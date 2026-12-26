local _, G = ...
local M,F,P,O=G.money,G.fees,G.pricing,G.opportunity
local Market={}
G.market=Market
local function positive(n) return M.valid(n) and n>0 end
local discount,validate=P.discount,G.validatePurchase

local function evaluate(row,index,ports,budget,prefs,ctx,cache,work)
    local reason=validate(row,ctx)
    if reason then return nil,reason end
    local key=G.itemKey(row)
    local e=P.get(cache,ports,key,ctx,row.id)
    if not e or e.confidence=="INSUFFICIENT_DATA" then return nil,"INSUFFICIENT_DATA" end
    local tiers=row.tiers
    if not tiers and row.quantity>e.limit then return nil,"DEPTH" end
    local best,alternatives=nil,{}
    local cost,tier,used=0,1,0
    local first=tiers and 1 or row.quantity
    local last=math.min(row.quantity,e.limit)
    local depth=0
    for q=first,last do
        local anchor,unit=e.anchor,row.unit
        if tiers then
            local t=tiers[tier]
            cost=cost+t.unit
            if tier==1 then unit=t.unit end
            used=used+1
            if used==t.quantity then tier,used=tier+1,0 end
            -- Remaining units can depress the quote, never raise the independent anchor.
            if tiers[tier] then anchor=math.min(anchor,tiers[tier].unit) end
        else
            cost=row.total
            if q==1 then unit=cost end
        end
        local haircut=math.min(q-1,20)
        local price=discount(anchor,95-haircut)
        -- A one-copper residual ask can round down to zero. Larger prefixes
        -- may remove that tier, so skip this quote without ending the search.
        if price>0 then
            local quote=F.quote(ctx.fees,cost,q,price,0)
            if not quote then return nil,"OVERFLOW" end
            if quote.capital>budget.limit then reason="BUDGET" break end
            depth=q
            alternatives[#alternatives+1]={quantity=q,cost=cost,capital=quote.capital,
                unitExit=price,profit=quote.profit}
            if not best or quote.profit>best.profit then
                best=quote
                best.quantity,best.cost,best.unitCost=q,cost,unit
                best.anchor,best.haircut=anchor,haircut
            end
        else
            reason="UNPRICEABLE"
        end
    end
    if not best then return nil,reason or "DEPTH" end
    best.strategy,best.name,best.depth="MARKET",e.name,depth
    best.pricingConfidence,best.unitExit=e.confidence,best.unit
    best.explanation="Below competing and historical asks after fees. Sale uncertain."
    local o,err=O.build(row,index,best,budget,prefs.minimum,work)
    if not o then return nil,err end
    o.pricing=e
    o.estimated=true
    o.riskOrder=not o.confirmed and 4 or ({HIGH=1,MODERATE=2,LOW=3})[e.confidence]
    if work then o.alternatives=alternatives return o end
    o.risk=({"RESALE","ELEVATED","HIGH","UNCONFIRMED"})[o.riskOrder]
    o.warning=e.confidence=="LOW" and "LOW evidence — fragile price estimate" or "Asks only. Demand unknown."
    o.alternatives=alternatives
    o.commission,o.deposit,o.refund=best.commission,best.deposit,best.refund
    o.nonrefundable,o.netProceeds=best.nonrefundable,best.net
    o.breakEven=F.breakEven(ctx.fees,best.cost,best.quantity)
    o.scenarios={base=best,unsold={loss=ctx.fees.deposit+ctx.fees.other,retained=true}}
    for name,factor in pairs({conservative=90,favorable=100}) do
        o.scenarios[name]=F.quote(ctx.fees,best.cost,best.quantity,
            discount(best.anchor,factor-best.haircut),0)
    end
    o.scenarios.relist={}
    for n=1,2 do
        o.scenarios.relist[n]=F.quote(ctx.fees,best.cost,best.quantity,best.unit,n)
    end
    return o
end

function Market.evaluate(rows,ports,budget,prefs,ctx,work)
    local result={ranked={},actionable={},hypothetical={},candidates={},excluded={}}
    if not prefs or prefs.market~=true then return result,"FILTERED" end
    if not budget or not M.valid(budget.limit) or not M.valid(budget.available)
        or not M.valid(prefs.minimum) then return result,"INVALID_LIMIT" end
    local block=G.providers.block(ports and ports.market,"market")
        or G.providers.block(ports and ports.history,"history")
    if block then return result,block end
    if type(ctx)~="table" or not M.valid(ctx.now) or type(ctx.ruleset)~="string"
        or ctx.ruleset=="" or not F.valid(ctx.fees) then return result,"INSUFFICIENT_DATA" end
    local seen,cache={},work and work.books or {}
    for _,r in ipairs(rows) do
        if type(r)=="table" and positive(r.id) then seen[r.id]=(seen[r.id] or 0)+1 end
    end
    for i,r in ipairs(rows) do
        local o,why
        if type(r)=="table" and positive(r.id) and seen[r.id]>1 then why="DUPLICATE_ID"
        else o,why=evaluate(r,i,ports,budget,prefs,ctx,cache,work) end
        if o then result.ranked[#result.ranked+1]=o else result.excluded[i]=why end
    end
    if work then return result end
    O.rank(result.ranked,prefs)
    for _,o in ipairs(result.ranked) do
        local list=o.requiresConfirmation and result.candidates or
            (o.affordable and result.actionable or result.hypothetical)
        list[#list+1]=o
    end
    return result
end
