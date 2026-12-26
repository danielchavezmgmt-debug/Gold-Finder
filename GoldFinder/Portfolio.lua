local _,G=...
local M=G.money
-- Reprice only the selected source lots, with fresh provider lookups.
-- No solver resource marks or cached financial totals are trusted.
function G.validatePortfolio(c,solution,mode)
    local b=c.budget
    local extended=mode=="extended"
    if (extended and b.limit<=b.available) or
        (not extended and mode~="funded" and mode~="vendor") then return nil,"MODE" end
    local cap=extended and b.limit or math.min(b.limit,b.available)
    local wanted,selected,rows={},{},{}
    for _,a in ipairs(solution.picks) do
        if c.work then c.work.tick() end
        if wanted[a.id] or (mode=="vendor" and a.strategy~="VENDOR") then return nil,"DUPLICATE_OR_MODE" end
        wanted[a.id]=a
    end
    for _,row in ipairs(c.rows) do
        if c.work then c.work.tick() end
        if wanted[row.id] then
            if selected[row.id] then return nil,"DUPLICATE" end
            rows[#rows+1],selected[row.id]=row,row
        end
    end
    local groups,err=G.alternatives({rows=rows,work=c.work and c.work:fresh(),ports=c.ports,prefs=c.prefs,budget=b,cancelled=c.cancelled})
    if not groups then return nil,err end
    if #groups~=#solution.picks then return nil,"INELIGIBLE" end
    local t={mode=mode,status=solution.status,upper=solution.upper,states=solution.states,pruned=solution.pruned,
        available=b.available,limit=b.limit,cap=cap,picks={},cost=0,capital=0,units=0,whole=0,fraction=0,
        counts={VENDOR=0,MARKET=0,DISENCHANT=0},subtotal={VENDOR=0,MARKET=0,DISENCHANT=0},
        low=false,risk=0}
    local used={}
    for _,group in ipairs(groups) do
        if c.cancelled and c.cancelled() then return nil,"CANCELLED" end
        local a,row=wanted[group.id],selected[group.id]
        local quote
        for _,q in ipairs(group) do
            if c.work then c.work.tick() end
            if q.strategy==a.strategy and q.quantity==a.quantity then quote=q end
        end
        if not quote then return nil,"QUANTITY_OR_EXIT" end
        for field,value in pairs(quote) do
            if field~="locks" and a[field]~=value then return nil,"REPRICE_"..field end
        end
        for _,key in ipairs(quote.locks) do
            if used[key] then return nil,"SHARED_RESOURCE" end
            used[key]=true
        end
        local cost=row.total
        if row.kind=="commodity" then
            local left=a.quantity
            cost=0
            for _,tier in ipairs(row.tiers) do
                local take=math.min(left,tier.quantity)
                cost,left=cost+take*tier.unit,left-take
            end
            if left~=0 then return nil,"SUPPLY" end
        elseif a.quantity~=row.quantity then return nil,"STACK" end
        if not a.confirmed or cost~=a.cost or a.capital<cost or a.capital>cap-t.capital
            or a.whole<c.prefs.minimum or (a.strategy=="DISENCHANT" and a.eligibility~="ELIGIBLE")
            then return nil,"CAPITAL_OR_ELIGIBILITY" end
        local f=t.fraction+a.fraction
        if a.whole>M.max-t.whole-math.floor(f/10000) or a.quantity>M.max-t.units then return nil,"OVERFLOW" end
        t.whole,t.fraction=t.whole+a.whole+math.floor(f/10000),f%10000
        t.units,t.cost,t.capital=t.units+a.quantity,t.cost+cost,t.capital+a.capital
        local s=a.strategy
        t.counts[s],t.subtotal[s]=t.counts[s]+1,t.subtotal[s]+a.whole+math.floor(f/10000)
        t.low=t.low or a.confidence=="LOW" or a.lootConfidence=="LOW"
        t.risk=t.risk+a.risk
        t.picks[#t.picks+1]=quote
    end
    t.count=#t.picks
    t.posting=t.capital-t.cost
    t.remaining,t.remainingSelected=cap-t.capital,b.limit-t.capital
    t.goldLeft,t.additional=math.max(0,b.available-t.capital),math.max(0,t.capital-b.available)
    t.profit=t.whole+t.fraction/10000
    t.expectedWhole=t.subtotal.DISENCHANT
    t.subtotal.DISENCHANT=t.subtotal.DISENCHANT+t.fraction/10000
    if t.cost>0 then t.roi,t.capitalReturn=t.profit/t.cost*100,t.profit/t.capital*100 end
    t.warning=t.posting>0 or t.counts.MARKET+t.counts.DISENCHANT>0
    for _,field in ipairs({"whole","fraction","capital","risk"}) do
        if solution[field]~=t[field] then return nil,"TOTAL_"..field end
    end
    if solution.mode then
        for field,value in pairs(t) do
            if type(value)~="table" and value~=solution[field] then return nil,"SUMMARY_"..field end
        end
        for s,v in pairs(t.subtotal) do
            if solution.subtotal[s]~=v or solution.counts[s]~=t.counts[s] then return nil,"SUBTOTAL" end
        end
    end
    return t
end
