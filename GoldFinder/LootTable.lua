local _,G=...
local L={mass=10000,maxUnits=32}
G.loot=L
local valid=G.money.valid
local function text(s) return type(s)=="string" and #s>0 and #s<=160 end
local function size(list,limit)
    if type(list)~="table" then return nil end
    local count=0
    for k in pairs(list) do
        count=count+1
        if not valid(k) or k<1 or k>limit or count>limit then return nil end
    end
    if count==#list then return count end
end

function L.lookup(row)
    local key=G.itemKey(row)
    if key and valid(row.quantity) and row.quantity>=1 and row.quantity<=L.maxUnits then
        return key.."/"..string.format("%d",row.quantity)
    end
end

-- Each branch describes the complete lot, never a per-unit roll.
function L.validate(d,row,ctx)
    if type(d)~="table" then return nil,"MISSING_LOOT" end
    if d.synthetic~=true or d.verified~=true or d.complete~=true or not text(d.source)
        or not text(d.version) or not text(d.id) or not text(d.name)
        or not text(d.ruleset) or d.ruleset~=ctx.ruleset or row.ruleset~=d.ruleset
        or not L.lookup(row) or d.identity~=G.itemKey(row) or d.itemID~=row.key.itemID
        or not valid(d.quality) or not valid(d.level) or d.level<1
        or (row.key.level~=nil and row.key.level~=d.level)
        or not text(d.category) or d.equipment~=true or d.units~=row.quantity
        or d.scope~="JOINT_LOT" or not valid(d.extra)
        or (d.confidence~="HIGH" and d.confidence~="MODERATE" and d.confidence~="LOW")
        then return nil,"LOOT_SCOPE" end
    if d.allowed==false or d.exception=="DENY" then return nil,"NOT_DISENCHANTABLE" end
    if d.allowed~=true or d.exception~="CLEAR" then return nil,"UNKNOWN_DISENCHANTABILITY" end
    if d.profession~="Enchanting" or not valid(d.skill)
        or (d.specialization~=false and not text(d.specialization)) then return nil,"UNKNOWN_REQUIREMENT" end
    local n=size(d.outcomes,32)
    if not n or n==0 then return nil,"OUTCOME_LIMIT" end
    local mass,ids,baskets=0,{},{}
    for _,o in ipairs(d.outcomes) do
        if type(o)~="table" or not text(o.id) or ids[o.id] then return nil,"OUTCOME_ID" end
        ids[o.id]=true
        if not valid(o.weight) or o.weight<1 or o.weight>L.mass then return nil,"PROBABILITY" end
        mass=mass+o.weight
        local count=size(o.drops,8)
        if not count or (count==0 and o.empty~=true) or (count>0 and o.empty~=nil and o.empty~=false)
            then return nil,"DROPS" end
        local parts,seen={},{}
        for i,t in ipairs(o.drops) do
            if type(t)~="table" or not valid(t.itemID) or t.itemID==0 or t.itemID==d.itemID
                or seen[t.itemID] or not valid(t.quantity) or t.quantity<1 or t.quantity>64
                then return nil,"MATERIAL" end
            -- Only exact ID-only material types with explicit counts are supported.
            for k in pairs(t) do
                if k~="itemID" and k~="quantity" then return nil,"MATERIAL_FORMAT" end
            end
            seen[t.itemID]=true
            parts[i]=string.format("%.0f=%d",t.itemID,t.quantity)
        end
        table.sort(parts)
        local signature=""
        for _,part in ipairs(parts) do signature=signature.."|"..part end
        if baskets[signature] then return nil,"DUPLICATE_BASKET" end
        baskets[signature]=true
    end
    if mass~=L.mass then return nil,"MASS" end
    return d
end
