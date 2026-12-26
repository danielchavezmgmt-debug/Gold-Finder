local _, G = ...
local C, money = {}, G.money
G.config = C

function C.load(saved)
    local prefs = { schema = 1, minimum = 1000, vendor = true, market = true,
        disenchant = true, sort = "profit", descending = true, view = "individual",
        allowLow = true, maxRisk = 4, sound = false, itemTips = true, minimap = true, compact = false, scale=100, orbitX=293, orbitY=293, category="all", x=40, y=40 }
    if saved == nil then return prefs end
    if type(saved) ~= "table" or saved.schema ~= 1 then return prefs, "SCHEMA" end
    local warning
    for key, default in pairs(prefs) do
        local v = saved[key]
        if v ~= nil then
            if (type(default) == "boolean" and type(v) == "boolean")
                or ((key=="x" or key=="y") and money.valid(v) and v<=16384)
                or ((key=="orbitX" or key=="orbitY") and money.valid(v) and v<=2000)
                or (key=="scale" and money.valid(v) and v>=65 and v<=140)
                or (key=="category" and (v=="all" or v=="VENDOR" or v=="MARKET" or v=="DISENCHANT"))
                or (key == "minimum" and money.valid(v))
                or (key == "maxRisk" and money.valid(v) and v <= 4)
                or (key == "sort" and (v == "profit" or v == "roi" or v == "cost" or v == "confidence" or v == "risk" or v == "capital"))
                or (key == "view" and (v == "individual" or v == "combined"))
                or key == "schema" then
                prefs[key] = v
            else
                warning = "INVALID_PREFERENCE"
            end
        end
    end
    return prefs, warning
end

function C.budget(balance, amount)
    if not money.valid(balance) then return nil, "BALANCE_UNAVAILABLE" end
    if amount ~= nil and not money.valid(amount) then return nil, "INVALID_BUDGET" end
    local limit = amount or balance
    return { available = balance, limit = limit, funded = math.min(balance, limit),
        mode = amount == nil and "available" or (limit > balance and "hypothetical" or "custom") }
end
