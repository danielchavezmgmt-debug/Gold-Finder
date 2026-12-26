local _,G=...
local D,M=G.design,G.money
local stages={normalize="Checking listings",vendor="Checking vendor values",market="Estimating resale",
    disenchant="Valuing materials",generate="Comparing quantities",sort="Ranking opportunities",
    prepare="Preparing rows",optimize="Allocating capital",validate="Checking plan",publish="Finishing"}
local function allowed(list,v)
    for _,k in ipairs(list) do if k==v then return true end end
end
local function positive(s)
    local n=M.parse(s)
    if n and n>0 then return n end
end
function G.interface(app,host)
    local s,p=app.scan,app.prefs
    local u={app=app,host=host,tab="Opportunities",period=30,historyCategory="all",plan="funded",
        first=1,book=app.ledger,data=not app.ledger and host.examples and G.examples() or {active={},history={}},live=false,selected={},pool={},controls={}}
    local function clear()
        u.first,u.expanded,u.dialog,u.error=1,nil,nil,nil
        u.order,u.thread,u.filtered,u.list=nil,nil,nil,nil
        u.selected.Opportunities=nil
        u.selected.combined=nil
        for _,slot in ipairs(u.pool) do slot:bind(nil) end
    end
    s.releaseView=function()
        if s.model then u.stale=true end
        u.portfolio=nil
        local keep=u.dialog and (u.dialog.receipt or u.dialog.action) and u.dialog
        clear()
        u.dialog=keep or nil
        u.token=nil
    end
    function u:layout()
        return host.preset or ((p.compact or host.width<1400 or host.height<850) and D.compact or D.desktop)
    end
    function u:move(x,y)
        local l=self:layout()
        p.x=math.floor(math.max(0,math.min(x,host.width-l.width)))
        p.y=math.floor(math.max(0,math.min(y,host.height-l.height)))
    end
    function u:navigate(tab)
        if not allowed(D.tabs,tab) and tab~="Settings" then return false end
        if app.browse and tab~="Opportunities" then app.browse:cancel() end
        if host.review and host.review.job and tab~="Opportunities" then host.review:clear() end
        if host.auction and host.auction.phase and tab~="Opportunities" then host.auction:stop("Item scan closed.") end
        self.tab,self.first,self.dialog,self.error,self.expanded=tab,1,nil,nil,nil
        return true
    end
    function u:scan()
        if self.closed or not host.demo or app.session.state~="OPEN" or self.token or s.localToken then return false end
        local token=s:start(true)
        if not token then return false end
        local ok,response=pcall(host.demo,token)
        if not ok then s:cancel(token) return false end
        if not s:process(token,response,{clock=host.clock}) then return false end
        self.token,self.stale=token,false
        return true
    end
    function u:cancel()
        local token=self.token or s.localToken
        if token then return s:cancel(token) end
        if self.thread then
            self.thread=nil
            p.sort,p.descending,p.category=self.previous.sort,self.previous.descending,self.previous.category
            self.screenRisk,self.highOnly=self.previous.risk,self.previous.high
            return true
        end
    end
    function u:close()
        self:cancel()
        if app.browse then app.browse:cancel() end
        if host.review then host.review:clear() end
        self.closed,self.dialog=true,nil
    end
    function u:budget(text)
        if app.browse and app.browse.active then return false end
        if s.state=="PROCESSING" then return false end
        local amount=M.parse(text)
        if text~=nil and not amount then return false end
        self.plan="funded"
        local ok,why=app:setBudget(amount)
        if ok and host.review and (host.review.rows or host.review.job) then
            if self.tab=="Opportunities" then host.review:start(self) else host.review:clear() end
        end
        return ok,why
    end
    function u:setting(key,v)
        if app.browse and app.browse.active then return false end
        if s.state=="PROCESSING" or self.thread then return false end
        if key=="minimum" then v=M.parse(v) end
        if v==nil or p[key]==nil or key=="schema" then return false end
        local prefs=G.config.load(p)
        prefs[key]=v
        local _,why=G.config.load(prefs)
        if why then return false end
        if key=="category" or key=="sort" or key=="descending" then
            return self:filter(key=="category" and v or p.category,key=="sort" and v or p.sort,
                key=="descending" and v or (key~="descending" and p.descending),self.screenRisk,self.highOnly)
        end
        if host.review and (key=="minimum" or key=="vendor") then host.review:clear() end
        p[key]=v
        if key=="view" then self.first,self.dialog=1,nil end
        if s.model and (key=="minimum" or key=="maxRisk" or key=="allowLow" or
            key=="vendor" or key=="market" or key=="disenchant") then return s:recalculate(true) end
        return true
    end
    function u:reset()
        if s.state=="PROCESSING" then return false end
        if host.review then host.review:clear() end
        for k,v in pairs(G.config.load()) do p[k]=v end
        clear()
        self.screenRisk,self.highOnly,self.plan=nil,nil,"funded"
        if s.model then return s:recalculate(true) end
        return true
    end
    -- Sort only references. A job never publishes an unfinished list.
    function u:filter(category,sort,desc,risk,high)
        if app.browse and app.browse.active then return false end
        if not allowed(D.categories,category) or not allowed(D.sorts,sort) or type(desc)~="boolean"
            or (risk~=nil and (not M.valid(risk) or risk>4)) or self.thread or s.state=="PROCESSING" then return false end
        local model=s.model
        self.previous={category=p.category,sort=p.sort,descending=p.descending,risk=self.screenRisk,high=self.highOnly}
        local same=p.sort==sort and p.descending==desc
        p.category,p.sort,p.descending=category,sort,desc
        self.first,self.screenRisk,self.highOnly,self.dialog=1,risk,high,nil
        if not model then
            if host.review and not same then host.review:sort(self) end
            return true
        end
        if same and not self.order and not risk and not high then self.filtered=nil return true end
        local generation=app.session.generation
        local left,deadline
        local function tick()
            left=left-1
            if left<=0 or (left%32==0 and host.clock()>=deadline) then coroutine.yield() end
        end
        local co=coroutine.create(function()
            local order=self.order
            if not same then
                order={}
                for i,o in ipairs(model.all) do tick() order[i]=o end
                G.opportunity.rank(order,{sort=sort,descending=desc},{tick=tick})
            end
            if category=="all" and not risk and not high then
                return {list=order or model.all,order=order}
            end
            local list={}
            for _,o in ipairs(order or model[category]) do
                tick()
                if (category=="all" or o.strategy==category) and
                    (not risk or (o.riskOrder or (o.confirmed and 0 or 4))<=risk)
                    and (not high or (o.confidence=="HIGH" or o.confidence=="FIXED_SPREAD")
                    and (not o.lootConfidence or o.lootConfidence=="HIGH")) then list[#list+1]=o end
            end
            return {list=list,order=order}
        end)
        self.thread=function()
            if model~=s.model or app.session.generation~=generation or not model:available() then clear() return end
            deadline,left=host.clock()+0.003,256
            local ok,out=coroutine.resume(co)
            if not ok then self:cancel() self.error="Could not update the table." return end
            if out and model==s.model then self.order,self.filtered,self.thread=out.order,out.list,nil end
        end
        return true
    end
    function u:step()
        local token=self.token or s.localToken
        if token then
            s:pump(token)
            if s.state=="COMPLETE" then
                self.token,self.stale=nil,false
                if self.screenRisk or self.highOnly then self:filter(p.category,p.sort,p.descending,self.screenRisk,self.highOnly) end
            end
        elseif self.thread then self.thread() end
    end
    function u:status()
        if host.samples then return "Synthetic examples only · Live scans and recording disabled" end
        if self.thread then return "Updating table…" end
        if s.state=="PROCESSING" then return (stages[s.stage] or "Processing").."  ·  "..(s.processed or 0).." normalized" end
        if s.state=="CANCELLED" then return "Cancelled. Start a new scan when ready." end
        if s.reason=="RESOURCE_LIMIT" then return "Processing limit reached. No partial results shown." end
        if s.state=="FAILED" then return "Incomplete or unverified data. Check the source." end
        if self.stale and not s.model then return "Previous results expired. Start a new scan." end
        if app.session.state~="OPEN" then return "Auction House unavailable" end
        if s.model and not s.model:available() then return "Results expired · Check availability" end
        if not s.model then return host.demo and "Ready for a manual demo scan" or "No results · Live scanning disabled" end
        if app.budget.limit==0 then return "Insufficient budget" end
        if #s.model.all==0 then return "No qualifying opportunities within budget" end
        return app.budget.mode=="hypothetical" and "Hypothetical budget · Check available funds" or "Scan complete"
    end
    function u:rows()
        self.portfolio=nil
        if self.tab=="Investments" then
            if self.book then self.data.active,self.openTotals=self.book:active() end
            return self.data.active
        end
        if self.tab=="History" then
            if self.book then self.history=self.book:history(app.now(),self.period,self.historyCategory)
            else self.history=G.historyTotals(self.data.history,self.period,self.historyCategory) end
            return self.history.rows
        end
        if host.review and host.review.rows and self.tab=="Opportunities" then
            if (p.category~="all" and p.category~="VENDOR") or self.screenRisk or self.highOnly then return {} end
            return host.review.rows
        end
        if host.samples and self.tab=="Opportunities" then return host.samples(self) end
        if not s.model or self.tab~="Opportunities" or not s.model:available() then return {} end
        if p.view=="combined" then
            self.portfolio=s.model.plans[self.plan] or s.model.plans.funded
            return self.portfolio.picks
        end
        return self.filtered or s.model[p.category]
    end
    function u:key() return self.portfolio and "combined" or self.tab end
    function u:select(o)
        self.selected[self:key()]=o
        self.expanded,self.dialog=nil,nil
    end
    function u:page(offset)
        local list=self:rows()
        local size=self:layout().visible
        self.first=math.max(1,math.min(self.first+(offset or 0),#list-size+1))
        local slots={}
        for i=1,size do
            if not self.pool[i] then self.pool[i]={bind=function(slot,row) slot.row=row end} end
            slots[i]=self.pool[i]
        end
        if self.tab=="Opportunities" and s.model and s.model:available() and not self.portfolio and not self.filtered then
            if not s.model:page(p.category,self.first,slots) then clear() return 0 end
        else
            for i,slot in ipairs(slots) do slot:bind(list[self.first+i-1]) end
        end
        local old=self.selected[self:key()]
        if old and self.book and old.id and (self.tab=="History" or self.tab=="Investments")
            and self.book.records[old.id]~=old then old=nil self:select(nil) end
        if self.tab=="Opportunities" and old and not self.portfolio then
            local risk=old.riskOrder or (old.confirmed and 0 or 4)
            if (p.category~="all" and old.strategy~=p.category) or (self.screenRisk and risk>self.screenRisk)
                or (self.highOnly and ((old.confidence~="HIGH" and old.confidence~="FIXED_SPREAD")
                or (old.lootConfidence and old.lootConfidence~="HIGH"))) then old=nil end
        elseif self.tab=="History" and old then
            if (self.period>0 and (old.age or self.history.day-math.floor(old.completed/86400))>=self.period) or
                (self.historyCategory~="all" and (old.finalExit or old.strategy)~=self.historyCategory) then old=nil end
        elseif self.portfolio and self.list~=list then old=nil end
        if self.tab=="Opportunities" and host.review and host.review.rows then
            if not old or #list==0 then self:select(nil) end
        elseif not old or #list==0 then self:select(list[1]) end
        self.list=list
        return #list
    end
    function u:detail()
        local o=self.selected[self:key()]
        if not o then return end
        if host.review and host.review.rows and self.tab=="Opportunities" then return o end
        if host.samples and self.tab=="Opportunities" then return o end
        if self.tab=="Opportunities" and (not s.model or not s.model:available()) then return end
        if self.tab=="Opportunities" and not self.portfolio then
            if s.model then return s.model:detail(o) end
            return
        end
        return o
    end
    function u:post(e)
        local d=self.dialog
        if not self.book or not d or not d.row or self.closed then return false end
        local r,why=self.book:post(d.row.id,d.row.revision,e)
        if not r then
            self.error=why=="LIMIT" and "Ledger limit reached. Keep your snapshot." or "Check the action, amount and remaining units."
            return false
        end
        self.dialog,self.action=nil,nil
        self.selected.Investments,self.selected.History=nil,nil
        if not r.removed then
            self:navigate(r.completed and "History" or "Investments")
            self.selected[self.tab]=r
        end
        return true
    end
    function u:record()
        if host.auction and not host.auction:usable() then
            host.auction:stop("Stale search. Check the Auction House again.")
            return false
        end
        if self.tab~="Opportunities" or not s.model or self.thread or (not self.book and not host.examples) then return false end
        local o=self:detail()
        if not o then return false end
        self.dialog={name=o.name or "Unverified item",quantity=o.quantity,cost=o.cost,
            unit=o.cost%o.quantity==0 and o.cost/o.quantity or nil,strategy=o.strategy,token=s.published,choice=self.selected[self:key()]}
        if host.auction then
            local save,why=self.book:receipt(s,self.dialog.choice)
            if not save then
                self.dialog=nil
                self.error=why=="DUPLICATE" and "Already recorded." or "Cannot verify this listing."
                return false
            end
            self.dialog.receipt=save
            self.dialog.choice,self.dialog.token=nil,nil
            host.auction:stop("Manual record only. Check the purchased item and actual cost.")
        end
        return true
    end
    function u:confirm(q,unit,total,strategy)
        local d=self.dialog
        local n,c=positive(q),positive(total)
        local price=positive(unit)
        if self.book and unit~="" and price and n and total=="" then c=M.multiply(price,n) end
        if not d or self.closed or (not d.receipt and
            (not s.model or d.token~=s.published or d.choice~=self.selected[self:key()] or not self:detail()))
            or not n or not c or not allowed(D.categories,strategy) or strategy=="all"
            or (unit~="" and (not price or M.multiply(n,price)~=c))
            or c<n then return false end
        if self.book then
            local r,why
            if d.receipt then r,why=d.receipt(app.now(),n,c,strategy)
            else r,why=self.book:purchase(s,d.choice,app.now(),n,c,strategy) end
            if not r then
                self.error=why=="DUPLICATE" and "Already recorded. Correct the existing purchase." or
                    (why=="LIMIT" and "Ledger limit reached. Keep your snapshot." or "Verify listing identity and purchase amounts.")
                return false
            end
            self:navigate("Investments")
            self:select(r)
            return true
        end
        if (unit=="" and c%n==0) or c>M.max-G.activeTotals(self.data.active).basis or #self.data.active>=100 then return false end
        self.data.active[#self.data.active+1]={name=d.name,quantity=n,left=n,cost=c,basis=c,
            expense=0,strategy=strategy,status="Confirmation required",icon=1}
        self.dialog=nil
        self:navigate("Investments")
        self.first=#self.data.active
        self:select(self.data.active[self.first])
        return true
    end
    return u
end
