local _,G=...
-- A group is one purchase decision. Its exits are mutually exclusive.
function G.compare(rows,ports,budget,prefs,ctx)
    local vendor,vReason,cache=G.vendor.evaluate(rows,ports,budget,prefs)
    local market,mReason=G.market.evaluate(rows,ports,budget,prefs,ctx)
    local disenchant,dReason=G.disenchant.evaluate(rows,ports,budget,prefs,ctx)
    local result={disenchant=disenchant,disenchantReason=dReason,ranked={},groups={},vendor=vendor,market=market,
        vendorReason=vReason,marketReason=mReason}
    local function add(o)
        result.ranked[#result.ranked+1]=o
        if not o.confirmed then return end
        local group=result.groups[o.listingID]
        if not group then
            group={exits={},listingID=o.listingID}
            result.groups[o.listingID]=group
        end
        group.exits[o.strategy]=o
        -- Compare only identical purchase quantities. Never sum alternative exits.
        group.byQuantity=group.byQuantity or {}
        local comparison=group.byQuantity[o.quantity]
        if not comparison then
            comparison={cost=o.cost,exits={},highest=o.strategy,profit=o.profit}
            group.byQuantity[o.quantity]=comparison
        end
        comparison.exits[o.strategy]=o
        if o.profit>comparison.profit then
            comparison.highest,comparison.profit=o.strategy,o.profit
        elseif o.profit==comparison.profit and comparison.highest~=o.strategy then
            comparison.highest="TIE"
        end
    end
    for _,o in ipairs(vendor.ranked) do add(o) end
    for _,o in ipairs(market.ranked) do
        add(o)
        local facts=cache and cache[o.pricing.identity]
        if o.confirmed and facts and facts.value then
            local proceeds=G.money.multiply(facts.value,o.quantity)
            if proceeds then
                local fixed=G.money.profit(proceeds,o.cost)
                o.vendorFallback={quantity=o.quantity,profit=fixed,roi=G.money.roi(proceeds,o.cost),
                    capital=o.cost,fees=0,gross=proceeds,confidence="FIXED_SPREAD"}
                local group=result.groups[o.listingID]
                local difference=o.profit-fixed
                if G.money.valid(math.abs(difference)) then group.premium=difference end
                group.higherReturn=o.profit==fixed and "TIE" or (o.profit>fixed and "MARKET" or "VENDOR")
                group.comparedQuantity=o.quantity
            end
        end
    end
    for _,o in ipairs(disenchant.ranked) do add(o) end
    G.opportunity.rank(result.ranked,prefs)
    return result, (#result.ranked==0 and (mReason or vReason)) or nil
end
