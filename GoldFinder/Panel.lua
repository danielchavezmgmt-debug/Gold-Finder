local _,G=...
local D=G.design
local function money(n)
    if not n then return "—" end
    if n~=0 and math.abs(n)<1 then return n<0 and "−<1c" or "<1c" end
    return (n<0 and "−" or "")..G.money.format(math.floor(math.abs(n)))
end
local function pct(n) return n and string.format("%.1f%%",n) or "—" end
local function number(n) return n and string.format("%.0f",n) or "" end
local function nextOf(list,current)
    for i,v in ipairs(list) do if v==current then return list[i%#list+1] end end
    return list[1]
end
local function profit(o)
    if o.realized then return o.realized end
    if o.net then return o.net-o.cost end
    if o.whole then return o.whole+o.fraction/10000 end
    if o.proceeds then return o.proceeds-o.basis-o.expense end
    return o.profit
end
local function tone(n) return not n and "muted" or (n<0 and "negative" or "positive") end
local function grade(o)
    if o.confidence=="FIXED_SPREAD" then return "Fixed" end
    if o.lootConfidence=="LOW" or o.confidence=="LOW" then return "Low" end
    return ({HIGH="High",MODERATE="Medium",CANDIDATE="Verify"})[o.confidence] or "—"
end
local function risk(o)
    local rank=o.risk or o.riskOrder
    if type(rank)~="number" then rank=o.confirmed and 0 or 4 end
    return ({[0]="Fixed","Low","Medium","High","Verify"})[rank] or "—"
end
local function details(u,o,group,line)
    if o and u.host.review and u.host.review.rows then
        local asks,median=G.marketStore.history(u.host.review.db,o.link)
        line(o.name,"gold")
        if o.supply then
            line("Summary only / check live listings","warning")
            line("Item "..o.itemID.." / level "..o.level)
            if o.suffix and o.suffix~=0 then line("Suffix "..o.suffix) end
            line("Lowest ask  "..money(o.cost))
            line("Total listed  "..o.supply.." / floor qty unknown")
            line("NPC price  "..money(o.gross))
            line("Potential +"..money(o.profit).." / "..pct(o.roi),"positive")
            local at=u.host.review.db:latest().at
            line("Observed  "..(u.host.stamp and u.host.stamp(at) or at))
            line("Median ask  "..money(median))
            local budget=u.app.budget
            line((o.hypothetical or not budget or o.cost>budget.funded) and "Outside funded budget" or "Floor within funded budget","warning")
            line("Check variant, seller and buyout.")
            return
        end
        line("Historical asking price / unit","warning")
        line("Acquisition  "..money(o.cost))
        line("Vendor proceeds  "..money(o.gross))
        line("Potential  +"..money(o.profit).." / "..pct(o.roi),"positive")
        line("Observed at floor  "..o.depth)
        line("Median ask  "..money(median))
        line(#asks.." scans / no verified sales")
        local evidence=u.host.review:evidence(o.link)
        line(evidence and "Low confidence / asking data" or "Insufficient resale data","warning")
        line(o.hypothetical and "Hypothetical only" or "Availability unknown","warning")
        line("Verify a current listing manually.")
        return
    end
    local p=u.portfolio
    if p then
        line(p.mode=="extended" and "Hypothetical only" or "Funded plan","gold")
        line(({EXACT_OPTIMAL="Exact optimum",FEASIBLE_APPROXIMATION="Approximate allocation"})[p.status] or "No eligible purchases")
        line(p.count.." purchases  ·  "..money(p.capital).." allocated")
        if u.host.samples then
            line("Gold left  "..money(p.goldLeft))
            line("Additional funds  "..money(p.additional))
        else line("Gold left  "..money(p.goldLeft).."   Extra  "..money(p.additional)) end
        line("Remaining  "..money(p.remaining))
        for _,k in ipairs({"VENDOR","MARKET","DISENCHANT"}) do
            line(({VENDOR="Fixed vendor",MARKET="Conditional market",DISENCHANT="Expected materials"})[k].."  "..money(p.subtotal[k]))
        end
        line("Modeled  "..money(p.profit).."   "..pct(p.roi),"positive")
        line("Sales and material values are uncertain.","warning")
    end
    if not o then return end
    line((o.name or "Unknown item").."  × "..o.quantity,"gold")
    line(D.labels[o.strategy].."  ·  "..grade(o).." confidence")
    if not p then
        line("Modeled net   +"..money(profit(o)),"positive")
        line("Return on cost  "..pct(o.roi),"positive")
    end
    line("Acquisition  "..money(o.cost))
    line("Posting  "..money(o.capital-o.cost))
    line("Upfront  "..money(o.capital))
    if p then
        line("Modeled net  "..money(profit(o)).."   "..pct(profit(o)/o.cost*100),"positive")
        return
    end
    if o.lootConfidence then line("Loot "..o.lootConfidence.." · "..risk(o).." risk","warning") end
    if o.hypothetical then line("Shortfall  "..money(o.additional),"warning") end
    line(u.host.samples and "Synthetic item / Example prices" or u.host.auction and "Snapshot / Recheck buyout and NPC price" or o.confirmed and "Verified fixture · Recheck availability" or "Confirm listing and quantity","warning")
    if o.strategy=="VENDOR" then line("Fixed NPC proceeds  "..money(o.gross))
    elseif o.strategy=="MARKET" then
        line("Estimated resale  "..money(o.gross))
        line("Fees  "..money(o.fees).." / Sale uncertain")
    else
        line("Expected materials  "..money(o.gross))
        line("If sold · Loss "..pct(o.projection.loss/100).."  Low "..money(o.projection.minimum))
        line("Enchanting "..o.skill..(o.eligibility=="ELIGIBLE" and " · Eligible" or " · Requirement unmet"),"warning")
    end
    if u.expanded then
        if u.host.auction and o.strategy=="VENDOR" then
            local tiers=u.host.auction.tiers
            local depth=tiers and tiers[o.link] and tiers[o.link][o.cost]
            line("At this price  "..(depth or "unknown").." single lots")
            line("Resale and disenchant unverified.")
        else line(o.explanation) end
        if o.projection then
            local b=o.projection.outcomes[u.expanded]
            line("Outcome "..u.expanded.." · "..pct(b.weight/100).." · "..money(b.profit))
            local m=b.basket.materials[u.material or 1]
            line(m and ((m.name or "Material").." × "..m.quantity.."  "..money(m.sale.gross)) or "No drops")
        elseif o.scenarios then
            line("One relist  "..money(o.scenarios.relist[1].profit))
            line("Break-even per unit  "..money(o.breakEven))
        elseif o.strategy=="MARKET" then line("Example resale  "..money(o.gross))
        else line("NPC per unit  "..money(o.unitExit)) end
    elseif group then
        local same=group.byQuantity[o.quantity]
        local safest
        for _,k in ipairs({"VENDOR","MARKET","DISENCHANT"}) do
            local e=same.exits[k]
            if e and (not safest or (e.riskOrder or 0)<(safest.riskOrder or 0)) then safest=e end
        end
        if safest.strategy~=same.highest then
            line("Best model "..(D.labels[same.highest] or "Tie").." · Lower risk "..D.labels[safest.strategy])
        else line("Highest return and lowest risk · "..D.labels[safest.strategy]) end
        for _,k in ipairs({"VENDOR","MARKET","DISENCHANT"}) do
            local alt=group.exits[k]
            if alt and alt~=o then line(D.labels[k].." × "..alt.quantity.."   "..money(alt.profit)) end
        end
    end
end

-- A host supplies isolated mouse widgets and a paint adapter. No native globals.
function G.panel(create,parent,app,host)
    local u,p,s=G.interface(app,host),app.prefs,app.scan
    local root=create("Frame",nil,parent)
    local widgets=u.controls
    local refresh
    -- Allocate the longest detail rail once, including the combined plan.
    for i=0,16 do widgets["line"..(150+i*22)]=create("Button",nil,root) end
    local function put(id,text,x,y,w,h,style,click,tip,edit,icon)
        local a=widgets[id]
        if not a then
            a=create(edit and "EditBox" or "Button",nil,root,id,click~=nil)
            widgets[id]=a
        end
        a.active=true
        if a.ClearAllPoints then a:ClearAllPoints() end
        a:SetPoint("TOPLEFT",x,-y)
        a:SetSize(w,h)
        a:SetText(text)
        a.paint=D.paint(id,style or "text",click~=nil)
        host.paint(a,style or "text",tip or text,D,id,text,icon)
        if a.Show then a:Show() end
        if not edit then
            local handler
            if click then handler=function()
                if not a.active or u.closed then return end
                u.error=nil
                click()
                refresh()
            end end
            a:SetScript("OnClick",handler)
            if not click then a:Disable() elseif a.Enable then a:Enable() end
        end
        return a
    end
    local function input(key,value,x,y,w)
        return put(key,number(value),x,y,w,30,"raised",nil,"Whole number",true)
    end
    local function amount(key,value,x,y)
        local group=G.money.entry(widgets[key] or {},function(i,label)
            local offset=({0,104,156})[i]
            local width=i==1 and 86 or 33
            local f=put(key..label,"",x+offset,y,width,30,"raised",nil,
                ({"Gold","Silver 0–99","Copper 0–99"})[i],true)
            put(key..label.."Label",label,x+offset+width,y,18,30,i==1 and "gold" or "muted")
            return f
        end)
        widgets[key]=group
        group:SetText(number(value))
        return group
    end
    local function setting(k,v)
        if not u:setting(k,v) then u.error="Check the value or finish processing first." end
    end
    local function diagnostics()
        local d=app.passive
        if not d or u.closed or u.tab~="Settings" or u.dialog then return end
        local r=d.log
        local x=700
        local width=u:layout().width-x-16
        local half=math.floor((width-6)/2)
        local function label(id,y,text,style)
            put("diag"..id,text,x,y,width,21,style or "text")
        end
        local function state(v) return v and "Ready" or "Busy" end
        local function seconds(t) return string.format("%.3f s",t) end
        label("Title",144,"Passive AH diagnostics","gold")
        local can=d.shown and not d.active
        put("diagStart","Start Diagnostics",x,168,half,30,can and "raised" or "disabled",can and function()
            local ok,reason=d:start(true)
            if not ok then u.error=reason=="REGISTRATION" and "Event registration failed. Observation stopped." or
                "Observation unavailable. Check the visible native Auction House." end
        end)
        put("diagFinish","Finish Diagnostics",x+half+6,168,half,30,d.active and "gold" or "disabled",
            d.active and function() d:finish() end)
        label("State",201,d.active and "Active / 3 events registered" or "Inactive / "..(r and r.reason or
            (d.shown and "Ready to start" or "Open the AH")),d.active and "positive" or "muted")
        if not r then
            label("Base",224,"Counts and readiness only.")
            label("Last",245,"No requests or saved log.")
            return
        end
        label("Base",224,"Baseline   "..r.base.." / "..state(r.baseReady))
        label("Last",245,(r.final and "Final" or "Last observed").."   "..r.last.." / "..state(r.ready),"gold")
        label("Elapsed",266,r.calls.." callbacks / "..seconds(r.elapsed).." elapsed")
        label("Changes",287,r.changes.." count changes / "..r.busy.." busy events")
        label("Span",308,r.total>0 and ("First +"..seconds(r.times[1]).." / "..r.counts[1]..
            "   Last +"..seconds(r.lastAt)) or "No replication samples")
        label("Stable",329,(r.lastAt==0 and "No measured interval" or
            "Unchanged span  "..seconds(r.lastAt-r.changedAt)),"muted")
        label("Head",352,"Replication "..r.replica.." / sampled "..r.total,"gold")
        local pages=math.max(1,math.ceil(r.total/6))
        local page=math.min(pages,d.page or pages)
        for i=1,6 do
            local k=(page-1)*6+i
            label("Event"..i,353+21*i,k<=r.total and string.format("#%d   +%.3f   %d   %s",
                k,r.times[k],r.counts[k],state(r.states[k])) or "")
        end
        put("diagPrev","<",x,498,40,28,"raised",function() d.page=math.max(1,page-1) end)
        put("diagPage",page.." / "..pages,x+45,498,width-135,28,"muted")
        put("diagNext",">",x+width-90,498,40,28,"raised",function() d.page=math.min(pages,page+1) end)
        put("diagEnd","Last",x+width-48,498,48,28,"raised",function() d.page=nil end)
        label("Note",527,"Browse updates "..r.updates.." / added "..r.additions,"muted")
        label("Scope",548,(r.updates+r.additions>0 and r.replica==0) and
            "Browse only / source unknown" or "Shared events / no proof of completion","muted")
    end
    local function settings()
        local function toggle(key,label,x,y,disabled)
            local id="set"..key
            local checked=not disabled and p[key]
            local control=put(id,host.check and "" or (checked and "On" or "Off"),x,y,30,30,
                disabled and "disabled" or "surface",not disabled and function() setting(key,not p[key]) end)
            if host.check then host.check(control,checked) end
            put(id.."Text",label,x+36,y,286,30,disabled and "disabled" or "text")
        end
        local function choice(key,label,values,x,y)
            local function choose(v) setting(key,v) refresh() end
            local v=p[key]
            put(key.."Choice",label.."  /  "..(D.labels[v] or v).."  ▾",x,y,246,28,"raised",function()
                if not host.menu or not host.menu(widgets[key.."Choice"],values,v,choose) then
                    setting(key,nextOf(values,v))
                end
            end)
        end
        put("advanced",u.advanced and "Hide advanced" or "Advanced settings",28,102,176,29,"raised",function()
            u.advanced=not u.advanced u.diagnostics=false
        end)
        if app.passive then
            put("diagnostics",u.diagnostics and "Hide diagnostics" or "Scan diagnostics",216,102,172,29,"raised",function()
                u.diagnostics=not u.diagnostics u.advanced=false u.statsOrigin=nil u.loadStats=false
            end)
        end
        put("reset","Restore defaults",404,102,156,29,"raised",function() u:reset() end)
        if u.diagnostics and app.passive then
            app.passive.redraw=diagnostics diagnostics()
            local t=app.browse.last
            put("attempt",t and ("Last attempt / "..t.stage.." / "..t.elapsed.."s / query "..t.call) or "No attempt this session",28,170,650,25,"gold")
            if t then
                put("signals","Sent "..t.sent.." / ready checks "..t.ready.." / updated "..t.updated.." / added "..t.added..
                    " / continuations "..t.more.." / pages "..t.pages,28,204,650,24)
                put("observed",t.keys.." keys / "..t.processed.." processed / "..t.repeats.." repeats / "..t.revisions.." revisions",28,234,650,24)
                put("outcome",t.outcome or "Active",28,264,650,24)
                if t.interrupt then put("interruption",t.interrupt,28,290,650,24,"warning") end
            end
            local v=app.review.stats
            if v then
                if app.review.saved and app.review.fresh then
                    if u.statsOrigin=="saved" then v=app.review.saved
                    elseif u.statsOrigin=="fresh" then v=app.review.fresh end
                    put("otherStats",v==app.review.saved and "View fresh scan" or "View saved review",227,316,168,26,"raised",function()
                        u.statsOrigin=v==app.review.saved and "fresh" or "saved"
                    end)
                end
                put("loadStats",u.loadStats and "Show valuation" or "Show metadata",28,316,188,26,"raised",function()
                    u.loadStats=not u.loadStats
                end)
                local function metric(i,text)
                    put("metric"..i,text,28,346+22*i,650,22,i==0 and "gold" or "text")
                end
                metric(0,v.origin.." / "..v.total.." keys / "..v.valued.." valued / "..v.qualified.." qualifying")
                if u.loadStats then
                    metric(1,"Provider "..(v.provider or "not applicable").." / distinct IDs "..v.ids.." / uncached eligible "..v.eligible)
                    metric(2,"IDs cached "..v.hits.." / filled before dispatch "..v.lateHits.." / unknown "..v.unknown.." / reuse "..v.reuse.." keys")
                    metric(3,"Queued "..v.queued.." / attempted "..v.requested.." / call returned "..v.dispatched.." / events "..v.events)
                    metric(4,"Resolved "..v.resolved.." / failed "..v.failed.." / timed out "..v.timedOut.." / deferred "..v.deferred)
                    metric(5,"Login attempts "..v.loginStart.." to "..v.loginEnd.." / previously attempted misses "..v.prior)
                    metric(6,"Suffix keys "..v.suffixKeys.." / attempted "..v.variants.." / matched "..v.matched.." / failed "..(v.variants-v.matched))
                    metric(7,"No link "..v.noLink.." / wrong link "..v.wrongLink.." / item mismatch "..v.mismatch.." / bonus matches "..v.bonus)
                    metric(8,"Suffix keys valued "..v.suffixValued.." / call return alone does not prove resolution.")
                else
                    metric(1,"Item data unavailable "..(v.uncached+v.missing).." (uncached "..v.uncached..") / load attempts "..v.requested)
                    metric(2,"Unverified variant or identity "..v.identity.." / ambiguous auction "..v.auction)
                    metric(3,"Unsupported category "..v.category.." / stack or unknown stack size "..v.stack)
                    metric(4,"Missing NPC price "..v.price.." / zero sale value "..v.zero.." / other "..v.other)
                    metric(5,"Valued exclusions / no profit "..v.loss.." / below minimum "..v.minimum)
                    metric(6,"Over budget "..v.budget.." / vendor disabled "..v.filtered)
                    metric(7,"Suffix keys "..v.suffixKeys.." / valued "..v.suffixValued.." (included above)")
                    metric(8,"Of over-budget keys, positive spread "..v.budgetProfit.." / also meet minimum "..v.budgetMinimum)
                end
            end
            return
        end
        if u.advanced then
            put("defaults","Advanced settings",28,158,350,24,"gold")
            if app.auction and app.auction.shown and app.auction.enabled and app.budget and not app.passive.active then
                put("inspect","Inspect next AH selection",28,402,245,32,"raised",function()
                    u:navigate("Opportunities")
                    app.review:clear() u:select(nil)
                    app.browse.message=nil
                    app.auction:click(u)
                end,"Choose your own item in the Auction House, then confirm its identity.")
            end
            choice("sort","Default sort",D.sorts,28,198)
            choice("category","Category",D.categories,28,240)
            choice("maxRisk","Maximum risk",{0,1,2,3,4},28,282)
            toggle("descending","Descending",320,198)
            toggle("allowLow","Allow low confidence",320,240)
            put("risk",u.screenRisk and "Lower risk" or "All risks",28,339,142,28,"raised",function()
                local r=1 if u.screenRisk then r=nil end
                u:filter(p.category,p.sort,p.descending,r,u.highOnly)
            end)
            put("confidence",u.highOnly and "High only" or "All confidence",178,339,152,28,"raised",function()
                u:filter(p.category,p.sort,p.descending,u.screenRisk,not u.highOnly)
            end)
            return
        end
        put("filters","Opportunity filters",28,158,400,24,"gold")
        put("minLabel","Minimum profit",28,191,220,24,"text",nil,"Exclude opportunities below this potential profit.")
        amount("min",p.minimum,28,219)
        put("applyMin","Apply",244,219,80,30,"gold",function() setting("minimum",widgets.min:GetText()) end,
            "Exclude opportunities below this potential profit.")
        toggle("vendor","Vendor opportunities",28,264)
        toggle("market","Market resale (unavailable live)",28,302,host.auction~=nil)
        toggle("disenchant","Disenchant (unavailable live)",28,340,host.auction~=nil)
        put("general","General",500,158,360,24,"gold")
        toggle("sound","Scan completion sound",500,191)
        toggle("minimap","Minimap shortcut",500,229)
        toggle("itemTips","Item tooltips",500,267)
        toggle("compact","Compact layout",500,305)
    end
    local titles={sale="Confirm sale · full or partial",gross="Gross sale with fee",material="Material sale",
        expense="Record expense",relist="Relisting expense",list="Record listing",expire="Settle deposit / expiry",
        change="Change exit",disenchant="Record disenchant",writeoff="Write off units",discard="Write off materials",
        correct="Correct purchase",undo="Reverse last activity",remove="Remove erroneous investment",verify="Confirm purchase"}
    local function actions(r,x,y)
        local kinds={}
        local function offer(k) kinds[#kinds+1]=k end
        if not r.completed then
            if r.source=="Confirmation required" then offer("verify")
            else
                if r.listed then offer("expire")
                elseif r.left>0 then
                    if r.strategy=="DISENCHANT" then offer("disenchant") else offer("sale") end
                    if r.strategy=="MARKET" then offer("gross") offer("list") offer("relist") end
                    offer("change") offer("writeoff")
                end
                if r.materialLeft>0 then offer("material") offer("discard") end
                offer("expense")
            end
        end
        offer("correct")
        if r.revision>0 then offer("undo") end
        offer("remove")
        local k=u.action
        local found=false
        for _,name in ipairs(kinds) do if name==k then found=true end end
        if not found then k=kinds[1] end
        put("action",titles[k].."  ▾",x,y,208,32,"raised",function() u.action=nextOf(kinds,k) end,"Click to cycle actions")
        put("edit","Open",x+211,y,67,32,"gold",function()
            u.dialog={action=k,row=r,strategy=r.strategy,lot=0}
            for i,m in ipairs(r.materials or {}) do if m.left>0 then u.dialog.lot=i break end end
        end)
    end
    local function activity(l,d)
        local x,y,k,r=math.floor(l.width/2)-240,112,d.action,d.row
        local function label(id,t) put(id,t,x,y,250,30,"text") end
        put("activity",titles[k].." · "..r.name,x,y,480,36,"gold")
        y=y+45
        local material=k=="material" or k=="discard"
        if material then
            local m=r.materials[d.lot]
            put("lot","Lot "..d.lot.." · Item "..m.itemID.." · "..m.left.." left · Next",x,y,480,32,"raised",function()
                for i=1,#r.materials do
                    local j=(i+d.lot-1)%#r.materials+1
                    if r.materials[j].left>0 then d.lot=j break end
                end
            end)
            y=y+40
        end
        local hasQ=material or k=="sale" or k=="gross" or k=="correct" or k=="writeoff" or k=="disenchant"
        if hasQ then
            label("actQLabel",k=="correct" and "Purchased quantity" or "Units")
            input("actQ",material and r.materials[d.lot].left or (k=="correct" and r.quantity or r.left),x+256,y,193)
            y=y+40
        end
        local moneyKey=({list="deposit",expire="refund",correct="cost",expense="amount",
            relist="amount",sale="amount",gross="amount",material="amount"})[k]
        if moneyKey then
            label("actMoneyLabel",({list="Deposit paid",expire="Refund (rest is lost)",correct="Actual purchase total",
                expense="Extra cost, not already netted",relist="New nonrefundable cost",gross="Gross proceeds"})[k] or "Actual net proceeds")
            amount("actMoney",k=="correct" and r.cost or nil,x+256,y)
            y=y+40
        end
        if k=="gross" then
            label("feeLabel","Fee excluded from gross")
            amount("fee",0,x+256,y)
            y=y+40
        elseif k=="change" then
            put("newExit",D.labels[d.strategy].." · Next",x,y,440,32,"raised",function()
                d.strategy=nextOf({"VENDOR","MARKET","DISENCHANT"},d.strategy)
            end)
            y=y+40
        elseif k=="disenchant" then
            label("dropLabel","Item ID × count, e.g. 901x2,902x1")
            put("drops","",x+256,y,214,30,"raised",nil,"Actual materials",true)
            y=y+40
        end
        put("notice",({remove="Exclude this purchase and all of its results?",undo="Reverse the latest non-correction entry?",
            expire="Settle the deposit before recording a sale.",list="Listing alone records no income."})[k]
            or "Record only an action you already performed.",x,y,480,32,"warning")
        put("save",k=="remove" and "Confirm removal" or "Confirm",x,y+50,224,34,"gold",function()
            local e={kind=k,at=app.now()}
            if hasQ then e.quantity=G.money.parse(widgets.actQ:GetText()) end
            if moneyKey then e[moneyKey]=G.money.parse(widgets.actMoney:GetText()) end
            if k=="gross" then e.fee=G.money.parse(widgets.fee:GetText()) end
            if k=="change" then e.strategy=d.strategy end
            if k=="remove" then e.confirmed=true end
            if material then e.lot=d.lot end
            if k=="disenchant" then
                local text=widgets.drops:GetText()
                if #text>512 then u.error="Use up to 16 material types." return end
                e.drops={}
                for pair in (text..","):gmatch("(.-),") do
                    local id,q=pair:match("^%s*(%d+)%s*x%s*(%d+)%s*$")
                    e.drops[#e.drops+1]={itemID=G.money.parse(id),quantity=G.money.parse(q)}
                end
            end
            u:post(e)
        end)
        put("dismiss","Cancel",x+235,y+50,224,34,"raised",function() u.dialog=nil end)
    end
    local function dialog(l)
        local d=u.dialog
        if d.action then return activity(l,d) end
        local x,y=math.floor(l.width/2)-230,148
        put("dialog",d.receipt and "Confirm only after buying this item manually" or u.book and "Record a manual purchase · Offline ledger" or "Record a manual purchase · Synthetic only",x,y,460,36,"gold")
        put("identity",d.name,x,y+40,460,32,"raised")
        for i,k in ipairs({"quantity","unit","cost"}) do
            put("label"..k,({"Quantity purchased","Actual unit price","Total cost"})[i],x,y+40+i*40,245,30)
            if i==1 then input(k,d[k],x+250,y+40+i*40,200) else amount(k,d[k],x+250,y+40+i*40) end
        end
        if u.book then put("unitHint","Enter unit or total. Clear all three fields of the unused amount.",x,y+239,452,16,"muted") end
        put("exit","Intended exit · "..D.labels[d.strategy],x,y+206,450,32,"raised",function()
            for _,k in ipairs({"quantity","unit","cost"}) do d[k]=G.money.parse(widgets[k]:GetText()) end
            d.strategy=nextOf({"VENDOR","MARKET","DISENCHANT"},d.strategy)
        end)
        put("confirm","Confirm purchase",x,y+255,220,34,"gold",function()
            if not u:confirm(widgets.quantity:GetText(),widgets.unit:GetText(),widgets.cost:GetText(),d.strategy) then
                u.error=u.error or "Check quantity, unit and total. Leave unit blank for uneven lots."
            end
        end)
        put("dismiss","Cancel",x+232,y+255,218,34,"raised",function() u.dialog=nil end)
    end
    refresh=function(delta)
        if app.passive then app.passive.redraw=nil end
        for _,a in pairs(widgets) do
            a.active=false
            if a.Hide then a:Hide() else a:SetText("") end
        end
        if host.sync then host.sync(p,u) end
        if u.closed then if root.Hide then root:Hide() end return end
        local l,b=u:layout(),app.budget
        local w,h=l.width,l.height
        u:move(p.x,p.y)
        if root.ClearAllPoints then root:ClearAllPoints() end
        root:SetSize(w,h) root:SetPoint("TOPLEFT",p.x,-p.y)
        host.paint(root,"base","Gold Finder",D)
        put("brand","Gold Finder",(w-300)/2,2,300,22,"gold")
        if not host.mode or app.preview then put("offline",host.mode or "OFFLINE",16,6,220,24,"warning") end
        put("close","",w-41,5,30,30,"raised",function() u:close() end,"Close")
        local tabWidth=host.measureTabs and host.measureTabs() or 166
        local tabStart=(w-tabWidth*3-8)/2
        for i,k in ipairs(D.tabs) do
            put(k,k,tabStart+(i-1)*(tabWidth+4),34,tabWidth,32,u.tab==k and "selected" or "surface",function() u:navigate(k) end)
        end
        local fy=h-48
        put("available","Gold  "..money(b and b.available),16,fy,188,30)
        put("budgetTitle","Budget",212,fy,58,30)
        amount("budget",b and b.limit,274,fy)
        put("apply","Apply",492,fy,64,30,"raised",function()
            if app.browse and app.browse.active then u.error="Finish the scan before changing budget." return end
            local text=widgets.budget:GetText()
            if not text or not u:budget(text) then u.error="Check gold, silver and copper." end
        end)
        put("restore","Reset",562,fy,64,30,"raised",function() u:budget(nil) end)
        put("chosen",app.preview and money(b and b.limit) or b and b.mode=="hypothetical" and "Hypothetical only" or "",634,fy,w-808,30,
            b and b.mode=="hypothetical" and "warning" or "muted")
        put("gear","Options",w-166,fy,82,30,"raised",function() u:navigate("Settings") end)
        local x=w-l.rail
        local y=150
        local function line(t,color)
            local top=y
            if u.tab=="Opportunities" and not u.portfolio then
                local row=(y-150)/22
                top=y+(row>=2 and 8 or 0)+(row>=4 and 8 or 0)+(row>=7 and 6 or 0)+(row>=11 and 6 or 0)
            end
            local selected=u.selected[u:key()]
            local icon=selected and (host.samples and true or selected.itemID)
            if icon and t:sub(1,#selected.name)==selected.name then t="◇ "..t end
            put("line"..y,t,x+12,top,l.rail-32,22,color,nil,nil,nil,icon)
            y=y+22
        end
        local total,fullWidth
        local function cards(items)
            local width=math.floor((x-32)/#items)
            for i,pair in ipairs(items) do
                local left=16+(i-1)*width
                put("summary"..i,pair[1],left,101,width-4,16,"muted")
                put("value"..i,pair[2],left,117,width-4,23,pair[3] or "gold")
            end
        end
        if host.mode and not app.preview and not u.book and (u.tab=="History" or u.tab=="Investments") then
            put("pending",app.ledgerStatus or "Character ledger unavailable",28,193,w-56,40,"warning")
        elseif u.dialog then dialog(l)
        elseif u.tab=="Settings" then settings()
        else
            local n=u:page(delta)
            total=n
            local o,group=u:detail()
            local headers,keys,widths
            if u.tab=="Opportunities" then
                local busy=u.token or s.localToken or u.thread
                local can=host.demo and app.session.state=="OPEN"
                local a=host.auction
                local review=host.review
                if a and review then
                    local browse=app.browse
                    fullWidth=not o and not u.portfolio and not a.phase
                    if fullWidth then x=w end
                    if a.phase=="done" then
                        put("endInspection","Back to market",16,102,150,32,"raised",function() a:stop() u:select(nil) end)
                    elseif not a.phase then
                        local width=w-450
                        if host.progress then
                            local label=put("scanProgress","Market",178,102,width,24,"gold")
                            host.progress(label,width)
                        end
                        put("finder",browse.active and "Cancel scan" or "Scan Market",16,102,150,32,
                            browse.active and "warning" or "gold",function()
                                if browse.active then browse:cancel() return end
                                if review.job then u.error="Finish loading saved results first." return end
                                local ok,why=browse:start(u,true)
                                if not ok and not browse.message then u.error=why or G.finder.blocked end
                            end,"Scan once at the open Auction House. Stay here until completion.")
                        local last=review.db and review.db:latest()
                        if last then put("fresh","Last scan  "..host.stamp(last.at),w-258,102,242,32,"muted") end
                    end
                    if a.enabled and a.shown and b and not browse.active and not review.job and a.phase~="done"
                        and (a.phase or (o and review.rows)) then
                        local cancel=a.phase=="working" or a.phase=="armed"
                        if a.phase=="confirm" then
                            put("abort","Cancel",x+6,h-86,90,30,"raised",function() a:stop("Cancelled.") end)
                        end
                        put("scan",cancel and "Cancel" or a.phase=="confirm" and a.label or "Check listings",
                            w-190,h-86,174,30,"gold",function()
                                app.browse.message=nil
                                local lead=review.rows and o
                                if review.rows then review:clear() u:select(nil) end
                                if cancel then a:stop("Cancelled.") else a:click(u,lead) end
                            end,"Click before selecting this item in your own Auction House search.")
                    end
                else
                    put("scan",busy and "Cancel" or (can and "Scan demo" or "Live scan disabled"),16,102,154,32,
                        (busy or can) and "gold" or "disabled",busy and function() u:cancel() end or can and function() u:scan() end)
                end
                if not a or a.phase=="done" then
                    put("view",p.view=="combined" and "Budget allocation" or "Single purchases",181,102,184,32,"raised",
                        function() setting("view",p.view=="combined" and "individual" or "combined") end,
                        "Switch between evaluating each purchase and allocating one budget across verified listings.")
                    if p.view=="combined" then
                        put("plan",u.plan=="extended" and "Hypothetical" or "Funded",373,102,150,32,"gold",function()
                            if (host.samples and b.limit>b.available) or (s.model and s.model.plans.extended) then u.plan=u.plan=="funded" and "extended" or "funded" u.first=1
                            else u.error="Set a budget above available gold for a hypothetical plan." end
                        end)
                    else
                        put("category","Exit / "..D.labels[p.category],373,102,178,32,"raised",function() setting("category",nextOf(D.categories,p.category)) end)
                    end
                end
                headers={"Item","Exit",review and review.rows and "Potential" or "Profit",review and review.rows and "Lowest ask" or "Cost","ROI"}
                widths={34,16,20,18,12}
                keys={[3]="profit",[4]="cost",[5]="roi"}
                details(u,o,group,line)
                if o and not (review and review.rows) then
                    if not u.portfolio then
                        put("more",u.expanded and "Next / less" or "Calculations",x+6,h-86,124,32,"raised",function()
                            if not u.expanded then u.expanded,u.material=1,1
                            elseif o.projection and u.material<#o.projection.outcomes[u.expanded].basket.materials then u.material=u.material+1
                            elseif o.projection and u.expanded<#o.projection.outcomes then u.expanded,u.material=u.expanded+1,1
                            else u.expanded=nil end
                        end)
                    end
                    local enabled=u.book or (host.examples and not host.samples)
                    put("record","Record purchase",w-160,h-86,146,32,enabled and "gold" or "disabled",enabled and function() u:record() end)
                elseif not fullWidth and not o and not u.portfolio then
                    if host.mode and not app.preview then
                        line(app.browse.active and "Vendor comparisons" or "Verify equipment listings","muted")
                        if host.auction and host.auction.summary then
                            local summary=host.auction.summary
                            line("Lowest buyout  "..money(summary.cost))
                            line("NPC proceeds  "..money(summary.npc))
                            line("Spread  "..money(summary.npc-summary.cost))
                            line("Single lots at floor  "..summary.depth)
                            line("Check filters, budget and minimum.")
                        else line("No verified purchase selected.") end
                    else line(n>0 and "Details unavailable · Verify data" or u:status(),"muted") end
                end
            elseif u.tab=="Investments" then
                local t=u.openTotals or G.activeTotals(u.data.active)
                if host.samples then
                    cards({{"Active",t.count.." lots"},{"Outstanding",money(t.basis)},{"Expenses",money(t.expense)},{"Known projection",money(t.profit),tone(t.profit)}})
                else put("active",t.count.." active   ·   Outstanding "..money(t.basis).."   ·   Expenses "..money(t.expense),16,104,x-24,32) end
                if u.book then
                    line("Active realized  "..money(t.realized),tone(t.realized))
                    line("Deposits held  "..money(t.held))
                    if o then
                        line(o.name.."  #"..o.id,"gold")
                        line(o.status,"warning")
                        line(o.left.." / "..o.quantity.." equipment · "..o.materialLeft.." materials")
                        line("Paid  "..money(o.cost).."  ·  "..o.source)
                        line("Basis left  "..money(o.basis))
                        line("Received  "..money(o.received))
                        line("Expenses  "..money(o.expense))
                        line("Realized  "..money(o.realized),tone(o.realized))
                        line("Original "..D.labels[o.recommended].."  "..money(o.projection))
                        line("Held  "..money(o.held).."  ·  Lost "..money(o.lost))
                        line("Refunded  "..money(o.refunds))
                        line("Corrections  "..o.corrections)
                        actions(o,x+6,h-86)
                    end
                else
                line("Portfolio / "..t.unknown.." pending","gold")
                line("Remaining proceeds  "..money(t.proceeds))
                line("Remaining profit  "..money(t.profit),tone(t.profit))
                if o then
                    line(o.name,"gold") line(o.status,"warning")
                    line(o.left.." of "..o.quantity.." left · "..D.labels[o.strategy])
                    if host.samples then
                        line("Acquisition  "..money(o.cost))
                        line("Expenses  "..money(o.expense))
                    else line("Paid "..money(o.cost).." · Fees "..money(o.expense)) end
                    line("Projected net  "..money(profit(o)),tone(profit(o)))
                    for _,action in ipairs(D.actions) do line(action.." · Future","disabled") end
                end
                end
                headers={"Item","Qty","Left","Paid","Exit","Status",u.book and "Realized" or "Projected"}
                widths={18,6,6,15,15,25,15}
            else
                local t=u.history
                put("period",u.period==0 and "Lifetime" or "Last "..u.period.." days",16,104,140,32,"raised",function()
                    u.period=nextOf({7,30,0},u.period) u.first=1
                end)
                put("strategy",D.labels[u.historyCategory],165,104,140,32,"raised",function()
                    u.historyCategory=nextOf(D.categories,u.historyCategory) u.first=1
                end)
                if host.samples then
                    put("summary5","Lifetime realized",320,101,180,16,"muted")
                    put("value5",money(t.lifetime),320,117,180,23,tone(t.lifetime))
                    put("summary6","Period profit",508,101,x-525,16,"muted")
                    put("value6",money(t.profit),508,117,x-525,23,tone(t.profit))
                    line("Performance","gold")
                else line("Lifetime realized  "..money(t.lifetime),tone(t.lifetime)) end
                line("Selected period · "..#t.rows.." completed","gold")
                if u.book then
                    line("Spent  "..money(t.spending).." · Completed "..money(t.cost))
                    line("Net proceeds  "..money(t.net))
                    line("Realized basis  "..money(t.basis))
                    line("Fees  "..money(t.expense).."  ·  Lost "..money(t.losses))
                    line("Written off  "..money(t.writeoffs))
                    line("Closed lots · Model / actual","gold")
                    line(money(t.projection).." / "..money(t.completedProfit))
                else line("Cost  "..money(t.cost)) line("Net proceeds  "..money(t.net)) end
                line((u.book and "Realized incl. partial  " or "Realized  ")..money(t.profit),tone(t.profit))
                if not u.book then line("Projected  "..money(t.projection)) end
                line("ROI "..pct(t.roi).."  ·  Wins "..pct(t.rate))
                line("Best  "..(t.best and t.best.name or "—"))
                for _,k in ipairs({"VENDOR","MARKET","DISENCHANT"}) do line(D.labels[k].."  "..money(t.by[k]),tone(t.by[k])) end
                if u.book then
                    put("outstanding","Open capital  "..money(t.outstanding),x+10,104,l.rail-32,32,"muted")
                    if o then actions(o,x+6,h-86) end
                else line("Open capital · separate","muted") line(money(G.activeTotals(u.data.active).basis)) end
                if o then line(o.name.." · "..o.source) end
                headers={"Age","Item","Exit","Cost","Net","Projected","Realized"}
                widths={8,19,14,14,15,15,15}
            end
            local left=16
            local selected=u.selected[u:key()]
            for j,label in ipairs(headers) do
                local width=math.floor((x-(host.mode and 44 or 30))*widths[j]/100)
                local key=keys and not u.portfolio and keys[j]
                put("head"..j,label..(key==p.sort and (p.descending and " ↓" or " ↑") or ""),left,150,width,27,"muted",
                    key and function() u:filter(p.category,key,not (key==p.sort and p.descending),u.screenRisk,u.highOnly) end)
                for i=1,l.visible do
                    local r=u.pool[i].row
                    if r then
                        local name="◇ "..(r.name or "Unknown")
                        local cells
                        if r.net then cells={(r.age or u.history.day-math.floor(r.completed/86400)).."d",name,D.labels[r.finalExit or r.strategy],money(r.cost),money(r.net),money(r.projection),money(profit(r))}
                        elseif r.left then cells={name,r.quantity,r.left,money(r.cost),D.labels[r.strategy],r.status,money(profit(r))}
                        else cells={name,D.labels[r.strategy],money(profit(r)),money(r.cost),pct(profit(r)*100/r.cost)} end
                        local style=(label=="Profit" or label=="Potential" or label=="Realized" or label=="Projected") and tone(label=="Projected" and r.projection or profit(r)) or (label=="Risk" and risk(r)=="High" and "warning")
                        put("cell"..i.."_"..j,""..cells[j],left,179+(i-1)*l.row,width,l.row-1,
                            style or (r==selected and "selected" or "surface"),function()
                                if host.review and host.review.rows and selected==r then u:select(nil) else u:select(r) end
                            end,nil,nil,host.samples and true or r.itemID)
                    end
                end
                left=left+width
            end
            if n==0 then
                local empty=u.tab=="History" and "No completed investments" or u.tab=="Investments" and "No active investments"
                    or host.auction and s.model and "No matching listings. Check budget and filters." or "No matching rows"
                if u.tab=="Opportunities" and host.review and not s.model then
                    local r=host.review
                    if r.failed then empty="Saved results unavailable."
                    elseif r.job or app.browse.active and not r.rows then empty=""
                    elseif host.auction.phase then empty="Select the item in the Auction House and confirm its identity."
                    elseif not r.rows then empty="Scan the market to find profitable opportunities."
                    elseif #r.rows>0 or not p.vendor then empty="No matches. Check opportunity filters in Options."
                    else empty="No profitable opportunities found." end
                end
                if empty~="" then put("empty",empty,28,220,x-60,34,"muted") end
            end
            if u.tab=="Opportunities" and host.review and host.review.rows then
                local v=host.review.stats
                if v and v.valued<v.total then
                    put("coverage","Some items could not be evaluated.",n==0 and 28 or 288,n==0 and 256 or h-78,360,26,"warning")
                end
            end
            if n>l.visible then
                    put("back",host.mode and "<" or "↑",16,h-78,35,28,"raised",function() u:page(-l.visible) end)
                put("next",host.mode and ">" or "↓",56,h-78,35,28,"raised",function() u:page(l.visible) end)
                put("count",u.first.." – "..math.min(n,u.first+l.visible-1).." of "..n,100,h-78,185,28,"muted")
            end
        end
        if host.scroll then host.scroll(l,total,u.first,fullWidth) end
        put("status",u.error or (host.status and host.status()) or (u.tab=="Opportunities" and u:status() or (host.samples and "Synthetic demonstration only / No game data or saved transactions") or (u.book and "Manual ledger · No transaction execution" or "Synthetic examples · No transactions or saved history")),16,71,w-32,24,u.error and "warning" or "muted")
    end
    host.mouse(root,function(delta) if not u.dialog then refresh(-delta) end end,
        function(x,y) u:move(x,y) refresh() end)
    refresh()
    return root,refresh,u
end
