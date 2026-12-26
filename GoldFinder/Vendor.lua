local _, G = ...
local M, P, O = G.money, G.providers, G.opportunity
local V = {}
G.vendor = V
local function positive(n) return M.valid(n) and n > 0 end
V.key = G.itemKey

local function facts(ports, key)
    local info = ports.metadata:item(key)
    if type(info) ~= "table" or info.identity ~= key then return {error="IDENTITY"} end
    if info.sellable == false then return {error="UNSELLABLE"} end
    if info.sellable ~= true then return {error="SELLABILITY_UNKNOWN"} end
    if info.verified ~= true or info.fresh ~= true or info.complete ~= true then
        return {error="UNVERIFIED_METADATA"}
    end
    local value = ports.vendor:sellValue(key)
    if value == nil then return {error="MISSING_VALUE"} end
    if not positive(value) or info.valueVerified ~= true then return {error="INVALID_VALUE"} end
    return { value=value, name=type(info.name)=="string" and info.name or nil }
end

-- A tier schedule certifies divisible quantities in these fixtures only.
-- Nondecreasing costs make the strictly profitable prefix optimal.
local function prefix(row, limit, value)
    local total, count, previous = 0, 0, 0
    local depth, quantity, cost, price = 0, 0, 0, nil
    local entries = 0
    if type(row.tiers) ~= "table" or row.unit ~= nil then return nil,"TIERS" end
    for i in pairs(row.tiers) do
        if not positive(i) then return nil,"TIERS" end
        entries = entries + 1
    end
    for i = 1, entries do
        local t = row.tiers[i]
        if type(t) ~= "table" or not positive(t.quantity) or not positive(t.unit)
            or t.unit < previous then return nil,"TIERS" end
        local extended = M.multiply(t.quantity, t.unit)
        if not extended or not M.valid(total + extended) or not M.valid(count + t.quantity) then
            return nil,"OVERFLOW"
        end
        if total < limit then
            local take = math.min(t.quantity, math.floor((limit - total) / t.unit))
            depth = depth + take
            if take > 0 and t.unit < value then
                if quantity == 0 then price = t.unit elseif price ~= t.unit then price = nil end
                quantity = quantity + take
                cost = cost + take * t.unit
            end
        end
        total, count, previous = total + extended, count + t.quantity, t.unit
    end
    if total ~= row.total or count ~= row.quantity then return nil,"TIER_CONFLICT" end
    if depth == 0 then return nil,"BUDGET" end
    if quantity == 0 then return nil,"NO_PROFIT" end
    return quantity, cost, depth, price
end

local function evaluate(row, index, budget, minimum, ports, cache, work)
    if type(row) ~= "table" or (row.source ~= "synthetic" and not (ports.context and ports.context.ticket and row.source==ports.context.ticket)) then return nil,"SOURCE" end
    if row.bidOnly ~= false then return nil,"BID_ONLY" end
    if row.complete ~= true or row.fresh ~= true or not M.valid(row.observed) then
        return nil,"STALE_OR_INCOMPLETE"
    end
    if not positive(row.quantity) or not positive(row.total) or row.verified ~= true
        or (row.unit ~= nil and (not positive(row.unit) or M.multiply(row.unit,row.quantity) ~= row.total))
        then return nil,"UNVERIFIED_COST" end
    if row.kind ~= "item" and row.kind ~= "commodity" and row.kind ~= "snapshot" then
        return nil,"TYPE"
    end
    if (row.id ~= nil and not positive(row.id)) or (row.kind == "snapshot" and row.id ~= nil)
        or (row.status == "confirmed" and (not row.id or row.reason or row.requiresConfirmation ~= false))
        or (row.status ~= "confirmed" and (row.status ~= "candidate" or row.requiresConfirmation ~= true
            or (row.reason ~= "NO_ID" and row.reason ~= "UNCONFIRMED"))) then
        return nil,"CONFIRMATION_CONFLICT"
    end
    local key = V.key(row)
    if not key then return nil,"IDENTITY" end
    local info = cache[key]
    if not info then
        info = facts(ports, key)
        cache[key] = info
    end
    if info.error then return nil,info.error end
    local q, cost, depth, unit = row.quantity, row.total, row.quantity, row.unit
    if row.kind == "commodity" then
        q, cost, depth, unit = prefix(row, budget.limit, info.value)
        if not q then return nil,cost end
    elseif row.tiers ~= nil then return nil,"TIERS"
    elseif cost > budget.limit then return nil,"BUDGET"
    elseif q == 1 then unit = cost end
    local gross = M.multiply(q, info.value)
    if not gross then return nil,"OVERFLOW" end
    return O.build(row,index,{
        strategy="VENDOR", name=info.name, quantity=q, depth=depth, cost=cost, unitCost=unit,
        unitExit=info.value, gross=gross, fees=0, confidence="FIXED_SPREAD",
        explanation="NPC proceeds exceed purchase cost. Availability may change."
    },budget,minimum,work)
end

function V.evaluate(rows, ports, budget, prefs, _, work)
    local result = { ranked={}, actionable={}, candidates={}, hypothetical={}, excluded={} }
    if not prefs or prefs.vendor ~= true then return result,"FILTERED" end
    if not budget or not M.valid(budget.limit) or not M.valid(budget.available)
        or not M.valid(prefs.minimum) then return result,"INVALID_LIMIT" end
    local block = P.block(ports and ports.metadata,"metadata") or P.block(ports and ports.vendor,"vendor")
    if block then return result,block end
    local cache, seen = work and work.metadata or {}, {}
    for _,row in ipairs(rows) do
        if type(row) == "table" and positive(row.id) then
            seen[row.id] = (seen[row.id] or 0) + 1
        end
    end
    for i,row in ipairs(rows) do
        local opp, reason
        if type(row)=="table" and positive(row.id) and seen[row.id] > 1 then
            reason = "DUPLICATE_ID"
        else
            opp, reason = evaluate(row,i,budget,prefs.minimum,ports,cache,work)
        end
        if opp then result.ranked[#result.ranked+1] = opp
        else result.excluded[i] = reason end
    end
    if work then return result end
    O.rank(result.ranked,prefs)
    for _,opp in ipairs(result.ranked) do
        local bucket = opp.requiresConfirmation and result.candidates
            or (opp.affordable and result.actionable or result.hypothetical)
        bucket[#bucket+1] = opp
    end
    return result, nil, cache
end
