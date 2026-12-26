local _,G=...
local valid=G.money.valid
local S={limit=50000}
G.summary=S
local first="AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"
local more="AUCTION_HOUSE_BROWSE_RESULTS_ADDED"
local sent="AUCTION_HOUSE_THROTTLED_MESSAGE_SENT"
local ready="AUCTION_HOUSE_THROTTLED_SYSTEM_READY"
local response="AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED"
local events={first,more,sent,ready,response,"AUCTION_HOUSE_BROWSE_FAILURE",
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
        suffix=tonumber(suffix),unresolved=not v[3] or v[1]==0 or v[2]==0,
        variant=pet~="0" or a~="0" or b~="0"}
end

-- Only single-unit item classes with positive, directly reported NPC proceeds.
-- Never infer a commodity price or turn a browse floor into executable depth.
local classes={[0]=true,[1]=true,[2]=true,[4]=true,[7]=true,[9]=true,[11]=true,[15]=true}
function S.supported(stack,class)
    return stack==1 and classes[class]==true
end
function S.matches(link,id,suffix)
    if type(link)~="string" then return false end
    local key,property=link:match("item:(%d+):[^:|]*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:(%-?%d*):")
    if not key then return suffix==0 and link=="item:"..id end
    return tonumber(key)==id and (property=="" and 0 or tonumber(property))==suffix
end
function S.vendor(api,q)
    if q.unresolved then return nil,"auction" end
    if q.variant then return nil,"identity" end
    local item=api.C_Item
    if item.IsItemDataCachedByID(q.itemID)~=true then return nil,"uncached" end
    local target=q.itemID
    if q.suffix~=0 then
        local tooltip=api.C_TooltipInfo
        if not tooltip or not tooltip.GetItemKey then return nil,"identity" end
        local info=tooltip.GetItemKey(q.itemID,q.level,q.suffix)
        target=info and info.hyperlink
        if not S.matches(target,q.itemID,q.suffix) then return nil,"identity" end
    end
    local name,link,_,level,_,_,_,stack,_,_,price,class=item.GetItemInfo(target)
    if type(name)~="string" or name=="" or type(link)~="string" then return nil,"missing" end
    if item.GetItemInfoInstant(link)~=q.itemID or (q.level~=0 and q.level~=level)
        or not S.matches(link,q.itemID,q.suffix) or (q.suffix~=0 and link~=target) then return nil,"identity" end
    if stack~=1 then return nil,"stack" end
    if not S.supported(stack,class) then return nil,"category" end
    if not valid(price) then return nil,"price" end
    if price==0 then return nil,"zero" end
    return {name=name,price=price,link=q.link,itemID=q.itemID,sellable=true,verified=true,fresh=true,complete=true}
end

