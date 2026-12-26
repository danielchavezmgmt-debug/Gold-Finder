local _,G=...
local N,S=G.foundation,G.skin
local tabs={Opportunities=true,Investments=true,History=true}
local function widget(api,kind,parent,template)
    if template then
        local ok,w=pcall(api.CreateFrame,kind,nil,parent,template)
        if ok and w then return w end
    end
    return api.CreateFrame(kind,nil,parent)
end
-- Only our own row owns the tooltip. Re-resolve recycled slots at hover time.
function N.exitTip(tip,app,u,index,coins)
    local model=app.scan.model
    if not app.prefs.itemTips or not model or not app.auction:usable() or u.tab~="Opportunities" or u.portfolio
        or not u.pool[index] then return false end
    local row=u.pool[index].row
    if not row then return false end
    local o,group=model:detail(row)
    local best=group and o and group.byQuantity[o.quantity]
    if not best or not o.link or not o.confirmed or not model:available() then return false end
    app.ownTip=true
    local ok=pcall(tip.SetHyperlink,tip,o.link)
    app.ownTip=nil
    if not ok then return false end
    local label=G.design.labels[best.highest] or "Equal exits"
    tip:AddLine("Gold Finder / Best evaluated exit: "..label,1,0.82,0)
    tip:AddLine(S.format(coins,"tip","Modeled profit +"..G.money.format(best.profit)),0.6,1,0.6)
    tip:AddLine(S.format(coins,"tip","NPC "..G.money.format(o.gross).." / ROI "..string.format("%.1f%%",o.roi)),1,1,1)
    tip:AddLine("Vendor only. Verify buyout and NPC price.",1,1,1)
    return true
end
local function create(api,kind,parent,id,click)
    if kind=="Frame" then
        local frame=widget(api,kind,parent,"BackdropTemplate")
        local base=frame:CreateTexture(nil,"BACKGROUND",nil,-8)
        base:SetAllPoints(frame)
        base:SetColorTexture(0.045,0.045,0.045,1)
        frame.gfBase=base
        local title=frame:CreateTexture(nil,"ARTWORK")
        if title.SetTexture then
            title:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
            title:SetPoint("TOP",frame,"TOP",0,14)
            title:SetSize(320,54)
            frame.gfTitle=title
        end
        if frame.SetBackdrop then
            frame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",tile=true,
                tileSize=32,edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
        end
        return frame
    end
    if kind=="EditBox" then
        local edit=widget(api,kind,parent,"InputBoxTemplate")
        edit:SetAutoFocus(false)
        edit:SetFontObject("GameFontHighlightSmall")
        edit:SetJustifyH("CENTER")
        edit:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
        edit:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
        return edit
    end
    if id=="close" then return widget(api,"Button",parent,"UIPanelCloseButton") end
    if id and id:match("^set%l+$") or id=="setitemTips" or id=="setallowLow" then
        return widget(api,"CheckButton",parent,"UICheckButtonTemplate")
    end
    local cell=id and id:match("^cell")
    local tab=tabs[id]
    local template=tab and "PanelTabButtonTemplate" or
        ((click or id=="diagStart" or id=="diagFinish" or id=="scan" or id=="record") and not cell and not id:match("^head") and "UIPanelButtonTemplate")
    local a=widget(api,"Button",parent,template)
    local f=a.GetFontString and a:GetFontString()
    if not f then
        f=a:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
        f:SetPoint("TOPLEFT",2,0)
        f:SetPoint("BOTTOMRIGHT",-2,0)
        f:SetWordWrap(false)
        a:SetFontString(f)
    end
    a.gfLabel=f
    if cell and a.SetHighlightTexture then a:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight","ADD") end
    local function enter()
        if a.gfHint and api.GameTooltip then
            api.GameTooltip:SetOwner(a,"ANCHOR_RIGHT")
            local ok,shown=pcall(function() return a.gfTip and a.gfTip(api.GameTooltip) end)
            if not ok or not shown then api.GameTooltip:SetText(a.gfHint) end
            api.GameTooltip:Show()
        end
    end
    local function leave()
        if api.GameTooltip and api.GameTooltip:IsOwned(a) then api.GameTooltip:Hide() end
    end
    if a.HookScript then
        a:HookScript("OnEnter",enter)
        a:HookScript("OnLeave",leave)
        a:HookScript("OnHide",leave)
    end
    return a
