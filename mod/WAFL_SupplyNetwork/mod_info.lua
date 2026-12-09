name = "[WAFL] Supply Network"
uid = "5b7d42a6-5719-wafl-40f7-9ec1e5dev23"
version = 23
copyright = ""
description = "Reseau de ravitaillement et cap d'unites evolutif, deux modes independants (switch de lobby chacun, actifs par defaut). Ravitaillement : les unites mobiles ont une reserve qui se vide selon leur activite hors de portee du reseau (Centre logistique, relais T1/T2/T3 terrestres et navals, noeud logistique T4, batterie des ACU et des usines). Cap : il demarre bas et monte par paliers grace au Centre logistique (10 paliers, 4 factions), le cap du lobby est le plafond. Options dans le lobby (AI Options). Remplace Evolving Unit Cap."
author = "Wafèlmolt"
url = ""
icon = ""
selectable = true
enabled = true
exclusive = false
ui_only = false
-- uid nouveau a chaque version : un ecart de version entre joueurs apparait au lobby.
requires = {}
requiresNames = {}
-- v23 : remplace [WAFL] Evolving Unit Cap (memes blueprints evu/eva/evr/evs), toutes versions
conflicts = {}
for v = 1, 300 do conflicts[v] = "1b651941-43a8-wafl-ba28-8fd05fa86v" .. v end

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
    After("b5f55c03-b3d0-wafl-a98d-b93d386d4", 300) -- EvolvingCap DLAI Compat
    Before("L4c1AcU-fG8T6jW-m8DBe9b-LegacyACU0", 300) -- LegacyACU
    Before("v54uFUp-fG8T6jW-m8DBe9b-TH1boFU11", 600) -- DarkLegacy
end
