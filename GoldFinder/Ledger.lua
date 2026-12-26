local _,G=...
local M=G.money
local L={limit=10000,eventLimit=128,totalLimit=100000}
G.ledger=L
local exits={VENDOR=true,MARKET=true,DISENCHANT=true}
local function positive(n) return M.valid(n) and n>0 end
local function units(n) return positive(n) and n<=1000000 end
local function text(s)
    return type(s)=="string" and #s>0 and #s<=160 and not s:find("[%c|]")
end
local function shape(t,keys)
    assert(type(t)=="table")
    for k in pairs(t) do
        assert(type(k)=="string" and #k<=32 and k:match("^%a+$") and (" "..keys.." "):find(" "..k.." ",1,true))
    end
end
local function dense(t,max,tick)
    assert(type(t)=="table")
    local n=0
    for i in pairs(t) do
        if tick and n%32==0 then tick() end
        n=n+1
        assert(n<=max and positive(i) and i<=max)
    end
    assert(n==#t)
    return n
end
local function copy(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=copy(v) end
    return out
end
local function add(a,b)
    assert(M.valid(b) and b<=M.max-a)
    return a+b
end
-- The first remainder units receive one extra copper. No cost * quantity product.
local function prefix(cost,n,q)
    local rem=cost%n
    return ((cost-rem)/n)*q+math.min(rem,q)
end
local function consume(stock,q)
    assert(units(q) and q<=stock.left)
    local used=stock.quantity-stock.left
    local basis=prefix(stock.cost,stock.quantity,used+q)-prefix(stock.cost,stock.quantity,used)
    stock.left,stock.basis=stock.left-q,stock.basis-basis
    return basis
end
local fields={
    list="deposit",expire="refund",expense="amount",relist="amount",
    sale="quantity amount",gross="quantity amount fee",change="strategy",
    disenchant="quantity drops",material="lot quantity amount",discard="lot quantity",
    writeoff="quantity",correct="quantity cost",remove="confirmed",undo="",verify=""
}
local function validateEvent(e,last)
    assert(type(e)=="table" and fields[e.kind])
    shape(e,"kind at "..fields[e.kind])
    assert(positive(e.at) and e.at>=last)
    if e.kind=="disenchant" then
        assert(dense(e.drops,16)>0)
        local seen={}
        for _,d in ipairs(e.drops) do
            shape(d,"itemID quantity")
            assert(positive(d.itemID) and units(d.quantity) and not seen[d.itemID])
            seen[d.itemID]=true
        end
    end
end
local function apply(r,e)
    local k=e.kind
    assert(not r.completed)
    if k=="verify" then
        assert(r.source=="Confirmation required")
        r.source="Manually confirmed"
        return
    end
    assert(r.source=="Manually confirmed")
    local spent,received,basis,loss=0,0,0,false
    local strategy=r.strategy
    if k=="change" then
        assert(exits[e.strategy] and e.strategy~=r.strategy and not r.listed and r.stock.left>0)
        r.strategy=e.strategy
        return
    elseif k=="list" then
        assert(not r.listed and strategy=="MARKET" and r.stock.left>0 and M.valid(e.deposit))
        r.listed=true
        r.held=e.deposit
        r.deposits=add(r.deposits,e.deposit)
        return
    elseif k=="expire" then
        assert(r.listed and M.valid(e.refund) and e.refund<=r.held)
        spent=r.held-e.refund
        r.refunds=add(r.refunds,e.refund)
        r.lost=add(r.lost,spent)
        r.listed,r.held=false,0
    elseif k=="expense" or k=="relist" then
        assert(positive(e.amount) and (k=="expense" or strategy=="MARKET"))
        spent=e.amount
        if r.stock.left==0 then strategy="DISENCHANT" end
    elseif k=="disenchant" then
        assert(strategy=="DISENCHANT" and not r.listed)
        local transferred=consume(r.stock,e.quantity)
        local total,offset=0,0
        for _,d in ipairs(e.drops) do
            assert(d.itemID~=r.itemID)
            total=total+d.quantity
        end
        for _,d in ipairs(e.drops) do
            local cost=prefix(transferred,total,offset+d.quantity)-prefix(transferred,total,offset)
            offset=offset+d.quantity
            r.materials[#r.materials+1]={itemID=d.itemID,quantity=d.quantity,left=d.quantity,
                cost=cost,basis=cost,at=e.at}
            r.materialLeft=r.materialLeft+d.quantity
        end
        return
    elseif k=="material" or k=="discard" then
        assert(positive(e.lot))
        basis=consume(r.materials[e.lot],e.quantity)
        r.materialLeft=r.materialLeft-e.quantity
        strategy="DISENCHANT"
        loss=k=="discard"
        if not loss then received=e.amount end
    else
        assert(not r.listed and (k=="writeoff" or strategy~="DISENCHANT"))
        basis=consume(r.stock,e.quantity)
        loss=k=="writeoff"
        if not loss then
            received=e.amount
            if k=="gross" then
                assert(strategy=="MARKET" and M.valid(e.fee) and e.fee<=received)
                spent=e.fee
            else assert(k=="sale") end
        end
    end
    r.received=add(r.received,received)
    r.expense=add(r.expense,spent)
    r.basis=r.basis-basis
    if loss then r.abandoned=true r.writeoffs=r.writeoffs+basis end
    if loss or k=="sale" or k=="gross" or k=="material" then r.partial=true end
    r.flows[#r.flows+1]={at=e.at,strategy=strategy,expense=spent,received=received,basis=basis,loss=loss}
    if r.stock.left==0 and r.materialLeft==0 then
        r.completed=e.at
        r.finalExit=strategy
    end
end

local function replay(a)
    local q,c=a.quantity,a.cost
    local stack,corrections={},0
    for _,e in ipairs(a.events) do
        if e.kind=="correct" then
            q,c=e.quantity,e.cost
            assert(units(q) and M.valid(c) and c>=q)
            corrections=corrections+1
        elseif e.kind=="undo" then
            assert(#stack>0)
            stack[#stack]=nil
            corrections=corrections+1
        elseif e.kind=="remove" then
            assert(e.confirmed==true)
            return {removed=true,id=a.id,revision=#a.events}
        else stack[#stack+1]=e end
    end
    local r={id=a.id,listing=a.listing,itemID=a.itemID,name=a.name,at=a.at,
        variant=copy(a.variant),recommended=a.recommended,strategy=a.strategy,
        source=a.source,quantity=q,cost=c,basis=c,received=0,expense=0,held=0,deposits=0,
        refunds=0,lost=0,writeoffs=0,flows={},materials={},materialLeft=0,revision=#a.events,
        stock={left=q,quantity=q,cost=c,basis=c},corrections=corrections,
        whole=a.whole,fraction=a.fraction,projection=a.whole+a.fraction/10000}
    for _,e in ipairs(stack) do apply(r,e) end
    r.left=r.stock.left
    r.realizedBasis=c-r.basis
    r.realized=r.received-r.expense-r.realizedBasis
    if r.completed then
        assert(r.basis==0 and not r.listed)
        r.net=r.received-r.expense
        r.status=r.abandoned and "Written off" or "Completed"
    elseif r.source=="Confirmation required" then r.status=r.source
    elseif r.listed then r.status="Listed on Auction House"
    elseif r.partial then r.status="Partially completed"
    elseif r.materialLeft>0 then r.status="Materials awaiting sale"
    else r.status=({VENDOR="Awaiting vendor sale",MARKET="Awaiting Auction House listing",
        DISENCHANT="Awaiting disenchant"})[r.strategy] end
    return r
end

local function validateRecord(a,id,tick)
    shape(a,"id listing itemID variant name at quantity cost whole fraction recommended strategy source events")
    assert(a.id==id and positive(a.listing) and positive(a.itemID) and text(a.name) and positive(a.at))
    shape(a.variant,"level suffix species")
    for _,n in pairs(a.variant) do assert(M.valid(n)) end
    assert(units(a.quantity) and M.valid(a.cost) and a.cost>=a.quantity)
    assert(M.valid(a.whole) and M.valid(a.fraction) and a.fraction<10000)
    assert(exits[a.strategy] and exits[a.recommended])
    assert(a.source=="Manually confirmed" or a.source=="Confirmation required")
    dense(a.events,L.eventLimit)
    local b={}
    for k,v in pairs(a) do if k~="events" then b[k]=v end end
    b.events={}
    local r,last=replay(b),a.at
    for i,e in ipairs(a.events) do
        if tick then tick() end
        assert(not r.removed)
        validateEvent(e,last)
        last=e.at
        b.events[i]=e
        r=replay(b)
    end
    return r
end

-- Keep checked control totals so each edit only replays the affected lot.
local function commit(book,a,r)
    local old=book.records[a.id]
    local totals={}
    for _,key in ipairs({"cost","expense","received","held","whole","fraction"}) do
        totals[key]=add(book.totals[key]-(old and old[key] or 0),r[key] or 0)
    end
    add(add(totals.cost,totals.expense),totals.held)
    add(totals.whole,math.ceil(totals.fraction/10000))
    local count=book.eventCount+#a.events-(old and old.revision or 0)
    assert(count<=L.totalLimit)
    assert(not book.seen[a.listing] or book.seen[a.listing]==a.id)
    if r.removed then book.seen[a.listing]=nil else book.seen[a.listing]=a.id end
    book.totals,book.eventCount=totals,count
    book.raw[a.id],book.records[a.id]=a,r
    book.views={}
    return r
end
local methods={}
local function load(scope,snapshot,tick)
    if not text(scope) then return nil,"SCOPE" end
    local b=setmetatable({scope=scope,records={},raw={},views={},seen={},eventCount=0,
        totals={cost=0,expense=0,received=0,held=0,whole=0,fraction=0}},{__index=methods})
    if snapshot==nil then return b end
    if type(snapshot)~="table" or snapshot.character~=scope then return nil,"SCOPE" end
    if snapshot.schema~=1 and snapshot.schema~=2 then return nil,"SCHEMA" end
    shape(snapshot,"schema character records")
    dense(snapshot.records,L.limit,tick)
    for i,a in ipairs(snapshot.records) do
        if tick then tick() end
        if snapshot.schema==1 then
            -- Initial import format had only confirmed purchase roots.
            assert(not a.events and not a.source and not a.fraction)
            local root={}
            for k,v in pairs(a) do root[k]=v end
            root.events,root.source,root.fraction={},"Manually confirmed",0
            a=root
        end
        local r=validateRecord(a,i,tick)
        commit(b,copy(a),r)
    end
    return b
end
function L.open(scope,snapshot)
    local ok,b,why=pcall(load,scope,snapshot)
    if not ok then return nil,"DAMAGED" end
    return b,why
end

-- Transfer read-only ownership of the input for the duration of the job.
-- Only a completely validated book can escape this coroutine.
function L.beginLoad(scope,snapshot,clock,now)
    if type(clock)~="function" or not M.valid(now) then return nil,"CONTEXT" end
    local thread,deadline,left
    local function tick()
        if left<=0 or clock()>=deadline then coroutine.yield() end
        left=left-1
    end
    thread=coroutine.create(function()
        local book,why=load(scope,snapshot,tick)
        if not book then return nil,why end
        book:history(now,30,"all",{tick=tick})
        return book
    end)
    local job={}
    function job:cancel() thread=nil end
    function job:step()
        if not thread then return nil,"CLOSED" end
        deadline,left=clock()+0.003,64
        local ok,out,why=coroutine.resume(thread)
        if not ok then thread=nil return nil,"DAMAGED" end
        if coroutine.status(thread)=="dead" then thread=nil return out,why end
        return false
    end
    return job
end
function methods:snapshot()
    return {schema=2,character=self.scope,records=copy(self.raw)}
end
function methods:post(id,revision,e)
    local r=self.records[id]
    if not r or r.removed or r.revision~=revision then return nil,"STALE" end
    if revision>=L.eventLimit or self.eventCount>=L.totalLimit then return nil,"LIMIT" end
    local ok,result=pcall(function()
        local a=copy(self.raw[id])
        validateEvent(e,revision==0 and a.at or a.events[revision].at)
        a.events[revision+1]=copy(e)
        return commit(self,a,replay(a))
    end)
    if ok then return result end
    return nil,"INVALID"
end

-- Only a selected, published recommendation can supply identity and projection.
local function prepare(self,scan,choice,live)
    if self.owner and self.owner~=scan then return nil,"SCOPE" end
    local model=scan.model
    if not model or not model:available() or not choice then return nil,"STALE" end
    if #self.raw>=L.limit then return nil,"LIMIT" end
    local row,o
    if choice.index then
        for _,entry in ipairs(model[choice.strategy] or {}) do
            if entry==choice then row=scan.results[choice.index] o=model:detail(choice) break end
        end
    else
        for _,plan in pairs(model.plans) do
            for _,pick in ipairs(plan.picks) do if pick==choice then o=pick break end end
        end
        if o then
            for _,v in ipairs(scan.results) do if v.id==o.id then row=v break end end
        end
    end
    if not row or not row.id or not o or not o.confirmed or not model:available() then return nil,"UNVERIFIED" end
    if self.seen[row.id] then return nil,"DUPLICATE" end
    local k=row.key
    local numerator=o.projection and o.projection.profitNumerator
    if live and (type(row.source)~="table" or o.strategy~="VENDOR" or row.quantity~=1) then return nil,"SCOPE" end
    -- Copy only the selected recommendation. Never retain a cache, link or
    -- actionable result past invalidation. Confirmation is an independent attestation.
    local listing,itemID,name,exit=row.id,k.itemID,o.name or "Unknown item",o.strategy
    local variant={level=k.level,suffix=k.suffix,species=k.species}
    local whole=o.whole or (numerator and math.floor(numerator/10000)) or o.profit
    local fraction=o.fraction or (numerator and numerator%10000) or 0
    return function(at,quantity,cost,strategy)
        if live and quantity~=1 then return nil,"QUANTITY" end
        if #self.raw>=L.limit then return nil,"LIMIT" end
        if self.seen[listing] then return nil,"DUPLICATE" end
        local a={id=#self.raw+1,listing=listing,itemID=itemID,name=name,variant=variant,
            at=at,quantity=quantity,cost=cost,whole=whole,fraction=fraction,
            recommended=exit,strategy=strategy,source="Manually confirmed",events={}}
        local ok,r=pcall(function() return commit(self,a,validateRecord(a,a.id)) end)
        if ok then return r end
        return nil,"INVALID"
    end
end
function methods:receipt(scan,choice)
    return prepare(self,scan,choice,true)
end
function methods:purchase(scan,choice,at,quantity,cost,strategy)
    local save,why=prepare(self,scan,choice,false)
    if not save then return nil,why end
    return save(at,quantity,cost,strategy)
end
L.methods=methods

-- Explicit recovery only. Keep the rejected input intact for investigation.
-- Never silently replace a different character, newer schema or healthy data.
function L.recover(scope,damaged,backup)
    local current,why=L.open(scope,damaged)
    if current or why~="DAMAGED" or backup==nil then return nil,"RECOVERY_REFUSED" end
    local restored,reason=L.open(scope,backup)
    if not restored then return nil,reason end
    return restored,"BACKUP_RESTORED"
end
