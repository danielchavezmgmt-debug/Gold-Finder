local _,G=...
local mass=G.loot.mass
local Q={limit=math.floor(G.money.max/mass)}
G.probability=Q

-- Operate in integer ten-thousandths of a copper. Bound each nonnegative
-- component before weighting so no numerator can exceed the exact domain.
local function add(a,b)
    if not G.money.valid(b) or b>Q.limit-a then return nil end
    return a+b
end

local function branch(o,d,ports,ctx,cache)
    if d.extra>Q.limit then return nil,"OVERFLOW" end
    local b={id=o.id,weight=o.weight,materials={},gross=0,commission=0,
        expenses=d.extra,deposit=0,refund=0,posting=d.extra,failed=d.extra,
        retryFees=d.extra,retryPosting=d.extra}
    for i,drop in ipairs(o.drops) do
        local item,reason=G.materials.quote(drop,ports,ctx,cache)
        if not item then return nil,reason end
        b.materials[i]=item
        local s=item.sale
        b.gross=add(b.gross,s.gross)
        b.commission=add(b.commission,s.commission)
        b.expenses=add(b.expenses,s.nonrefundable)
        b.deposit=add(b.deposit,s.deposit)
        b.refund=add(b.refund,s.refund)
        b.posting=add(b.posting,s.capital)
        b.failed=add(b.failed,item.failedCost)
        b.retryFees=add(b.retryFees,item.relist.fees)
        b.retryPosting=add(b.retryPosting,item.relist.capital)
        if not (b.gross and b.commission and b.expenses and b.deposit and b.refund
            and b.posting and b.failed and b.retryFees and b.retryPosting) then return nil,"OVERFLOW" end
    end
    b.fees=add(b.commission,b.expenses)
    if not b.fees then return nil,"OVERFLOW" end
    b.net=b.gross-b.fees
    return b
end

local grade={HIGH=3,MODERATE=2,LOW=1}
function Q.model(d,ports,ctx,cache)
    local m={branches={},quantities={},gross=0,fees=0,posting=0,deposit=0,commission=0,
        maxPosting=0,minPosting=Q.limit,maxRetry=0,confidence="HIGH"}
    for i,o in ipairs(d.outcomes) do
        local b,reason=branch(o,d,ports,ctx,cache)
        if not b then return nil,reason end
        m.branches[i]=b
        m.minPosting=math.min(m.minPosting,b.posting)
        m.maxPosting=math.max(m.maxPosting,b.posting)
        m.maxRetry=math.max(m.maxRetry,b.retryPosting)
        for _,k in ipairs({"gross","fees","posting","commission","deposit"}) do
            m[k]=m[k]+b[k]*o.weight
        end
        for _,t in ipairs(b.materials) do
            m.quantities[t.key]=(m.quantities[t.key] or 0)+o.weight*t.quantity
            local c=t.pricing.confidence
            if grade[c]<grade[m.confidence] then m.confidence=c end
        end
    end
    return m
end

function Q.project(m,cost,minimum,compact)
    local maxCapital=add(cost,m.maxPosting)
    if not maxCapital or not add(cost,m.maxRetry) then return nil,"OVERFLOW" end
    local p={loss=0,even=0,gain=0,threshold=0,minCapital=cost+m.minPosting,
        maxCapital=maxCapital,capitalNumerator=mass*cost+m.posting,
        netNumerator=m.gross-m.fees,outcomes={},scale=mass}
    p.profitNumerator=p.netNumerator-cost*mass
    if math.abs(p.profitNumerator)>G.money.max then return nil,"OVERFLOW" end
    for i,b in ipairs(m.branches) do
        local profit=b.net-cost
        if math.abs(profit)>Q.limit or math.abs(b.gross-b.retryFees-cost)>Q.limit then
            return nil,"OVERFLOW"
        end
        p.minimum=math.min(p.minimum or profit,profit)
        p.maximum=math.max(p.maximum or profit,profit)
        local k=profit<0 and "loss" or (profit==0 and "even" or "gain")
        p[k]=p[k]+b.weight
        if profit>=minimum then p.threshold=p.threshold+b.weight end
        p.outcomes[i]=compact and {basket=b} or {basket=b,weight=b.weight,cost=cost,capital=cost+b.posting,profit=profit,
            retryProfit=b.gross-b.retryFees-cost,retryCapital=cost+b.retryPosting}
    end
    return p
end
