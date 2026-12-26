local _,G=...
function G.enchanting(d,player)
    if type(player)~="table" or player.synthetic~=true or player.ruleset~=d.ruleset then
        return "PLAYER_UNKNOWN"
    end
    if player.enchanting==false then return "NO_PROFESSION" end
    if player.enchanting~=true then return "PROFESSION_UNKNOWN" end
    if not G.money.valid(player.skill) then return "SKILL_UNKNOWN" end
    if player.skill<d.skill then return "SKILL_LOW" end
    if d.specialization and player.specialization~=d.specialization then return "SPECIALIZATION_UNMET" end
    return "ELIGIBLE"
end
