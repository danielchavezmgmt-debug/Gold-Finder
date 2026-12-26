local _,G=...
-- Reserved passive input only. No native provider, dispatch or ledger mutation.
G.evidence={enabled=false,kinds={purchase=true,sale=true,disenchant=true,expense=true},
    verified="Automatically verified"}
function G.evidence.review(book,e,accepted)
    if type(e)~="table" or not G.evidence.kinds[e.kind] then return "UNSUPPORTED" end
    if not G.money.valid(e.eventID) or e.eventID==0 or e.character~=book.scope then
        return "CONFIRMATION_REQUIRED"
    end
    if accepted and accepted[e.eventID] then return "DUPLICATE" end
    local id=book.seen[e.listing]
    if e.kind=="purchase" and id then return "DUPLICATE" end
    if e.reliable~=true or not G.money.valid(e.listing) or e.listing==0 or
        (e.kind~="purchase" and (not id or id~=e.investment or book.records[id].completed)) then
        return "CONFIRMATION_REQUIRED"
    end
    local function positive(n) return G.money.valid(n) and n>0 end
    if not positive(e.at) or not positive(e.itemID) or
        (e.kind~="expense" and not positive(e.quantity)) then return "CONFIRMATION_REQUIRED" end
    if e.kind=="purchase" then
        if not e.matchedRecommendation or not positive(e.amount) then return "CONFIRMATION_REQUIRED" end
    else
        local r=book.records[id]
        if e.itemID~=r.itemID or e.at<r.at or (e.kind~="expense" and e.quantity>r.left) then
            return "CONFIRMATION_REQUIRED"
        end
    end
    if e.kind=="disenchant" then
        if type(e.drops)~="table" or #e.drops<1 or #e.drops>16 then return "CONFIRMATION_REQUIRED" end
        for _,d in ipairs(e.drops) do
            if type(d)~="table" or not positive(d.itemID) or not positive(d.quantity) then
                return "CONFIRMATION_REQUIRED"
            end
        end
    elseif not G.money.valid(e.amount) then return "CONFIRMATION_REQUIRED" end
    return "DISABLED"
end
