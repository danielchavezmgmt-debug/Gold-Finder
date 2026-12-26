local _,G=...
local function better(a,b)
    if a.whole~=b.whole then return a.whole>b.whole end
    if a.fraction~=b.fraction then return a.fraction>b.fraction end
    if a.capital~=b.capital then return a.capital<b.capital end
    if a.risk~=b.risk then return a.risk<b.risk end
    if a.id~=b.id then return a.id<b.id end
    if a.strategy~=b.strategy then return a.strategy<b.strategy end
    return a.quantity<b.quantity
end

-- Exact multiple-choice traversal with a hard node ceiling. Larger batches
-- compare two feasible constructions without recursively visiting groups.
function G.optimize(groups,cap,vendor,cancel,work)
    if not G.money.valid(cap) then return nil,"INVALID_INPUT" end
    local tick=work and work.tick
    local choices,flat={},{}
    local visited,pruned,upper=0,0,0
    for _,group in ipairs(groups) do
        if cancel and cancel() then return nil,"CANCELLED" end
        local list,maximum=#choices<=16 and {} or nil,0
        for _,a in ipairs(group) do
            if tick then tick() end
            if work and not work.orders then flat[#flat+1]=a end
            if a.capital<=cap and (not vendor or a.strategy=="VENDOR") then
                if list then list[#list+1]=a end
                if not work then flat[#flat+1]=a end
                maximum=math.max(maximum,a.whole+(a.fraction>0 and 1 or 0))
            else pruned=pruned+1 end
        end
        if maximum>0 then
            if maximum>G.money.max-upper then return nil,"RESOURCE_LIMIT" end
            upper=upper+maximum
            if list then choices[#choices+1]=list end
        end
    end
    local best={whole=0,fraction=0,capital=0,risk=0,id=0,strategy="",quantity=0,picks={}}
    local used,path={},{}
    local w,f,k,r=0,0,0,0
    local function take(a)
        if used[a.id] or a.capital>cap-k then return false end
        for _,key in ipairs(a.locks) do if used[key] then return false end end
        for _,key in ipairs(a.locks) do used[key]=true end
        used[a.id]=true
        path[#path+1]=a
        local sum=f+a.fraction
        w,f,k,r=w+a.whole+math.floor(sum/10000),sum%10000,k+a.capital,r+a.risk
        return true
    end
    local function save()
        local candidate={whole=w,fraction=f,capital=k,risk=r,id=0,strategy="",quantity=0}
        if better(candidate,best) then
            best=candidate
            best.picks={}
            for i,a in ipairs(path) do
                if tick then tick() end
                best.picks[i]=a
            end
        end
    end
    -- Compare the two common numerical keys directly on dense search
    -- candidates. All remaining ties use the shared canonical comparator.
    local function denseBetter(a,b)
        if a[8]~=b[8] then return a[8]>b[8] end
        if a[9]~=b[9] then return a[9]>b[9] end
        return better(a,b)
    end
    local function denseDensity(a,b)
        local x,y=(a[8]+a[9]/10000)/a[7],(b[8]+b[9]/10000)/b[7]
        if x==y then return denseBetter(a,b) end
        return x>y
    end
    local function greedy(work,order,slot,flat)
        local sorted=flat
        if work then
            work.orders=work.orders or {}
            sorted=work.orders[slot]
            if not sorted then
                sorted=flat
                if slot==1 then
                    sorted={}
                    for i,a in ipairs(flat) do
                        tick()
                        sorted[i]=a
                    end
                end
                if work.output then order=slot==1 and denseBetter or denseDensity end
                G.order(sorted,work,order)
                work.orders[slot]=sorted
            end
        else table.sort(flat,order) end
        for _,a in ipairs(sorted) do
            if tick then tick() end
            if cancel and cancel() then return false end
            if a.capital<=cap and (not vendor or a.strategy=="VENDOR") then
                visited=visited+1
                take(a)
            end
        end
        save()
        used,path,w,f,k,r={},{},0,0,0,0
        return true
    end
    local truncated=#choices>16
    local stopped=false
    local function visit(i)
        if tick then tick() end
        if cancel and cancel() then stopped=true return end
        visited=visited+1
        if visited>60000 then truncated=true return end
        if not choices[i] then save() return end
        for _,a in ipairs(choices[i]) do
            if tick then tick() end
            local x,y,z,t=w,f,k,r
            if take(a) then
                visit(i+1)
                w,f,k,r=x,y,z,t
                used[a.id],path[#path]=nil,nil
                for _,key in ipairs(a.locks) do used[key]=nil end
            end
            if truncated or stopped then return end
        end
        visit(i+1)
    end
    if not truncated then
        for _,list in ipairs(choices) do G.order(list,work,better) end
        visit(1)
    end
    if stopped then return nil,"CANCELLED" end
    if truncated then
        local function density(a,b)
            local x,y=(a.whole+a.fraction/10000)/a.capital,(b.whole+b.fraction/10000)/b.capital
            if x==y then return better(a,b) end
            return x>y
        end
        if not greedy(work,better,1,flat) or not greedy(work,density,2,flat) then return nil,"CANCELLED" end
    end
    best.status=#choices==0 and "NO_ELIGIBLE_OPPORTUNITIES" or
        (truncated and "FEASIBLE_APPROXIMATION" or "EXACT_OPTIMAL")
    best.upper,best.states,best.pruned=upper,visited,pruned
    local result=best
    best,used,path,choices=nil,nil,nil,nil
    return result
end
