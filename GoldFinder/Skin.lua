local _,G=...
local S={}
G.skin=S
function S.coinFile(api,n)
    local fn=api.C_CurrencyInfo and api.C_CurrencyInfo.GetCoinTextureString or api.GetCoinTextureString
    if type(fn)=="function" then
        local ok,text=pcall(fn,n,12)
        if ok and type(text)=="string" then return text:match("|T([^:|]+)") end
    end
end
function S.currency(api)
    local result={}
    for i,k in ipairs({"G","S","C"}) do
        local file=S.coinFile(api,({10000,100,1})[i])
        result[k]=file and "|T"..file..":11:11|t" or k:lower()
    end
    return result
end
function S.icon(api,itemID)
    local fn=api.C_Item and api.C_Item.GetItemInfoInstant
    if itemID and type(fn)=="function" then
        local ok,id,_,_,_,icon=pcall(fn,itemID)
        if ok and id==itemID and G.money.valid(icon) and icon>0 then return icon end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end
local symbols={["↑"]="Up",["↓"]="Down",["⚙"]="Set",["×"]="x",
    ["−"]="-",["—"]="-",["·"]="/",["…"]="...",["–"]="-",["▾"]="v"}
function S.format(coins,id,value,icon)
    if id=="brand" then return "Gold Finder" end
    if id:match("[GSC]Label$") and coins[value] then return coins[value] end
    local s=value:gsub("◇",icon and "|T"..icon..":18:18|t" or "")
    for from,to in pairs(symbols) do s=s:gsub(from,to) end
    return (s:gsub("(%d+)([gsc])%f[%A]",function(n,k)
        return n..coins[k:upper()]
    end))
end

function S.perimeter(w,h,dx,dy,square)
    local x,y=dx/math.max(1,w/2),dy/math.max(1,h/2)
    if x==0 and y==0 then return 0,-1 end
    local n=square and math.max(math.abs(x),math.abs(y)) or math.sqrt(x*x+y*y)
    return x/n,y/n
end
function S.minimap(api,mini,p)
    local map=api.Minimap
    local face=mini:CreateTexture(nil,"ARTWORK")
    face:SetSize(20,20)
    face:SetPoint("CENTER",0,0)
    if face.SetTexture then
        local coin=S.coinFile(api,10000)
        face:SetTexture(tonumber(coin) or coin or "Interface\\MoneyFrame\\UI-GoldIcon")
        local border=mini:CreateTexture(nil,"OVERLAY")
        border:SetSize(54,54)
        border:SetPoint("TOPLEFT",0,0)
        border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    end
    local function place(dx,dy)
        local w,h=map:GetWidth(),map:GetHeight()
        local shape
        if type(api.GetMinimapShape)=="function" then
            local ok,s=pcall(api.GetMinimapShape)
            if ok then shape=s end
        end
        local x,y=S.perimeter(w,h,dx,dy,shape=="SQUARE" or w~=h)
        mini:ClearAllPoints()
        mini:SetPoint("CENTER",map,"CENTER",x*w/2,y*h/2)
    end
    mini:SetSize(32,32)
    place(p.orbitX-1000,p.orbitY-1000)
    mini:SetScript("OnEnter",function()
        if face.SetVertexColor then face:SetVertexColor(1,1,1) end
        local tip=api.GameTooltip
        if tip then
            tip:SetOwner(mini,"ANCHOR_LEFT")
            tip:SetText("Gold Finder")
            tip:AddLine("Click to toggle  /  Drag to move",1,.86,.57)
            tip:Show()
        end
    end)
    local function leave()
        if face.SetVertexColor then face:SetVertexColor(.89,.88,.83) end
        if api.GameTooltip and api.GameTooltip:IsOwned(mini) then api.GameTooltip:Hide() end
    end
    leave()
    mini:SetScript("OnLeave",leave)
    local function drag()
        local x,y=api.GetCursorPosition()
        local cx,cy=map:GetCenter()
        if not cx or not cy then return end
        local scale=map:GetEffectiveScale()
        x,y=x/scale-cx,y/scale-cy
        local length=math.sqrt(x*x+y*y)
        if length<1 then return end
        p.orbitX,p.orbitY=1000+math.floor(x/length*1000),1000+math.floor(y/length*1000)
        place(x,y)
    end
    mini:RegisterForDrag("LeftButton")
    mini:SetScript("OnDragStart",function() leave() mini:SetScript("OnUpdate",drag) end)
    mini:SetScript("OnDragStop",function() mini:SetScript("OnUpdate",nil) drag() end)
    mini:SetScript("OnHide",function() mini:SetScript("OnUpdate",nil) leave() end)
end


-- Native slider template. Older clients may only supply the thumb assets.
function S.scroll(api,root,refresh)
    local ok,bar=pcall(api.CreateFrame,"Slider",nil,root,"UIPanelScrollBarTemplate")
    if not ok or not bar then return function() end end
    local current,updating
    if bar.SetValueStep then
        bar:SetValueStep(1)
        bar:SetScript("OnValueChanged",function(_,value)
            local index=math.floor(value+.5)
            if not updating and current and current~=index then refresh(index-current) end
        end)
    end
    return function(l,n,start,fullWidth)
        if not n or n<=l.visible or not bar.SetMinMaxValues then bar:Hide() return end
        updating=true
        current=start
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT",l.width-(fullWidth and 0 or l.rail)-22,-198)
        bar:SetSize(16,l.row*l.visible-40)
        bar:SetMinMaxValues(1,n-l.visible+1)
        bar:SetValue(start)
        bar:Show()
        updating=false
    end
end
