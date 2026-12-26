local _, G = ...
local format = G.money.format
local function yes(value) return value and "On" or "Off" end

-- A single host-supplied frame factory allows offline rendering against fake widgets.
function G.window(create, parent, app, host)
    if host then return G.panel(create,parent,app,host) end
    local panel = create("Frame", nil, parent)
    panel:SetSize(850, 674)
    panel:SetPoint("CENTER")
    local bg = panel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.055, 0.055, 0.065, 0.98)
    local lines = {}
    for i = 1, 10 do
        local line = panel:CreateFontString(nil, "OVERLAY", i == 1 and "GameFontNormalLarge" or "GameFontHighlight")
        line:SetPoint("TOPLEFT", 24, -20 - (i - 1) * 29)
        if i <= 2 then line:SetTextColor(0.95, 0.76, 0.38) end
        lines[i] = line
    end
    local function button(x, title)
        local b = create("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(194, 30)
        b:SetPoint("BOTTOMLEFT", x, 20)
        b:SetText(title)
        return b
    end
    local live = button(24, "Live scan unavailable")
    live:Disable()
    local toggle = button(635, "Settings")
    local nextItem = button(228, "Next opportunity")
    local settings, page = false, 1
    for i = 11, 19 do
        local line = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        line:SetPoint("TOPLEFT", 24, -20 - (i - 1) * 29)
        lines[i] = line
    end
    local detailButton=button(432,"Loot details")
    local detail=0
    local function signed(n)
        return (n<0 and "-" or "")..format(math.abs(n))
    end
    local function showLoot(o,group)
        local p=o.projection
        if detail>0 then
            local branch=p.outcomes[detail]
            local b=branch.basket
            lines[9]:SetText(string.format("Outcome %d/%d   %s    %.2f%%",detail,#p.outcomes,b.id,b.weight/100))
            if #b.materials==0 then lines[10]:SetText("No materials") end
            for i,t in ipairs(b.materials) do
                lines[9+i]:SetText(string.format("%s x%d    Gross %s    Fees %s    Deposit %s",
                    t.name or t.key,t.quantity,format(t.sale.gross),format(t.sale.fees),format(t.sale.deposit)))
            end
            lines[18]:SetText("If sold: profit "..signed(branch.profit).."    Capital "..format(branch.capital))
            lines[19]:SetText("Synthetic joint drop. Material sales remain uncertain.")
            return
        end
        lines[9]:SetText(string.format("Disenchant estimate   %s x%d    %s",o.name,o.quantity,
            o.confirmed and "Confirmed fixture" or "Candidate only — confirm purchase"))
        lines[10]:SetText("Buy "..format(o.cost).."    Expected material gross "..format(math.floor(o.gross)))
        lines[11]:SetText("Expected profit if sold "..format(math.floor(o.profit))..string.format("    ROI %.2f%%",o.roi))
        lines[12]:SetText("Capital up to "..format(o.capital).."    Additional funds "..format(o.additional))
        lines[13]:SetText("Modeled profit range "..signed(p.minimum).." to "..signed(p.maximum))
        lines[14]:SetText(string.format("Loss chance if materials sell at estimates: %.2f%%",p.loss/100))
        lines[15]:SetText(string.format("Enchanting %d   %s   %s",o.skill,o.specialization or "",o.eligibility))
        lines[16]:SetText("Material evidence "..o.materialConfidence.."    Synthetic loot confidence "..o.lootConfidence)
        lines[17]:SetText(o.explanation)
        local exits=group and group.byQuantity[o.quantity].exits or {}
        lines[18]:SetText("NPC fixed: "..(exits.VENDOR and format(exits.VENDOR.profit) or "—")..
            "    Market if sold: "..(exits.MARKET and format(exits.MARKET.profit) or "—"))
        lines[19]:SetText("Outcomes vary. No real loot or sale probabilities verified.")
    end
    local function showVendor(o, count)
        lines[9]:SetText(string.format("Vendor  %d/%d    %s  x%.0f", page, count,
            o.name or ("Item " .. o.itemID), o.quantity))
        lines[10]:SetText("Buy    " .. format(o.cost) .. "      NPC proceeds    " .. format(o.gross))
        lines[11]:SetText("Net profit    " .. format(o.profit) .. string.format("      ROI    %.2f%%",o.roi))
        lines[12]:SetText(o.confirmed and "Verified fixed spread (synthetic)" or
            ("Candidate only — confirmation required: " .. o.reason))
        lines[13]:SetText(o.affordable and "Within available gold" or
            ("Hypothetical only — need " .. format(o.additional) .. " more"))
        lines[14]:SetText("Selected budget remaining    " .. format(o.remaining))
        lines[15]:SetText(o.explanation)
    end
    local function showMarket(o,count)
        lines[9]:SetText(string.format("Market estimate %d/%d    %s  x%.0f",page,count,
            o.name or ("Item "..o.itemID),o.quantity))
        lines[10]:SetText("Buy "..format(o.cost).."    Estimated unit resale "..format(o.unitExit))
        lines[11]:SetText("Estimated gross "..format(o.gross).."    Fees "..format(o.fees))
        lines[12]:SetText("If sold: net profit "..format(o.profit)..string.format("   ROI %.2f%%",o.roi))
        lines[13]:SetText("Pricing "..o.confidence.."    "..(o.confirmed and "Purchase confirmed (fixture)" or "Candidate — confirmation required"))
        lines[14]:SetText("Capital "..format(o.capital).."    Deposit "..format(o.deposit))
        lines[15]:SetText(o.affordable and "Within available gold" or "Hypothetical — need "..format(o.additional).." more")
        lines[16]:SetText(o.explanation)
        lines[17]:SetText(o.warning.."    Unsold posting loss "..format(o.scenarios.unsold.loss))
        if o.vendorFallback then
            local fixed=o.vendorFallback.profit
            lines[18]:SetText("Same units at NPC: "..(fixed<0 and "loss " or "spread ")..format(math.abs(fixed)))
        end
    end
    local mode=button(24,"Combined")
    local input=create("Frame",nil,panel)
    input:SetSize(180,28)
    input:SetPoint("BOTTOMLEFT",248,62)
    input.parts={}
    G.money.entry(input,function(i,label)
        local left=({0,86,131})[i]
        local width=i==1 and 72 or 31
        local field=create("EditBox",nil,input,"InputBoxTemplate")
        field:SetSize(width,28)
        field:SetPoint("LEFT",left,0)
        local suffix=input:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
        suffix:SetPoint("LEFT",left+width,0)
        suffix:SetText(label)
        return field
    end)
    local apply=button(432,"Apply budget")
    local reset=button(635,"Restore gold")
    mode:SetPoint("BOTTOMLEFT",24,62)
    apply:SetPoint("BOTTOMLEFT",432,62)
    reset:SetPoint("BOTTOMLEFT",635,62)
    local funds=button(635,"Show funded")
    funds:SetPoint("BOTTOMLEFT",635,550)
    local result, reason, batch, plans
    local choice, funded="funded",false
    local function showPlan(t)
        lines[9]:SetText(choice.."   "..t.status.."   "..t.count.." purchases")
        lines[10]:SetText("Buy "..format(t.cost).."   Posting "..format(t.posting).."   Capital "..format(t.capital))
        lines[11]:SetText("Modeled profit "..format(t.whole).."   Budget left "..format(t.remaining))
        lines[12]:SetText("Gold left "..format(t.goldLeft).."    Additional funding "..format(t.additional))
        lines[13]:SetText("Fixed "..format(t.subtotal.VENDOR).."   Conditional "..format(t.subtotal.MARKET)
            .."   Expected "..format(t.expectedWhole))
        if page>t.count then page=1 end
        local a=t.picks[page]
        if a then
            lines[14]:SetText(string.format("%d/%d  %s  %s x%d  #%d",page,t.count,a.strategy,a.name or a.key,a.quantity,a.id))
            lines[15]:SetText("Capital "..format(a.capital).."   Modeled profit "..format(a.whole).."   "..a.confidence)
            lines[16]:SetText(string.format("Acquisition ROI %.2f%%    Return on capital %.2f%%",t.roi,t.capitalReturn))
        end
        lines[17]:SetText((t.low and "LOW CONFIDENCE   " or "")..(t.warning and "Sales uncertain. Relisting may cost more." or "Fixed fixture spreads"))
        lines[18]:SetText("Separate plans. Never add together. Fractional copper hidden.")
        lines[19]:SetText(choice=="extended" and "HYPOTHETICAL ONLY" or "Funded with synthetic gold")
    end
    app.scan.releaseView=function()
        result,plans,batch=nil,nil,nil
        funded=false
    end
    local function refresh(navigate)
        local p, b, scan = app.prefs, app.budget, app.scan
        if navigate ~= true or batch ~= scan.results then
            batch, page, detail = scan.results, 1, 0
            result,plans=nil,nil
            if p.view=="combined" then
                plans,reason=app:allocations()
                if not plans or not plans[choice] then choice="funded" end
            else result, reason = app:opportunities(funded) end
            input:SetText(b and string.format("%.0f",b.limit) or "")
        end
        lines[1]:SetText("Gold Finder")
        lines[2]:SetText("OFFLINE   /   SYNTHETIC DATA ONLY")
        lines[3]:SetText("Available gold    " .. format(b and b.available))
        lines[4]:SetText("Budget    " .. format(b and b.limit) .. (b and "   " .. b.mode .. (funded and p.view=="individual" and " (funded view)" or "") or ""))
        lines[5]:SetText("Minimum profit    " .. format(p.minimum))
        lines[6]:SetText("Scan    " .. scan.state .. "    " .. (scan.reason or (scan.state=="PROCESSING" and scan.stage) or app.warning or app.budgetError or ""))
        lines[7]:SetText("Vendor " .. yes(p.vendor) .. "     Market " .. yes(p.market) .. "     Disenchant " .. yes(p.disenchant))
        lines[8]:SetText("Sort    " .. p.sort .. (p.descending and " descending" or " ascending") .. "    /    " .. p.view)
        for i = 11,19 do lines[i]:SetText("") end
        funds:SetText(p.view=="combined" and "Switch plan" or (funded and "Show selected" or "Show funded"))
        mode:SetText(p.view=="combined" and "Individual" or "Combined")
        if settings then
            lines[9]:SetText("Completion sound    " .. yes(p.sound) .. "     Minimap    " .. yes(p.minimap))
            lines[10]:SetText("Compact display    " .. yes(p.compact))
        else
            if plans then showPlan(plans[choice])
            elseif result and #result.ranked > 0 then
                if page > #result.ranked then page = 1 end
                local o=result.ranked[page]
                local group
                if result.detail then
                    o,group=result:detail(o)
                    if not o then
                        lines[9]:SetText("Detail unavailable")
                        lines[10]:SetText(group)
                        return
                    end
                else group=result.groups[o.listingID] end
                if o.strategy=="DISENCHANT" then showLoot(o,group)
                elseif o.strategy=="MARKET" then showMarket(o,#result.ranked)
                else showVendor(o,#result.ranked) end
                if o.strategy~="DISENCHANT" and group and group.premium then
                    local diff=group.premium
                    local comparison=diff==0 and "matches NPC" or
                        ((diff>0 and "above NPC by " or "below NPC by ")..format(math.abs(diff)))
                    lines[19]:SetText(string.format("At %.0f units, estimated resale %s",
                        group.comparedQuantity,comparison))
                end
            else
                local first = scan.results[1]
                lines[9]:SetText("Synthetic results    " .. #scan.results)
                lines[10]:SetText(first and ("Item " .. first.key.itemID .. "    " .. first.status .. "    " .. format(first.total)) or "No listing selected")
                if result or reason then lines[11]:SetText(reason or "No qualifying spread") end
            end
        end
        local current=result and result.ranked[page]
        if current and result.detail then current=result:detail(current) end
        local supports=not settings and current and current.strategy=="DISENCHANT"
        local label="Loot details"
        if supports and detail>0 then
            label=detail==#current.projection.outcomes and "Summary" or "Next outcome"
        end
        if not supports then label="—" end
        detailButton:SetText(label)
        toggle:SetText(settings and "Results" or "Settings")
    end
    mode:SetScript("OnClick",function()
        if funded and app.scan.model then app.scan:recalculate(true) end
        app.prefs.view=app.prefs.view=="combined" and "individual" or "combined"
        settings=false
        refresh()
    end)
    apply:SetScript("OnClick",function()
        local v=G.money.parse(input:GetText())
        if not v or not app:setBudget(v) then lines[4]:SetText("Invalid budget") return end
        funded=false
        refresh()
    end)
    reset:SetScript("OnClick",function() app:setBudget(nil) funded=false refresh() end)
    local function switchPlan()
        if plans then
            if choice=="funded" and plans.extended then choice="extended"
            elseif choice~="vendor" and plans.vendor then choice="vendor"
            else choice="funded" end
            page=1
            refresh(true)
            return
        end
        local target=not funded
        if app.scan.model and not app.scan:recalculate(true,nil,target) then return end
        funded=target
        refresh()
    end
    funds:SetScript("OnClick",switchPlan)
    detailButton:SetScript("OnClick",function()
        local o=result and result.ranked[page]
        if o and result.detail then o=result:detail(o) end
        if not settings and o and o.strategy=="DISENCHANT" then
            detail=(detail+1)%(#o.projection.outcomes+1)
            refresh(true)
        
        end
    end)
    nextItem:SetScript("OnClick", function() if not settings then detail=0 page = page + 1 refresh(true) end end)
    toggle:SetScript("OnClick", function() settings = not settings refresh(true) end)
    refresh()
    return panel, refresh
end
