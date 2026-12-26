local _,G=...
local N,S=G.foundation,G.skin
local function rgb(hex)
    return tonumber(hex:sub(2,3),16)/255,tonumber(hex:sub(4,5),16)/255,tonumber(hex:sub(6,7),16)/255
end
local function texture(frame,layer)
    local t=frame:CreateTexture(nil,layer)
    t:SetAllPoints()
    return t
end
local function label(frame)
    local f=frame:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    f:SetPoint("TOPLEFT",3,0)
    f:SetPoint("BOTTOMRIGHT",-3,0)
    f:SetWordWrap(false)
    return f
end
local function create(api,kind,parent)
    local a=api.CreateFrame(kind,nil,parent)
    a.gfBackground=texture(a,"BACKGROUND")
    if kind=="Button" then
        a.gfLabel=label(a)
        a:SetFontString(a.gfLabel)
        a:SetScript("OnEnter",function(self)
            if self.paint.hover then
                self.gfBackground:SetColorTexture(rgb(self.paint.hover))
                self.gfLabel:SetTextColor(rgb(G.design.colors.text))
            end
            if self.gfTip and self.gfHint then
                self.gfTip.text:SetText(self.gfHint)
                self.gfTip:Show()
            end
        end)
        a:SetScript("OnLeave",function(self)
            if self.gfTip then self.gfTip:Hide() end
            N.paint(self)
        end)
    elseif kind=="EditBox" then
        a:SetAutoFocus(false)
        a:SetFontObject("GameFontHighlightSmall")
        a:SetJustifyH("CENTER")
        a:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
        a:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    end
    return a
end
function N.paint(a)
    local c=G.design.colors
    local p=a.paint
    if not a.gfDecor then a.gfBackground:SetColorTexture(rgb(p and p.background or c.base)) end
    if not p then return end
    local f=a.gfLabel or a
    f:SetTextColor(rgb(p.color or c.text))
    if a.gfLabel then
        local font=f:GetFont()
        if font then f:SetFont(font,p.size) end
        f:SetJustifyH(string.upper(p.align))
        S.fit(a)
    end
end

local function window(api,app,mini)
    local screen=api.UIParent
    local host={examples=true,samples=N.samples()}
    local root,tip,refresh,u
    local coins=S.currency(api)
    local function dimensions()
        local w,h=screen:GetWidth(),screen:GetHeight()
        local l=(app.prefs.compact or w<1400 or h<850) and G.design.compact or G.design.desktop
        local scale=math.min(app.prefs.scale/100,w/l.width,h/l.height)
        host.width,host.height=w/scale,h/scale
        host.preset=l
        if root then root:SetScale(scale) end
    end
    local function factory(kind,_,parent)
        local a=create(api,kind,parent)
        if kind=="Frame" then
            root=a
            host.scroll=S.scroll(api,root,function(delta) refresh(delta) end)
            root:SetFrameStrata("DIALOG")
            root:SetClampedToScreen(true)
            root:SetMovable(true)
            root:EnableMouse(true)
            tip=api.CreateFrame("Frame",nil,root)
            tip:SetSize(480,28)
            tip:SetPoint("BOTTOM",0,4)
            tip:SetFrameLevel(root:GetFrameLevel()+8)
            texture(tip,"BACKGROUND"):SetColorTexture(rgb(G.design.colors.tooltip))
            tip.text=label(tip)
            tip:Hide()
        end
        return a
    end
    function host.paint(a,style,hint,design,id,text,icon)
        if not id then
            N.paint(a)
            S.frame(a,host.view,host.preset)
            return
        end
        S.button(a,id,style)
        if a.gfLabel then
            a:SetText(S.format(coins,id,text,icon))
            hint=hint==text and a:GetText() or S.format(coins,id,hint,icon)
        end
        N.paint(a)
        if a.gfLabel then
            a.gfTip,a.gfHint=tip,hint
            a:EnableMouse(a.paint.hover~=nil)
        end
    end
    function host.sync(p,view)
        host.view=view
        dimensions()
        tip:Hide()
        if mini then if p.minimap or not N.driver.slash then mini:Show() else mini:Hide() end end
    end
    function host.mouse(frame,wheel,move)
        frame:EnableMouseWheel(true)
        frame:SetScript("OnMouseWheel",function(_,delta) wheel(delta) end)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart",function() frame:StartMoving() end)
        frame:SetScript("OnDragStop",function()
            frame:StopMovingOrSizing()
            move(frame:GetLeft(),host.height-frame:GetTop())
        end)
        frame:SetScript("OnHide",function() frame:StopMovingOrSizing() tip:Hide() end)
        -- Resize by scaling the entire preset, keeping the table and rail together.
        for _,direction in ipairs({-1,1}) do
            local button=api.CreateFrame("Button",nil,frame)
            button:SetPoint("BOTTOMRIGHT",direction<0 and -46 or -16,12)
            button:SetSize(26,26)
            texture(button,"BACKGROUND"):SetColorTexture(rgb(G.design.colors.raised))
            local title=label(button)
            title:SetText(direction<0 and "-" or "+")
            title:SetTextColor(rgb(G.design.colors.gold))
            button:SetScript("OnClick",function()
                local current=math.floor(frame:GetScale()*100+0.5)
                app.prefs.scale=math.min(140,math.max(65,current+direction*5))
                refresh()
            end)
        end
    end
    dimensions()
    root,refresh,u=G.window(factory,screen,app,host)
    return root,refresh,u