end
local function window(api,app,mini)
    local screen=api.UIParent
    local host={examples=app.preview,samples=app.preview and N.samples(),
        mode=app.preview and "SYNTHETIC DEMO" or "CHARACTER"}
    host.review=app.review
    host.auction,host.clock=app.auction,api.GetTimePreciseSec or api.GetTime
    local root,refresh,u
    local coins=S.currency(api)
    function host.check(control,value)
        if control.SetChecked then control:SetChecked(value==true) end
    end
    function host.stamp(at)
        if api.date then return api.date("%m/%d %H:%M",at) end
        return at
    end
    function host.menu(owner,values,current,choose)
        if not api.MenuUtil or not api.MenuUtil.CreateContextMenu then return false end
        return pcall(api.MenuUtil.CreateContextMenu,owner,function(_,menu)
            for _,value in ipairs(values) do
                local v=value
                menu:CreateRadio(G.design.labels[v] or (""..v),function() return current==v end,function() choose(v) end)
            end
        end)
    end
    function host.status()
        if app.preview then return "Synthetic examples only. Use /goldfinder to return to your character." end
        if app.warning then return "Settings could not be loaded. Original saved data preserved." end
        if not app.budget then return "Character funds unavailable. Scanning disabled." end
        local a=app.auction
        if u and u.tab~="Opportunities" then return "" end
        if a and a.message then return a.message end
        if app.review.failed then return app.review.message end
        if app.ledgerStatus then return app.ledgerStatus end
        return ""
    end
    local function dimensions()
        local w,h=screen:GetWidth(),screen:GetHeight()
        local l=(app.prefs.compact or w<1400 or h<850) and G.design.compact or G.design.desktop
        local scale=math.min(app.prefs.scale/100,w/l.width,h/l.height)
        host.width,host.height=w/scale,h/scale
        host.preset=l
        if root then root:SetScale(scale) end
    end
    local function factory(kind,_,parent,id,click)
        local a=create(api,kind,parent,id,click)
        local index=id and id:match("^cell(%d+)_1$")
        if index and app.auction then
            a.gfTip=function(tip) return N.exitTip(tip,app,u,tonumber(index),coins) end
        end
        if kind=="Frame" then
            root=a
            host.scroll=S.scroll(api,root,function(delta) refresh(delta) end)
            root:SetFrameStrata("DIALOG")
            root:SetClampedToScreen(true)
            root:SetMovable(true)
            root:EnableMouse(true)
        end
        return a
    end
    function host.paint(a,style,hint,design,id,text,item)
        if not id or not a.gfLabel then return end
        local icon=item and S.icon(api,not app.preview and item or nil)
        local formatted=S.format(coins,id,text,icon)
        a:SetText(formatted)
        local f=a.gfLabel
        if tabs[id] then
            local select=style=="selected" and api.PanelTemplates_SelectTab or api.PanelTemplates_DeselectTab
            if select then pcall(select,a) end
            local offset=id=="Opportunities" and -1 or id=="History" and 1 or 0
            a:ClearAllPoints()
            a:SetPoint("TOP",root,"TOP",offset*(host.tabWidth+4),-34)
            -- Tab templates may resize to their individual text on selection.
            a:SetSize(host.tabWidth,32)
            if f.ClearAllPoints then
                f:ClearAllPoints()
                f:SetPoint("LEFT",a,"LEFT",6,0)
                f:SetPoint("RIGHT",a,"RIGHT",-6,0)
            end
        elseif id=="brand" and root.gfTitle then
            a:ClearAllPoints()
            a:SetPoint("CENTER",root.gfTitle,"CENTER",0,0)
        end
        if f.SetFontObject then
            local small=id:match("^summary") or id=="chosen"
            f:SetFontObject(id=="brand" and "GameFontNormalLarge" or small and "GameFontHighlightSmall" or "GameFontHighlight")
        end
        local column=id:match("^head(%d+)$") or id:match("^cell%d+_(%d+)$")
        local align=(tabs[id] or id=="brand" or id:match("Label$")) and "CENTER" or string.upper(a.paint.align)
        if column and host.opportunities then align=tonumber(column)>=3 and "RIGHT" or "LEFT" end
        f:SetJustifyH(align)
        if f.SetJustifyV then f:SetJustifyV("MIDDLE") end
        local tint=style=="negative" and api.RED_FONT_COLOR or style=="positive" and api.GREEN_FONT_COLOR
            or (style=="selected" or style=="gold" or style=="warning") and api.NORMAL_FONT_COLOR
            or style=="disabled" and api.GRAY_FONT_COLOR or api.HIGHLIGHT_FONT_COLOR
        if tint then f:SetTextColor(tint.r,tint.g,tint.b) end
        if f.GetUnboundedStringWidth and f:GetUnboundedStringWidth()>a:GetWidth()-5 and f.SetFontObject then
            f:SetFontObject("GameFontHighlightSmall")
        end
        a.gfHint=hint==text and formatted or S.format(coins,id,hint,icon)
        a:EnableMouse(a.paint.hover~=nil or id=="minLabel")
    end
    -- Measure using a common font, independently of the tab template's padding.
    function host.measureTabs()
        if not host.measure then host.measure=root:CreateFontString(nil,"OVERLAY","GameFontHighlight") end
        local m=host.measure
        local width=166
        if m.GetUnboundedStringWidth then
            for _,name in ipairs(G.design.tabs) do
                m:SetText(name)
                width=math.max(width,math.ceil(m:GetUnboundedStringWidth())+32)
            end
            m:SetText("")
        end
        host.tabWidth=math.min(width,300)
        return host.tabWidth
    end
    local meter,pulse
    function host.progress(label,width)
        if not meter then
            meter=api.CreateFrame("StatusBar",nil,label)
            meter:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
            meter:SetMinMaxValues(0,100)
            meter:SetPoint("TOPLEFT",label,"BOTTOMLEFT",0,0)
            local track=meter:CreateTexture(nil,"BACKGROUND")
            track:SetAllPoints(meter)
            track:SetColorTexture(0.25,0.25,0.25,1)
            pulse=meter:CreateTexture(nil,"OVERLAY")
            pulse:SetColorTexture(0.95,0.77,0.32,1)
            meter.pulse=pulse
        end
        meter:SetSize(width,7)
        local elapsed,phase,moving=0,0,false
        local function position()
            pulse:ClearAllPoints()
            pulse:SetPoint("LEFT",meter,"LEFT",(1-math.abs(phase-1))*width*0.8,0)
        end
        local function paint()
            local text,percent,indeterminate=app.browse:progress()
            label:SetText(text)
            moving=indeterminate
            meter:SetValue(percent or 0)
            if moving then pulse:SetSize(width*0.2,7) position() pulse:Show() else pulse:Hide() end
            local left=app.review.scan:remaining()
            if not app.browse.active and not app.review.job and (not app.auction.shown or not left or left==0) then
                meter:SetScript("OnUpdate",nil)
            end
        end
        meter:SetScript("OnUpdate",function(_,dt)
            elapsed=elapsed+(dt or 0)
            if moving then phase=(phase+(dt or 0))%2 position() end
            if elapsed>=((app.browse.active or app.review.job) and 0.2 or 1) then elapsed=0 paint() end
        end)
        paint()
    end
    function host.sync(_,view)
        host.opportunities=view.tab=="Opportunities"
        if meter then meter:SetScript("OnUpdate",nil) end
        if app.auction then
            app.auction:sync(view)
            local review=app.review
            if not view.closed and view.tab=="Opportunities" and not view.dialog and not app.auction.phase
                and not app.browse.active and not review.job and not review.rows and not review.failed
                and app.budget and review.db and review.db:latest() then review:start(view) end
        end
        dimensions()
        if mini then
            if app.prefs.minimap or not N.driver.slash then mini:Show() else mini:Hide() end
        end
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
        frame:SetScript("OnHide",function()
            frame:StopMovingOrSizing()
            if app.browse then app.browse:cancel() end
            if app.auction then app.auction:stop() app.review:clear() end
        end)
        -- Resize by scaling the entire preset, keeping the table and rail together.
        for _,direction in ipairs({-1,1}) do
            local button=widget(api,"Button",frame,"UIPanelButtonTemplate")
            button:SetPoint("BOTTOMRIGHT",direction<0 and -46 or -16,20)
            button:SetSize(26,26)
            button:SetText(direction<0 and "-" or "+")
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

