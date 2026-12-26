local _,G=...
G.design={
    colors={base="#141516",surface="#1D1E20",raised="#26282A",border="#3A3936",
        gold="#D6B36C",ink="#151412",text="#F0EDE6",muted="#B0B0AE",positive="#89D0A3",
        negative="#F18B86",warning="#E3B66F",hover="#303033",selected="#373125",
        disabled="#858684",tooltip="#101112",track="#212224",thumb="#82755E"},
    fonts={brand=22,title=18,body=14,small=12,number=20},
    spacing={4,8,12,16,24},border=1,radius=6,icon=30,scroll=6,button=32,
    desktop={width=1160,height=702,rail=338,row=44,visible=10},
    compact={width=1000,height=624,rail=300,row=39,visible=9},
    tabs={"Opportunities","Investments","History"},
    categories={"all","VENDOR","MARKET","DISENCHANT"},
    labels={all="All",VENDOR="Vendor",MARKET="Market",DISENCHANT="Disenchant"},
    sorts={"profit","roi","cost","capital","risk","confidence"},
    actions={"Confirm sale","Record expense","Confirm disenchant outcome","Record partial sale",
        "Change exit strategy","Correct investment","Remove with confirmation"}
}
local D=G.design
-- Immutable paint tokens interpreted by the isolated frame host.
function D.paint(id,style,clickable)
    local c=D.colors
    local cell=id:match("^cell")
    local bg=({surface=c.surface,selected=c.selected,raised=c.raised,base=c.base})[style]
    local fg=bg and (style=="selected" and c.gold or c.text) or c[style]
    if cell and not bg then bg=c.surface end
    if style=="gold" and clickable then bg,fg=c.gold,c.ink end
    local size=id=="brand" and D.fonts.brand or (cell and D.fonts.small or D.fonts.body)
    if id=="line150" then size=D.fonts.title end
    if id=="line194" and style=="positive" then size=D.fonts.title end
    if id=="status" or id:match("^head") then size=D.fonts.small end
    return {background=bg,color=fg,size=size,
        hover=clickable and c.hover,tooltip=c.tooltip,border=c.border,radius=cell and 0 or D.radius,
        inset=cell and 4 or 8,align=cell and "left" or (clickable and "center" or "left")}
end