end

local function registerSlash(api,toggle)
    if not api.SlashCmdList or api.SlashCmdList.GOLDFINDER or api.SLASH_GOLDFINDER1 then return false end
    for key,value in pairs(api) do
        if type(key)=="string" and key:match("^SLASH_") and type(value)=="string"
            and value:lower()=="/goldfinder" then return false end
    end
    api.SLASH_GOLDFINDER1="/goldfinder"
    api.SlashCmdList.GOLDFINDER=toggle
    return true
end
-- Storage is a separate injected capability. The shell bootstrap passes none.
function N.install(api,name,storage)
    if N.driver then return N.driver end
    local driver=api.CreateFrame("Frame")
    N.driver=driver
    driver:RegisterEvent("ADDON_LOADED")
    driver:SetScript("OnEvent",function(_,event,loaded)
        if event~="ADDON_LOADED" or loaded~=name or driver.app then return end
        driver:UnregisterEvent("ADDON_LOADED")
        local app=G.new(storage and storage.GoldFinderDB,N.ports())
        driver.app=app
        app.preview=true
        driver.lifecycle=N.observeWindow(api,app.session)
        app.budget=G.config.budget(1250000)
        -- Save only validated preferences. Leave rejected data untouched.
        local writable=storage and not app.warning
        local root,refresh,u,mini
        local function toggle()
            if not root then
                root,refresh,u=window(api,app,mini)
                driver.panel,driver.view=root,u
            elseif root:IsShown() then u:close() refresh()
            else u.closed=false root:Show() refresh() end
        end
        driver.slash=registerSlash(api,toggle)
        if api.Minimap then
            mini=api.CreateFrame("Button",nil,api.UIParent)
            mini:SetFrameStrata("MEDIUM")
            if mini.SetScale and api.Minimap.GetEffectiveScale then
                mini:SetScale(api.Minimap:GetEffectiveScale()/api.UIParent:GetEffectiveScale())
            end
            S.minimap(api,mini,app.prefs)
            mini:SetScript("OnClick",toggle)
            driver.mini=mini
            if not app.prefs.minimap and driver.slash then mini:Hide() end
        end
        if not writable then driver:SetScript("OnEvent",nil) return end
        driver:RegisterEvent("PLAYER_LOGOUT")
        driver:SetScript("OnEvent",function(_,signal)
            if signal=="PLAYER_LOGOUT" and writable then
                local clean,why=G.config.load(app.prefs)
                if not why then storage.GoldFinderDB=clean end
            end
        end)
    end)
    return driver
end
