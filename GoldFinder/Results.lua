local _,G=...
local fields={index=1,strategy=2,profit=3,capital=4,cost=5,quantity=6,roi=7,
    riskOrder=8,confidence=9,itemID=10,listingID=11,confirmed=12,actionable=13,name=14,lootConfidence=15}
local summary={__index=function(t,k)
    local i=fields[k]
    if i then return t[i] end
end}

-- The scan owns one ordered list and three lists of references.
function G.results(rows,ports,budget,prefs,valid)
    local model={all={},VENDOR={},MARKET={},DISENCHANT={},cache={}}
    function model:available() return valid() end
    model.ranked=model.all
    function model:add(o,index)
        self.all[#self.all+1]=setmetatable({index,o.strategy,o.profit,o.capital,o.cost,
            o.quantity,o.roi,o.riskOrder,o.confidence,o.itemID,o.listingID,o.confirmed,o.actionable,o.name,o.lootConfidence},summary)
    end
    function model:prepare(work)
        work.stage("sort")
        G.opportunity.rank(self.all,prefs,work)
        work.stage("prepare")
        for _,o in ipairs(self.all) do
            work.tick()
            local list=self[o.strategy]
            list[#list+1]=o
        end
    end
    function model:page(category,first,widgets)
        if not valid() then return nil,"STALE" end
        local list=category=="all" and self.all or
            ((category=="VENDOR" or category=="MARKET" or category=="DISENCHANT") and self[category])
        if not list or not G.money.valid(first) or first<1 or #widgets>24 then return nil,"RANGE" end
        for i,w in ipairs(widgets) do w:bind(list[first+i-1]) end
        return #list
    end
    local last,detail,group
    function model:detail(o)
        if not valid() then return nil,"STALE" end
        if last==o then return detail,group end
        local r=rows[o.index]
        if not r then return nil,"STALE" end
        local full=G.compare({r},ports,budget,prefs,ports.context)
        if not valid() then return nil,"STALE" end
        for _,d in ipairs(full.ranked) do
            if d.strategy==o.strategy then
                d.index,d.opportunityID=o.index,d.strategy.."/"..string.format("%d",o.index)
                for key in pairs(fields) do
                    if d[key]~=o[key] then return nil,"CHANGED" end
                end
                last,detail,group=o,d,full.groups[r.id]
                return d,group
            end
        end
        return nil,"CHANGED"
    end
    return model
end
