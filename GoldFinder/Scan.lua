local _, G = ...
function G.scan(session, provider, log, prefs, app, ports)
    local scan = { state = "IDLE", results = {} }
    local active, pending
    local function stop(state, reason)
        if active and active.job then active.job.cancelled=true end
        if active and active.job and active.job.release and not active.running then active.job.release() end
        active, pending = nil, nil
        scan.localToken,scan.options=nil,nil
        if scan.releaseView then scan.releaseView() end
        scan.model,scan.published,scan.stage,scan.processed=nil,nil,nil,nil
        scan.state, scan.reason, scan.results = state, reason, {}
        return nil, reason
    end
    session.invalidate = function()
        if active then stop("CANCELLED", "SESSION_CHANGED")
        else stop(session.state == "OPEN" and "READY" or "IDLE") end
    end
    function scan:check()
        if not active then return false end
        local reason = G.providers.block(provider, "listings")
        if reason or session.state ~= "OPEN" or session.generation ~= active.generation then
            return stop("CANCELLED", reason or "SESSION_CHANGED")
        end
        return true
    end
    function scan:start(manual)
        if active then self:check() return nil, "BUSY" end
        if manual ~= true then return stop("BLOCKED", "MANUAL_REQUIRED") end
        if session.state ~= "OPEN" then return stop("BLOCKED", "CLOSED") end
        local reason = G.providers.block(provider, "listings")
        if reason then return stop("BLOCKED", reason) end
        stop("REQUESTED")
        active = { generation = session.generation, token = {} }
        local token = active.token
        local ok, sent = pcall(provider.request, provider, token)
        if not active or active.token ~= token then return nil, "STALE" end
        if not ok or sent ~= true then return stop("FAILED", "REQUEST_FAILED") end
        if not self:check() then return nil, self.reason end
        self.state = "WAITING_FOR_RESULTS"
        return token
    end
    local function accept(self,token,response)
        if not active or self.state ~= "WAITING_FOR_RESULTS" then return nil, "STALE" end
        if type(token) ~= "table" then return stop("FAILED", "AMBIGUOUS") end
        if token ~= active.token then return nil, "STALE" end
        if not self:check() then return nil, self.reason end
        self.state = "VALIDATING"
        if type(response) ~= "table" or response.owner ~= provider then
            return stop("FAILED", "AMBIGUOUS")
        end
        if response.error then return stop("FAILED", "RETRIEVAL") end
        if response.complete ~= true or type(response.rows) ~= "table"
            or not G.money.valid(response.count) then return stop("FAILED", "INCOMPLETE") end
        if response.count>50000 then return stop("FAILED","RESOURCE_LIMIT") end
        return true
    end
    function scan:receive(token,response)
        local ok,why=accept(self,token,response)
        if not ok then return nil,why end
        local count = 0
        for i in pairs(response.rows) do
            if not G.money.valid(i) or i < 1 or i > response.count then
                return stop("FAILED", "INVALID_INDEX")
            end
            count = count + 1
        end
        if count ~= response.count then return stop("FAILED", "INCOMPLETE") end
        pending = { rows = response.rows, count = count, output = {}, seen = {} }
        self.state = "PROCESSING"
        return true
    end
    -- Each synthetic step consumes one row. Publish atomically on the final step.
    function scan:step(token)
        if not active or active.job or token ~= active.token or self.state ~= "PROCESSING" then
            return nil, "STALE"
        end
        if not self:check() then return nil, self.reason end
        local i = #pending.output + 1
        if i <= pending.count then
            local row, why = G.normalize(pending.rows[i])
            if not row or not row.complete or not row.fresh then
                return stop("FAILED", why or "INCOMPLETE_OR_STALE")
            end
            if row.id then
                if pending.seen[row.id] then return stop("FAILED", "DUPLICATE_ID") end
                pending.seen[row.id] = true
            end
            pending.output[i] = row
            if i < pending.count then return true end
        end
        self.state, self.results = "COMPLETE", pending.output
        active, pending = nil, nil
        log:finish(prefs.sound)
        return true
    end
    local function guard(token,generation)
        return function()
            return scan.published==token and session.generation==generation and session.state=="OPEN"
                and not G.providers.block(provider,"listings")
        end
    end
    local function launch(response,rows,options,funded)
        if type(options)~="table" then return stop("FAILED","OPTIONS") end
        local job={}
        scan.options={clock=options.clock,units=options.units,seconds=options.seconds}
        local budget=app.budget
        if funded and budget then budget=G.config.budget(budget.available,budget.funded) end
        active.job,active.rows,active.budget=job,rows,app.budget
        local ok,why=G.pipeline(job,response,rows,ports,budget,G.config.load(prefs),options,
            guard(active.token,active.generation))
        if not ok then return stop("FAILED",why) end
        scan.state,scan.stage,scan.processed="PROCESSING","normalize",0
        return true
    end
    function scan:process(token,response,options)
        local ok,why=accept(self,token,response)
        if not ok then return nil,why end
        return launch(response,{},options)
    end
    function scan:recalculate(manual,options,funded)
        if manual~=true or not self.model or session.state~="OPEN"
            or G.providers.block(provider,"listings") then return nil,"NO_BATCH" end
        local rows=self.results
        options=options or self.options
        stop("PROCESSING")
        active={token={},generation=session.generation,recalc=true}
        local ok,why=launch(nil,rows,options,funded)
        if not ok then return nil,why end
        self.localToken=active.token
        return active.token
    end
    function scan:cancel(token)
        if not active or token~=active.token then return nil,"STALE" end
        stop("CANCELLED","MANUAL")
        return true
    end
    function scan:pump(token)
        local task=active
        if not task or task.token~=token or not task.job or task.running then return nil,"STALE" end
        if not self:check() then return nil,self.reason end
        if task.budget~=app.budget then return stop("CANCELLED","BUDGET_CHANGED") end
        task.running=true
        local ok,model,why=pcall(task.job.resume)
        task.running=false
        if task~=active then task.job.release() return nil,"STALE" end
        if not self:check() then return nil,self.reason end
        if task.budget~=app.budget then return stop("CANCELLED","BUDGET_CHANGED") end
        if not ok or model==nil then return stop("FAILED",why or "INVALID_INPUT") end
        self.stage,self.processed=task.job.stage,task.job.processed
        if model then
            self.state,self.results,self.model,self.published="COMPLETE",task.rows,model,token
            task.job.release()
            self.localToken=nil
            active=nil
            if not task.recalc then log:finish(prefs.sound) end
        end
        return true
    end
    return scan
end
