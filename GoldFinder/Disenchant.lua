local _,G=...
local D,L,Q,O= {},G.loot,G.probability,G.opportunity
G.disenchant=D

local function model(row,ports,ctx,cache)
    local key=L.lookup(row)
    if not key then return nil,"LOT_LIMIT" end
    if cache.lots[key] then return cache.lots[key].data,cache.lots[key].reason end
    local d,reason=L.validate(ports.disenchant:outcomes(key),row,ctx)
    local data
    if d then
        local stats
        stats,reason=Q.model(d,ports,ctx,cache)
        if stats then data={loot=d,stats=stats,eligibility=G.enchanting(d,ctx.player)} end
    end
    cache.lots[key]={data=data,reason=reason}
    return data,reason
end

local function evaluate(row,index,ports,budget,prefs,ctx,cache,work)
    local why=G.validatePurchase(row,ctx)
    if why then return nil,why end
    if row.kind~="item" and row.kind~="snapshot" then return nil,"EQUIPMENT_ONLY" end
    if row.total>Q.limit then return nil,"OVERFLOW" end
    local data,reason=model(row,ports,ctx,cache)
    if not data then return nil,reason end
    local m,d=data.stats,data.loot
    local p,err=Q.project(m,row.total,prefs.minimum,work)
    if not p then return nil,err end
    local o,block=O.build(row,index,{strategy="DISENCHANT",name=d.name,
        quantity=row.quantity,depth=row.quantity,cost=row.total,
        unitCost=row.quantity==1 and row.total or row.unit,capital=p.maxCapital,
        scale=L.mass,gross=m.gross,fees=m.fees,pricingConfidence=m.confidence,
        explanation="Weighted material proceeds exceed cost if the drops sell."},budget,prefs.minimum,work)
    if not o then return nil,block end
    o.eligibility,o.lootVerified,o.lootConfidence=data.eligibility,d.verified,d.confidence
    o.projection=p
    o.riskOrder=not o.confirmed and 4 or
        ((m.confidence=="LOW" or d.confidence=="LOW" or p.loss>0) and 3 or 2)
    if o.eligibility~="ELIGIBLE" then
        o.actionable=false
        o.riskOrder=4
    end
    if work then return o end
    o.expected=true
    o.skill,o.profession,o.specialization=d.skill,d.profession,d.specialization
    o.distributionID=d.id
    o.ruleset,o.lootSource,o.lootVersion=d.ruleset,d.source,d.version
    o.category,o.quality,o.level=d.category,d.quality,d.level
    o.materialConfidence=m.confidence
    o.risk="LOOT_AND_RESALE"
    o.expectedGross,o.expectedFees,o.expectedProfit,o.expectedROI=o.gross,o.fees,o.profit,o.roi
    o.expectedCommission,o.expectedDeposit=m.commission/L.mass,m.deposit/L.mass
    o.expectedNet=p.netNumerator/L.mass
    o.expectedCapital=p.capitalNumerator/L.mass
    o.minCapital,o.maxCapital=p.minCapital,p.maxCapital
    o.quantityNumerators=m.quantities
    o.alternatives={{quantity=o.quantity,cost=o.cost,profit=o.profit,capital=o.capital}}
    return o
end

function D.evaluate(rows,ports,budget,prefs,ctx,work)
    local result={ranked={},excluded={},actionable={},candidates={},hypothetical={},restricted={}}
    if not prefs or prefs.disenchant~=true then return result,"FILTERED" end
    if not budget or not G.money.valid(budget.limit) or not G.money.valid(budget.available)
        or not G.money.valid(prefs.minimum) then return result,"INVALID_LIMIT" end
    for _,role in ipairs({"disenchant","market","history"}) do
        local reason=G.providers.block(ports and ports[role],role)
        if reason then return result,reason end
    end
    if type(ctx)~="table" or type(ctx.ruleset)~="string" or ctx.ruleset==""
        or not G.money.valid(ctx.now) or type(ctx.materialFees)~="table" then return result,"SCOPE" end
    local seen,cache={},work and work.loot or {lots={},quotes={},books={}}
    for _,r in ipairs(rows) do
        if type(r)=="table" and G.money.valid(r.id) then seen[r.id]=(seen[r.id] or 0)+1 end
    end
    for i,row in ipairs(rows) do
        local o,reason
        if type(row)=="table" and G.money.valid(row.id) and seen[row.id]>1 then
            reason="DUPLICATE_ID"
        else
            o,reason=evaluate(row,i,ports,budget,prefs,ctx,cache,work)
        end
        if o then result.ranked[#result.ranked+1]=o else result.excluded[i]=reason end
    end
    if work then return result end
    O.rank(result.ranked,prefs)
    for _,o in ipairs(result.ranked) do
        local bucket=o.requiresConfirmation and result.candidates
            or (o.eligibility~="ELIGIBLE" and result.restricted)
            or (o.affordable and result.actionable or result.hypothetical)
        bucket[#bucket+1]=o
    end
    return result
end
