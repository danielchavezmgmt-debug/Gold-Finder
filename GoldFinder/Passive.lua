local _,G=...
local event="REPLICATE_ITEM_LIST_UPDATE"
local duration,limit=180,65536

-- Record each notification, including duplicates. No event arguments, row
-- getters, request tokens or financial objects enter this temporary log.
function G.foundation.passive(api)
    local d={shown=false}
    local clock=api.GetTimePreciseSec or api.GetTime
    local frame=api.CreateFrame("Frame")
    d.frame=frame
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
        frame:SetScript("OnEvent",nil)
        frame:UnregisterEvent(event)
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
        if r.total>=limit then stop(r,"Event limit") end
        return true
    end
    function d:finish()
        local r=self.active
        if r and read(r,false) then
            r.final=true
            stop(r,"Finished")
            return true
        end
        return false
    end
    function d:start(manual)
        if self.active or manual~=true or not clock or not visible() then return false end
        local valid,known=pcall(function() return api.C_EventUtils.IsEventValid(event) end)
        if not valid or known~=true then return false end
        local ok,n,ready=pcall(sample)
        if not ok or not n then return false end
        local r={start=clock(),elapsed=0,base=n,baseReady=ready,last=n,ready=ready,
            changedAt=0,lastAt=0,changes=0,busy=0,total=0,times={},counts={},states={}}
        local success,registered=pcall(frame.RegisterEvent,frame,event)
        if not success or registered==false then
            pcall(frame.UnregisterEvent,frame,event)
            return false
        end
        self.active,self.log,self.page=r,r,nil
        frame:SetScript("OnEvent",function(_,name)
            if name==event then read(r,true) end
        end)
        local nextDraw=1
        frame:SetScript("OnUpdate",function()
            if self.active~=r then return end
            local elapsed=clock()-r.start
            if elapsed>=nextDraw or elapsed<0 then
                if not current(r) then return end
                nextDraw=math.min(duration,elapsed+1)
                if self.redraw then self.redraw() end
            end
        end)
        return true
    end
    return d
end
