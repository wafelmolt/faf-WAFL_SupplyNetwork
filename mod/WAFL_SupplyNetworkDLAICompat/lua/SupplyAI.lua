--------------------------------------------------------------------------------
-- SupplyNetwork DLAI Compat (SupplyAI.lua) - ravitaillement pour les IA M28 (DarkLegacyAI)
--
-- Toutes les 10 s, pour chaque IA M28 soumise au ravitaillement :
--   v22 : reseau structure. Cibles par priorite (rassemblement de l'armee et
--      extracteurs en debut de partie, puis groupes et postes avances, puis
--      extracteurs) ; une ligne de relais a la fois vers la cible retenue,
--      jusqu'a 4 places planifiees d'avance ; une defense (anti-air d'abord)
--      posee a cote de chaque relais fini ; prolongations de chantier loggees.
--   1. Pose de relais (v11 : jusqu'a 3 en parallele) : cible = extracteur de masse ou groupe d'unites hors
--      reseau le plus proche du reseau. Le relais est pose depuis le noeud
--      relie le plus proche, vers la cible, a 85 % de sa portee (il est donc
--      relie a coup sur). La chaine s'etend d'un relais a chaque passage.
--      Un ingenieur est reserve (drapeau de micro speciale M28), comme pour
--      le Centre dans CapAI.lua.
--   2. Amelioration : un relais sature (demande >= 90 % du debit) passe au
--      tier suivant si l'economie suit (recherche ResearchMode lancee si
--      verrouille).
--   3. Repli : une unite hors reseau a moins de 15 % de reserve, hors combat (v11), est retiree
--      a M28 pendant 30 s et renvoyee vers le noeud le plus proche.
-- Tout est deterministe (meme calcul chez tous les joueurs).
--------------------------------------------------------------------------------
local SN = import('/mods/WAFL_SupplyNetwork/lua/SupplyManager.lua')
local M28UnitInfo = import('/mods/DarkLegacyAI/lua/AI/M28UnitInfo.lua')
local M28Engineer = import('/mods/DarkLegacyAI/lua/AI/M28Engineer.lua')

local CFG = {
    CheckSeconds   = 10,
    JobTimeout     = 90,   -- s avant d'abandonner une pose, + trajet (v11)
    TravelMargin   = 1.5,  -- v11 : delai + distance / vitesse x 1,5
    MaxJobs        = 3,    -- v11 : poses en parallele (1 + 1 par 8 ingenieurs)
    EngineersPerJob = 8,
    TargetTries    = 4,    -- v11 : cibles essayees par passage
    DepotDistance  = 250,  -- v12 : cible a plus de 250 du reseau -> depot avance (T4)
    DepotMax       = 2,    -- v12 : depots avances par IA
    DepotMassSeconds = 300, -- v12 : revenu masse/s >= cout / 300
    ReissueSeconds = 15,   -- ingenieur reserve inactif -> ordre redonne
    LinkFactor     = 0.85, -- pose a 85 % de la portee du noeud parent
    ClusterMin     = 4,    -- unites hors reseau a moins de ClusterRadius = un groupe
    ClusterRadius  = 30,
    MaxBuildDistance = 3000, -- v11 : 600 bloquait l'extension (la chaine avance d'un relais a la fois)
    EnergyMargin   = 2.0,  -- surplus E >= entretien x 2 + RelayFlowReserve
    RelayFlowReserve = 20,  -- v8 : 100 bloquait la pose (M28 tourne a l'equilibre en energie)
    MassSeconds    = 300,  -- amelioration : revenu masse/s >= cout / 300
    Saturation     = 0.9,
    RetreatBelow   = 15,   -- v11 : 25 -> 15, et jamais une unite qui combat
    RetreatMicro   = 30,
    PlanAhead      = 4,    -- v22 : places planifiees d'avance sur une ligne
    LineMaxSeconds = 300,  -- v22 : une ligne est gardee au plus 5 min
    LineKeepRadius = 60,   -- v22 : la cible de la ligne peut bouger de 60 (groupe en marche)
    BlobMin        = 10,   -- v22 : groupe de 10 unites ou plus = rassemblement (priorite 1)
    MaxPosts       = 8,    -- v22 : postes avances retenus par passage
    Defenses       = true, -- v22 : defense posee a cote de chaque relais fini (anti-air d'abord)
    DefenseRadius  = 25,   -- v22 : une defense de ce type deja a moins de 25 : rien
    DefenseOffset  = 5,    -- v22 : distance au relais
    DefenseMassSeconds = 30, -- v22 : cout de la defense <= revenu masse x 30 s (20 masse/s : T2)
    EarlyGame      = 900,  -- v22 : extracteurs en priorite pendant les 15 premieres minutes
    ExtendSeconds  = 30,   -- v21 : prolongation d'un chantier qui avance
    ExtendMinGain  = 15,   -- v21 : rapprochement minimal entre deux prolongations
    ExtendMax      = 600,  -- v21 : prolongation totale maximale (s)
    CommanderReturnBelow = 25, -- v20 : batterie de l'ACU de soutien (%) sous laquelle il rentre recharger (penalites des 50 %)
    CommanderReturnMicro = 40,
    MaxRetreats    = 15,   -- v11 : 40 -> 15 (3 700 replis : l'IA restait chez elle)
    BadSpotRadius  = 15,
    EnergyMinStored = 0.2, -- v22 : pas de nouveau relais si le stock d'energie est sous 20 %
    EnergyAlertStored = 0.1, -- v22 : stock sous 10 % et surplus negatif = alerte au LLM Commander
    EnergyAlertEvery = 120,  -- v22 : au plus une alerte par IA toutes les 120 s
    PathFactor     = 3,    -- v22 : chemin reel > 3 x ligne droite + PathSlack = place refusee pour cet ingenieur
    PathSlack      = 100,
    PathTries      = 4,    -- v22 : requetes de longueur de chemin par place (cout)
    ReserveMax     = 1200, -- v22 : fin de reservation lointaine (jamais -1 : voir Reserve)
    GuardSeconds   = 2,    -- v22 : l'ingenieur de chantier est repris a M28 en 2 s au plus
    GuardMax       = 30,   -- v22 : reprises par chantier (au-dela, on laisse le delai trancher)
    EngineerMinReserve = 40, -- v3 : ingenieurs soumis, on n'envoie pas un ingenieur presque vide
    Debug          = false,
}
local PREFIX = '[SupplyAI] '
local FACTION_PREFIX = { [1] = 'snu', [2] = 'sna', [3] = 'snr', [4] = 'sns' }

local jobs = {}       -- [armee] = { { eng=, pos=, bpId=, started=, idle=, timeout= }, ... }
local badSpots = {}   -- [armee] = { {x, z}, ... }
local lines = {}      -- v22 : [armee] = { x=, z=, since= } cible de la ligne en cours
local counts = {}     -- [armee] = { built=, upgrades=, retreats= }

local function dbg(msg) if CFG.Debug then LOG(PREFIX .. msg) end end
-- v8 : raison pour laquelle aucun relais n'est pose, dans le log au plus
-- une fois par minute et par raison (log game_28199197 : rien n'expliquait
-- l'absence de relais)
local lastWhy = {}
local function why(i, key, msg)
    local k = i .. key
    local now = GetGameTimeSeconds()
    if (lastWhy[k] or -999) + 60 <= now then
        lastWhy[k] = now
        LOG(PREFIX .. 'armee ' .. i .. ' : pas de relais, ' .. msg)
    end
end
local function Valid(u) return u and not u.Dead and not u:BeenDestroyed() end
local function Count(i, k) counts[i] = counts[i] or { built = 0, upgrades = 0, retreats = 0, defenses = 0 } counts[i][k] = counts[i][k] + 1 end

-- v22 : jamais -1 comme heure de fin. M28 (M28Micro.ForkedResetMicroFlag) garde un
-- fil de remise a zero de la micro : s'il se reveille apres notre reservation, il
-- compare l'heure a refiGameTimeToResetMicroActive et, avec -1, remet le drapeau a
-- false (game_28234580 : 70 « PLUS RESERVE », ingenieur repris 50-100 s apres le
-- debut). Avec une heure future, il se rendort au lieu de nous retirer l'ingenieur.
local function Reserve(u, seconds)
    u[M28UnitInfo.refbSpecialMicroActive] = true
    u[M28UnitInfo.refiGameTimeMicroStarted] = GetGameTimeSeconds()
    u[M28UnitInfo.refiGameTimeToResetMicroActive] = GetGameTimeSeconds() + (seconds or CFG.ReserveMax)
    if EntityCategoryContains(categories.ENGINEER, u) then
        u.EVCProtected = true
        pcall(M28Engineer.ClearEngineerTracking, u)
    end
    IssueClearCommands({ u })
end

local function Release(u)
    if not Valid(u) then return end
    u.EVCProtected = nil
    u[M28UnitInfo.refbSpecialMicroActive] = false
    u[M28UnitInfo.refiGameTimeToResetMicroActive] = GetGameTimeSeconds()
    IssueClearCommands({ u })
end

local function RMLocked(i, id)
    local RM = rawget(_G, 'RSR_Control')
    return RM and RM.BuildLocked and RM.BuildLocked(i, id)
end

local function RMBuy(i, id)
    local RM = rawget(_G, 'RSR_Control')
    if RM and RM.OnBuy then
        RM.OnBuy({ army = i, id = 'U_' .. id, count = 1 })
        dbg('armee ' .. i .. ' : recherche U_' .. id .. ' demandee')
    end
end

local function ESurplus(brain)
    return (brain:GetEconomyIncome('ENERGY') - brain:GetEconomyRequested('ENERGY')) * 10
end

-- v22 : l'energie suffit-elle pour un relais de plus ? (game_28218413 : Jables,
-- 33 surplus negatifs, 5 relais sur 15 hors reseau). Compte l'entretien des
-- relais deja en chantier (pas encore dans la demande) et exige un stock.
local function EnergyOK(i, brain, up)
    local pending = 0
    for _, j in ipairs(jobs[i] or {}) do
        if not j.done and not j.defense then
            local bp = __blueprints[j.bpId]
            pending = pending + ((bp and bp.Economy and bp.Economy.MaintenanceConsumptionPerSecondEnergy) or 0)
        end
    end
    local need = (up + pending) * CFG.EnergyMargin + CFG.RelayFlowReserve
    local surplus = ESurplus(brain)
    local stored = brain:GetEconomyStoredRatio('ENERGY')
    if surplus < need then
        return false, 'surplus d\'energie ' .. math.floor(surplus) .. ' E/s < ' .. math.floor(need)
            .. ' (dont ' .. math.floor(pending) .. ' d\'entretien de relais en chantier)'
    end
    if stored < CFG.EnergyMinStored then
        return false, 'stock d\'energie a ' .. math.floor(stored * 100) .. ' % < ' .. math.floor(CFG.EnergyMinStored * 100) .. ' %'
    end
    return true
end

-- v22 : previent LLM Commander quand l'energie manque (une alerte par IA et par 120 s)
local lastEnergyAlert = {}
local function EnergyAlert(i, brain, nodes)
    local surplus, stored = ESurplus(brain), brain:GetEconomyStoredRatio('ENERGY')
    if surplus >= 0 or stored >= CFG.EnergyAlertStored then return end
    local now = GetGameTimeSeconds()
    if (lastEnergyAlert[i] or -999) + CFG.EnergyAlertEvery > now then return end
    lastEnergyAlert[i] = now
    local relays = 0
    for _, nd in ipairs(nodes) do if nd.relay then relays = relays + 1 end end
    LOG(PREFIX .. 'armee ' .. i .. ' : energie insuffisante pour le reseau (surplus ' .. math.floor(surplus)
        .. ' E/s, stock ' .. math.floor(stored * 100) .. ' %, ' .. relays .. ' relais), LLM Commander prevenu')
    local f = rawget(_G, 'WAFL_LLM_Event')
    if f then
        pcall(f, 'supply_energy', { army = i, surplus = math.floor(surplus), stored = math.floor(stored * 100), relays = relays })
    end
end

--------------------------------------------------------------------------------
-- Couverture
--------------------------------------------------------------------------------
local function Covered(nodes, x, z)
    for _, n in ipairs(nodes) do
        local dx, dz = x - n.x, z - n.z
        if dx * dx + dz * dz <= n.r * n.r then return true end
    end
    return false
end

local function NearestLink(nodes, x, z)
    local best, bd = nil, nil
    for _, n in ipairs(nodes) do
        if n.link and not n.unit.Dead then
            local dx, dz = x - n.x, z - n.z
            local d = dx * dx + dz * dz
            if bd == nil or d < bd then best, bd = n, d end
        end
    end
    return best, bd and math.sqrt(bd)
end

local function NearBadSpot(i, x, z)
    for _, b in badSpots[i] or {} do
        if VDist2(x, z, b[1], b[2]) < CFG.BadSpotRadius then return true end
    end
    return false
end

-- cibles hors reseau : extracteurs d'abord, puis groupes d'unites
local function Targets(i, brain, nodes)
    local list = {}
    -- v22 : extracteurs prioritaires en debut de partie, puis apres les groupes
    local mexPrio = (GetGameTimeSeconds() < CFG.EarlyGame) and 1 or 3
    for _, u in ipairs(brain:GetListOfUnits(categories.MASSEXTRACTION * categories.STRUCTURE, false) or {}) do
        if Valid(u) and u:GetFractionComplete() >= 1 then
            local p = u:GetPosition()
            if not Covered(nodes, p[1], p[3]) then table.insert(list, { p[1], p[3], 'extracteur', mexPrio }) end
        end
    end
    -- v22 : postes avances (defenses, radars, usines hors reseau), un par zone
    local posts = {}
    for _, u in ipairs(brain:GetListOfUnits(categories.STRUCTURE * (categories.DEFENSE + categories.INTELLIGENCE + categories.FACTORY)
                                            - categories.WALL - categories.MASSEXTRACTION, false) or {}) do
        if table.getn(posts) >= CFG.MaxPosts then break end
        if Valid(u) and u:GetFractionComplete() >= 1 then
            local p = u:GetPosition()
            local near = false
            for _, q in ipairs(posts) do if VDist2(p[1], p[3], q[1], q[2]) < CFG.ClusterRadius * 2 then near = true break end end
            if not near and not Covered(nodes, p[1], p[3]) then
                table.insert(posts, { p[1], p[3], 'poste avance', 2 })
            end
        end
    end
    for _, q in ipairs(posts) do table.insert(list, q) end
    local out = {}
    -- v8 : groupes terrestres seulement (un relais se pose a terre ; les groupes
    -- navals ou en mer donnaient des cibles inaccessibles)
    -- v9 : unites a terre (relais terrestre) et flottes (relais naval)
    for _, u in ipairs(brain:GetListOfUnits(categories.MOBILE * (categories.LAND + categories.NAVAL) - categories.ENGINEER, false) or {}) do
        if Valid(u) and u.SNSupplied == false then table.insert(out, u:GetPosition()) end
    end
    -- v15 (ralentissements, log game_28200958) : voisins comptes par grille
    -- (cellule = ClusterRadius) au lieu de comparer chaque paire (150 unites
    -- hors reseau = 22 500 distances par IA a chaque passage), et un seul
    -- groupe par zone (les unites deja dans un groupe retenu ne sont plus des
    -- cibles en double)
    local R = CFG.ClusterRadius
    local R2 = R * R
    local grid = {}
    for k, p in ipairs(out) do
        local key = math.floor(p[1] / R) * 4096 + math.floor(p[3] / R)
        local cell = grid[key]
        if not cell then cell = {} grid[key] = cell end
        table.insert(cell, k)
    end
    local chosen = {}
    for _, p in ipairs(out) do
        local taken = false
        for _, c in ipairs(chosen) do
            local dx, dz = p[1] - c[1], p[3] - c[2]
            if dx * dx + dz * dz <= R2 then taken = true break end
        end
        if not taken then
            local cx, cz, n = math.floor(p[1] / R), math.floor(p[3] / R), 0
            for gx = cx - 1, cx + 1 do
                for gz = cz - 1, cz + 1 do
                    local cell = grid[gx * 4096 + gz]
                    if cell then
                        for _, m in ipairs(cell) do
                            local q = out[m]
                            local dx, dz = p[1] - q[1], p[3] - q[3]
                            if dx * dx + dz * dz <= R2 then n = n + 1 end
                        end
                    end
                end
            end
            if n >= CFG.ClusterMin then
                -- v22 : gros groupe = rassemblement de l'armee (priorite 1)
                table.insert(list, { p[1], p[3], (n >= CFG.BlobMin and 'rassemblement de ' or 'groupe de ') .. n .. ' unites',
                                     n >= CFG.BlobMin and 1 or 2 })
                table.insert(chosen, { p[1], p[3] })
            end
        end
    end
    return list
end

--------------------------------------------------------------------------------
-- Pose
--------------------------------------------------------------------------------
local function RelayIdFor(i, eng, naval)
    local pref = FACTION_PREFIX[ArmyBrains[i]:GetFactionIndex()]
    local prefs = { pref }
    for _, p in ipairs(FACTION_PREFIX) do if p ~= pref then table.insert(prefs, p) end end
    for t = 3, 1, -1 do
        for _, p in ipairs(prefs) do
            local id = p .. '0' .. t .. (naval and '11' or '01')
            if __blueprints[id] and eng:CanBuild(id) and not RMLocked(i, id) then return id end
        end
    end
    return nil
end

local function FindSpot(brain, bpId, cx, cz, parent)
    local i = brain:GetArmyIndex()
    for r = 0, 15, 3 do
        local steps = (r == 0) and 1 or 8
        for s = 0, steps - 1 do
            local a = s * math.pi * 2 / steps
            local x, z = cx + r * math.cos(a), cz + r * math.sin(a)
            if VDist2(x, z, parent.x, parent.z) <= parent.r * 0.95 and not NearBadSpot(i, x, z) then
                local pos = { x, GetSurfaceHeight(x, z), z }
                if brain:CanBuildStructureAt(bpId, pos) then return pos end
            end
        end
    end
    return nil
end

-- v11 : l'ingenieur doit pouvoir atteindre la place (log game_28200236 : des
-- ingenieurs terrestres envoyes vers des places en mer ne les atteignaient jamais)
local NavUtils = nil
pcall(function() NavUtils = import('/lua/sim/navutils.lua') end)
local LAYER = { RULEUMT_Land = 'Land', RULEUMT_Amphibious = 'Amphibious', RULEUMT_AmphibiousFloating = 'Amphibious',
                RULEUMT_Hover = 'Hover', RULEUMT_Water = 'Water', RULEUMT_SurfacingSub = 'Water' }
local function CanReach(u, x, z, onWater)
    local bp = u:GetBlueprint()
    local mt = bp.Physics and bp.Physics.MotionType
    if EntityCategoryContains(categories.AIR, u) then return true end
    local layer = LAYER[mt] or 'Land'
    if onWater and layer == 'Land' then return false end
    if not onWater and layer == 'Water' then return false end
    if NavUtils and NavUtils.CanPathTo then
        local p = u:GetPosition()
        local ok, res, reason = pcall(NavUtils.CanPathTo, layer, p, { x, GetSurfaceHeight(x, z), z })
        -- maillage de navigation absent : on ne conclut rien
        if ok and res == false and not (type(reason) == 'string' and string.find(string.lower(reason), 'generat')) then
            return false
        end
    end
    return true
end

-- v22 : longueur reelle du chemin (maillage de navigation, NavUtils.PathTo), nil si
-- inconnue. game_28237596 : ingenieurs reserves mais a 130-270 de la place et qui
-- s'en eloignent (detours) : 21 delais sur 29 poses. Sert a refuser une place dont le
-- chemin est trop long pour cet ingenieur et a caler le delai sur le chemin reel.
local function PathLength(u, x, z, onWater)
    if not (NavUtils and NavUtils.PathTo) then return nil end
    if EntityCategoryContains(categories.AIR, u) then return nil end
    local mt = (u:GetBlueprint().Physics or {}).MotionType
    local layer = LAYER[mt] or 'Land'
    local p = u:GetPosition()
    local ok, path, n, dist = pcall(NavUtils.PathTo, layer, p, { x, GetSurfaceHeight(x, z), z })
    if ok and path and type(dist) == 'number' then return dist end
    return nil
end

-- v15 : distances calculees une fois (le tri appelait GetPosition a chaque
-- comparaison) ; l'accessibilite (requete de chemin) n'est plus testee pour
-- tous les ingenieurs mais par l'appelant, du plus proche au plus loin,
-- jusqu'au premier qui convient (Usable)
local function Engineers(brain, x, z)
    local list = {}
    local cat = categories.ENGINEER - categories.COMMAND - categories.SUBCOMMANDER - categories.POD
    for _, u in ipairs(brain:GetListOfUnits(cat, false) or {}) do
        if Valid(u) and u:GetFractionComplete() >= 1 and not u[M28UnitInfo.refbSpecialMicroActive]
           and not u:IsUnitState('Attached') and (u.SNReserve or 100) >= CFG.EngineerMinReserve then
            local p = u:GetPosition()
            table.insert(list, { u = u, d = VDist2(p[1], p[3], x, z), id = u:GetEntityId() })
        end
    end
    table.sort(list, function(a, b)
        if a.d ~= b.d then return a.d < b.d end
        return a.id < b.id
    end)
    for k, e in ipairs(list) do list[k] = e.u end
    return list
end

local function NearJob(i, x, z)
    for _, j in ipairs(jobs[i] or {}) do
        if VDist2(x, z, j.pos[1], j.pos[3]) < 40 then return true end
    end
    return false
end

-- v12 : depot avance (T4, racine du reseau) pose directement sur la cible
local function TryDepot(i, brain, c)
    local depots = brain:GetListOfUnits(categories.SUPPLYDEPOT, false) or {}
    if table.getn(depots) >= CFG.DepotMax then return false end
    for _, j in ipairs(jobs[i] or {}) do if j.depot then return false end end
    local x, z = c.t[1], c.t[2]
    if GetTerrainHeight(x, z) < GetSurfaceHeight(x, z) then return false end
    if NearBadSpot(i, x, z) then return false end
    local pref = FACTION_PREFIX[brain:GetFactionIndex()]
    for _, e in ipairs(Engineers(brain, x, z)) do
        for _, p in ipairs(CanReach(e, x, z, false) and { pref, 'snu', 'sna', 'snr', 'sns' } or {}) do
            local id = p .. '0401'
            if __blueprints[id] and e:CanBuild(id) then
                if RMLocked(i, id) then RMBuy(i, id) return false end
                local bp = __blueprints[id]
                local massIncome = brain:GetEconomyIncome('MASS') * 10
                local up = bp.Economy.MaintenanceConsumptionPerSecondEnergy or 0
                if massIncome < (bp.Economy.BuildCostMass or 0) / CFG.DepotMassSeconds
                   or not EnergyOK(i, brain, up) then
                    return false
                end
                local pos = FindSpot(brain, id, x, z, { x = x, z = z, r = 1000000 })
                if not pos then
                    badSpots[i] = badSpots[i] or {}
                    table.insert(badSpots[i], { x, z })
                    return false
                end
                Reserve(e)
                IssueBuildMobile({ e }, pos, id, {})
                local ep = e:GetPosition()
                local speed = math.max(0.5, (e:GetBlueprint().Physics or {}).MaxSpeed or 1.5)
                local timeout = CFG.JobTimeout * 4 + VDist2(ep[1], ep[3], pos[1], pos[3]) / speed * CFG.TravelMargin
                jobs[i] = jobs[i] or {}
                table.insert(jobs[i], { eng = e, pos = pos, bpId = id, started = GetGameTimeSeconds(), timeout = timeout, depot = true })
                LOG(PREFIX .. 'armee ' .. i .. ' (' .. tostring(brain.Nickname) .. ') : depot avance ' .. id .. ' en '
                    .. math.floor(pos[1]) .. ',' .. math.floor(pos[3]) .. ' vers ' .. c.t[3] .. ' (a ' .. math.floor(c.d) .. ' du reseau)')
                return true
            end
        end
    end
    return false
end

-- v22 : places successives d'une ligne de relais, du noeud relie le plus
-- proche vers la cible : la 1re a LinkFactor x portee du noeud, les suivantes
-- a LinkFactor x portee d'un relais T1 de la faction (relais encore a poser).
-- Plusieurs chantiers d'une meme ligne peuvent avancer en parallele.
local function PlanLine(i, brain, c)
    local n, t = c.n, c.t
    local out = {}
    local dist = c.d
    if dist < 1 then return out end
    local ux, uz = (t[1] - n.x) / dist, (t[2] - n.z) / dist
    local pref = FACTION_PREFIX[brain:GetFactionIndex()] or 'snu'
    local rbp = __blueprints[pref .. '0101']
    local rr = (rbp and rbp.SupplyNetwork and rbp.SupplyNetwork.Radius) or 35
    local parent = n
    local done = 0
    local step = math.min(dist, n.r * CFG.LinkFactor)
    for k = 1, CFG.PlanAhead do
        done = done + step
        if done > dist then done = dist end
        local x, z = n.x + ux * done, n.z + uz * done
        table.insert(out, { x = x, z = z, parent = parent, k = k })
        if done >= dist then break end
        parent = { x = x, z = z, r = rr }
        step = rr * CFG.LinkFactor
    end
    return out
end

-- v11 : plusieurs cibles essayees, de la plus proche du reseau a la plus
-- lointaine ; une place deja ratee ou deja en chantier passe a la suivante
-- (la v10 restait bloquee sur la meme cible : « aucune place constructible
-- vers extracteur (121,803) » pendant toute la partie)
local function TryBuild(i, brain, nodes)
    local targets = Targets(i, brain, nodes)
    local cands = {}
    for _, t in ipairs(targets) do
        local n, d = NearestLink(nodes, t[1], t[2])
        if n and d <= CFG.MaxBuildDistance then table.insert(cands, { t = t, n = n, d = d }) end
    end
    if table.getn(cands) == 0 then
        if table.getn(targets) > 0 then
            why(i, 't', table.getn(targets) .. ' cible(s) hors reseau mais aucun noeud relie a moins de ' .. CFG.MaxBuildDistance)
        end
        return
    end
    table.sort(cands, function(a, b)
        -- v22 : priorite de la cible (1 = rassemblement / extracteurs en debut
        -- de partie, 2 = groupes et postes avances, 3 = extracteurs ensuite)
        if (a.t[4] or 2) ~= (b.t[4] or 2) then return (a.t[4] or 2) < (b.t[4] or 2) end
        if a.d ~= b.d then return a.d < b.d end
        if a.t[1] ~= b.t[1] then return a.t[1] < b.t[1] end
        return a.t[2] < b.t[2]
    end)
    -- v22 : une ligne a la fois. La cible de la ligne en cours est gardee tant
    -- qu'elle reste hors reseau (au plus LineMaxSeconds), sinon la meilleure
    -- cible prend la place (priorite, puis distance au reseau).
    local now = GetGameTimeSeconds()
    local line = lines[i]
    if line then
        local keepIt = nil
        if now - line.since < CFG.LineMaxSeconds then
            for k, c in ipairs(cands) do
                if VDist2(c.t[1], c.t[2], line.x, line.z) < CFG.LineKeepRadius then keepIt = k break end
            end
        end
        if keepIt then
            local c = table.remove(cands, keepIt)
            table.insert(cands, 1, c)
            line.x, line.z = c.t[1], c.t[2]   -- un rassemblement se deplace
        else
            lines[i] = nil
        end
    end
    -- v12 : tout est loin du reseau et l'economie suit -> depot avance sur place
    if cands[1].d > CFG.DepotDistance and TryDepot(i, brain, cands[1]) then return end
    local tries = 0
    for _, c in ipairs(cands) do
        if tries >= CFG.TargetTries then return end
        local t = c.t
        for _, sp in ipairs(PlanLine(i, brain, c)) do
            local cx, cz, n = sp.x, sp.z, sp.parent
            if not NearBadSpot(i, cx, cz) and not NearJob(i, cx, cz) then
                tries = tries + 1
                -- relais terrestre si la place est a terre, sinon relais naval
                local onWater = GetTerrainHeight(cx, cz) < GetSurfaceHeight(cx, cz)
                local engs = Engineers(brain, cx, cz)
                local id = nil
                local stop = false
                local pathTries, pathLen = 0, nil
                for _, e in ipairs(engs) do
                    id = CanReach(e, cx, cz, onWater) and RelayIdFor(i, e, onWater) or nil
                    pathLen = nil
                    if id and pathTries < CFG.PathTries then
                        pathTries = pathTries + 1
                        local ep0 = e:GetPosition()
                        local straight = VDist2(ep0[1], ep0[3], cx, cz)
                        pathLen = PathLength(e, cx, cz, onWater)
                        if pathLen and pathLen > CFG.PathFactor * straight + CFG.PathSlack then
                            why(i, 'p', 'chemin de ' .. math.floor(pathLen) .. ' pour ' .. math.floor(straight) .. ' en ligne droite, ingenieur suivant')
                            id = nil
                            pathLen = nil
                        end
                    end
                    if id then
                        local up = __blueprints[id].Economy.MaintenanceConsumptionPerSecondEnergy or 0
                        local eok, ewhy = EnergyOK(i, brain, up)
                        if not eok then
                            why(i, 'e', ewhy)
                            return
                        end
                        local pos = FindSpot(brain, id, cx, cz, n)
                        if not pos then
                            badSpots[i] = badSpots[i] or {}
                            table.insert(badSpots[i], { cx, cz })
                            why(i, 's' .. math.floor(cx) .. math.floor(cz), 'aucune place constructible vers ' .. t[3] .. ' (' .. math.floor(cx) .. ',' .. math.floor(cz) .. '), place suivante')
                            stop = true
                            break
                        end
                        Reserve(e)
                        IssueBuildMobile({ e }, pos, id, {})
                        local ep = e:GetPosition()
                        local speed = math.max(0.5, (e:GetBlueprint().Physics or {}).MaxSpeed or 1.5)
                        local timeout = CFG.JobTimeout + math.max(pathLen or 0, VDist2(ep[1], ep[3], pos[1], pos[3])) / speed * CFG.TravelMargin
                        jobs[i] = jobs[i] or {}
                        table.insert(jobs[i], { eng = e, pos = pos, bpId = id, started = now, idle = nil, timeout = timeout, army = i })
                        if not lines[i] then
                            lines[i] = { x = t[1], z = t[2], since = now }
                            LOG(PREFIX .. 'armee ' .. i .. ' : nouvelle ligne de relais vers ' .. t[3] .. ' ('
                                .. math.floor(t[1]) .. ',' .. math.floor(t[2]) .. ', a ' .. math.floor(c.d) .. ' du reseau)')
                        end
                        LOG(PREFIX .. 'armee ' .. i .. ' (' .. tostring(brain.Nickname) .. ') : pose de ' .. id .. ' en '
                            .. math.floor(pos[1]) .. ',' .. math.floor(pos[3]) .. ' vers ' .. t[3]
                            .. (onWater and ' (en mer)' or '') .. ' (etape ' .. sp.k .. '), delai ' .. math.floor(timeout) .. ' s'
                            .. (pathLen and (', chemin ' .. math.floor(pathLen)) or ''))
                        return
                    end
                end
                if not id and not stop then
                    why(i, 'g' .. (onWater and 'w' or 'l'), 'aucun ingenieur disponible pour une place ' .. (onWater and 'en mer' or 'a terre')
                        .. ' (libre, a plus de ' .. CFG.EngineerMinReserve .. ' % de reserve, capable d\'y aller et de poser un relais)')
                end
                if tries >= CFG.TargetTries then return end
            end
        end
    end
end

local function RelayDoneAt(brain, pos)
    for _, r in ipairs(brain:GetListOfUnits(categories.SUPPLYRELAY, false) or {}) do
        if Valid(r) and r:GetFractionComplete() >= 1 then
            local p = r:GetPosition()
            if VDist2(p[1], p[3], pos[1], pos[3]) < 3 then return true end
        end
    end
    return false
end

-- v21 : delai prolonge (log game_28211118 : 34 chantiers coupes alors que
-- l'ingenieur construisait, 51 alors qu'il etait encore en route) :
--   * l'ingenieur construit ou repare : +ExtendSeconds ;
--   * il s'est rapproche d'au moins ExtendMinGain depuis la verification
--     precedente : +ExtendSeconds.
-- Au plus ExtendMax secondes en tout.
-- v22 : chaque prolongation est loggee (game_28212625 : 68 ingenieurs encore
-- « en route » a 181 de la place en mediane). On note aussi si l'ingenieur est
-- toujours reserve (drapeau de micro speciale) : s'il ne l'est plus, un autre
-- systeme (M28, commandant LLM...) lui a repris la main.
local function EngState(e)
    local st = {}
    for _, s in ipairs({ 'Building', 'Repairing', 'Moving', 'Guarding', 'Reclaiming', 'Attached' }) do
        if e:IsUnitState(s) then table.insert(st, s) end
    end
    if e:IsIdleState() then table.insert(st, 'Idle') end
    return table.concat(st, '+') .. (e[M28UnitInfo.refbSpecialMicroActive] and ', reserve' or ', PLUS RESERVE')
end

local function Extend(j, now)
    if (j.extended or 0) >= CFG.ExtendMax then return false end
    local e = j.eng
    local p = e:GetPosition()
    local d = VDist2(p[1], p[3], j.pos[1], j.pos[3])
    local ok = e:IsUnitState('Building') or e:IsUnitState('Repairing')
    local gain = j.lastDist and (j.lastDist - d) or nil
    if not ok and e:IsUnitState('Moving') and (gain == nil or gain >= CFG.ExtendMinGain) then ok = true end
    j.lastDist = d
    LOG(PREFIX .. 'armee ' .. tostring(j.army) .. ' : chantier ' .. j.bpId .. ' en ' .. math.floor(j.pos[1]) .. ',' .. math.floor(j.pos[3])
        .. (ok and ' prolonge' or ' non prolonge') .. ' (ingenieur a ' .. math.floor(d)
        .. (gain and (', ' .. math.floor(gain) .. ' de rapproche en ' .. CFG.ExtendSeconds .. ' s') or '')
        .. ', ' .. EngState(e) .. ')')
    if not ok then return false end
    j.timeout = (j.timeout or CFG.JobTimeout) + CFG.ExtendSeconds
    j.extended = (j.extended or 0) + CFG.ExtendSeconds
    return true
end

--------------------------------------------------------------------------------
-- v22 : defenses autour des relais (demande de Wafèlmolt : « principe de
-- precaution », l'anti-air d'abord). L'ingenieur qui vient de finir un relais
-- pose dans la foulee, a cote, la meilleure defense anti-air que l'economie
-- permet ; s'il y en a deja une, une defense au sol. Une seule par relais fini.
--------------------------------------------------------------------------------
local DEF_KINDS = {
    { cat = 'ANTIAIR', label = 'anti-air' },
    { cat = 'DIRECTFIRE', label = 'defense au sol' },
}

local function DefenseNear(brain, catName, x, z)
    local cat = categories.STRUCTURE * categories.DEFENSE * categories[catName]
    for _, u in ipairs(brain:GetListOfUnits(cat, false) or {}) do
        if Valid(u) then
            local p = u:GetPosition()
            if VDist2(p[1], p[3], x, z) <= CFG.DefenseRadius then return true end
        end
    end
    return false
end

local function DefenseDoneAt(brain, pos)
    for _, u in ipairs(brain:GetListOfUnits(categories.STRUCTURE * categories.DEFENSE, false) or {}) do
        if Valid(u) and u:GetFractionComplete() >= 1 then
            local p = u:GetPosition()
            if VDist2(p[1], p[3], pos[1], pos[3]) < 3 then return true end
        end
    end
    return false
end

local function TryDefense(i, brain, j)
    if not CFG.Defenses or not Valid(j.eng) or j.eng.SNLocked then return false end
    local x, z = j.pos[1], j.pos[3]
    if GetTerrainHeight(x, z) < GetSurfaceHeight(x, z) then return false end   -- relais naval
    local kind = nil
    for _, k in ipairs(DEF_KINDS) do
        if not DefenseNear(brain, k.cat, x, z) then kind = k break end
    end
    if not kind then return false end
    local budget = brain:GetEconomyIncome('MASS') * 10 * CFG.DefenseMassSeconds
    local bestId, bestCost = nil, -1
    local ok, ids = pcall(EntityCategoryGetUnitList, categories.STRUCTURE * categories.DEFENSE * categories[kind.cat] - categories.EXPERIMENTAL)
    for _, id in ipairs(ok and ids or {}) do
        local bp = __blueprints[id]
        local cost = bp and bp.Economy and bp.Economy.BuildCostMass or 0
        if bp and cost <= budget and cost > bestCost and j.eng:CanBuild(id) and not RMLocked(i, id) then
            bestId, bestCost = id, cost
        end
    end
    if not bestId then return false end
    local pos = nil
    for r = CFG.DefenseOffset, CFG.DefenseOffset + 6, 2 do
        for s = 0, 7 do
            local a = s * math.pi / 4
            local px, pz = x + r * math.cos(a), z + r * math.sin(a)
            local p = { px, GetSurfaceHeight(px, pz), pz }
            if brain:CanBuildStructureAt(bestId, p) then pos = p break end
        end
        if pos then break end
    end
    if not pos then return false end
    IssueClearCommands({ j.eng })
    IssueBuildMobile({ j.eng }, pos, bestId, {})
    j.defense = kind.label
    j.relayPos = j.pos
    j.pos, j.bpId = pos, bestId
    j.started, j.timeout, j.extended, j.lastDist, j.idle, j.reissued = GetGameTimeSeconds(), CFG.JobTimeout, 0, nil, nil, 0
    LOG(PREFIX .. 'armee ' .. i .. ' : ' .. kind.label .. ' ' .. bestId .. ' posee a cote du relais ('
        .. math.floor(pos[1]) .. ',' .. math.floor(pos[3]) .. ', ' .. math.floor(bestCost) .. ' masse)')
    return true
end

-- v22 : M28 reprenait l'ingenieur en route (game_28218413 : 234 prolongations
-- « PLUS RESERVE », ingenieur a 76 de la place en mediane, 16 perdus). Toutes
-- les GuardSeconds, un ingenieur de chantier qui n'est plus reserve est repris
-- (drapeau de micro, protection) et son ordre de pose redonne, sans rien
-- toucher s'il construit deja. Il reste reserve jusqu'a la fin du chantier.
local guardTaken = 0
local function GuardJobs()
    for i = 1, table.getn(ArmyBrains) do
        for _, j in ipairs(jobs[i] or {}) do
            local e = j.eng
            if not j.done and Valid(e) and not e[M28UnitInfo.refbSpecialMicroActive] and (j.guarded or 0) < CFG.GuardMax then
                j.guarded = (j.guarded or 0) + 1
                guardTaken = guardTaken + 1
                local building = e:IsUnitState('Building') or e:IsUnitState('Repairing')
                local stBefore = EngState(e) -- avant de remettre le drapeau
                -- diagnostic (game_28244998 : 222 reprises malgre l'heure de fin future) :
                -- ce que M28 avait pose sur l'ingenieur au moment ou le drapeau tombe
                local m28Act = e[M28Engineer.refiAssignedAction]
                local m28Resets = e[M28UnitInfo.refiGameTimeToResetMicroActive]
                local m28Low = e[M28UnitInfo.refbLowerPriorityMicroActive]
                e[M28UnitInfo.refbSpecialMicroActive] = true
                e[M28UnitInfo.refiGameTimeMicroStarted] = GetGameTimeSeconds()
                e[M28UnitInfo.refiGameTimeToResetMicroActive] = GetGameTimeSeconds() + CFG.ReserveMax
                e.EVCProtected = true
                pcall(M28Engineer.ClearEngineerTracking, e)
                -- game_28232936 : vider les ordres a chaque reprise relancait le trajet
                -- (135 reprises, ingenieurs « en mouvement » sans rapprochement).
                -- On ne redonne l'ordre que si l'ingenieur est inactif.
                if not building and e:IsIdleState() then
                    IssueBuildMobile({ e }, j.pos, j.bpId, {})
                end
                if j.guarded <= 3 then
                    local p = e:GetPosition()
                    LOG(PREFIX .. 'armee ' .. tostring(i) .. ' : ingenieur de ' .. j.bpId .. ' repris a M28 (reprise ' .. j.guarded
                        .. ', a ' .. math.floor(VDist2(p[1], p[3], j.pos[1], j.pos[3])) .. ' de la place, ' .. stBefore
                        .. ', ' .. math.floor(GetGameTimeSeconds() - j.started) .. ' s apres le debut, action M28 '
                        .. tostring(m28Act) .. ', fin de micro ' .. tostring(m28Resets and math.floor(m28Resets) or nil)
                        .. ', micro secondaire ' .. tostring(m28Low) .. ', maintenant ' .. math.floor(GetGameTimeSeconds()) .. ')')
                end
            end
        end
    end
end

local function WatchJob(i, brain, j)
    local now = GetGameTimeSeconds()
    local why = nil
    j.army = j.army or i
    if j.defense then
        if DefenseDoneAt(brain, j.pos) then why = j.defense .. ' finie' end
    elseif RelayDoneAt(brain, j.pos) then
        why = 'relais fini' Count(i, 'built')
        -- v22 : l'ingenieur enchaine sur une defense a cote du relais
        if TryDefense(i, brain, j) then
            LOG(PREFIX .. 'armee ' .. i .. ' : pose de relais terminee (relais fini), defense en cours')
            return
        end
    end
    if why then
        -- fini
    elseif not Valid(j.eng) then why = 'ingenieur perdu'
    elseif j.eng.SNLocked then why = 'ingenieur en panne'
    elseif now - j.started > (j.timeout or CFG.JobTimeout) and not Extend(j, now) then
        local p = j.eng:GetPosition()
        j.timedOut = true
        why = 'delai depasse ; ingenieur a ' .. math.floor(VDist2(p[1], p[3], j.pos[1], j.pos[3]))
            .. ' de la place, reserve ' .. math.floor(j.eng.SNReserve or 100) .. ' %'
            .. (j.eng.SNLocked and ', EN PANNE' or '') .. (j.eng:IsIdleState() and ', inactif' or '')
            .. (j.eng:IsUnitState('Moving') and ', en mouvement' or '') .. (j.eng:IsUnitState('Building') and ', construit' or '')
    elseif j.eng:IsIdleState() then
        j.idle = j.idle or now
        if now - j.idle >= CFG.ReissueSeconds then
            j.idle = nil
            IssueBuildMobile({ j.eng }, j.pos, j.bpId, {})
            j.reissued = (j.reissued or 0) + 1
            if j.reissued > 2 then why = 'ordre refuse' end
        end
    else
        j.idle = nil
    end
    if why then
        -- v21 : un delai depasse ne condamne plus la place (sur une carte
        -- d'iles le trajet depasse souvent l'estimation en ligne droite)
        if why ~= 'relais fini' and not j.timedOut and not j.defense then
            badSpots[i] = badSpots[i] or {}
            table.insert(badSpots[i], { j.pos[1], j.pos[3] })
        end
        Release(j.eng)
        j.done = true
        LOG(PREFIX .. 'armee ' .. i .. ' : pose de ' .. j.bpId .. ' terminee (' .. why .. ')')
        if j.defense then Count(i, 'defenses') end
    end
end

--------------------------------------------------------------------------------
-- Amelioration des relais satures
--------------------------------------------------------------------------------
local function TryUpgrade(i, brain, nodes)
    for _, n in ipairs(nodes) do
        local r = n.unit
        if n.relay and Valid(r) and not r:IsUnitState('Upgrading') and (n.demand or 0) >= n.cap * CFG.Saturation then
            local bp = r:GetBlueprint()
            local nextId = bp.General.UpgradesTo
            if nextId and nextId ~= '' and __blueprints[nextId] then
                if RMLocked(i, nextId) then RMBuy(i, nextId) return end
                local nbp = __blueprints[nextId]
                local massIncome = brain:GetEconomyIncome('MASS') * 10
                local needMass = (nbp.Economy.BuildCostMass or 0) / CFG.MassSeconds
                local upkeep = (nbp.Economy.MaintenanceConsumptionPerSecondEnergy or 0)
                             - (bp.Economy.MaintenanceConsumptionPerSecondEnergy or 0)
                local drain = (nbp.Economy.BuildCostEnergy or 0) / math.max(nbp.Economy.BuildTime or 1, 1)
                              * (r:GetBuildRate() or 1)
                if massIncome >= needMass and ESurplus(brain) >= upkeep * CFG.EnergyMargin + drain then
                    IssueUpgrade({ r }, nextId)
                    Count(i, 'upgrades')
                    LOG(PREFIX .. 'armee ' .. i .. ' : relais sature (' .. math.floor(n.demand) .. '/' .. n.cap
                        .. ' pts/s), amelioration vers ' .. nextId)
                end
                return
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Repli des unites a reserve basse
--------------------------------------------------------------------------------
local function InCombat(u)
    for k = 1, u:GetWeaponCount() do
        local w = u:GetWeapon(k)
        if w and w:WeaponHasTarget() then return true end
    end
    return false
end

local function Retreat(i, brain, nodes)
    local n = 0
    local now = GetGameTimeSeconds()
    for _, u in ipairs(brain:GetListOfUnits(categories.MOBILE * (categories.LAND + categories.NAVAL), false) or {}) do
        if n >= CFG.MaxRetreats then break end
        -- v6 : jamais les ingenieurs ni les unites deja en micro speciale (ingenieurs
        -- reserves par EvolvingCap DLAI Compat pour le Centre : le repli effacait
        -- leur ordre de construction, log game_28199136)
        if Valid(u) and u.SNSupplied == false and (u.SNReserve or 100) < CFG.RetreatBelow
           and (u.SNAIRetreatUntil or 0) < now and not u:IsUnitState('Attached')
           and not EntityCategoryContains(categories.ENGINEER, u)
           and not u.EVCProtected and not u[M28UnitInfo.refbSpecialMicroActive] and not InCombat(u) then
            local p = u:GetPosition()
            local best, bd = nil, nil
            for _, nd in ipairs(nodes) do
                if not nd.unit.Dead then
                    local d = VDist2(p[1], p[3], nd.x, nd.z)
                    if bd == nil or d < bd then best, bd = nd, d end
                end
            end
            if best then
                Reserve(u, CFG.RetreatMicro)
                IssueMove({ u }, { best.x, GetSurfaceHeight(best.x, best.z), best.z })
                u.SNAIRetreatUntil = now + CFG.RetreatMicro
                n = n + 1
            end
        end
    end
    if n > 0 then
        for k = 1, n do Count(i, 'retreats') end
        dbg('armee ' .. i .. ' : ' .. n .. ' unite(s) renvoyee(s) se ravitailler')
    end
end

-- v19 : commandant (batterie) presque vide et hors du reseau : retour vers le
-- noeud fixe le plus proche pour recharger. Jamais en combat, en
-- construction ou deja en micro speciale ; au plus une fois par minute.
local function CommanderReturn(i, brain, nodes)
    if not SN.GetBattery then return end
    local now = GetGameTimeSeconds()
    -- v20 : ACU de soutien seulement. L'ACU reste autonome (sa batterie ne
    -- sert qu'a ravitailler les autres) : on ne touche plus a ses ordres M28.
    for _, u in ipairs(brain:GetListOfUnits(categories.SUBCOMMANDER - categories.COMMAND, false) or {}) do
        if Valid(u) then
            local pct, charging = SN.GetBattery(u)
            if pct and pct < CFG.CommanderReturnBelow and not charging
               and (u.SNAIReturnUntil or 0) < now and not InCombat(u)
               and not u:IsUnitState('Building') and not u:IsUnitState('Upgrading')
               and not u.EVCProtected and not u[M28UnitInfo.refbSpecialMicroActive] then
                local p = u:GetPosition()
                local best, bd = nil, nil
                for _, nd in ipairs(nodes) do
                    if Valid(nd.unit) then
                        local d = VDist2(p[1], p[3], nd.x, nd.z)
                        if bd == nil or d < bd then best, bd = nd, d end
                    end
                end
                if best then
                    Reserve(u, CFG.CommanderReturnMicro)
                    IssueMove({ u }, { best.x, GetSurfaceHeight(best.x, best.z), best.z })
                    u.SNAIReturnUntil = now + 60
                    LOG(PREFIX .. 'armee ' .. i .. ' : ACU de soutien ' .. tostring(u.UnitId) .. ' batterie a '
                        .. math.floor(pct) .. ' %, retour au reseau (' .. math.floor(bd) .. ')')
                end
            end
        end
    end
end

local function Tick(i, brain)
    local st = SN.GetState(i)
    if not st.active or not st.subject or not st.graph then return end
    local nodes = st.graph.nodes
    -- relais proteges des sacrifices de M28 pres du cap (EvolvingCap DLAI Compat)
    for _, nd in ipairs(nodes) do if nd.relay and Valid(nd.unit) then nd.unit.EVCProtected = true end end
    EnergyAlert(i, brain, nodes)
    Retreat(i, brain, nodes)
    CommanderReturn(i, brain, nodes)
    TryUpgrade(i, brain, nodes)
    local list = jobs[i] or {}
    local keep = {}
    for _, j in ipairs(list) do
        WatchJob(i, brain, j)
        if not j.done then table.insert(keep, j) end
    end
    jobs[i] = keep
    local engCount = table.getn(brain:GetListOfUnits(categories.ENGINEER - categories.COMMAND - categories.SUBCOMMANDER - categories.POD, false) or {})
    local maxJobs = math.min(CFG.MaxJobs, 1 + math.floor(engCount / CFG.EngineersPerJob))
    if table.getn(keep) < maxJobs then TryBuild(i, brain, nodes) end
end

-- v22 : reprise apres la micro de M28. game_28248271 / 28248547 : 445 reprises d'ingenieurs
-- a M28, l'heure de fin de micro etant a moins de 3 s de l'heure de jeu au lieu de nos
-- +1200 s : M28Micro.TrackTemporaryUnitMicro (esquive de bombes, de missiles, etc.)
-- s'applique a toute unite, ingenieurs en chantier compris, la reecrit (maintenant + n s)
-- et remet le drapeau. M28 gere ses propres ingenieurs ainsi : la micro les interrompt,
-- puis son gestionnaire d'ingenieurs leur redonne l'ordre. Nous faisons pareil : la micro
-- s'execute (l'ingenieur esquive), puis, des qu'elle est finie, l'ingenieur de chantier
-- (EVCProtected, pose par Reserve de SupplyAI et de CapAI) est re-reserve et son ordre de
-- pose redonne, avant que M28 ne le reaffecte. M28Micro est un module FAF : les appels
-- internes passent par la meme table, le remplacement vaut donc pour tous les appelants.
local shield = { interrupted = 0, resumed = 0, logged = 0 }

local function ResumeAfterMicro(u, seconds)
    WaitSeconds(seconds + 0.3)
    -- une autre micro a pu prolonger la premiere : on attend la derniere
    for _ = 1, 6 do
        if not Valid(u) or not u.EVCProtected then return end
        local untilT = u[M28UnitInfo.refiGameTimeToResetMicroActive]
        if u[M28UnitInfo.refbSpecialMicroActive] and untilT and untilT > GetGameTimeSeconds() + 0.1
           and untilT < GetGameTimeSeconds() + 60 then
            WaitSeconds(untilT - GetGameTimeSeconds() + 0.3)
        else
            break
        end
    end
    if not Valid(u) or not u.EVCProtected then return end
    u[M28UnitInfo.refbSpecialMicroActive] = true
    u[M28UnitInfo.refiGameTimeMicroStarted] = GetGameTimeSeconds()
    u[M28UnitInfo.refiGameTimeToResetMicroActive] = GetGameTimeSeconds() + CFG.ReserveMax
    pcall(M28Engineer.ClearEngineerTracking, u)
    for i = 1, table.getn(ArmyBrains) do
        for _, j in ipairs(jobs[i] or {}) do
            if j.eng == u and not j.done then
                if not (u:IsUnitState('Building') or u:IsUnitState('Repairing')) then
                    IssueClearCommands({ u })
                    IssueBuildMobile({ u }, j.pos, j.bpId, {})
                end
                shield.resumed = shield.resumed + 1
                return
            end
        end
    end
end

local function InstallMicroShield()
    local ok, M28Micro = pcall(import, '/mods/DarkLegacyAI/lua/AI/M28Micro.lua')
    if not ok or type(M28Micro) ~= 'table' or type(M28Micro.TrackTemporaryUnitMicro) ~= 'function' then
        WARN(PREFIX .. 'reprise apres micro non installee (M28Micro introuvable)')
        return
    end
    -- le module est un environnement FAF strict : lire une globale inexistante leve une erreur
    if rawget(M28Micro, 'WAFL_SNShield') then return end
    local old = M28Micro.TrackTemporaryUnitMicro
    M28Micro.TrackTemporaryUnitMicro = function(u, seconds, tracking, lowerPriority)
        local held = u and not u.Dead and u.EVCProtected and EntityCategoryContains(categories.ENGINEER, u)
        local r = old(u, seconds, tracking, lowerPriority)
        if held and type(seconds) == 'number' and seconds > 0 and seconds < 60 then
            shield.interrupted = shield.interrupted + 1
            if shield.logged < 5 then
                shield.logged = shield.logged + 1
                local tb = ''
                pcall(function() tb = debug.traceback('', 2) end)
                LOG(PREFIX .. 'micro M28 de ' .. tostring(seconds) .. ' s sur un ingenieur de chantier ' .. tostring(u:GetUnitId())
                    .. ' (appel ' .. shield.interrupted .. '), reprise a sa fin ' .. string.sub(tostring(tb), 1, 500))
            end
            ForkThread(ResumeAfterMicro, u, seconds)
        end
        return r
    end
    rawset(M28Micro, 'WAFL_SNShield', true)
    LOG(PREFIX .. 'reprise apres micro M28 installee')
end

function Start()
    if not SN.IsActive() then LOG(PREFIX .. 'Supply Network inactif') return end
    local list = {}
    for i, brain in ArmyBrains do
        if brain.M28AI and not brain:IsDefeated() and SN.GetState(i).subject then table.insert(list, i) end
    end
    table.sort(list)
    LOG(PREFIX .. 'actif pour ' .. table.getn(list) .. ' IA M28')
    if table.getn(list) == 0 then return end
    local last = 0
    InstallMicroShield()
    ForkThread(function()
        while true do
            GuardJobs()
            WaitSeconds(CFG.GuardSeconds)
        end
    end)
    ForkThread(function()
        while true do
            -- v15 : une IA par tick (toutes dans le meme tick faisaient un pic)
            for _, i in ipairs(list) do
                local brain = ArmyBrains[i]
                if brain and not brain:IsDefeated() then
                    local ok, err = pcall(Tick, i, brain)
                    if not ok then WARN(PREFIX .. 'erreur armee ' .. i .. ' : ' .. tostring(err)) end
                end
                WaitTicks(1)
            end
            if GetGameTimeSeconds() - last >= 300 then
                last = GetGameTimeSeconds()
                for _, i in ipairs(list) do
                    local c = counts[i]
                    if c then
                        LOG(PREFIX .. 'armee ' .. i .. ' : ' .. c.built .. ' relais poses, ' .. c.upgrades
                            .. ' ameliorations, ' .. c.retreats .. ' replis, ' .. (c.defenses or 0) .. ' defenses, ' .. guardTaken .. ' reprises d\'ingenieur a M28 (tous chantiers), ' .. shield.interrupted .. ' micros M28 sur ingenieurs de chantier, ' .. shield.resumed .. ' reprises apres micro')
                    end
                end
            end
            WaitSeconds(CFG.CheckSeconds)
        end
    end)
end
