local _,G=...
local D,M={},G.money
G.marketStore=D
local function pos(n) return M.valid(n) and n>0 end
local function identity(id,link)
    return pos(id) and type(link)=="string" and #link<=512 and
        tonumber(link:match("^item:(%d+):"))==id and link:match("^item:[%d:%-]+$")~=nil
end
-- Plain item strings only. A price tier describes asking supply, never a sale.
-- One dense vector per exact variant: ID, unit price, quantity, ...
local function add(stage,r)
    if type(r)~="table" or r.complete~=true or not identity(r.id,r.link) or
        not pos(r.quantity) or not M.valid(r.total) or stage.read>=stage.count then return false end
    stage.read=stage.read+1
    if r.total==0 then return r.bidOnly==true end
    if r.bidOnly or r.total%r.quantity~=0 then return false end
    local price=r.total/r.quantity
    local v=stage.items[r.link]
    if not v then
        v={r.id}
        stage.items[r.link]=v
        stage.keys[#stage.keys+1]=r.link
    end
    for i=2,#v,2 do
        if v[i]==price then
            if not pos(v[i+1]+r.quantity) then return false end
            v[i+1]=v[i+1]+r.quantity
            return true
        end
    end
    if #v>=129 then return false end
    local i=#v+1
    while i>2 and v[i-2]>price do
        v[i],v[i+1]=v[i-2],v[i-1]
        i=i-2
    end
    v[i],v[i+1]=price,r.quantity
    return true
end
function D.open(raw)
    if raw==nil then raw={schema=1,scans={}} end
    if type(raw)~="table" or raw.schema~=1 or type(raw.scans)~="table" or #raw.scans>4 then return end
    local scans=raw.scans
    local prior=M.max
    for k in pairs(scans) do if not pos(k) or k>#scans then return end end
    for i=1,#scans do
        local s=scans[i]
        if type(s)~="table" or s.origin~="Forever" or s.complete~=true or not pos(s.at)
            or s.at>=prior or not pos(s.count) or s.count>50000 or type(s.keys)~="table"
            or (s.kind~=nil and (s.kind~="summary" or #s.keys~=s.count))
            or #s.keys>s.count or type(s.items)~="table" then return end
        prior=s.at
    end
    local db={raw=raw}
    function db:latest() return scans[1] end
    -- No tier conversion. The total supply says nothing about floor depth.
    function db:publishSummary(at,keys,items)
        if not pos(at) or not pos(#keys) or #keys>G.summary.limit or scans[1] and at<=scans[1].at then return false end
        local record={origin="Forever",kind="summary",at=at,count=#keys,keys=keys,items=items,complete=true}
        for i=4,2,-1 do scans[i]=scans[i-1] end
        scans[1]=record
        return true
    end
    function db:stage(at,n)
        if not pos(at) or not pos(n) or n>50000 or scans[1] and at<=scans[1].at then return end
        local s={origin="Forever",at=at,count=n,keys={},items={},read=0}
        local failed
        function s:add(r)
            if failed or not add(self,r) then failed=true return false end
            return true
        end
        function s:commit()
            if failed or self.read~=n or scans[1] and at<=scans[1].at then return false end
            local record={origin="Forever",at=at,count=n,keys=self.keys,items=self.items,complete=true}
            for i=4,2,-1 do scans[i]=scans[i-1] end
            scans[1]=record
            failed=true
            return true
        end
        return s
    end
    return db
end
local function tiers(s,link)
    if s.kind=="summary" then return end
    local v=s.items[link]
    if type(v)~="table" or not identity(v[1],link) or #v<3 or #v>129 or #v%2~=1 then return end
    for i in pairs(v) do if not pos(i) or i>#v then return end end
    local last=0
    for i=2,#v,2 do
        if not pos(v[i]) or not pos(v[i+1]) or v[i]<=last then return end
        last=v[i]
    end
    return v
end
function D.history(db,link)
    local asks,prices={},{}
    for _,s in ipairs(db.raw.scans) do
        local v=tiers(s,link)
        if s.kind=="summary" then
            local a=s.items[link]
            if type(a)=="table" and pos(a[1]) and pos(a[2]) then
                asks[#asks+1]={time=s.at,unit=a[1],supply=a[2],method="SUMMARY"}
                prices[#prices+1]=a[1]
            end
        end
        if v then
            asks[#asks+1]={time=s.at,unit=v[2],quantity=v[3],method="ASK"}
            prices[#prices+1]=v[2]
        end
    end
    return asks,G.pricing.median(prices)
end
-- Shared asking evidence for exact resale and material keys. Without listing
-- identity we cannot exclude a purchase or infer a sellable quantity.
function D.evidence(db,link,now)
    local s=db:latest()
    if not s or not pos(now) or now<s.at or now-s.at>120*3600 then return end
    local v=tiers(s,link)
    if not v then return end
    local periods={}
    for _,old in ipairs(db.raw.scans) do
        local day=math.floor(old.at/86400)
        local row=tiers(old,link)
        if row and day<math.floor(s.at/86400) and now-old.at<=720*3600 then
            if not periods[day] or periods[day].unit>row[2] then
                periods[day]={time=old.at/3600,unit=row[2]}
            end
        end
    end
    return G.pricing.periods({method="ASK",latest=721,current=v[2],depth=v[3],
        age=(now-s.at)/3600,uncertain=true,outliers=0,share=1},periods,{now=now/3600},0)
end
function D.source(db,vendor,api)
    local s=db:latest()
    if not s then return end
    if s.kind=="summary" then
        return {origin=s.origin,kind="summary",revision=s.at,completed=s.at,complete=s.complete,count=#s.keys,
            current=function() return db:latest()==s end,
            vendor=function(_,_,q,stats,cache)
                local ok,f,reason=pcall(G.summary.vendor,api,q,stats,cache)
                if ok then return f,reason end
                return nil,"missing"
            end,
            read=function(i) return G.summary.quote(s,i) end}
    end
    return {origin=s.origin,kind="full",revision=s.at,completed=s.at,complete=s.complete,count=#s.keys,
        current=function() return db:latest()==s end,vendor=vendor,
        read=function(i)
            local link=s.keys[i]
            local v=tiers(s,link)
            if v then return {revision=s.at,itemID=v[1],link=link,unit=v[2],depth=v[3]} end
        end}
end

-- Saved reviews do not acquire an AH session or create a purchasable lot.
function D.bind(api,app,update)
    if api.GoldFinderThrottle==nil then api.GoldFinderThrottle={schema=1,untilTime=0} end
    local clock=api.GetTimePreciseSec or api.GetTime
    local db=D.open(api.GoldFinderMarket)
    if db and api.GoldFinderMarket==nil then api.GoldFinderMarket=db.raw end
    local scan=G.replication.new(G.replication.native(api),db,api.GoldFinderThrottle,clock)
    local r={db=db,scan=scan,prepare=G.summary.loader(api)}
    local worker=api.CreateFrame("Frame")
    function r:evidence(link)
        return D.evidence(db,link,api.GetServerTime())
    end
    -- All review rows are vendor leads of the same confidence. Categories
    -- and risk are O(1) views. Only a sort change needs a new reference order.
    function r:sort(u)
        if not self.rows then
            if self.job then self:start(u) end
            return
        end
        local rows,settings=self.rows,G.config.load(app.prefs)
        local deadline,left
        local function tick(force)
            left=left-1
            if force or left<=0 or clock()>=deadline then coroutine.yield() end
        end
        local thread=coroutine.create(function()
            local out={}
            for i,row in ipairs(rows) do tick() out[i]=row end
            G.opportunity.rank(out,settings,{tick=tick})
            return out
        end)
        worker:SetScript("OnUpdate",function()
            left,deadline=256,clock()+0.002
            local ok,out=coroutine.resume(thread)
            if not ok or out then
                worker:SetScript("OnUpdate",nil)
                if ok then r.rows=out else r:clear() r.message="Review sort failed." end
                update()
            end
        end)
    end
    function r:clear()
        worker:SetScript("OnUpdate",nil)
        if self.job then self.job:cancel() end
        self.job,self.rows,self.message,self.nextProgress=nil,nil,nil,nil
        self.failed=nil
    end
    local function timestamp(at)
        if api.date then
            local ok,text=pcall(api.date,"%Y-%m-%d %H:%M",at)
            if ok and type(text)=="string" then return text end
        end
        return at
    end
    function r:status()
        if not db then return "Market history unavailable. Saved data preserved." end
        if self.job then return "Reviewing saved asking prices: "..self.job.processed.." items checked" end
        if self.message then return self.message end
        local left=scan:remaining()
        local last=db:latest()
        return "Summary browse / "..(not left and "Cooldown unknown" or
            left>0 and "Cooldown "..left.."s" or "No local cooldown")..
            (last and " / Last scan "..timestamp(last.at) or " / No completed scans")
    end
    function r:start(u)
        self:clear()
        if app.browse and not app.browse.active and app.browse.last and app.browse.last.complete then app.browse.message=nil end
        if not db or not db:latest() or not app.budget then return end
        if app.auction.phase then app.auction:stop() end
        u:select(nil)
        u.first=1
        local source=D.source(db,app.vendorLookup,api)
        if source.completed>api.GetServerTime() then self.failed=true self.message="Invalid scan time." return end
        local b=app.budget
        if source.kind=="summary" then source.prepare=self.prepare end
        self.job=G.finder.begin(source,b,app.prefs,clock,true)
        if not self.job then self.failed=true self.message="Invalid market history." return end
        worker:SetScript("OnUpdate",function()
            if u.closed or u.tab~="Opportunities" or b~=app.budget then r:clear() update() return end
            local list=r.job:step()
            if list==false then
                if r.job.processed>=(r.nextProgress or 512) then
                    r.nextProgress=r.job.processed+512
                    update()
                end
                return
            end
            local unresolved=r.job.unresolved
            if list then r.stats=r.job.stats r.saved=r.stats end
            r:clear()
            r.rows=list
            r.failed=not list
            r.message=list and "Historical only / "..source.count.." variants / "..#list.." leads / scan "..timestamp(source.completed)..
                " / verify in listing inspection" or "Market review incomplete. Saved data preserved."
            if list and source.kind=="summary" then
                r.message=source.count.." shared keys / "..unresolved.." unvalued / "..#list.." leads / "..
                    timestamp(source.completed).." / verify in listing inspection"
            end
            update()
        end)
    end
    return r
end
