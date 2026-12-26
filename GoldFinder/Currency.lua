local _, G = ...
local M = { max = 9007199254740991 }
G.money = M

function M.valid(n)
    return type(n) == "number" and n >= 0 and n <= M.max and n == math.floor(n)
end

function M.parse(s)
    if type(s) ~= "string" or not s:match("^%d+$") or #s > 16 then return nil end
    local n = tonumber(s, 10)
    if M.valid(n) then return n end
end

function M.copper(g, s, c)
    if not (M.valid(g) and M.valid(s) and M.valid(c)) then return nil end
    if s >= 100 or c >= 100 or g > math.floor(M.max / 10000) then return nil end
    local n = g * 10000 + s * 100 + c
    if M.valid(n) then return n end
end

function M.format(n)
    if not M.valid(n) then return "Unavailable" end
    if n==0 then return "0" end
    local g,s,c=math.floor(n/10000),math.floor(n/100)%100,math.floor(n%100)
    local text=g>0 and string.format("%.0fg",g) or ""
    if s>0 then text=text..(text~="" and " " or "")..s.."s" end
    if c>0 then text=text..(text~="" and " " or "")..c.."c" end
    return text
end

function M.profit(proceeds, cost)
    if M.valid(proceeds) and M.valid(cost) then return proceeds - cost end
end

function M.roi(proceeds, cost)
    local profit = M.profit(proceeds, cost)
    if profit and cost > 0 then return (profit / cost) * 100 end
end

function M.multiply(a, b)
    if not M.valid(a) or not M.valid(b) then return nil end
    if b == 0 then return 0 end
    if a > math.floor(M.max / b) then return nil end
    local n = a * b
    if M.valid(n) then return n end
end


-- Only the three child edit boxes accept user input. The group exchanges
-- canonical copper text with the existing financial controllers.
function M.denominations(g,s,c)
    if type(s)~="string" or type(c)~="string" or #s>2 or #c>2 then return nil end
    return M.copper(M.parse(g),M.parse(s),M.parse(c))
end

function M.entry(group,create)
    local fields={}
    for i,label in ipairs({"G","S","C"}) do
        local f=create(i,label)
        fields[i]=f
        if i>1 then
            f:SetScript("OnEditFocusLost",function()
                local v=M.parse(f:GetText())
                if v and v<100 and #f:GetText()<=2 then f:SetText(string.format("%02d",v)) end
            end)
        end
    end
    function group:SetText(text)
        local n=M.parse(text)
        fields[1]:SetText(n and string.format("%.0f",math.floor(n/10000)) or "")
        fields[2]:SetText(n and string.format("%02d",math.floor(n/100)%100) or "")
        fields[3]:SetText(n and string.format("%02d",n%100) or "")
    end
    function group:GetText()
        local g,s,c=fields[1]:GetText(),fields[2]:GetText(),fields[3]:GetText()
        if g=="" and s=="" and c=="" then return "" end
        local n=M.denominations(g,s,c)
        return n and string.format("%.0f",n) or nil
    end
    return group
end
