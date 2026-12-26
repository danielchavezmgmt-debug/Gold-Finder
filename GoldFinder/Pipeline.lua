local _,G=...
-- FIFO eviction only forgets derived evidence. A miss recomputes it.
local function bounded(limit,stats,key)
    local ring,pos={},1
    stats[key]=0
    return setmetatable({}, {__newindex=function(t,k,v)
        if ring[pos] then t[ring[pos]]=nil end
        ring[pos]=k
        stats[key]=math.max(stats[key],pos)
        pos=pos%limit+1
        rawset(t,k,v)
    end})
end

local function worker(stage,tick,c,model)
    local stats=model and model.cache or {}
    local books=bounded(256,stats,"prices")
    local work={context=c,output=model,books=books,metadata=bounded(256,stats,"metadata"),tick=tick,stage=stage,
        loot={books=books,lots=bounded(64,stats,"lots"),quotes=bounded(256,stats,"materials")}}
    function work:evaluate(batch,first)
        local model,c=self.output,self.context
        local ranked={}
        for _,name in ipairs({"vendor","market","disenchant"}) do
            if model then stage(name) end
            tick(true)
            local result=G[name].evaluate(batch,c.ports,c.budget,c.prefs,c.ports.context,self)
            for _,o in ipairs(result.ranked) do
                if model then model:add(o,first+o.index-1) end
                ranked[#ranked+1]=o
            end
        end
        if model then stage("generate") end
        return {ranked=ranked}
    end
    function work:prepare() self.output:prepare(self) end
    function work:fresh() return worker(stage,tick,self.context) end
    return work
end

-- Synthetic caller supplies seconds and resumes explicitly. No timer ownership.
function G.pipeline(job,response,rows,ports,budget,prefs,options,valid)
    local clock,trace=options.clock,options.trace
    local units,seconds=options.units or 192,options.seconds or 0.003
    if type(clock)~="function" or not G.money.valid(units) or units<1 or units>4096
        or type(seconds)~="number" or not (seconds>0 and seconds<=1) then return nil,"BUDGET" end
    local left,deadline,start
    local function stage(name)
        if trace and job.stage then trace(job.stage,start) end
        job.stage=name
        if trace then start=clock() end
    end
    local function tick(force)
        if job.cancelled then coroutine.yield() end
        if left<=0 or ((force or left%16==0) and clock()>=deadline) then
            if trace then trace(job.stage,start) end
            coroutine.yield()
            if trace then start=clock() end
        end
        left=left-1
    end
    local function run()
        stage("normalize")
        if response then
            local seen,keys,n={},{},0
            for i in pairs(response.rows) do
                tick()
                if not G.money.valid(i) or i<1 or i>response.count then return nil,"INVALID_INDEX" end
                n=n+1
            end
            if n~=response.count then return nil,"INCOMPLETE" end
            for i=1,n do
                tick()
                local r,why=G.normalize(response.rows[i],ports.context)
                if not r or not r.complete or not r.fresh then return nil,why or "INCOMPLETE_OR_STALE" end
                if r.id then
                    if seen[r.id] then return nil,"DUPLICATE_ID" end
                    seen[r.id]=true
                end
                local k=G.itemKey(r)
                keys[k]=keys[k] or r.key
                r.key=keys[k]
                rows[i]=r
                job.processed=i
            end
            response=nil
        end
        local c={rows=rows,ports=ports,budget=budget,prefs=prefs}
        local model=G.results(rows,ports,budget,prefs,valid)
        c.work=worker(stage,tick,c,model)
        local plans,why=G.solveBatch(c)
        if not plans then return nil,why end
        model.plans,model.alternatives=plans,c.work.count
        stage("publish")
        tick()
        return model
    end
    local thread=coroutine.create(run)
    function job.release()
        thread,response,rows=nil,nil,nil
    end
    function job.resume()
        left,deadline=units,clock()+seconds
        local ok,result,why=coroutine.resume(thread)
        if not ok then return nil,"INVALID_INPUT" end
        if coroutine.status(thread)=="dead" then return result,why end
        return false
    end
    return true
end
