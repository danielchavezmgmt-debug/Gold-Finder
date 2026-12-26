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
    local settings=G.config.load(prefs)
    local thread,deadline,left
    local function tick(force)
        left=left-1
        if force or left<=0 or clock()>=deadline then coroutine.yield() end
    end
    local function run()
        local seen,out={},{}
        for i=1,count do
            tick()
            local q=source.read(i)
            if type(q)~="table" or q.revision~=revision or not M.valid(q.itemID) or q.itemID==0
                or type(q.link)~="string" or #q.link>1024 or #q.link==0 or seen[q.link]
                or not M.valid(q.unit) or (q.unit==0 and not q.unresolved) then return nil,"INVALID_QUOTE" end
            seen[q.link]=true
            local fact=source.vendor(q.itemID,q.link,q)
            if fact and fact.itemID==q.itemID and fact.link==q.link then
                -- A one-unit comparison basis only, never executable depth.
                local row=G.normalize({kind="snapshot",itemID=q.itemID,link=q.link,quantity=1,
                    unit=q.unit,source=ctx.ticket,observed=at,ruleset=ctx.ruleset,verified=true,
                    fresh=true,complete=true},ctx)
                local key=G.itemKey(row)
                ports.facts[key]={identity=key,name=fact.name,price=fact.price,sellable=fact.sellable,
                    verified=fact.verified,valueVerified=fact.verified,complete=fact.complete,fresh=fact.fresh}
                local o=G.vendor.evaluate({row},ports,budget,settings).candidates[1]
                ports.facts[key]=nil
                if o then
                    out[#out+1]={itemID=q.itemID,link=q.link,index=i,quantity=1,supply=q.supply,level=q.level,depth=q.depth,name=o.name,cost=o.cost,
                        capital=o.capital,profit=o.profit,roi=o.roi,gross=o.gross,strategy="VENDOR",
                        confirmed=false,actionable=false,requiresConfirmation=true,confidence="CANDIDATE",
                        hypothetical=o.hypothetical}
                    if q.supply then out[#out].quantity=nil end
                end
            else job.unresolved=job.unresolved+1 end
            job.processed,job.excluded=i,i-#out
        end
        G.opportunity.rank(out,settings,{tick=tick})
        return out
    end
    thread=coroutine.create(run)
    function job:cancel()
        thread,source=nil,nil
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
