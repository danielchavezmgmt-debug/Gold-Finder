local _, G = ...
local valid = G.money.valid
local function positive(x) return valid(x) and x > 0 end
local multiply = G.money.multiply

local flags={"complete", "fresh", "verified", "confirmed", "bidOnly"}
local amounts={"unit", "total", "rawPrice"}
local variants={"level", "suffix", "species"}
function G.normalize(r,ctx)
    if type(r) ~= "table" or not positive(r.itemID) or not positive(r.quantity)
        or not valid(r.observed) or (r.source ~= "synthetic" and not (ctx and ctx.ticket and r.source==ctx.ticket))
        or (r.kind ~= "item" and r.kind ~= "commodity" and r.kind ~= "snapshot")
        or (r.link ~= nil and type(r.link) ~= "string")
        or (r.id ~= nil and not positive(r.id))
        or (r.kind == "item" and r.tiers ~= nil)
        or (r.kind == "snapshot" and r.id ~= nil) then return nil, "INVALID_ROW" end
    for _, key in ipairs(flags) do
        if r[key] ~= nil and type(r[key]) ~= "boolean" then return nil, "INVALID_FLAG" end
    end
    for _, key in ipairs(amounts) do
        if r[key] ~= nil and not positive(r[key]) then return nil, "INVALID_PRICE" end
    end
    local key = { itemID = r.itemID }
    for _, field in ipairs(variants) do
        if r[field] ~= nil and not valid(r[field]) then return nil, "INVALID_KEY" end
        key[field] = r[field]
    end
    local out = { key = key, link = r.link, kind = r.kind, quantity = r.quantity,
        ruleset = r.ruleset, source = r.source, observed = r.observed, id = r.id, complete = r.complete == true,
        fresh = r.fresh == true, verified = false, bidOnly = r.bidOnly == true }
    local total, unit = r.total, r.unit
    if r.bidOnly and (unit or total or r.tiers or r.rawPrice) then return nil, "BID_CONFLICT" end
    if r.rawPrice and (unit or total or r.tiers or r.verified) then return nil, "AMBIGUOUS" end
    if r.tiers ~= nil then
        if r.kind ~= "commodity" or type(r.tiers) ~= "table" or unit then return nil, "TIERS" end
        local sum, count, previous, entries = 0, 0, 0, 0
        local tiers = {}
        for index in pairs(r.tiers) do
            if not positive(index) then return nil, "TIERS" end
            entries = entries + 1
            if entries > 128 then return nil,"RESOURCE_LIMIT" end
        end
        for i = 1, entries do
            local t = r.tiers[i]
            if type(t) ~= "table" or not positive(t.quantity) or not positive(t.unit)
                or t.unit < previous then return nil, "TIERS" end
            local price = multiply(t.quantity, t.unit)
            if not price or not valid(sum + price) or not valid(count + t.quantity) then
                return nil, "OVERFLOW"
            end
            sum, count, previous = sum + price, count + t.quantity, t.unit
            tiers[i] = { unit = t.unit, quantity = t.quantity }
        end
        if count ~= r.quantity or (total and total ~= sum) then return nil, "TIER_CONFLICT" end
        total = sum
        if r.verified then out.tiers = tiers end
    elseif unit then
        local cost = multiply(unit, r.quantity)
        if not cost or (total and total ~= cost) then return nil, "COST_CONFLICT" end
        total = cost
    end
    if r.verified and total then
        out.verified, out.total, out.unit = true, total, unit
    end
    local reason
    if r.bidOnly then reason = "BID_ONLY"
    elseif not out.complete then reason = "INCOMPLETE"
    elseif not out.fresh then reason = "STALE"
    elseif not out.verified then reason = "UNVERIFIED_PRICE"
    elseif not out.id or r.kind == "snapshot" then reason = "NO_ID"
    elseif not r.confirmed then reason = "UNCONFIRMED" end
    out.reason, out.requiresConfirmation = reason, reason ~= nil
    out.status = reason and "candidate" or "confirmed"
    return out
end

local function component(n)
    if n == nil then return "-" end
    if valid(n) then return string.format("%.0f", n) end
end

-- One-entry cache for consecutive plain items. Compare scalar identity on
-- every lookup, including during independent repricing. No row retained.
local plainID,plainKey
-- An omitted variant component is distinct from an explicit zero.
function G.itemKey(row)
    local k = row.key
    if type(k) ~= "table" or not positive(k.itemID)
        or (row.link ~= nil and type(row.link) ~= "string") then return nil end
    if k.level==nil and k.suffix==nil and k.species==nil and row.link==nil then
        if k.itemID~=plainID then
            plainID,plainKey=k.itemID,component(k.itemID)..":-:-:-:"
        end
        return plainKey
    end
    local level, suffix, species = component(k.level), component(k.suffix), component(k.species)
    if level and suffix and species then
        return component(k.itemID)..":"..level..":"..suffix..":"..species..":"..(row.link or "")
    end
end


function G.validatePurchase(row,ctx)
    if type(row)~="table" or (row.source~="synthetic" and not (ctx.ticket and row.source==ctx.ticket)) or row.ruleset~=ctx.ruleset
        or row.fresh~=true or row.complete~=true or not valid(row.observed)
        or row.observed>ctx.now or ctx.now-row.observed>2 then return "STALE_OR_SCOPE" end
    if row.bidOnly~=false or row.verified~=true or not positive(row.total)
        or not positive(row.quantity) or (row.unit~=nil and multiply(row.unit,row.quantity)~=row.total)
        then return "ACQUISITION" end
    if row.id~=nil and not positive(row.id) then return "IDENTITY" end
    if row.status=="confirmed" then
        if not row.id or row.requiresConfirmation~=false or row.reason or row.kind=="snapshot" then
            return "IDENTITY"
        end
    elseif row.status~="candidate" or row.requiresConfirmation~=true or
        (row.reason~="NO_ID" and row.reason~="UNCONFIRMED") then return "UNCONFIRMED" end
    if row.kind=="commodity" then
        if type(row.tiers)~="table" or row.unit then return "TIERS" end
        local count,sum,prev,n=0,0,0,0
        for i in pairs(row.tiers) do
            n=n+1
            if not positive(i) or i>128 or n>128 then return "TIERS" end
        end
        for i=1,n do
            local t=row.tiers[i]
            if type(t)~="table" or not positive(t.unit) or t.unit<prev or not positive(t.quantity)
                then return "TIERS" end
            local extension=multiply(t.unit,t.quantity)
            if not extension or not valid(sum+extension) or not valid(count+t.quantity)
                then return "OVERFLOW" end
            count,sum,prev=count+t.quantity,sum+extension,t.unit
        end
        if sum~=row.total or count~=row.quantity then return "TIERS" end
    elseif (row.kind~="item" and row.kind~="snapshot") or row.tiers~=nil then return "TYPE" end
end

