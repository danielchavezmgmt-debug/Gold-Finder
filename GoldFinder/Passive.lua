local _,G=...
local event="REPLICATE_ITEM_LIST_UPDATE"
local updated="AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"
local added="AUCTION_HOUSE_BROWSE_RESULTS_ADDED"
local signals={event,updated,added}
local duration,limit=180,65536

-- Record each notification, including duplicates. No event arguments, row
-- getters, request tokens or financial objects enter this temporary log.
function G.foundation.passive(api)
    local d={shown=false}
    local clock=api.GetTimePreciseSec or api.GetTime
    local frame=api.CreateFrame("Frame")
    d.frame=frame
    local function unregister()
        for _,signal in ipairs(signals) do pcall(frame.UnregisterEvent,frame,signal) end
        frame:SetScript("OnEvent",nil)
    end
    local function registered()
        for _,signal in ipairs(signals) do
            local ok,yes=pcall(frame.IsEventRegistered,frame,signal)
            if not ok or yes~=true then return false end
        end
        return true
    end
    local function supported()
        for _,signal in ipairs(signals) do
            if api.C_EventUtils.IsEventValid(signal)~=true then return false end
        end
        return true
    end
    local function subscribe()
        for _,signal in ipairs(signals) do
            if frame:RegisterEvent(signal)==false then
                return false
            end
        end
        return registered()
    end
    local function visible()
        local ok,v=pcall(function() return api.AuctionHouseFrame:IsVisible() end)
        return d.shown and ok and v==true
    end
    local function sample()
        local h=api.C_AuctionHouse
        local n=h.GetNumReplicateItems()
        local ready=h.IsThrottledMessageSystemReady()
        if api.issecretvalue and (api.issecretvalue(n) or api.issecretvalue(ready)) then return end
        if G.money.valid(n) and type(ready)=="boolean" then return n,ready end
    end
    local function stop(r,why)
        if d.active~=r then return end
        d.active=nil
        frame:SetScript("OnUpdate",nil)
        unregister()
        r.elapsed=math.min(duration,math.max(0,clock()-r.start))
        r.reason=why
        if d.redraw then d.redraw() end
    end
    function d:boundary(shown)
        self.shown=shown==true
        if self.active then stop(self.active,shown and "Session changed" or "AH ended") end
    end
    local function current(r)
        if d.active~=r then return false end
        r.elapsed=clock()-r.start
        if r.elapsed>=duration or r.elapsed<0 then stop(r,"Time limit") return false end
        if not visible() then stop(r,"AH hidden") return false end
        return true
    end
    local function read(r,isEvent)
        if not current(r) then return end
        local ok,n,ready=pcall(sample)
        if not ok or not n then stop(r,"Read unavailable") return end
        if isEvent then
            r.total=r.total+1
            r.times[r.total],r.counts[r.total],r.states[r.total]=r.elapsed,n,ready
            if not ready then r.busy=r.busy+1 end
        end
        if n~=r.last then
            r.changes=r.changes+1
            r.changedAt=r.elapsed
        end
        r.last,r.ready,r.lastAt=n,ready,r.elapsed
        return true
    end
    function d:finish()
        local r=self.active
        if r and not registered() then stop(r,"Registration lost") return false end
        if r and read(r,false) then
            r.final=true
            stop(r,"Finished")
            return true
        end
        return false
    end
    function d:start(manual)
        if self.active or manual~=true or not clock or not visible() then return false end
        local valid,known=pcall(supported)
        if not valid or not known then return false,"REGISTRATION" end
        local ok,n,ready=pcall(sample)
        if not ok or not n then return false end
        local r={start=clock(),elapsed=0,base=n,baseReady=ready,last=n,ready=ready,
            changedAt=0,lastAt=0,changes=0,busy=0,total=0,times={},counts={},states={}}
        r.calls,r.replica,r.updates,r.additions=0,0,0,0
        -- No payload parameter. Shared browse traffic carries no proof of
        -- ownership and must never become a replication sample.
        frame:SetScript("OnEvent",function(_,name)
            if self.active~=r or (name~=event and name~=updated and name~=added) then return end
            r.calls=r.calls+1
            if name==event then
                r.replica=r.replica+1
                read(r,true)
            elseif current(r) then
                if name==updated then r.updates=r.updates+1 else r.additions=r.additions+1 end
            end
            if r.calls>=limit then stop(r,"Event limit") end
        end)
        local success,verified=pcall(subscribe)
        if not success or not verified then
            unregister()
            return false,"REGISTRATION"
        end
        self.active,self.log,self.page=r,r,nil
        local nextDraw=1
        frame:SetScript("OnUpdate",function()
            if self.active~=r then return end
            local elapsed=clock()-r.start
            if elapsed>=nextDraw or elapsed<0 then
                if not current(r) then return end
                if not registered() then stop(r,"Registration lost") return end
                nextDraw=math.min(duration,elapsed+1)
                if self.redraw then self.redraw() end
            end
        end)
        return true
    end
    return d
end
