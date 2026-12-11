name = "[WAFL] SupplyNetwork DLAI Compat"
uid = "df5e623b-21be-wafl-4795-8a343f79v23"
version = 23
copyright = ""
description = "Apprend aux IA DarkLegacyAI (M28) a jouer avec Supply Network : construire le Centre logistique et l'ameliorer quand le cap les bloque (recherches ResearchMode comprises), poser des relais relies au Centre vers leurs extracteurs et leurs troupes, ameliorer les relais satures, replier les unites a reserve basse. Remplace EvolvingCap DLAI Compat."
author = "Wafèlmolt"
url = ""
icon = ""
selectable = true
enabled = true
exclusive = false
ui_only = false
requires = {}
requiresNames = {}
-- v23 : (v22 ->) remplace EvolvingCap DLAI Compat (fusionne), toutes versions
conflicts = {}
for v = 1, 300 do conflicts[v] = "b5f55c03-b3d0-wafl-a98d-b93d386d4v" .. v end

-- ORDRE DE CHARGEMENT WAFL (genere par WAFL_Pack/tools/wafl_order.py, ne pas editer a la main).
-- FAF 3841 ordonne les mods sans contrainte selon ce qui est installe sur chaque PC
-- (desync au beat 0). Chaque mod WAFL se place apres tous les precedents de la
-- chaine, toutes versions confondues : uid = prefixe fixe .. 'v' .. version.
-- Publier une nouvelle version d'un mod n'oblige donc pas a republier les autres.
-- Seules des boucles et des concatenations sont possibles ici (pas de bibliotheque).
before = {}
after = { "75F56086-6E69-4F21-9E66-1F17E0AAE001" } -- Infinite Mass Extractors
do
    local nb, na = 0, 1
    local function After(prefix, maxv) for v = 1, maxv do na = na + 1; after[na] = prefix .. "v" .. v end end
    local function Before(prefix, maxv) for v = 1, maxv do nb = nb + 1; before[nb] = prefix .. "v" .. v end end
    After("6f2b7c31-9d4e-5a8f-b3c2-7e1d0f9a4", 300) -- DarkLegacyAI
    After("a5fc2685-f77a-wafl-47ef-a3540d9c", 300) -- Lobby Limits Patch
    After("5b7d42a6-5719-wafl-40f7-9ec1e5de", 300) -- Supply Network (+ Evolving Unit Cap)
    Before("L4c1AcU-fG8T6jW-m8DBe9b-LegacyACU0", 300) -- LegacyACU
    Before("v54uFUp-fG8T6jW-m8DBe9b-TH1boFU11", 600) -- DarkLegacy
end