-- One metadata request per distinct uncached ID, shared across the login.
-- Only driven by an active foreground worker. No callbacks or retry timers.
function S.loader(api)
    local item=api.C_Item
    if not item or type(item.RequestLoadItemDataByID)~="function" then return end
    local asked,total={},0
    return function(read,count,tick,stats)
        local batch=0
        for i=1,count do
            if total>=512 then break end
            tick()
            local q=read(i)
            stats.prepared=i
            if q and not q.variant and not q.unresolved and not asked[q.itemID] then
                local ok,cached=pcall(item.IsItemDataCachedByID,q.itemID)
                if ok and cached==false then
                    asked[q.itemID]=true
                    total,batch=total+1,batch+1
                    stats.requested=stats.requested+1
                    pcall(item.RequestLoadItemDataByID,q.itemID)
                    if batch==4 then batch=0 tick(true) end
                end
            end
        end
        stats.prepared=count
        if stats.requested>0 then tick(true) end
    end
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
    -- The trace retains only counters and fixed labels, never rows or native errors.
    local function finish(j,outcome)
        local d=j.trace
        d.outcome=outcome
        d.elapsed=math.floor(j.now-j.start)
        d.keys,d.pages=j.n,j.pages
        if j.finder then j.finder:cancel() end
        detach()
        s.message=outcome
    end
    function s:cancel(reason)
        if job then finish(job,"Cancelled / "..(reason or "player stopped scan")) end
    end
    function s:progress()
        local j=job
        local left=review.scan:remaining()
        local suffix=not left and " / cooldown unknown" or left>0 and " / "..left.."s cooldown" or ""
        if j then
            if j.verify then
                local done=j.finder and (j.n+j.finder.processed) or j.checked
                if j.finder then done=done+j.finder.stats.prepared end
                local pct=math.min(99,math.floor(100*done/((review.prepare and 3 or 2)*j.n)))
                return "Finding opportunities... "..pct.."%",pct
            end
            return "Scanning market... "..j.n.." keys",nil,true
        end
        if review.job then
            local v=review.job.stats
            local passes=review.prepare and review.db:latest().kind=="summary" and 2 or 1
            local pct=math.min(99,math.floor((v.prepared+review.job.processed)*100/(v.total*passes)))
            return "Finding opportunities... "..pct.."%",pct
        end
        if not app.auction.shown then suffix="" end
        if self.last and self.message==self.last.outcome and self.last.outcome then
            if self.last.complete then return "Scan complete - 100%"..suffix,100 end
            return self.last.outcome..suffix
        end
        if suffix~="" then return "Scan Market"..suffix end
        if not app.auction.shown then return "Open the Auction House to scan." end
        if app.auction.shown and not app.auction.phase and not app.passive.active and app.budget and review.db
            and api.C_AuctionHouse and type(api.C_AuctionHouse.IsThrottledMessageSystemReady)=="function" then
            local ok,r=pcall(api.C_AuctionHouse.IsThrottledMessageSystemReady)
            if ok and r==true then return "Ready" end
        end
        return "Market / AH unavailable or busy"
    end
    local function check(j)
        return j==job and api.GoldFinderThrottle==throttle and app.auction.shown and app.session.generation==j.generation
            and not j.view.closed and j.view.tab=="Opportunities" and api.AuctionHouseFrame:IsVisible()==true
            and clock()<j.deadline and clock()>=j.start
    end
    local function abort(msg)
        if not job then return end
        finish(job,"Failed / "..(msg or "Shared browse results changed."))
        update(true)
    end
    local function dispatch(j,initial)
        local h=j.h
        assert(check(j) and h.IsThrottledMessageSystemReady()==true)
        j.signalled=nil
        j.expected=initial and first or more
        j.dispatched,j.sent,j.waitReady=clock(),false,false
        if initial then
            local now=api.GetServerTime()
            assert(valid(now) and now>0 and valid(now+901) and review.scan:remaining()==0)
            throttle.untilTime=now+901
            j.trace.call="reserved, calling"
            local accepted=h.SendBrowseQuery({searchString="",sorts={},filters={},itemClassFilters={}})
            j.trace.call=accepted==false and "rejected" or "returned"
            if accepted==false and job==j then abort("Initial query rejected.") end
        else
            assert(h.HasFullBrowseResults()==false)
            j.trace.stage="continuation"
            j.trace.more=j.trace.more+1
            if h.RequestMoreBrowseResults()==false and job==j then abort("Continuation rejected.") end
        end
    end
    local function onSignal(j,name,rows)
        local d=j.trace
        j.now=clock()
        if name==first then d.updated=d.updated+1 elseif name==more then d.added=d.added+1 end
        if not check(j) then return abort("Session ended or expired.") end
        if (j.expected or j.waitReady) and clock()-j.dispatched>=20 then
            return abort("Late browse signal. No retry.")
        end
        if name==ready or name==response then
            local available=j.h.IsThrottledMessageSystemReady()
            if type(available)~="boolean" then return abort("Readiness unavailable.") end
            -- Native state can settle after the event handler returns.
            j.signalled=true
            if available then j.waitReady=false end
            d.ready=d.ready+1
            return
        end
        if name==sent then
            d.sent=d.sent+1
            if j.expected and not j.sent then j.sent=true return end
        end
        if name~=j.expected then
            d.interrupt=name
            return abort(({
                AUCTION_HOUSE_BROWSE_FAILURE="Native browse failure.",
                AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED="Native request dropped.",
                AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED="Native queue busy."
            })[name] or "Unexpected AH traffic. See Options.")
        end
        d.stage="collection"
        s.message="Receiving shared results. Keep AH open."
        -- Accept only the expected transition. Events do not attest a sender.
        j.expected=nil
        local page=name==first and j.h.GetBrowseResults() or rows
        if type(page)~="table" or #page<1 then return abort("Empty or invalid browse page. No snapshot saved.") end
        if #page>S.limit then return abort("Over 50000 browse keys. No partial scan saved.") end
        j.page,j.index,j.pages,j.before=page,1,j.pages+1,j.n
        j.beforeChanges=j.trace.revisions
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
            local same=v and v[1]==price and v[2]==quantity and v[3]==eligible
            if j.verify then
                -- Final cache may itself contain overlap. Require one coherent
                -- value per key and exact set equality, independent of ordering.
                if not same then return abort("Conflicting final browse cache.") end
                if v[4] then
                    v[4]=nil
                    j.checked=j.checked+1
                end
            elseif not v then
                if j.n>=S.limit then return abort("Over 50000 distinct keys.") end
                j.n=j.n+1
                j.items[key]={price,quantity,eligible,j.pages}
                j.keys[j.n]=key
            else
                j.trace.repeats=j.trace.repeats+1
                if not same then
                    if v[4]==j.pages then return abort("Conflicting summaries within page.") end
                    -- A later page is provisional until confirmed by the full cache.
                    v[1],v[2],v[3]=price,quantity,eligible
                    j.trace.revisions=j.trace.revisions+1
                end
                v[4]=j.pages
            end
            j.index=i+1
            if clock()>=untilTime then break end
        end
        if j.index>#page then
            j.page=nil
            if j.verify then
                if j.checked~=j.n then return abort("Incomplete final browse cache.") end
            elseif j.before==j.n and j.h.HasFullBrowseResults()~=true then
                -- A genuine revision can fill one page without growing the set.
                -- No change or consecutive non-growing pages stop pagination.
                if j.noGrowth or j.trace.revisions==j.beforeChanges then
                    return abort("Stalled page. No new browse keys.")
                end
                j.noGrowth=true
            elseif j.pages==1 and j.n==1 and #page>1 then
                return abort("Initial page contains only copies of one key.")
            else j.noGrowth=false end
        end
    end
    local function advance(j)
        local now=clock()
        j.now=now
        if now>=j.deadline then return abort("Scan timed out during "..j.trace.stage..".") end
        if not check(j) then return abort("AH session unavailable.") end
        if j.waitReady and j.signalled then
            local available=j.h.IsThrottledMessageSystemReady()
            if type(available)~="boolean" then return abort("Readiness unavailable.") end
            j.waitReady=not available
        end
        if j.expected or j.waitReady then
            if now-j.dispatched>=20 then
                abort(j.expected and "Browse response timeout." or "Readiness timeout.")
            end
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
            if #all<j.n or #all>S.limit then return abort("Final browse count changed. Previous scan retained.") end
            j.trace.stage="validation"
            j.page,j.index,j.verify,j.checked=all,1,true,0
            return
        end
        if not j.finder then
            -- Reuse the same key and price tables. The candidate stays private
            -- through the final incremental valuation and sort.
            j.trace.stage="processing"
            local candidate=G.marketStore.open({schema=1,scans={}})
            if not candidate:publishSummary(j.at,j.keys,j.items) then return abort("Invalid candidate.") end
            local source=G.marketStore.source(candidate,app.vendorLookup,api)
            source.prepare=review.prepare
            j.finder=G.finder.begin(source,app.budget,app.prefs,clock,true)
            if not j.finder then return abort("Cannot validate opportunity input.") end
            return
        end
        local rows=j.finder:step()
        j.trace.processed=j.finder.processed
        if rows==false then return end
        if not rows then return abort("Opportunity processing failed.") end
        j.trace.stage="commit"
        local result=j.n.." shared keys / "..j.finder.unresolved.." unvalued / "..#rows.." leads / verify in listing inspection"
        if not check(j) or api.GoldFinderMarket~=review.db.raw or not review.db:publishSummary(j.at,j.keys,j.items) then
            return abort("Snapshot commit rejected.")
        end
        review:clear()
        review.rows,review.message=rows,result
        review.stats,j.trace.stats=j.finder.stats,j.finder.stats
        j.trace.complete=true
        finish(j,"Complete / "..result)
        j.view:select(nil)
        j.view.first=1
        update(true)
    end
    local function begin(view)
        if api.GoldFinderThrottle~=throttle or not app.auction.shown or app.auction.phase or app.passive.active or not app.budget
            or review.job or not review.db or not clock or not api.AuctionHouseFrame:IsVisible() then return false end
        local h=api.C_AuctionHouse
        for _,name in ipairs({"SendBrowseQuery","GetBrowseResults","RequestMoreBrowseResults",
            "HasFullBrowseResults","IsThrottledMessageSystemReady"}) do
            if type(h[name])~="function" then return false end
        end
        if h.IsThrottledMessageSystemReady()~=true then return false,"Native AH busy." end
        local left=review.scan:remaining()
        if not left or left>0 then return false,left and ("Cooldown "..left.."s") or "Cooldown unavailable." end
        local start=clock()
        local j={h=h,view=view,generation=app.session.generation,start=start,deadline=start+180,
            trace=s.last,now=start,at=api.GetServerTime(),n=0,pages=0,keys={},items={}}
        job,s.active=j,true
        j.trace.stage="registration"
        f:SetScript("OnEvent",function(_,name,rows)
            if job==j and not pcall(onSignal,j,name,rows) then abort("Browse event unavailable. No retry.") end
        end)
        for _,name in ipairs(events) do
            assert(api.C_EventUtils.IsEventValid(name)==true and f:RegisterEvent(name)~=false
                and f:IsEventRegistered(name)==true)
        end
        app.auction.message=nil
        j.trace.stage="dispatch"
        s.message="Starting scan / keep AH open and avoid competing searches."
        f:SetScript("OnUpdate",function()
            if job==j and not pcall(advance,j) then abort("Interrupted during "..j.trace.stage..". No retry.") end
        end)
        dispatch(j,true)
        if job~=j then return false,s.message end
        j.trace.stage="collection"
        s.message="Query returned / waiting for shared results. Keep AH open."
        return true
    end
    function s:start(view,manual)
        if job or manual~=true or not view or view.closed or view.tab~="Opportunities" then return false end
        -- A blocked click must not destroy the previous request trace.
        local left=review.scan:remaining()
        if left and left>0 then return false,"Cooldown "..left.."s. Last attempt in Options." end
        local d={repeats=0,revisions=0,stage="preflight",call="not called",sent=0,updated=0,added=0,more=0,ready=0,processed=0,keys=0,pages=0,elapsed=0}
        self.last=d
        local ok,began,why=pcall(begin,view)
        if not ok and job then
            if d.call=="reserved, calling" then d.call="error after reservation" end
            finish(job,"Failed / "..d.stage.." error. No retry.")
            return false,self.message
        end
        if not ok or not began then
            if not d.outcome then
                d.outcome="Rejected / "..(why or G.finder.blocked)
                self.message=d.outcome
            end
            return false,why
        end
        return true
    end
    return s
end
