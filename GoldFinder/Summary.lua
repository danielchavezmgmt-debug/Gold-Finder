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
local classes={[0]=true,[1]=true,[2]=true,[3]=true,[4]=true,[5]=true,[6]=true,
    [7]=true,[8]=true,[9]=true,[11]=true,[13]=true,[15]=true,[16]=true}
function S.supported(stack,class,singleBuyout)
    return (stack==1 or singleBuyout==true and valid(stack) and stack>1) and classes[class]==true
end
-- Identity comes from a native item link. Display text and color can change.
local function payload(link)
    if type(link)~="string" or #link>1024 then return end
    return link:match("|H(item:[^|]+)|h") or link:match("^(item:[^|]+)$")
end
function S.matches(link,id,suffix)
    local value=payload(link)
    if not value then return false end
    local key,property=value:match("^item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d*):")
    if not key then return suffix==0 and value=="item:"..id end
    if tonumber(key)~=id then return false end
    local field=property=="" and 0 or tonumber(property)
    if field==suffix then return true end
    if field~=0 or suffix<=0 then return false end
    -- Only the declared bonus list on the native key-specific link counts.
    -- Never search unrelated fields or synthesize a suffix-to-bonus mapping.
    local i,length,found=0,nil,false
    for token in (value:sub(6)..":"):gmatch("([^:]*):") do
        i=i+1
        if i==13 then
            length=tonumber(token)
            if not valid(length) or length<1 or length>64 then return false end
        elseif i>13 then
            if not token:match("^%d+$") then return false end
            if tonumber(token)==suffix then found=true end
            if i==13+length then return found,found end
        end
    end
    return false
end
function S.vendor(api,q,v,cache)
    if q.unresolved then return nil,"auction" end
    if q.variant then return nil,"identity" end
    local item=api.C_Item
    if cache and cache[q.itemID] then
        if cache[q.itemID]==1 then v.reuse=v.reuse+1 end
        cache[q.itemID]=1
    else
        local state=item.IsItemDataCachedByID(q.itemID)
        if state~=true then return nil,state==false and "uncached" or "missing" end
    end
    local target=q.itemID
    local bonus
    if q.suffix~=0 then
        if v then v.variants=v.variants+1 end
        local tooltip=api.C_TooltipInfo
        local info=tooltip and tooltip.GetItemKey and tooltip.GetItemKey(q.itemID,q.level,q.suffix)
        target=info and info.hyperlink
        if not target then
            if v then v.noLink=v.noLink+1 end
            return nil,"identity"
        end
        local match
        match,bonus=S.matches(target,q.itemID,q.suffix)
        if not match then
            if v then v.wrongLink=v.wrongLink+1 end
            return nil,"identity"
        end
    end
    local name,link,_,level,_,_,_,stack,_,_,price,class=item.GetItemInfo(target)
    if type(name)~="string" or name=="" or type(link)~="string" then return nil,"missing" end
    if item.GetItemInfoInstant(link)~=q.itemID or (q.level~=0 and q.level~=level)
        or not S.matches(link,q.itemID,q.suffix) or (q.suffix~=0 and payload(link)~=payload(target)) then
        if v and q.suffix~=0 then v.mismatch=v.mismatch+1 end
        return nil,"identity"
    end
    if v and q.suffix~=0 then
        v.matched=v.matched+1
        if bonus then v.bonus=v.bonus+1 end
    end
    -- With exactly one unit in the entire summary, the unit and whole
    -- listing bases coincide. No inference about larger stacks.
    if not valid(stack) or stack<1 or (stack>1 and q.supply~=1) then return nil,"stack" end
    if not S.supported(stack,class,q.supply==1) then return nil,"category" end
    if not valid(price) then return nil,"price" end
    if price==0 then return nil,"zero" end
    return {name=name,price=price,link=q.link,itemID=q.itemID,sellable=true,verified=true,fresh=true,complete=true}
end

