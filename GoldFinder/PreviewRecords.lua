local _,G=...
-- Temporary examples only. Money is copper. Partial rows carry an explicit remaining basis.
function G.examples()
    local names={"Sunflare Opal","Ironwood Axe","Moonsilk Cowl","Verdant Shard","Dusksteel Edge",
        "Amber Loop","Frostbloom","Cinder Crystal","Skyguard Helm","Nightfall Band","Kingsfoil","Azure Pendant"}
    local states={"Awaiting vendor sale","Awaiting Auction House listing","Listed on Auction House",
        "Awaiting disenchant","Materials awaiting sale","Partially completed","Confirmation required"}
    local s={"VENDOR","MARKET","MARKET","DISENCHANT","DISENCHANT","MARKET","VENDOR"}
    local active,history={},{}
    for i,status in ipairs(states) do
        local cost=20000+i*3000
        local basis=i==6 and cost/2 or cost
        local proceeds=i~=7 and basis+12000-i*900 or nil
        active[i]={name=names[i],status=status,strategy=s[i],quantity=4,left=i==6 and 2 or 4,
            cost=cost,basis=basis,expense=i*75,proceeds=proceeds,icon=i}
    end
    for i,profit in ipairs({35800,-7200,14700,9600,18540,-2150,36300,8400,7700,-3400,28750,5500}) do
        local cost=25400+i*1050
        history[i]={name=names[i],icon=i,age=({0,1,2,3,6,7,11,19,28,30,55,72})[i],
            strategy=s[(i-1)%7+1],cost=cost,net=cost+profit,projection=13000+800*i,
            source="Manually confirmed"}
    end
    return {active=active,history=history,names=names}
end

function G.activeTotals(rows)
    local t={count=#rows,basis=0,expense=0,proceeds=0,profit=0,unknown=0}
    for _,r in ipairs(rows) do
        t.basis=t.basis+r.basis
        t.expense=t.expense+r.expense
        if r.proceeds then
            t.proceeds=t.proceeds+r.proceeds
            t.profit=t.profit+r.proceeds-r.basis-r.expense
        else t.unknown=t.unknown+1 end
    end
    return t
end

function G.historyTotals(rows,period,category)
    local t={cost=0,net=0,projection=0,wins=0,profit=0,lifetime=0,rows={},
        by={VENDOR=0,MARKET=0,DISENCHANT=0}}
    for _,r in ipairs(rows) do
        local profit=r.net-r.cost
        t.lifetime=t.lifetime+profit
        if (period==0 or r.age<period) and (category=="all" or category==r.strategy) then
            t.rows[#t.rows+1]=r
            t.cost,t.net,t.projection=t.cost+r.cost,t.net+r.net,t.projection+r.projection
            t.profit=t.profit+profit
            t.by[r.strategy]=t.by[r.strategy]+profit
            if profit>0 then t.wins=t.wins+1 end
            if not t.best or profit>t.best.net-t.best.cost then t.best=r end
        end
    end
    if t.cost>0 then t.roi=t.profit*100/t.cost t.rate=t.wins*100/#t.rows end
    return t
end
