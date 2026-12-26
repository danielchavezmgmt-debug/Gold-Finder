local _,G=...
local N={}
G.foundation=N

-- No game globals or economic call sites. No setting can grant authority.
function N.ports()
    local out={}
    for kind,method in pairs(G.providers.contracts) do
        out[kind]={authorized=false,capable=false,ready=false,
            [method]=function() return nil,"DISABLED" end}
    end
    for _,name in ipairs({"fees","profession","transactions"}) do
        out[name]={read=function() return nil,"DISABLED" end}
    end
    return out
end

-- An opening signal alone does not establish an active replacement UI.
-- The full throttle adapter remains detached. See observeWindow below.
local events={"AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","AUCTION_HOUSE_DISABLED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT","AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED","AUCTION_HOUSE_THROTTLED_SYSTEM_READY"}
function N.boundary(session)
    local b={shown=false,ready=false}
    function b:invalidate(state)
        self.shown,self.ready=false,false
        session:change(state or "UNAVAILABLE")
    end
    function b:event(event)
        if event=="AUCTION_HOUSE_SHOW" then
            self:invalidate()
            self.shown=true
        elseif event=="AUCTION_HOUSE_CLOSED" then self:invalidate("CLOSED")
        elseif event~="AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then self:invalidate() end
    end
    function b:verify(active,ready)
        if not self.shown or active~=true or ready~=true then self:invalidate() return false end
        if not self.ready then session:change("OPEN") end
        self.ready=true
        return true
    end
    function b:accept(generation,owner,expected,attributed)
        if not self.ready or session.state~="OPEN" or generation~=session.generation then return false end
        if not expected or owner~=expected or attributed~=true then self:invalidate() return false end
        -- No native request can have been issued in this build.
        return false
    end
    function b:bind(frame)
        frame:SetScript("OnEvent",function(_,event) self:event(event) end)
        for _,name in ipairs(events) do frame:RegisterEvent(name) end
    end
    return b
end

-- Only called by a future authorized character host or offline tests.
function N.character(app,slot,snapshot,clock,utc)
    if app.ledger or type(utc)~="function" or app.preview then return nil,"CONTEXT" end
    local job,why=G.ledger.beginLoad(slot,snapshot,clock,utc())
    if not job then return nil,why end
    local binding={}
    function binding:snapshot(currentSlot)
        if currentSlot~=slot or app.preview or not self.loaded or self.loaded~=app.ledger then
            return nil,"CONTEXT"
        end
        return self.loaded:snapshot()
    end
    function binding:cancel() job:cancel() end
    function binding:step()
        if app.ledger or app.preview then job:cancel() return nil,"CONTEXT" end
        local book,reason=job:step()
        if book then
            self.loaded=book
            book.owner=app.scan
            app.ledger,app.now=book,utc
        end
        return book,reason
    end
    return binding
end

