--------------------------------------------------------------------------------
-- Supply Network - hook de /lua/ui/help/unitdescription.lua
-- Description de l'amelioration « Relais de commandement » (icones snrelay1..3).
-- La cle est '<id de l'unite>-<icone>' et les ACU viennent de plusieurs mods
-- (base, LegacyACU...) : on repond pour toute cle qui finit par -snrelayN.
--------------------------------------------------------------------------------
do
    local SN_TEXT = {
        snrelay1 = "Relais logistique integre ameliore : le commandant ravitaille les unites autour de lui sur une plus grande portee (ACU : portee 40, debit 120 pts/s ; ACU de soutien : portee 25, debit 60 pts/s). Il ne relie pas les relais au reseau.",
        snrelay2 = "Relais integre de niveau II (ACU : portee 55, debit 300 pts/s ; ACU de soutien : portee 35, debit 150 pts/s). Necessite une usine T2.",
        snrelay3 = "Relais integre de niveau III (ACU : portee 70, debit 600 pts/s). Necessite une usine T3.",
        snbatt1 = "Batterie de commandement : le commandant ravitaille les unites autour de lui sur sa batterie quand il est hors du reseau. Elle se recharge dans la portee du reseau, et partout ailleurs en puisant dans l'energie de l'armee (20 E par point). Capacite 18 000 points et recharge 50 pts/s (ACU), 7 500 points et 25 pts/s (ACU de soutien).",
        snbatt2 = "Batterie de commandement II : capacite 36 000 points et recharge 100 pts/s (ACU), 15 000 points et 50 pts/s (ACU de soutien). Necessite une usine T2.",
        snbatt3 = "Batterie de commandement III : capacite 72 000 points et recharge 200 pts/s (ACU). Necessite une usine T3.",
    }
    local mt = getmetatable(Description) or {}
    local prevIndex = mt.__index
    mt.__index = function(t, key)
        if type(key) == 'string' then
            local _, _, icon = string.find(key, '%-(sn%a+%d)$')
            if icon and SN_TEXT[icon] then return SN_TEXT[icon] end
        end
        if type(prevIndex) == 'function' then return prevIndex(t, key) end
        if type(prevIndex) == 'table' then return prevIndex[key] end
        return nil
    end
    setmetatable(Description, mt)
end