-- One login, one foreground valuation at a time. No retry or independent pump.
local event="ITEM_DATA_LOAD_RESULT"
local capacity=8192
function S.loader(api)
    local asked,total,resolved,frame={},0,0
    return function(read,count,tick,v,job,clock)
        local item=api.C_Item or {}
        local cache=item.IsItemDataCachedByID
        local request=item.RequestLoadItemDataByID
        local known,frequency,ids={},{},{}
        v.loginStart=total
        v.provider=type(request)=="function" and "available" or "load API missing"
        if type(cache)~="function" then v.provider="cache API missing" end
        for i=1,count do
            tick()
            local q=read(i)
            if q and not q.variant and not q.unresolved then
                local id=q.itemID
                if not frequency[id] then ids[#ids+1]=id end
                frequency[id]=(frequency[id] or 0)+1
            end
            v.prepared=math.floor(i/3)
        end
        v.ids=#ids
        local function cached(id)
            local ok,hit=pcall(cache,id)
            if ok and hit==true then known[id]=true return true end
            if ok and hit==false then return false end
        end
        local groups={{},{},{}}
        for i,id in ipairs(ids) do
            tick()
            local state=cached(id)
            if state then v.hits=v.hits+1
            elseif state==nil then v.unknown=v.unknown+1
            else
                v.eligible=v.eligible+1
                if asked[id] then v.prior=v.prior+1
                elseif v.queued<capacity then
                    local queue=groups[frequency[id]>=10 and 1 or frequency[id]>1 and 2 or 3]
                    queue[#queue+1]=id
                    v.queued=v.queued+1
                end
            end
            v.prepared=math.floor(count*(1+i/#ids)/3)
        end
        job.cache=known
        local pending,n,live={},0,true
        local function stop()
            if not live then return end
            live=false
            if frame then
                frame:SetScript("OnEvent",nil)
                pcall(frame.UnregisterEvent,frame,event)
            end
            job.stopLoading=nil
        end
        local function register()
            if api.C_EventUtils and api.C_EventUtils.IsEventValid and api.C_EventUtils.IsEventValid(event)~=true then return false end
            frame=frame or api.CreateFrame("Frame")
            job.stopLoading=stop
            frame:SetScript("OnEvent",function(_,name,id,success)
                local entry=live and name==event and pending[id]
                if not entry or entry.signalled then return end
                entry.signalled,entry.ok=true,success==true
                v.events=v.events+1
            end)
            return frame:RegisterEvent(event)~=false and frame:IsEventRegistered(event)==true
        end
        if v.queued>0 and v.provider=="available" then
            local ok,registered=pcall(register)
            v.provider=ok and registered and "listening" or "event unavailable"
        end
        local start=clock()
        local nextBatch=start
        local group,index=1,1
        while v.provider=="listening" do
            local now=clock()
            for id,entry in pairs(pending) do
                local done=false
                if entry.signalled and not entry.ok then
                    v.failed=v.failed+1 done=true
                elseif (entry.signalled or not entry.checked or now>=entry.untilTime) and cached(id) then
                    v.resolved=v.resolved+1 resolved=resolved+1 done=true
                elseif now>=entry.untilTime then
                    v.timedOut=v.timedOut+1 done=true
                end
                entry.checked=true
                if done then pending[id]=nil n=n-1 end
            end
            local limited=total>=capacity or total-resolved>=512 or now-start>=75 or now<start
                or v.failed+v.timedOut>=16
            if not limited and now>=nextBatch then
                local sent=0
                while n<16 and sent<4 and group<=3 and total<capacity and total-resolved<512 and v.failed+v.timedOut<16 do
                    local id=groups[group][index]
                    if not id then group,index=group+1,1
                    else
                        index=index+1
                        local state=cached(id)
                        if state then v.lateHits=v.lateHits+1
                        elseif state==false then
                            asked[id]=true
                            total,sent,v.requested=total+1,sent+1,v.requested+1
                            pending[id]={untilTime=now+3}
                            n=n+1
                            local ok,result=pcall(request,id)
                            if not ok or result==false then
                                pending[id]=nil n=n-1 v.failed=v.failed+1
                            else v.dispatched=v.dispatched+1 end
                        end
                        if clock()-now>=0.002 then break end
                    end
                end
                if sent>0 then nextBatch=now+1/30 end
            end
            if n==0 and (limited or group>3) then break end
            v.prepared=math.floor(count*(2+(v.requested+v.lateHits-n)/v.queued)/3)
            tick(true)
        end
        if v.provider=="listening" then
            v.provider=total>=capacity and "login limit" or total-resolved>=512 and "unresolved limit"
                or v.failed+v.timedOut>=16 and "failure limit" or clock()-start>=75 and "time limit" or "event registered"
        end
        stop()
        v.deferred=v.eligible-v.requested-v.lateHits
        v.loginEnd=total
        v.prepared=count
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
        review.stats,review.fresh,j.trace.stats=j.finder.stats,j.finder.stats,j.finder.stats
        review.stats.origin="Fresh scan"
        j.view.statsOrigin=nil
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
