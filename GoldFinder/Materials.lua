local _,G=...
local P,F=G.pricing,G.fees
local A={}
G.materials=A

function A.key(id)
    return G.itemKey({key={itemID=id}})
end

-- Shared by exact material and quantity within one synthetic evaluation.
function A.quote(drop,ports,ctx,cache)
    local key=A.key(drop.itemID)
    local q=drop.quantity
    local bySize=cache.quotes[key]
    if not bySize then bySize={} cache.quotes[key]=bySize end
    if bySize[q] then return bySize[q] end
    local fees=ctx.materialFees[key]
    if not F.valid(fees) then return nil,"MATERIAL_FEES" end
    local e=P.get(cache.books,ports,key,ctx,nil)
    if not e or e.confidence=="INSUFFICIENT_DATA" then return nil,"MATERIAL_PRICE" end
    if q>e.limit then return nil,"MATERIAL_DEPTH" end
    local price=P.discount(e.anchor,95-math.min(q-1,20))
    if price<1 then return nil,"MATERIAL_PRICE" end
    local successful=F.posting(fees,q,price,0)
    local relist=F.posting(fees,q,price,1)
    if not successful or not relist then return nil,"OVERFLOW" end
    local item={itemID=drop.itemID,key=key,name=e.name,quantity=q,unit=price,pricing=e,
        sale=successful,relist=relist,failedCost=fees.deposit+fees.other}
    bySize[q]=item
    return item
end
