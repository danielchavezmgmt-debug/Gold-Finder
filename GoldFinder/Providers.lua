local _, G = ...
local P = { contracts = { listings = "request", metadata = "item", vendor = "sellValue",
    gold = "balance", market = "price", history = "observations", disenchant = "outcomes" } }
G.providers = P

-- Only internally registered ports can pass this gate.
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

-- One local read ticket. No dispatch or cache population from this interface.
function P.snapshot(out)
    local function bind(kind,fn)
        local p=out[kind]
        ports[p]=kind
        p[P.contracts[kind]]=fn
    end
    bind("listings",function(p,token)
        if not p.armed or P.block(p,"listings") then return false end
        p.armed=nil
        return token~=nil
    end)
    bind("metadata",function(_,key) return out.facts[key] end)
    bind("vendor",function(_,key) return out.facts[key] and out.facts[key].price end)
    return function(context)
        out.context,out.facts=context,{}
        out.listings.armed=context~=nil
        for _,kind in ipairs({"metadata","vendor","listings"}) do
            local p=out[kind]
            p.authorized,p.capable,p.ready=context~=nil,context~=nil,context~=nil
        end
    end
end
