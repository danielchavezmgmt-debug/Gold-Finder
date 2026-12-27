local _,G=...
local N,valid=G.foundation,G.money.valid
local function positive(n) return valid(n) and n>0 end
local function supported(k)
    return k and positive(k.itemID) and valid(k.itemLevel or 0) and
        valid(k.itemSuffix or 0) and (k.battlePetSpeciesID or 0)==0 and
        (k.craftedSecondaryStat1 or 0)==0 and (k.craftedSecondaryStat2 or 0)==0
end
local changed="ITEM_SEARCH_RESULTS_UPDATED"
local signals={changed,"ITEM_SEARCH_RESULTS_ADDED","COMMODITY_SEARCH_RESULTS_UPDATED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED","AUCTION_HOUSE_THROTTLED_MESSAGE_SENT",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED"}
local function register(api,f)
    for _,event in ipairs(signals) do
        assert(api.C_EventUtils.IsEventValid(event)==true and f:RegisterEvent(event)~=false)
    end
end

-- The player chooses a shared-cache snapshot. No request or traffic is attributed
-- to this addon. Only the second click can create a local processing token.
function N.auction(api,app,ports,update)
    local frame=api.CreateFrame("Frame")
    local clock=api.GetTimePreciseSec or api.GetTime
    local gate=G.providers.snapshot(ports)
    local session,s=app.session,app.scan
    local a={frame=frame}
    local job
    function a:stop(message)
        if job then
            job=nil
            frame:SetScript("OnUpdate",nil)
            gate(nil)
            session:change(self.shown and "UNAVAILABLE" or "CLOSED")
        end
        self.summary=nil
        self.phase,self.message,self.label,self.tiers=nil,message,nil,nil
    end
    function a:boundary(shown)
        self.shown=shown
        self:stop()
    end
    function a:enable()
        if not clock or not api.C_Timer or not api.C_Timer.After then return end
        self.enabled=pcall(register,api,frame)
    end
    local function visible()
        return a.shown and api.AuctionHouseFrame:IsVisible()==true
    end
    local function ready()
        return visible() and api.C_AuctionHouse.IsThrottledMessageSystemReady()==true
    end
    local function expire(seconds)
        local stamp={}
        job.stamp,job.untilTime=stamp,clock()+seconds
        api.C_Timer.After(seconds,function()
            if job and job.stamp==stamp then a:stop("Expired. Arm again for fresh results.") update() end
        end)
    end
    local function current()
        return job and job.generation==session.generation and clock()<job.untilTime and ready()
    end
    local function signal(event,k,auction)
        if event=="AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then return false end
        if a.phase=="armed" and event:find("THROTTLED") then return true end
        if a.phase~="armed" or event~=changed or auction~=nil or not supported(k)
            or not visible() or job.generation~=session.generation or clock()>=job.untilTime then return false end
        if job.target and (job.target~=k.itemID or (k.itemSuffix or 0)~=job.suffix or (job.level and job.level>0 and job.level~=(k.itemLevel or 0))) then return false end
        job.key={itemID=k.itemID,itemLevel=k.itemLevel or 0,itemSuffix=k.itemSuffix or 0,battlePetSpeciesID=0}
        local name
        if api.C_Item.IsItemDataCachedByID(k.itemID)==true then
            name=api.C_Item.GetItemInfo(k.itemID)
        end
        if type(name)~="string" or name=="" then return false end
        a.phase,a.label="confirm", "Confirm ID "..k.itemID
        a.message="Confirm your search only: "..name.." (ID "..k.itemID..", level "..job.key.itemLevel.."). Wait for WoW to finish."
        expire(15)
        return true
    end
    frame:SetScript("OnEvent",function(_,event,...)
        if not job then return end
        local ok,keep=pcall(signal,event,...)
        if not ok or not keep then a:stop("Auction results changed or unsupported. Arm again.") end
        if a.phase~="armed" then update() end
    end)

    function a:usable()
        local ok,result=pcall(current)
        return ok and result==true
    end
    local function complete(h,k)
        return h.HasSearchResults(k)==true and h.HasFullItemSearchResults(k)==true and
            h.GetNumItemSearchResults(k)==job.count and h.GetItemSearchResultsQuantity(k)==job.quantity
    end
    local function capture(h,k,i)
        local r=h.GetItemSearchResultInfo(k,i)
        if not r or not supported(r.itemKey) or r.itemKey.itemID~=k.itemID or
            (r.itemKey.itemSuffix or 0)~=k.itemSuffix or (r.itemKey.itemLevel or 0)~=k.itemLevel or not positive(r.auctionID)
            or job.ids[r.auctionID] or not positive(r.quantity) then return false end
        job.ids[r.auctionID]=true
        job.sum=job.sum+r.quantity
        if r.quantity~=1 or r.containsOwnerItem~=false or r.containsAccountItem~=false
            or not positive(r.buyoutAmount) then return true end
        local item,link=api.C_Item,r.itemLink
        if not G.summary.matches(link,k.itemID,k.itemSuffix) or #link>1024 or item.IsItemDataCachedByID(link)~=true
            or item.GetItemInfoInstant(link)~=k.itemID then return true end
        local row={source=ports.context.ticket,ruleset=ports.context.ruleset,observed=job.time,
            itemID=k.itemID,level=k.itemLevel,suffix=k.itemSuffix,species=0,id=r.auctionID,link=link,
            quantity=1,total=r.buyoutAmount,kind="item",complete=true,fresh=true,verified=true,confirmed=true}
        local key=G.itemKey({key={itemID=k.itemID,level=k.itemLevel,suffix=k.itemSuffix,species=0},link=link})
        if not ports.facts[key] then
            local name,exact,_,level,_,_,_,stack,_,_,price,class=item.GetItemInfo(link)
            if exact~=link or (k.itemLevel~=0 and level~=k.itemLevel) or type(name)~="string" or #name==0 or not G.summary.supported(stack,class,true) or not positive(price) then return true end
            ports.facts[key]={identity=key,name=name,price=price,sellable=true,verified=true,
                fresh=true,complete=true,valueVerified=true}
        end
        local tier=job.tiers[link] or {}
        tier[row.total]=(tier[row.total] or 0)+1
        job.tiers[link]=tier
        if not job.floor or row.total<job.floor.cost then
            job.floor={link=link,cost=row.total,npc=ports.facts[key].price}
        end
        job.rows[#job.rows+1]=row
        return true
    end
    local function step()
        if not current() then return false end
        local h,k=api.C_AuctionHouse,job.key
        if job.rows then
            if not complete(h,k) then return false end
            local deadline=clock()+0.002
            for i=job.index,math.min(job.count,job.index+7) do
                if not capture(h,k,i) then return false end
                job.index=i+1
                if clock()>=deadline then break end
            end
            if job.index<=job.count then return true end
            if job.sum~=job.quantity or not complete(h,k) or not current() then return false end
            job.accepted=#job.rows
            if job.accepted==0 then return false,"No verified single item buyouts. Check cached items and NPC values." end
            if not s:process(job.token,{owner=ports.listings,count=job.accepted,rows=job.rows,complete=true},
                {clock=clock,seconds=0.002,units=64}) then return false end
            job.rows,job.ids=nil,nil
            return true
        end
        job.view:step()
        if s.state=="FAILED" or s.state=="CANCELLED" then return false end
        if not (s.localToken or job.view.token or job.view.thread) then
            if not s.model or not current() or not complete(h,k) then return false end
            frame:SetScript("OnUpdate",nil)
            a.phase,a.tiers,a.summary="done",job.tiers,job.floor
            a.summary.depth=a.tiers[a.summary.link][a.summary.cost]
            a.message=job.accepted.."/"..job.count.." verified single buyouts, "..#s.model.all..
                " qualifying. One item snapshot only. Recheck price and NPC sale."
            update()
        end
        return true
    end
    local function pump()
        local ok,keep,why=pcall(step)
        if not ok or not keep then
            a:stop(ok and why or "Incomplete, changed or unavailable results. No partial results shown.")
            update()
        end
    end
    function a:sync(view)
        if job and (view.thread or s.localToken) then
            self.phase,self.message="working","Updating vendor results..."
            frame:SetScript("OnUpdate",pump)
        end
    end
    local function begin(view,lead)
        if not a.enabled or not app.budget or not ready() then return false end
        if a.phase~="confirm" then
            a:stop()
            job={view=view,generation=session.generation,target=lead and lead.itemID,suffix=lead and lead.suffix or 0,level=lead and lead.level}
            a.phase,a.message="armed","Select one item search in WoW now. No addon requests."
            expire(30)
            return true
        end
        if not current() then return false end
        local h,k=api.C_AuctionHouse,job.key
        local info=h.GetItemKeyInfo(k)
        if not info or info.isCommodity~=false then return false end
        job.count,job.quantity=h.GetNumItemSearchResults(k),h.GetItemSearchResultsQuantity(k)
        if not positive(job.count) or not positive(job.quantity) or not complete(h,k) then return false end
        if job.count>128 then return false,"Over 128 auctions. No partial results shown." end
        job.time=api.GetServerTime()
        if not positive(job.time) then return false end
        session:change("OPEN")
        job.generation=session.generation
        gate({ticket={},ruleset="Forever",now=job.time})
        job.token=s:start(true)
        if not job.token then return false end
        view.token=job.token
        job.rows,job.ids,job.sum,job.index,job.tiers={},{},0,1,{}
        a.phase,a.message="working","Checking "..job.count.." auctions for vendor spreads..."
        frame:SetScript("OnUpdate",pump)
        return true
    end
    function a:click(view,lead)
        local ok,started,why=pcall(begin,view,lead)
        if not ok or not started then
            self:stop(ok and why or "Check native AH visibility, readiness and complete item results. Arm again.")
        end
    end
    return a
end
