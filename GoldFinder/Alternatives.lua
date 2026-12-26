local _,G=...
local M=G.money
-- Dense transient candidates. Repricing always reconstructs named fields
-- independently, and only those validated quotes reach the public portfolio.
local field={id=1,key=2,name=3,strategy=4,quantity=5,cost=6,capital=7,whole=8,
    fraction=9,locks=10,risk=11,confidence=12,lootConfidence=13,eligibility=14,confirmed=15,depth=16}
local candidate={__index=function(t,k)
    local i=field[k]
    if i then return t[i] end
end}
-- Exclusive resources are scoped to this batch's single ruleset.
local function resources(row,o)
    local keys={}
    if row.kind=="commodity" then keys[1]="buy/"..string.format("%.0f",row.key.itemID) end
    if o.strategy=="MARKET" then keys[#keys+1]="sell/"..string.format("%.0f",row.key.itemID) end
    if o.strategy=="DISENCHANT" then
        local seen={}
        for _,branch in ipairs(o.projection.outcomes) do
            for _,d in ipairs(branch.basket.materials) do
                if not seen[d.itemID] then
                    keys[#keys+1]="sell/"..string.format("%.0f",d.itemID)
                    seen[d.itemID]=true
                end
            end
        end
    end
    return keys
end

function G.alternatives(c)
    local rows,b,p,ctx=c.rows,c.budget,c.prefs,c.ports and c.ports.context
    if type(rows)~="table" or not b or not p or not ctx or not M.valid(ctx.now)
        or type(ctx.ruleset)~="string" or ctx.ruleset=="" or not M.valid(p.minimum)
        or not M.valid(b.limit) or not M.valid(b.available) or b.funded~=math.min(b.limit,b.available)
        then return nil,"INVALID_INPUT" end
    if #rows>50000 then return nil,"RESOURCE_LIMIT" end
    local work=c.work
    local ids,groups,count,n,edges={},{},0,0,0
    for i,row in pairs(rows) do
        if work then work.tick() end
        n=n+1
        if n>50000 or not M.valid(i) or i==0 or i>#rows or type(row)~="table" then return nil,"INVALID_INPUT" end
        if M.valid(row.id) then ids[row.id]=(ids[row.id] or 0)+1 end
    end
    if n~=#rows then return nil,"INVALID_INPUT" end
    local size=work and 8 or 128
    for first=1,n,size do
        if c.cancelled and c.cancelled() then return nil,"CANCELLED" end
        local batch,map={},{}
        for i=first,math.min(first+size-1,n) do
            local r=rows[i]
            if work or ids[r.id]==1 and r.status=="confirmed" and not G.validatePurchase(r,ctx) and G.itemKey(r) then
                batch[#batch+1]=r
            end
        end
        local result=work and work:evaluate(batch,first) or G.compare(batch,c.ports,b,p,ctx)
        for _,o in ipairs(result.ranked) do
            local row,s=batch[o.index],o.strategy
            local risk=o.riskOrder or 0
            if o.confirmed and (not work or (ids[row.id]==1 and not G.validatePurchase(row,ctx) and G.itemKey(row))) and (s~="DISENCHANT" or (o.eligibility=="ELIGIBLE" and o.lootVerified))
                and risk<=(p.maxRisk or 4) and (p.allowLow~=false or
                (o.confidence~="LOW" and o.lootConfidence~="LOW")) then
                local locks=resources(row,o)
                local function add(work,groups,q,cost,capital,profit,fraction)
                    if work then work.tick() end
                    if profit<p.minimum or (profit==0 and fraction==0) then return end
                    local g=map[row.id]
                    if not g then
                        g={id=row.id,key=G.itemKey(row),available=row.quantity,itemID=o.itemID}
                        map[row.id]=g
                        groups[#groups+1]=g
                    end
                    count=count+1
                    edges=edges+#locks
                    if work and work.output then
                        g[#g+1]=setmetatable({row.id,g.key,o.name,s,q,cost,capital,profit,fraction,
                            locks,risk,o.confidence,o.lootConfidence,o.eligibility,true,
                            o.pricing and o.pricing.limit or row.quantity},candidate)
                        return
                    end
                    g[#g+1]={id=row.id,key=g.key,name=o.name,strategy=s,quantity=q,cost=cost,
                        capital=capital,whole=profit,fraction=fraction,locks=locks,risk=risk,
                        confidence=o.confidence,lootConfidence=o.lootConfidence,eligibility=o.eligibility,
                        confirmed=true,depth=o.pricing and o.pricing.limit or row.quantity}
                end
                if s=="MARKET" then
                    for _,a in ipairs(o.alternatives) do add(work,groups,a.quantity,a.cost,a.capital,a.profit,0) end
                elseif s=="DISENCHANT" then
                    local v=o.projection.profitNumerator
                    add(work,groups,o.quantity,o.cost,o.capital,math.floor(v/10000),v%10000)
                elseif row.kind=="commodity" then
                    if o.quantity>256 then return nil,"RESOURCE_LIMIT" end
                    local cost,q=0,0
                    for _,tier in ipairs(row.tiers) do
                        for j=1,math.min(tier.quantity,o.quantity-q) do
                            q,cost=q+1,cost+tier.unit
                            add(work,groups,q,cost,cost,M.profit(M.multiply(o.unitExit,q),cost),0)
                        end
                    end
                else add(work,groups,o.quantity,o.cost,o.capital,o.profit,0) end
                if count>150000 or edges>300000 then return nil,"RESOURCE_LIMIT" end
            end
        end
    end
    if work then work.count=count end
    G.order(groups,work,function(a,b) return a.id<b.id end)
    return groups
end
