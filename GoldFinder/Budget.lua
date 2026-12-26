local _,G=...
local function allocate(c)
    if c.work then c.work.stage("generate") end
    local groups,err=G.alternatives(c)
    if not groups then return nil,err end
    if c.work then c.work:prepare() end
    local plans={}
    for _,mode in ipairs({"funded","extended","vendor"}) do
        local b=c.budget
        if mode=="funded" or (mode=="vendor" and c.prefs.vendor) or
            (mode=="extended" and b.limit>b.available) then
            if c.cancelled and c.cancelled() then return nil,"CANCELLED" end
            if c.work then c.work.stage("optimize") end
            local s,reason=G.optimize(groups,mode=="extended" and b.limit or b.funded,mode=="vendor",c.cancelled,c.work)
            if not s then return nil,reason end
            if c.work then c.work.stage("validate") end
            local plan,why=G.validatePortfolio(c,s,mode)
            if not plan then return nil,why end
            plans[mode]=plan
        end
    end
    if c.cancelled and c.cancelled() then return nil,"CANCELLED" end
    return plans
end
G.solveBatch=allocate
function G.allocate(c)
    local ok,result,reason=pcall(allocate,c)
    if not ok then return nil,"INVALID_INPUT" end
    return result,reason
end
