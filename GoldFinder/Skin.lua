local _,G=...
local S={}
G.skin=S
local path="Interface\\AddOns\\GoldFinder\\Art\\"
local function tag(name,size)
    return "|T"..path..name..":"..size..":"..size.."|t"
end
local function graphic(t,name)
    if t.SetTexture then t:SetTexture(path..name) end
end
local function plate(a,layer,name,x,y,w,h)
    local t=a:CreateTexture(nil,layer)
    if w then t:SetPoint("TOPLEFT",x,-y) t:SetSize(w,h)
    else t:SetAllPoints() end
    if name then graphic(t,name) end
    return t
end
local function stripe(t,x,y,w,h)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT",x,-y)
    t:SetSize(w,h)
end
-- Read only denomination artwork from the client formatter on constant
-- amounts. Never pass an item ID, balance, or player reference.
function S.currency(api)
    local coins={}
    for i,c in ipairs({"G","S","C"}) do
        local name=({"Gold","Silver","Copper"})[i]
        if api.GetCoinTextureString then
            local ok,value=pcall(api.GetCoinTextureString,({10000,100,1})[i],12)
            if ok and type(value)=="string" then
                local file=value:match("|T([^:|]+)")
                if file then coins[c]="|T"..file..":11:11|t" end
            end
        end
        coins[c]=coins[c] or tag(name,11)
    end
    return coins
end
local symbols={["↑"]=tag("Up",14),["↓"]=tag("Down",14),["⚙"]=tag("Cog",19),
    ["×"]="x",["−"]="-",["—"]="-",["·"]=" / ",["…"]="...",["–"]="-",["▾"]="v"}
function S.format(coins,id,value,icon)
    if id=="brand" then return tag("Crown",31).." Gold Finder" end
    if id:match("[GSC]Label$") and coins[value] then return coins[value] end
    local s=string.gsub(value,"◇",icon and tag("Item"..icon,21) or "")
    for key,replacement in pairs(symbols) do
        if s:find(key,1,true) then s=s:gsub(key,replacement) end
    end
    s=s:gsub("(%d+)g (%d%d)s (%d%d)c",function(g,s,c)
        return g..coins.G..s..coins.S..c..coins.C
    end)
    return s
end

-- Frame-owned decoration. Reposition existing regions on preset changes.
function S.frame(root,u,l)
    if not root.gfBackground.SetTexture then return end
    local d=root.gfDecor
    if not d then
        d={}
        root.gfDecor=d
        graphic(root.gfBackground,"Slate")
        if root.gfBackground.SetHorizTile then
            root.gfBackground:SetHorizTile(true)
            root.gfBackground:SetVertTile(true)
        end
        for i=1,9 do
            d[i]=plate(root,"BORDER",i<=6 and "Brass" or nil)
        end
        d[7]:SetColorTexture(.04,.045,.055,.63)
        d[8]:SetColorTexture(.07,.075,.085,.78)
        d[9]:SetColorTexture(.08,.085,.095,.82)
    end
    local w,h,x=l.width,l.height,l.width-l.rail
    stripe(d[1],0,0,w,2) stripe(d[2],0,h-2,w,2)
    stripe(d[3],0,2,2,h-4) stripe(d[4],w-2,2,2,h-4)
    stripe(d[5],2,95,w-4,1)
    stripe(d[6],x-2,143,1,h-194)
    stripe(d[7],2,2,w-4,52)
    stripe(d[8],x,143,l.rail-12,h-194)
    stripe(d[9],12,143,x-22,h-238)
    for i=6,9 do
        if i~=7 then
            if u.tab=="Settings" or u.dialog then d[i]:Hide() else d[i]:Show() end
        end
    end
