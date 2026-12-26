local _,G=...
local valid=G.money.valid
local S={limit=50000}
G.summary=S
local first="AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"
local more="AUCTION_HOUSE_BROWSE_RESULTS_ADDED"
local sent="AUCTION_HOUSE_THROTTLED_MESSAGE_SENT"
local ready="AUCTION_HOUSE_THROTTLED_SYSTEM_READY"
local events={first,more,sent,ready,"AUCTION_HOUSE_BROWSE_FAILURE",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED","AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "ITEM_SEARCH_RESULTS_UPDATED","COMMODITY_SEARCH_RESULTS_UPDATED"}
local function nonnegative(v) return v==nil or valid(v) end

-- This is a browse identity, never an item hyperlink or an auction ID.
local function unpackRow(row)
    local k=row.itemKey
    if not k or not valid(k.itemID) or k.itemID==0 or not nonnegative(k.itemLevel)
        or not valid(math.abs(k.itemSuffix or 0)) or not nonnegative(k.battlePetSpeciesID)
        or not nonnegative(k.craftedSecondaryStat1) or not nonnegative(k.craftedSecondaryStat2)
        or not valid(row.totalQuantity) or not valid(row.minPrice) then return end
    local key=string.format("b:%.0f:%.0f:%.0f:%.0f:%.0f:%.0f",k.itemID,k.itemLevel or 0,
        k.itemSuffix or 0,k.battlePetSpeciesID or 0,k.craftedSecondaryStat1 or 0,k.craftedSecondaryStat2 or 0)
    return key,row.minPrice,row.totalQuantity,row.containsOwnerItem==false
end

-- Summary price and total supply are independent. Never multiply them.
function S.quote(s,i)
    local key=s.keys[i]
    local v=s.items[key]
    if type(key)~="string" or #key>120 or type(v)~="table" or not valid(v[1])
        or not valid(v[2]) or type(v[3])~="boolean" then return end
    local id,level,suffix,pet,a,b=key:match("^b:(%d+):(%d+):(%-?%d+):(%d+):(%d+):(%d+)$")
    if not id then return end
    return {revision=s.at,itemID=tonumber(id),link=key,unit=v[1],supply=v[2],level=tonumber(level),
        unresolved=not v[3] or v[1]==0 or v[2]==0 or suffix~="0" or pet~="0" or a~="0" or b~="0"}
end
function S.vendor(api,q)
    if q.unresolved then return end
    local item=api.C_Item
    if item.IsItemDataCachedByID(q.itemID)~=true then return end
    local name,link,_,level,_,_,_,stack,_,_,price,class=item.GetItemInfo(q.itemID)
    if type(name)~="string" or name=="" or type(link)~="string" or item.GetItemInfoInstant(link)~=q.itemID
        or (q.level~=0 and q.level~=level) or stack~=1 or (class~=2 and class~=4)
        or not valid(price) or price==0 then return end
    return {name=name,price=price,link=q.link,itemID=q.itemID,sellable=true,verified=true,fresh=true,complete=true}
end

