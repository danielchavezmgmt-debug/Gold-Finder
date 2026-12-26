local _,G=...
local N,M=G.foundation,G.money

-- Cache only successful exact-link lookups. No load request, event or timer
-- on cache miss. The same evidence powers historical vendor comparisons.
function N.vendorLookup(api)
    local ring,facts,nextSlot={}, {},1
    local function lookup(id,link)
        local item=api.C_Item
        if type(link)~="string" or #link>1024 or not item then return end
        local f=facts[link]
        if f and (not id or id==f.itemID) then return f end
        if item.IsItemDataCachedByID(link)~=true then return end
        local actual=item.GetItemInfoInstant(link)
        if not M.valid(actual) or actual==0 or id and id~=actual then return end
        local name,exact,_,_,_,_,_,stack,_,_,price,class=item.GetItemInfo(link)
        local key=exact and exact:match("|H(item:[^|]+)|h")
        if (exact~=link and key~=link) or type(name)~="string" or name=="" or
            stack~=1 or (class~=2 and class~=4) or not M.valid(price) or price==0 then return end
        f={itemID=actual,link=link,name=name,price=price,sellable=true,verified=true,fresh=true,complete=true}
        if ring[nextSlot] then facts[ring[nextSlot]]=nil end
        ring[nextSlot],facts[link]=link,f
        nextSlot=nextSlot%256+1
        return f
    end
    return function(id,link)
        local ok,f=pcall(lookup,id,link)
        if ok then return f end
    end
end

function N.itemTips(api,app)
    local proc,types=api.TooltipDataProcessor,api.Enum and api.Enum.TooltipDataType
    if not proc or not types or not types.Item or not api.GameTooltip then return end
    local coins=G.skin.currency(api)
    local function append(tip,data)
        if not app.prefs.itemTips or tip~=api.GameTooltip or not data or app.ownTip then return end
        local link=data.hyperlink
        if api.issecretvalue and api.issecretvalue(link) then return end
        local f=app.vendorLookup(nil,link)
        if f then
            tip:AddLine(G.skin.format(coins,"tip","Gold Finder / Vendor "..M.format(f.price)..
                " (only verified exit)"),1,0.82,0)
        end
    end
    return pcall(proc.AddTooltipPostCall,types.Item,function(tip,data) pcall(append,tip,data) end)
end
