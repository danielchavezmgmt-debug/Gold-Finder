local _, G = ...
function G.confidence(e)
    if e.samples<2 or e.depth<2 or e.recent==0 then return "INSUFFICIENT_DATA" end
    if e.samples<4 or e.age>60 or e.latest>48 or e.dispersion>0.20
        or e.depth<6 or e.share>0.75 or e.uncertain or e.outliers>0
        or e.current/e.median>1.5 or e.current/e.median<0.6 then return "LOW" end
    if e.samples>=6 and e.recent>=2 and e.latest<=24 and e.age<=12
        and e.dispersion<=0.10 and e.depth>=12 and e.share<=0.5
        and e.current/e.median<=1.2 and e.current/e.median>=0.8 then return "HIGH" end
    return "MODERATE"
end
