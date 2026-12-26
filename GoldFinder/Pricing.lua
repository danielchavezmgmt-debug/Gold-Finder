local _, G = ...
local P,M={},G.money
G.pricing=P
local function text(s) return type(s)=="string" and #s>0 end
local function pos(n) return M.valid(n) and n>0 end
local function bounded(a)
    if type(a)~="table" then return false end
    local n=0
    for i in pairs(a) do
        n=n+1
        if n>128 or not pos(i) or i>128 then return false end
    end
    return n==#a
end

-- One period contributes one asking floor. An origin is shared by all mirrors.
local function valid(r,key,ctx)
    return type(r)=="table" and r.identity==key and r.ruleset==ctx.ruleset
        and text(r.source) and text(r.origin) and pos(r.listingID)
        and r.method=="ASK" and r.complete==true and M.valid(r.time) and r.time<=ctx.now
        and pos(r.unit) and pos(r.quantity) and (r.quality=="verified" or r.quality=="weak")
end

function P.median(a)
    if #a==0 then return nil end
    table.sort(a)
    local i=math.floor((#a+1)/2)
    if #a%2==1 then return a[i] end
    return a[i]+math.floor((a[i+1]-a[i])/2)
end

function P.load(ports,key,ctx)
    local b=ports.market:price(key)
    local h=ports.history:observations(key)
    if type(b)~="table" or b.synthetic~=true or b.identity~=key or b.ruleset~=ctx.ruleset
        or (b.name~=nil and not text(b.name)) or not text(ctx.ruleset) or not M.valid(ctx.now) or not pos(b.cap) or b.cap>64
        or not bounded(b.rows) or not bounded(h) then return nil end
    local ids={}
    for _,list in ipairs({b.rows,h}) do
        for _,r in ipairs(list) do
            if type(r)=="table" and pos(r.listingID) then ids[r.listingID]=true end
        end
    end
    return {book=b,history=h,ids=ids,identity=key}
end

function P.aggregate(data,ctx,exclude)
    local b,key=data.book,data.identity
    local e={depth=0,age=0,latest=721,outliers=0,recent=0,origins={},sources={},
        identity=key,ruleset=ctx.ruleset,method="ASK",name=b.name}
    local current,largest,origin,stamp={},0
    for _,r in ipairs(b.rows) do
        if not valid(r,key,ctx) or ctx.now-r.time>120 then return nil end
        if origin and (origin~=r.origin or stamp~=r.time) then return nil end
        origin,stamp=r.origin,r.time
        local prior=current[r.listingID]
        if prior and (prior.unit~=r.unit or prior.quantity~=r.quantity) then return nil end
        if r.listingID~=exclude and not prior then
            current[r.listingID]=r
            e.current=math.min(e.current or r.unit,r.unit)
            e.depth=e.depth+r.quantity
            if not M.valid(e.depth) then return nil end
            largest=math.max(largest,r.quantity)
            e.age=ctx.now-r.time
            e.sources[r.source]=true
            if r.quality=="weak" then e.uncertain=true end
        end
    end
    if e.depth<2 then return nil end
    e.share=largest/e.depth
    e.origins[origin]=true
    local periods,seen,unique={},{},{}
    for _,r in ipairs(data.history) do
        if valid(r,key,ctx) and r.origin~=origin and r.listingID~=exclude
            and not current[r.listingID] then
            local age=ctx.now-r.time
            if age<=720 and math.floor(r.time/24)<math.floor(ctx.now/24) then
                local day=math.floor(r.time/24)
                if seen[r.origin] and seen[r.origin]~=day then return nil end
                seen[r.origin]=day
                local d=unique[r.listingID]
                if d and (d.unit~=r.unit or d.quantity~=r.quantity) then return nil end
                if not d or r.time<d.time then unique[r.listingID]=r end
                if r.quality=="weak" then e.uncertain=true end
                e.sources[r.source]=true
                e.origins[r.origin]=true
            end
        end
    end
    for _,r in pairs(unique) do
        local day=math.floor(r.time/24)
        local d=periods[day]
        if not d or r.unit<d.unit or (r.unit==d.unit and r.time<d.time) then periods[day]=r end
    end
    return P.periods(e,periods,ctx,b.cap)
end

-- Input periods are independent daily asking floors. Times in hours.
function P.periods(e,periods,ctx,cap)
    local prices,recent,dev={},{},{}
    for _,r in pairs(periods) do
        local age=ctx.now-r.time
        e.latest=math.min(e.latest,age)
        prices[#prices+1]=r.unit
        if age<=72 then recent[#recent+1]=r.unit end
    end
    e.samples,e.recent=#prices,#recent
    if e.samples<2 or e.recent==0 then return nil end
    e.median=P.median(prices)
    e.recentMedian=P.median(recent)
    for _,price in ipairs(prices) do
        dev[#dev+1]=math.abs(price-e.median)
        if price/e.median>2 or price/e.median<0.5 then e.outliers=e.outliers+1 end
    end
    e.dispersion=P.median(dev)/e.median
    -- With two periods the upper observation alone could inflate their midpoint.
    e.anchor=math.min(e.current,e.median,e.recentMedian,prices[#prices-1])
    e.limit=math.min(cap,math.floor(e.depth/2))
    e.confidence=G.confidence(e)
    return e
end

-- No durable state. Cache the common book, recompute only on actual ID overlap.
function P.get(cache,ports,key,ctx,id)
    if not key then return nil end
    local data=cache[key]
    if data==nil then
        data=P.load(ports,key,ctx) or false
        cache[key]=data
    end
    if not data or (not id and data.book.independent~=true) then return nil end
    if id and data.ids[id] then return P.aggregate(data,ctx,id) end
    if data.common==nil then data.common=P.aggregate(data,ctx,nil) or false end
    return data.common or nil
end

function P.discount(price,percent)
    return math.floor(price/100)*percent + math.floor((price%100)*percent/100)
end

