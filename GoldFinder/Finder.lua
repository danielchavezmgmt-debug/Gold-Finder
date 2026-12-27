local _,G=...
local M=G.money
local F={blocked="Open the native AH and check readiness. Finish diagnostics or listing inspection first."}
G.finder=F

-- Consumer for completed, locally owned snapshots only. One quote per exact link, in
-- copper per unit. A historical low is never a purchasable listing.
function F.begin(source,budget,prefs,clock,manual)
    if manual~=true or type(source)~="table" or type(clock)~="function" or not budget or source.origin~="Forever" or (source.kind~="full" and source.kind~="summary")
        or source.complete~=true or not M.valid(source.count) or source.count>50000
        or not M.valid(source.completed) or type(source.read)~="function"
        or type(source.vendor)~="function" or type(source.current)~="function" or not source.revision then return nil,"UNVERIFIED" end
    local count,revision,at=source.count,source.revision,source.completed
    local ports=G.foundation.ports()
    local gate=G.providers.snapshot(ports)
    local ctx={ticket={},ruleset="Forever",now=at}
    gate(ctx)
    local job={processed=0,excluded=0,unresolved=0}
    local stats={total=count,valued=0,uncached=0,missing=0,identity=0,auction=0,category=0,stack=0,
        price=0,zero=0,loss=0,minimum=0,budget=0,filtered=0,other=0,qualified=0,requested=0,prepared=0,suffixKeys=0,suffixValued=0}
    stats.origin="Saved snapshot"
    for _,k in ipairs({"ids","eligible","unknown","hits","lateHits","reuse","prior","queued","dispatched","events",
        "resolved","failed","timedOut","deferred","loginStart","loginEnd","variants","matched","noLink","wrongLink",
        "mismatch","budgetProfit","budgetMinimum","bonus"}) do stats[k]=0 end
    job.stats=stats
    local settings=G.config.load(prefs)
    local thread,deadline,left
    local function tick(force)
        left=left-1
        if force or left<=0 or clock()>=deadline then coroutine.yield() end
    end
    local function run()
        if source.prepare then source.prepare(source.read,count,tick,stats,job,clock) end
        local seen,out={},{}
        for i=1,count do
            tick()
            local q=source.read(i)
            if type(q)~="table" or q.revision~=revision or not M.valid(q.itemID) or q.itemID==0
                or type(q.link)~="string" or #q.link>1024 or #q.link==0 or seen[q.link]
                or not M.valid(q.unit) or (q.unit==0 and not q.unresolved) then return nil,"INVALID_QUOTE" end
            seen[q.link]=true
            local fact,reason=source.vendor(q.itemID,q.link,q,stats,job.cache)
            if fact and fact.itemID==q.itemID and fact.link==q.link then
                -- A one-unit comparison basis only, never executable depth.
                local row=G.normalize({kind="snapshot",itemID=q.itemID,link=q.link,quantity=1,
                    unit=q.unit,source=ctx.ticket,observed=at,ruleset=ctx.ruleset,verified=true,
                    fresh=true,complete=true},ctx)
                local key=G.itemKey(row)
                ports.facts[key]={identity=key,name=fact.name,price=fact.price,sellable=fact.sellable,
                    verified=fact.verified,valueVerified=fact.verified,complete=fact.complete,fresh=fact.fresh}
                local result,blocked=G.vendor.evaluate({row},ports,budget,settings)
                local o=result.candidates[1]
                local code=result.excluded[1] or blocked
                reason=o and "qualified" or code=="BUDGET" and "budget" or code=="NO_PROFIT" and "loss"
                    or code=="BELOW_MINIMUM" and "minimum" or code=="FILTERED" and "filtered" or "other"
                if reason=="budget" and M.valid(fact.price) and fact.price>q.unit then
                    stats.budgetProfit=stats.budgetProfit+1
                    if fact.price-q.unit>=settings.minimum then stats.budgetMinimum=stats.budgetMinimum+1 end
                end
                if reason~="other" then stats.valued=stats.valued+1 end
                ports.facts[key]=nil
                if o then
                    out[#out+1]={itemID=q.itemID,link=q.link,index=i,quantity=1,supply=q.supply,level=q.level,suffix=q.suffix,depth=q.depth,name=o.name,cost=o.cost,
                        capital=o.capital,profit=o.profit,roi=o.roi,gross=o.gross,strategy="VENDOR",
                        confirmed=false,actionable=false,requiresConfirmation=true,confidence="CANDIDATE",
                        hypothetical=o.hypothetical}
                    if q.supply then out[#out].quantity=nil end
                end
            elseif not stats[reason] then reason="missing" end
            if q.suffix and q.suffix~=0 then
                stats.suffixKeys=stats.suffixKeys+1
                if reason=="qualified" or reason=="budget" or reason=="loss" or reason=="minimum" or reason=="filtered" then
                    stats.suffixValued=stats.suffixValued+1
                end
            end
            stats[reason]=stats[reason]+1
            job.unresolved=i-stats.valued
            job.processed,job.excluded=i,i-#out
        end
        G.opportunity.rank(out,settings,{tick=tick})
        return out
    end
    thread=coroutine.create(run)
    function job:cancel()
        if self.stopLoading then self.stopLoading() end
        thread,source,self.cache=nil,nil,nil
        gate(nil)
    end
    local function current()
        if not source then return false end
        local ok,value=pcall(source.current,revision,at)
        return ok and value==true and source and source.revision==revision and source.count==count and source.completed==at and source.complete==true
    end
    function job:step()
        if not thread or not current() then self:cancel() return nil,"STALE" end
        deadline,left=clock()+0.002,64
        local co=thread
        local ok,result,why=coroutine.resume(co)
        if not ok or not current() then self:cancel() return nil,ok and "STALE" or "FAILED" end
        if coroutine.status(co)~="dead" then return false end
        self:cancel()
        return result,why
    end
    return job
end
