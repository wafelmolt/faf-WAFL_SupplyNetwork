--------------------------------------------------------------------------------
-- Supply Network - hook de /mods/researchmode/data/unitnames.lua
-- Les relais T1 (terrestre et naval) sont libres des le depart (sinon impossible de sortir de sa base
-- avant la premiere recherche). T2 et T3 restent des recherches ResearchMode.
--------------------------------------------------------------------------------
do
    for _, p in { 'snu', 'sna', 'snr', 'sns' } do
        UNIT_EXCLUDE[p .. '0101'] = true
        UNIT_EXCLUDE[p .. '0111'] = true  -- relais naval T1
    end
end

--------------------------------------------------------------------------------
-- Evolving Unit Cap - hook de /mods/researchmode/data/unitnames.lua
-- (lu par la sim ET par l'UI de ResearchMode)
-- Choix de Wafèlmolt : le Centre de base (palier 1) et sa 1re amelioration (palier 2) sont libres
-- des le depart, les ameliorations suivantes (paliers 3 a 10) sont des recherches ResearchMode.
-- Ajouter un palier a EXCLUDED_LEVELS le rend libre (hors arbre).
--------------------------------------------------------------------------------
do
    local EXCLUDED_LEVELS = { 1, 2 }
    local prefixes = { 'evu', 'eva', 'evr', 'evs' }
    for _, p in prefixes do
        for _, k in EXCLUDED_LEVELS do
            UNIT_EXCLUDE[string.format('%s%02d01', p, k)] = true
        end
    end
end
