local _,G=...
local R,M={},G.money
G.replication=R
local function positive(n) return M.valid(n) and n>0 end

-- No synthetic request token is ever inferred from REPLICATE_ITEM_LIST_UPDATE.
-- A future transport must independently prove exclusive response ownership.
function R.native(api)
    return {
        now=api.GetServerTime,
        visible=function() return api.AuctionHouseFrame:IsVisible()==true end,
        ready=function() return api.C_AuctionHouse.IsThrottledMessageSystemReady()==true end,
        eligible=function() return false end
    }
end

function R.new(port,store,throttle,clock)
    local scan={state="idle",processed=0}
    local task
    local function release()
        local pending=task
        task=nil
        if pending and port.release then pcall(port.release) end
    end
    function scan:cancel(reason)
        release()
        self.state,self.reason="stopped",reason or "CANCELLED"
    end
    function scan:remaining()
        local t=throttle
        if type(t)~="table" or t.schema~=1 or not M.valid(t.untilTime) then return nil end
        local ok,now=pcall(port.now)
        if ok and positive(now) then return math.max(0,t.untilTime-now) end
    end
    local function check()
        return task and port.visible()==true and port.ready()==true and
            task.session.state=="OPEN" and task.session.generation==task.generation and
            port.now()>=task.sent and port.now()<task.sent+180
    end
    local function guard()
        local ok,v=pcall(check)
        if not ok or not v then scan:cancel("INTERRUPTED") return false end
        return true
    end
    local function start(session)
        local left=scan:remaining()
        if not store or not left or left>0 then return nil,"COOLDOWN" end
        if session.state~="OPEN" or port.visible()~=true or port.ready()~=true or
            port.eligible()~=true or not port.prove or not port.dispatch then return nil,"NOT_READY" end
        local now=port.now()
        local delay=math.max(901,port.minimum or 0)
        if not positive(now) or not positive(delay) or not M.valid(now+delay) then return nil,"CLOCK" end
        local ticket={}
        task={delay=delay,session=session,generation=session.generation,sent=now,ticket=ticket}
        scan.processed,scan.state,scan.reason=0,"waiting",nil
        throttle.untilTime=now+delay
        if port.dispatch(ticket)~=true or not task or task.ticket~=ticket then
            scan:cancel("DISPATCH") return nil,"DISPATCH"
        end
        return ticket
    end
    function scan:start(session,manual)
        if task then return nil,"BUSY" end
        if manual~=true then return nil,"MANUAL" end
        local ok,v,why=pcall(start,session)
        if not ok then self:cancel("FAILED") return nil,"FAILED" end
        return v,why
    end
    function scan:receive(proof)
        if not task or not guard() then return false end
        local ok,ticket,n,full=pcall(port.prove,proof)
        if not ok or self.state~="waiting" or not task or ticket~=task.ticket or full~=true
            or not positive(n) or n>50000 then self:cancel("AMBIGUOUS") return false end
        local completed=port.now()
        if not positive(completed) or not M.valid(completed+task.delay) or completed<task.sent then
            self:cancel("CLOCK") return false
        end
        throttle.untilTime=math.max(throttle.untilTime,completed+task.delay)
        task.stage=store:stage(completed,n)
        if not task.stage then self:cancel("INVALID") return false end
        task.count,self.state=n,"reading"
        return true
    end
    local function step()
        if not guard() then return nil end
        if scan.state=="waiting" then return false end
        local t=task
        local deadline=clock()+0.002
        for i=scan.processed+1,math.min(scan.processed+32,t.count) do
            local row=port.read(t.ticket,i-1)
            if t~=task or not t.stage:add(row) then scan:cancel("INVALID_ROW") return nil end
            scan.processed=i
            if clock()>=deadline then break end
        end
        if scan.processed<t.count then return false end
        if not guard() or port.seal(t.ticket,t.count)~=true or not guard()
            or not t.stage:commit() then scan:cancel("INCOMPLETE") return nil end
        release()
        scan.state="complete"
        return true
    end
    function scan:step()
        if not task then return nil,"IDLE" end
        local ok,v=pcall(step)
        if not ok then self:cancel("FAILED") return nil,self.reason end
        return v,self.reason
    end
    return scan
end
