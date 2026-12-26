local _, G = ...
local M = G.money
local O = {}
G.opportunity = O

-- Only verified monetary inputs reach this common, strategy-independent filter.
function O.build(row, index, quote, budget, minimum, work)
    local cost, gross, fees = quote.cost, quote.gross, quote.fees
    if not M.valid(cost) or cost == 0 or not M.valid(gross) or not M.valid(fees)
        or not M.valid(minimum) then return nil, "MONEY" end
    local capital = quote.capital or cost
    if not M.valid(capital) or capital < cost then return nil, "CAPITAL" end
    if capital > budget.limit then return nil, "BUDGET" end
    if fees >= gross then return nil, "NO_PROFIT" end
    -- Distribution quotes supply exact weighted numerators in a common scale.
    local scale = quote.scale or 1
    local basis = M.multiply(cost,scale)
    if not basis or scale==0 then return nil,"OVERFLOW" end
    local profit = M.profit(gross - fees, basis)
    if profit <= 0 then return nil, "NO_PROFIT" end
    if math.floor(profit / scale) < minimum then return nil, "BELOW_MINIMUM" end
    local confirmed = row.status == "confirmed" and not row.requiresConfirmation
    local needed = math.max(0, capital - budget.available)
    local key = row.key
    -- Batch quotes are private to one evaluation. Reuse their fields through
    -- summary extraction. The lazy detail path still builds a complete record.
    if work then
        quote.index,quote.itemID,quote.listingID=index,key.itemID,row.id
        quote.profit,quote.roi,quote.capital=profit/scale,M.roi(gross-fees,basis),capital
        quote.confirmed,quote.actionable=confirmed,confirmed and needed==0
        quote.confidence=quote.pricingConfidence or (confirmed and quote.confidence or "CANDIDATE")
        return quote
    end
    return {
        opportunityID = quote.strategy .. "/" .. string.format("%d", index),
        listingID = row.id, source = row.source, observed = row.observed, index = index,
        itemID = key.itemID, name = quote.name, link = row.link, kind = row.kind,
        variant = { level = key.level, suffix = key.suffix, species = key.species },
        strategy = quote.strategy, quantity = quote.quantity, affordableQuantity = quote.depth,
        unitCost = quote.unitCost, cost = cost, unitExit = quote.unitExit,
        gross = gross / scale, fees = fees / scale, profit = profit / scale, roi = M.roi(gross - fees, basis),
        budget = budget.limit, capital = capital, acquisitionAffordable = cost <= budget.available,
        remaining = budget.limit - capital, additional = needed,
        affordable = needed == 0, hypothetical = needed > 0,
        confirmed = confirmed, requiresConfirmation = not confirmed,
        actionable = confirmed and needed == 0, reason = row.reason,
        confidence = quote.pricingConfidence or (confirmed and quote.confidence or "CANDIDATE"),
        explanation = quote.explanation
    }
end

local quality = { FIXED_SPREAD=4, HIGH=3, MODERATE=2, LOW=1, CANDIDATE=0 }
function O.rank(list, prefs, work)
    local field = prefs.sort
    G.order(list,work,function(a,b)
        local x,y = a[field], b[field]
        if field == "confidence" then
            x,y = quality[a.confidence], quality[b.confidence]
        elseif field == "risk" then
            x,y = a.riskOrder or (a.confirmed and 0 or 4), b.riskOrder or (b.confirmed and 0 or 4)
        end
        if x ~= y then
            if prefs.descending then return x > y end
            return x < y
        end
        if a.itemID ~= b.itemID then return a.itemID < b.itemID end
        if a.listingID ~= b.listingID then
            if not a.listingID then return false end
            if not b.listingID then return true end
            return a.listingID < b.listingID
        end
        if a.index == b.index then return a.strategy < b.strategy end
        return a.index < b.index
    end)
end
