local _, G = ...
local P = { contracts = { listings = "request", metadata = "item", vendor = "sellValue",
    gold = "balance", market = "price", history = "observations", disenchant = "outcomes" } }
G.providers = P

-- Only test-created ports can pass this gate. No runtime adapter or settings override.
local ports = setmetatable({}, { __mode = "k" })
function P.synthetic(kind, fixture)
    if not P.contracts[kind] then return nil end
    local port = { authorized = false, capable = false, ready = false, calls = 0 }
    ports[port] = kind
    port[P.contracts[kind]] = function(self, key)
        local reason = P.block(self, kind)
        if reason or self ~= port then return nil, reason or "PORT" end
        self.calls = self.calls + 1
        if kind == "listings" then return true end
        if kind == "gold" then return fixture end
        if fixture then return fixture[key] end
    end
    return port
end

function P.block(port, kind)
    if not port or ports[port] ~= kind then return "NO_PROVIDER" end
    if port.authorized ~= true then return "UNAUTHORIZED" end
    if port.capable ~= true then return "UNVERIFIED" end
    if port.ready ~= true then return "NOT_READY" end
end