function S.bind(api,app,update)
    local f=api.CreateFrame("Frame")
    local clock=api.GetTimePreciseSec or api.GetTime
    local review=app.review
    local throttle=api.GoldFinderThrottle
    local s={frame=f}
    local job
    local function detach()
        job,s.active=nil,false
        f:SetScript("OnUpdate",nil)
        f:SetScript("OnEvent",nil)
        for _,name in ipairs(events) do pcall(f.UnregisterEvent,f,name) end
    end
    function s:cancel(reason)
        if not job then return end
        detach()
        self.message=reason or "Summary cancelled. Previous scan retained."
    end
    local function check(j)
        return j==job and api.GoldFinderThrottle==throttle and app.auction.shown and app.session.generation==j.generation
            and not j.view.closed and j.view.tab=="Opportunities" and api.AuctionHouseFrame:IsVisible()==true
            and clock()<j.deadline and clock()>=j.start
    end
    local function abort(msg)
        s:cancel(msg or "Shared AH traffic or changed results. Scan discarded.")
        update()
    end
    local function dispatch(j,initial)
        local h=j.h
        assert(check(j) and h.IsThrottledMessageSystemReady()==true)
        j.expected=initial and first or more
        j.dispatched,j.sent,j.waitReady=clock(),false,false
        if initial then
            local now=api.GetServerTime()
            assert(valid(now) and now>0 and valid(now+901) and review.scan:remaining()==0)
            throttle.untilTime=now+901
            h.SendBrowseQuery({searchString="",sorts={},filters={},itemClassFilters={}})
        else
            assert(h.HasFullBrowseResults()==false)
            h.RequestMoreBrowseResults()
        end
    end
    local function onSignal(j,name,rows)
        if not check(j) then return abort() end
        if (j.expected or j.waitReady) and clock()-j.dispatched>=20 then
            return abort("Late browse signal. No retry.")
        end
        if name==ready then
            if j.h.IsThrottledMessageSystemReady()==true then j.waitReady=false end
            return
        end
        if name==sent and j.expected and not j.sent then j.sent=true return end
        if name~=j.expected then return abort() end
        -- Accept only the expected transition. Events do not attest a sender.
        j.expected=nil
        local page=name==first and j.h.GetBrowseResults() or rows
        if type(page)~="table" or #page<1 then return abort("Empty or invalid browse page. No snapshot saved.") end
        if #page+j.n>S.limit then return abort("Over 50000 browse keys. No partial scan saved.") end
        j.page,j.index,j.pages=page,1,j.pages+1
        local available=j.h.IsThrottledMessageSystemReady()
        if type(available)~="boolean" then return abort("Readiness unavailable. Scan stopped.") end
        j.waitReady=not available
    end
    local function consume(j)
        local untilTime=clock()+0.002
        local page=j.page
        for i=j.index,math.min(j.index+95,#page) do
            local key,price,quantity,eligible=unpackRow(page[i])
            if not key then return abort("Unreadable browse data. Previous scan retained.") end
            local v=j.items[key]
            if j.verify then
                if not v or v[1]~=price or v[2]~=quantity or v[3]~=eligible or not v[4] then return abort() end
                v[4]=nil
            else
                if v then return abort("Repeated browse key. Previous scan retained.") end
                j.n=j.n+1
                j.items[key]={price,quantity,eligible,true}
                j.keys[j.n]=key
            end
            j.index=i+1
            if clock()>=untilTime then break end
        end
        if j.index>#page then j.page=nil end
    end
    local function advance(j)
        if not check(j) then return abort("Summary expired or AH unavailable. Previous scan retained.") end
        local now=clock()
        if now>=j.nextDraw then
            j.nextDraw=now+0.5
            s.message=(j.verify and "Checking" or "Scanning").." shared browse / "..j.pages.." pages / "..j.n.." keys"
            update()
        end
        if j.expected or j.waitReady then
            if now-j.dispatched>=20 then abort("Browse response or readiness timeout. No retry.") end
            return
        end
        if j.page then
            if j.h.IsThrottledMessageSystemReady()~=true then return abort("Readiness changed. Scan stopped.") end
            consume(j)
            return
        end
        if j.h.IsThrottledMessageSystemReady()~=true then return abort("AH busy. Scan stopped.") end
        if j.continueAt and now<j.continueAt then return end
        local full=j.h.HasFullBrowseResults()
        if full==false and not j.verify then
            if j.n>=S.limit then return abort("Browse capacity reached. No partial scan saved.") end
            if j.pages>=160 then return abort("Page limit reached. No partial scan saved.") end
            if now-j.dispatched>=1 then
                j.continueAt=nil
                dispatch(j,false)
            else j.continueAt=j.dispatched+1 end
            return
        end
        if full~=true or j.continueAt then return abort() end
        if not j.verify then
            -- One final cumulative read. Reconcile by key, allowing the client to reorder.
            local all=j.h.GetBrowseResults()
            if #all~=j.n then return abort("Final browse count changed. Previous scan retained.") end
            j.page,j.index,j.verify=all,1,true
            return
        end
        if not check(j) or not review.db:publishSummary(j.at,j.keys,j.items) then return abort() end
        detach()
        s.message=nil
        review:start(j.view)
        update()
    end
    local function begin(view)
        if api.GoldFinderThrottle~=throttle or not app.auction.shown or app.auction.phase or app.passive.active or not app.budget
            or not review.db or not clock or not api.AuctionHouseFrame:IsVisible() then return false end
        local h=api.C_AuctionHouse
        for _,name in ipairs({"SendBrowseQuery","GetBrowseResults","RequestMoreBrowseResults",
            "HasFullBrowseResults","IsThrottledMessageSystemReady"}) do
            if type(h[name])~="function" then return false end
        end
        if h.IsThrottledMessageSystemReady()~=true then return false end
        local left=review.scan:remaining()
        if not left or left>0 then return false,review:status() end
        local start=clock()
        local j={h=h,view=view,generation=app.session.generation,start=start,deadline=start+180,
            nextDraw=start+0.5,at=api.GetServerTime(),n=0,pages=0,keys={},items={}}
        job,s.active=j,true
        f:SetScript("OnEvent",function(_,name,rows)
            if job==j and not pcall(onSignal,j,name,rows) then abort("Browse event unavailable. No retry.") end
        end)
        for _,name in ipairs(events) do
            assert(api.C_EventUtils.IsEventValid(name)==true and f:RegisterEvent(name)~=false
                and f:IsEventRegistered(name)==true)
        end
        review:clear()
        app.auction.message=nil
        view:select(nil)
        s.message="Waiting for shared browse results..."
        f:SetScript("OnUpdate",function()
            if job==j and not pcall(advance,j) then abort("Browse interrupted. No retry.") end
        end)
        dispatch(j,true)
        return job==j
    end
    function s:start(view,manual)
        if job or manual~=true or not view or view.closed or view.tab~="Opportunities" then return false end
        local ok,began,why=pcall(begin,view)
        if not ok then
            self:cancel("Browse unavailable or dispatch interrupted. No retry.")
            return false,self.message
        end
        return began,why
    end
    return s
end