-- WoW selects the per-character file. Do not collect name, GUID or account.
local slot="per-character-v1"
function N.balance(api,app)
    if app.preview then return false end
    local ok,value=pcall(function()
        local n=api.GetMoney()
        if api.issecretvalue and api.issecretvalue(n) then return end
        if G.money.valid(n) then return n end
    end)
    app.budget,app.budgetError=G.config.budget(ok and value or nil,app.override)
    return app.budget~=nil
end

function N.install(api,name)
    if N.driver then return N.driver end
    local driver=api.CreateFrame("Frame")
    N.driver=driver
    driver:RegisterEvent("ADDON_LOADED")
    driver:SetScript("OnEvent",function(_,event,loaded)
        if event~="ADDON_LOADED" or loaded~=name or driver.app then return end
        driver:UnregisterEvent("ADDON_LOADED")
        local saved=api.GoldFinderDB
        local ports=N.ports()
        local app=G.new(saved,ports)
        driver.app=app
        local windows,mini={},nil
        local function update(force)
            local w=windows.character
            if not w then return end
            w.view.book=app.ledger
            if not w.root:IsShown() or w.view.dialog then return end
            local fields=w.view.controls
            for _,a in pairs(fields) do
                if force~=true and a.HasFocus and a:HasFocus() then return end
            end
            w.refresh()
        end
        app.vendorLookup=N.vendorLookup(api)
        app.review=G.marketStore.bind(api,app,update)
        app.auction=N.auction(api,app,ports,update)
        app.passive=N.passive(api)
        app.browse=G.summary.bind(api,app,update)
        N.itemTips(api,app)
        driver.lifecycle=N.observeWindow(api,app.session,function(status,shown)
            app.browse:cancel("AH session ended. Previous scan retained.")
            app.passive:boundary(shown)
            app.review.scan:cancel("BOUNDARY")
            app.auction:boundary(shown)
            app.ahStatus=status
            update()
        end)
        if driver.lifecycle then app.auction:enable() end
        local function toggle(message)
            local demo=type(message)=="string" and message:lower():match("^%s*demo%s*$")~=nil
            local key=demo and "examples" or "character"
            local w=windows[key]
            for _,other in pairs(windows) do
                if other.root:IsShown() then
                    other.view:close()
                    other.refresh()
                    if other==w then return end
                end
            end
            if not w then
                local owner=app
                if demo then
                    owner=G.new(nil,N.ports())
                    owner.preview=true
                    owner.budget=G.config.budget(1250000)
                end
                w={}
                w.root,w.refresh,w.view=window(api,owner,not demo and mini or nil)
                windows[key]=w
            else
                w.view.closed=false
                w.root:Show()
                w.refresh()
            end
            driver.panel,driver.view=w.root,w.view
        end
        driver.slash=registerSlash(api,toggle)
        if api.Minimap then
            mini=api.CreateFrame("Button",nil,api.UIParent)
            mini:SetFrameStrata("MEDIUM")
            if mini.SetScale and api.Minimap.GetEffectiveScale then
                mini:SetScale(api.Minimap:GetEffectiveScale()/api.UIParent:GetEffectiveScale())
            end
            S.minimap(api,mini,app.prefs)
            mini:SetScript("OnClick",function() toggle() end)
            driver.mini=mini
            if not app.prefs.minimap and driver.slash then mini:Hide() end
        end

        local source=api.GoldFinderInvestments
        local loader,logged
        local function pump()
            local result=loader:step()
            if result==false then return end
            driver:SetScript("OnUpdate",nil)
            if result then app.ledgerStatus=nil
            else app.ledgerStatus="Ledger unavailable. Original saved records preserved." end
            update()
        end
        local function login()
            if logged then return end
            logged=true
            N.balance(api,app)
            local clock=api.GetTimePreciseSec or api.GetTime
            local utc=api.GetServerTime
            local ok,job=pcall(N.character,app,slot,source,clock,utc)
            if ok and job then
                loader=job
                app.ledgerStatus="Loading character history..."
                driver:SetScript("OnUpdate",pump)
                pump()
            else app.ledgerStatus="Ledger unavailable. Original saved records preserved." end
            update()
        end
        driver:SetScript("OnEvent",function(_,signal)
            if signal=="PLAYER_LOGIN" then login()
            elseif signal=="PLAYER_MONEY" and logged then
                app.browse:cancel("Balance changed.")
                app.review:clear()
                if app.auction.phase then app.auction:stop("Balance changed. Recheck listings.") end
                N.balance(api,app)
                update()
            elseif signal=="PLAYER_LOGOUT" then
                app.browse:cancel()
                app.review:clear()
                app.passive:boundary(false)
                app.auction:stop()
                driver:SetScript("OnUpdate",nil)
                if not app.warning and api.GoldFinderDB==saved then
                    local clean,why=G.config.load(app.prefs)
                    if not why then api.GoldFinderDB=clean end
                end
                if loader and api.GoldFinderInvestments==source then
                    local data=loader:snapshot(slot)
                    if data then api.GoldFinderInvestments=data end
                    loader:cancel()
                end
            end
        end)
        for _,signal in ipairs({"PLAYER_LOGIN","PLAYER_MONEY","PLAYER_LOGOUT"}) do
            driver:RegisterEvent(signal)
        end
        if api.IsLoggedIn and api.IsLoggedIn() then login() end
    end)
    return driver
end
