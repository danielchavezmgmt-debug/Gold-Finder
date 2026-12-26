local _,G=...
-- Bound native sort calls and yield between merge blocks. All financial
-- comparators include stable identity tie breakers.
function G.order(list,work,less)
    if not work then return table.sort(list,less) end
    local tick,n,width=work.tick,#list,128
    local sorted=true
    for i=2,n do
        if i%32==0 then tick() end
        if less(list[i],list[i-1]) then sorted=false break end
    end
    if sorted then return end
    local tmp,run={},{}
    for first=1,n,width do
        tick(true)
        for i=#run,math.min(first+width-1,n)-first+2,-1 do run[i]=nil end
        for i=first,math.min(first+width-1,n) do run[i-first+1]=list[i] end
        table.sort(run,less)
        for i,v in ipairs(run) do list[first+i-1]=v end
    end
    local src,dst=list,tmp
    while width<n do
        for first=1,n,2*width do
            local mid,last=math.min(first+width,n+1),math.min(first+2*width-1,n)
            local l,r=first,mid
            for i=first,last do
                if i%32==1 then tick() end
                if r>last or (l<mid and not less(src[r],src[l])) then
                    dst[i],l=src[l],l+1
                else dst[i],r=src[r],r+1 end
            end
        end
        src,dst,width=dst,src,width*2
    end
    if src~=list then
        for i=1,n do
            if i%32==1 then tick() end
            list[i]=src[i]
        end
    end
end