-- Twelve authored examples. No scan session, provider, real funds or saved lots.
function N.samples()
    local names=G.examples().names
    local rows={}
    for i,name in ipairs(names) do
        local market=i%2==0
        local cost=15000+i*8400
        local fees=market and 1500 or 0
        local gain=2200+i*1350
        rows[i]={index=i,itemID=i,listingID=i,name=name,strategy=market and "MARKET" or "VENDOR",
            cost=cost,quantity=1,capital=cost+(market and 2000 or 0),gross=cost+fees+gain,
            fees=fees,unitExit=cost+gain,profit=gain,roi=gain*100/cost,confirmed=true,
            confidence=market and "MODERATE" or "FIXED_SPREAD",riskOrder=market and 2 or 0,
            explanation=market and "Illustrative resale after fees" or "Example NPC spread"}
    end
    -- Equal-weight outcomes preserve the displayed expected proceeds.
    for i=3,12,3 do
        local r=rows[i]
        local low,high=r.cost-1000,r.cost+2*r.profit+1000
        local function outcome(gross)
            return {weight=5000,profit=gross-r.cost,basket={materials={{
                name="Example dust",quantity=1,sale={gross=gross}}}}}
        end
        r.strategy,r.capital,r.gross,r.fees="DISENCHANT",r.cost,r.cost+r.profit,0
        r.riskOrder,r.confidence,r.lootConfidence=3,"MODERATE","MODERATE"
        r.skill,r.eligibility,r.unitExit=70,"ELIGIBLE",nil
        r.explanation="Example drops at illustrative prices"
        r.projection={loss=5000,minimum=-1000,outcomes={outcome(low),outcome(high)}}
    end
    local savedPlan
    return function(u)
        local p,b=u.app.prefs,u.app.budget
        local out,groups,mask={},{},0
        for i,r in ipairs(rows) do
            if p[string.lower(r.strategy)] and r.profit>=p.minimum and r.capital<=b.limit and
                r.riskOrder<=p.maxRisk then
                r.hypothetical,r.additional=r.capital>b.available,math.max(0,r.capital-b.available)
                if p.view=="combined" then
                    r.id,r.whole,r.fraction,r.risk,r.locks=i,r.profit,0,r.riskOrder,r.locks or {}
                    mask=mask+2^i
                    groups[#groups+1]={r}
                elseif (p.category=="all" or p.category==r.strategy) and
                    (not u.screenRisk or r.riskOrder<=u.screenRisk) and (not u.highOnly or r.riskOrder==0) then
                    out[#out+1]=r
                end
            end
        end
        if p.view=="combined" then
            local ext=u.plan=="extended" and b.limit>b.available
            local cap=ext and b.limit or b.funded
            if savedPlan and savedPlan.mask==mask and savedPlan.budget==b and savedPlan.ext==ext then
                u.portfolio=savedPlan.plan
                u.list=u.portfolio.picks
                return u.list
            end
            local plan=G.optimize(groups,cap,false)
            plan.mode,plan.count,plan.profit=ext and "extended" or "funded",#plan.picks,plan.whole
            plan.remaining,plan.goldLeft=cap-plan.capital,math.max(0,b.available-plan.capital)
            plan.additional=math.max(0,plan.capital-b.available)
            plan.subtotal={VENDOR=0,MARKET=0,DISENCHANT=0}
            local paid=0
            for _,r in ipairs(plan.picks) do
                plan.subtotal[r.strategy]=plan.subtotal[r.strategy]+r.profit
                paid=paid+r.cost
            end
            if paid>0 then plan.roi=100*plan.profit/paid end
            savedPlan={mask=mask,budget=b,ext=ext,plan=plan}
            u.portfolio=plan
            out=plan.picks
        else G.opportunity.rank(out,p) end
        local found=false
        for _,r in ipairs(out) do if r==u.selected[u:key()] then found=true end end
        if not found then u:select(nil) end
        u.list=out
        return out
    end
end

-- These three UI signals only revoke work. No event payload, throttle signal
-- or visibility transition is evidence of permission to begin a request.
function N.observeWindow(api,session,notify)
    local valid=api.C_EventUtils and api.C_EventUtils.IsEventValid
    if type(valid)~="function" then return nil,"UNVERIFIED" end
    local names={"AUCTION_HOUSE_CLOSED","AUCTION_HOUSE_DISABLED","AUCTION_HOUSE_SHOW"}
    for _,name in ipairs(names) do
        local ok,known=pcall(valid,name)
        if not ok or known~=true then return nil,"UNVERIFIED" end
    end
    local frame=api.CreateFrame("Frame")
    local b=N.boundary(session)
    for i,name in ipairs(names) do
        local ok,result=pcall(frame.RegisterEvent,frame,name)
        if not ok or result==false then
            for j=1,i do pcall(frame.UnregisterEvent,frame,names[j]) end
            b:invalidate()
            return nil,"UNAVAILABLE"
        end
    end
    frame:SetScript("OnEvent",function(_,name)
        b:event(name)
        if notify then notify(b.shown and "Auction House shown" or
            (session.state=="CLOSED" and "Auction House closed" or "Auction House unavailable"),b.shown) end
    end)
    return frame
end

-- Offline integration seam. No live providers, character identifiers or
-- SavedVariables globals are supplied by the visual bootstrap.
function N.accounts(app,storage,slot,clock,utc,balance)
    if app.preview or app.ledger or type(storage)~="table" or type(balance)~="function"
        or type(slot)~="string" or #slot==0 then return nil,"CONTEXT" end
    local ok,copper=pcall(balance)
    if not ok or not G.money.valid(copper) then return nil,"BALANCE_UNAVAILABLE" end
    local source=storage.GoldFinderInvestments
    local loader,why=N.character(app,slot,source,clock,utc)
    if not loader then return nil,why end
    local account={}
    function account:step()
        if storage.GoldFinderInvestments~=source then loader:cancel() return nil,"STALE" end
        local result,reason=loader:step()
        if result then app.budget,app.budgetError=G.config.budget(copper) end
        return result,reason
    end
    function account:cancel() loader:cancel() end
    function account:save(currentSlot)
        if storage.GoldFinderInvestments~=source then return nil,"STALE" end
        local snapshot,reason=loader:snapshot(currentSlot)
        if not snapshot then return nil,reason end
        storage.GoldFinderInvestments,source=snapshot,snapshot
        return true
    end
    return account
end

-- Single-item, manual search preflight. Never obtains a provider or invokes
-- a game API. A shown UI cannot stand in for independently checked state.
function N.searchCheck(session,intent)
    if type(intent)~="table" or intent.manual~=true then return nil,"MANUAL_REQUIRED" end
    if session.state~="OPEN" or intent.generation~=session.generation then return nil,"STALE" end
    if intent.active~=true or intent.ready~=true then return nil,"NOT_READY" end
    if not G.money.valid(intent.itemID) or intent.itemID==0 then return nil,"ITEM" end
    if intent.owned~=true then return nil,"AMBIGUOUS" end
    -- No user preference or event payload can grant dispatch permission.
    return nil,"DISABLED"
end
