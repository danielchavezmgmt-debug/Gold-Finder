local _,G=...
local methods=G.ledger.methods
local function recent(at,day,period)
    local age=day-math.floor(at/86400)
    return age>=0 and (period==0 or age<period)
end
function methods:active(work)
    if self.views.open then return self.views.open,self.views.openTotals end
    local rows,t={},{basis=0,expense=0,held=0,realized=0}
    for i=#self.records,1,-1 do
        if work then work.tick() end
        local r=self.records[i]
        if not r.removed and not r.completed then
            rows[#rows+1]=r
            t.basis,t.expense=t.basis+r.basis,t.expense+r.expense
            t.held,t.realized=t.held+r.held,t.realized+r.realized
        end
    end
    t.count=#rows
    self.views.open,self.views.openTotals=rows,t
    return rows,t
end

-- Cash and released basis belong to their event dates. Completed-lot
-- comparisons use the date and strategy of the final disposition.
function methods:history(now,period,category,work)
    if not G.money.valid(now) or (period~=0 and period~=7 and period~=30)
        or not G.design.labels[category] then return nil,"FILTER" end
    local day=math.floor(now/86400)
    local cached=self.views.history
    if cached and cached.day==day and cached.category==category and cached.period==period then return cached end
    local t={day=day,period=period,category=category,rows={},cost=0,spending=0,lifetime=0,
        received=0,expense=0,basis=0,wins=0,losses=0,writeoffs=0,writeoffCount=0,
        completedProfit=0,whole=0,fraction=0,by={VENDOR=0,MARKET=0,DISENCHANT=0}}
    local function match(k) return category=="all" or k==category end
    for _,r in ipairs(self.records) do
        if work then work.tick() end
        if not r.removed then
            t.lifetime=t.lifetime+r.realized
            if match(r.recommended) and recent(r.at,day,period) then t.spending=t.spending+r.cost end
            for _,e in ipairs(r.flows) do
                if match(e.strategy) and recent(e.at,day,period) then
                    t.received=t.received+e.received
                    t.expense=t.expense+e.expense
                    t.basis=t.basis+e.basis
                    t.by[e.strategy]=t.by[e.strategy]+e.received-e.expense-e.basis
                    if e.loss then
                        t.writeoffs=t.writeoffs+e.basis
                        t.writeoffCount=t.writeoffCount+1
                    end
                end
            end
            if r.completed and match(r.finalExit) and recent(r.completed,day,period) then
                t.rows[#t.rows+1]=r
                t.cost=t.cost+r.cost
                t.completedProfit=t.completedProfit+r.realized
                local f=t.fraction+r.fraction
                t.whole,t.fraction=t.whole+r.whole+math.floor(f/10000),f%10000
                if r.realized>0 then t.wins=t.wins+1 end
                if r.realized<0 then t.losses=t.losses-r.realized end
                if not t.best or r.realized>t.best.realized then t.best=r end
            end
        end
    end
    G.order(t.rows,work,function(a,b)
        if a.completed~=b.completed then return a.completed>b.completed end
        return a.id>b.id
    end)
    t.projection=t.whole+t.fraction/10000
    t.net=t.received-t.expense
    t.profit=t.net-t.basis
    if t.basis>0 then t.roi=t.profit/t.basis*100 end
    if #t.rows>0 then t.rate=t.wins/#t.rows*100 end
    local _,open=self:active(work)
    t.outstanding,t.active=open.basis,open.count
    self.views.history=t
    return t
end