end
function S.button(a,id,style)
    if not a.gfBackground.SetTexture then return end
    local p=a.paint
    local row=id:match("^cell(%d+)")
    local selected=style=="selected"
    local bevel=(p.hover and not row) or style=="raised" or selected or id:match("^summary")
    if bevel and not a.gfShine then
        a.gfShine=plate(a,"BORDER","Bevel")
        a.gfEdge=plate(a,"ARTWORK","Brass")
        a.gfEdge:SetPoint("BOTTOMLEFT",1,0)
        a.gfEdge:SetPoint("BOTTOMRIGHT",-1,0)
    end
    if a.gfShine then
        if bevel then
            a.gfShine:Show()
            a.gfEdge:SetHeight(selected and 2 or 1)
            a.gfEdge:SetAlpha(selected and 1 or .49)
            a.gfEdge:Show()
        else a.gfShine:Hide() a.gfEdge:Hide() end
    end
    if row and style~="selected" and tonumber(row)%2==0 then p.background="#222326" end
    if id:match("^head") then p.background="#2C2923" p.color="#DEC58E" end
    if id=="brand" then p.size=19 end
    if id=="offline" or id:match("^summary") then p.size=12 end
    if id:match("^value") then p.size=16 p.background="#282620" end
    if id=="chosen" or id=="available" then p.size=12 end
    if id:match("[GSC]Label$") then p.align="center" end
end
function S.fit(a)
    local f=a.gfLabel
    if not f or not f.GetUnboundedStringWidth then return end
    local font,size=f:GetFont()
    if not font or not size then return end
    local width=a:GetWidth()-6
    if width<1 then return end
    while size>10 and f:GetUnboundedStringWidth()>width do
        size=size-1
        f:SetFont(font,size)
    end
    if f:GetUnboundedStringWidth()>width and f.SetSpacing then
        f:SetWordWrap(true)
        f:SetSpacing(0)
    else f:SetWordWrap(false) end
end

function S.perimeter(w,h,dx,dy,square)
    local x,y=dx/math.max(1,w/2),dy/math.max(1,h/2)
    if x==0 and y==0 then return 0,-1 end
    local n=square and math.max(math.abs(x),math.abs(y)) or math.sqrt(x*x+y*y)
    return x/n,y/n
end
function S.minimap(api,mini,p)
    local map=api.Minimap
    local face=plate(mini,"ARTWORK","Crown")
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
    mini:SetSize(36,36)
    place(p.orbitX-1000,p.orbitY-1000)
    mini:SetScript("OnEnter",function()
        if face.SetVertexColor then face:SetVertexColor(1,1,1) end
        local tip=api.GameTooltip
        if tip then
            tip:SetOwner(mini,"ANCHOR_LEFT")
            tip:SetText("Gold Finder")
            tip:AddLine("Synthetic demo  /  Click to toggle  /  Drag to move",1,.86,.57)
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

function S.scroll(api,root,refresh)
    local bar=api.CreateFrame("Frame",nil,root)
    bar:EnableMouse(true)
    plate(bar,"BACKGROUND",nil):SetColorTexture(.04,.04,.04,1)
    local thumb=plate(bar,"ARTWORK","Brass")
    local count,visible,travel,first
    local function slide()
        local _,cursor=api.GetCursorPosition()
        local dy=bar:GetTop()-cursor/bar:GetEffectiveScale()
        local pos=(dy-thumb:GetHeight()/2)/travel
        local target=1+math.floor(math.min(1,math.max(0,pos))*(count-visible)+.5)
        if first~=target then refresh(target-first) end
    end
    local function stop() bar:SetScript("OnUpdate",nil) end
    bar:SetScript("OnMouseDown",function(_,button)
        if button=="LeftButton" then slide() bar:SetScript("OnUpdate",slide) end
    end)
    bar:SetScript("OnMouseUp",stop)
    bar:SetScript("OnHide",stop)
    return function(l,n,start)
        if not n or n<=l.visible then bar:Hide() return end
        count,visible,first=n,l.visible,start
        local height=visible*l.row
        local size=math.max(24,height*visible/count)
        travel=height-size
        stripe(bar,l.width-l.rail-13,179,9,height)
        stripe(thumb,1,travel*(first-1)/(count-visible),7,size)
        bar:Show()
    end
end
