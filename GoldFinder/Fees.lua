local _, G = ...
local F, M = {}, G.money
G.fees = F

-- Fixed per posting, in copper. There is no default regional schedule.
function F.valid(s)
    return type(s)=="table" and s.synthetic==true and M.valid(s.bps) and s.bps<10000
        and M.valid(s.deposit) and M.valid(s.refund) and s.refund<=s.deposit
        and M.valid(s.other) and M.valid(s.relist) and M.valid(s.hours) and s.hours>0
end

-- Split before multiplying, so even the largest supported gross stays exact.
function F.commission(gross,bps)
    if not M.valid(gross) or not M.valid(bps) or bps>=10000 then return nil end
    return math.floor(gross/10000)*bps + math.ceil((gross%10000)*bps/10000)
end

local function sale(s,cost,q,price,failures)
    if not F.valid(s) or not M.valid(failures) or not M.valid(cost)
        or not M.valid(q) or q==0 or not M.valid(price) or price==0 then return nil end
    local gross=M.multiply(q,price)
    local retries=M.multiply(failures,s.deposit+s.relist)
    if not gross or not retries then return nil end
    local spent=s.other+retries
    local capital=cost+spent+s.deposit
    local nonrefundable=spent+(s.deposit-s.refund)
    local cut=F.commission(gross,s.bps)
    local fees=cut+nonrefundable
    if not M.valid(capital) or not M.valid(fees) or fees-gross > M.max-cost then return nil end
    return {gross=gross,commission=cut,nonrefundable=nonrefundable,fees=fees,
        deposit=s.deposit,refund=s.refund,capital=capital,net=gross-fees,
        profit=gross-fees-cost,unit=price,failures=failures,hours=s.hours}
end

-- Smallest uniform unit price covering acquisition and unrecovered costs.
function F.breakEven(s,cost,q)
    if not F.valid(s) or not M.valid(cost) or cost==0 or not M.valid(q) or q==0 then return nil end
    local target=cost+s.other+(s.deposit-s.refund)
    if not M.valid(target) then return nil end
    local keep=10000-s.bps
    local major=M.multiply(math.floor(target/keep),10000)
    if not major then return nil end
    local gross=major+math.ceil((target%keep)*10000/keep)
    if not M.valid(gross) then return nil end
    local price=math.ceil(gross/q)
    if M.multiply(q,price) then return price end
end

function F.quote(s,cost,q,price,failures)
    if cost==0 then return nil end
    return sale(s,cost,q,price,failures)
end

-- Material posting excludes equipment acquisition, charged once per outcome.
function F.posting(s,q,price,failures)
    return sale(s,0,q,price,failures)
end
