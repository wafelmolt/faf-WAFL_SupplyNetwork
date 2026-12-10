--------------------------------------------------------------------------------
-- SupplyNetwork DLAI Compat (CapAI.lua, ex EvolvingCap DLAI Compat) - pilotage du Centre logistique pour les IA M28
--
-- Toutes les 5 s, pour chaque IA M28 vivante :
--   1. "Signal" : l'IA est bloquee si (unites / cap) >= SignalRatio
--   2. Pas de Centre -> on reserve un ingenieur (M28 le laisse tranquille
--      grace au drapeau de micro speciale), on pose le Centre pres de la
--      base de depart, 2 ingenieurs viennent aider ; puis on rend la main.
--   3. Centre fini et IA bloquee -> amelioration vers le palier suivant si
--      l'economie suit. Si ResearchMode verrouille ce palier, on lance la
--      recherche U_<id> a la place (ResearchMode debloque aussi tout seul
--      les unites de mod de l'IA a chaque tier).
-- Tout est deterministe (meme calcul chez tous les joueurs).
--------------------------------------------------------------------------------
local Cap = import('/mods/WAFL_SupplyNetwork/lua/CapManager.lua')
local M28UnitInfo = import('/mods/DarkLegacyAI/lua/AI/M28UnitInfo.lua')
local M28Engineer = import('/mods/DarkLegacyAI/lua/AI/M28Engineer.lua')
local M28Orders = import('/mods/DarkLegacyAI/lua/AI/M28Orders.lua')
local M28Overseer = import('/mods/DarkLegacyAI/lua/AI/M28Overseer.lua')

local CFG = {
    CheckSeconds   = 5,
    SignalRatio    = 0.90, -- unites / cap au-dela duquel l'IA est "bloquee" (log)
    -- v13 : on anticipe (log game_28199136 : pose lancee a 90 %, ~8 min de
    -- chantier pendant lesquelles M28 sacrifiait ses T1, 103 -> 41 unites)
    BuildRatio     = 0.60, -- (v13) remplace en v19 par BuildEarly*
    -- v19 (Wafèlmolt : le Centre doit etre une priorite absolue de l'IA ; et le
    -- palier 1 ne releve plus le cap) : pose des que l'IA a 30 % du cap OU
    -- 4 min de jeu, comme un joueur qui le pose tot
    BuildEarlyRatio   = 0.30,
    BuildEarlySeconds = 240,
    -- chantier jamais abandonne : sans progres pendant SwapSeconds, l'equipe
    -- est relevee par des ingenieurs frais (ceux relaches se reposent RestSeconds,
    -- ils sont souvent a court de ravitaillement Supply Network)
    SwapSeconds    = 45,
    RestSeconds    = 90,
    -- renforts proportionnes : assez d'ingenieurs pour finir en TargetSeconds
    TargetSeconds  = 150,
    MinTeam        = 3,
    MaxTeam        = 12,
    UpgradeRatio   = 0.75, -- amelioration / recherche des 75 % du cap
    -- abandon seulement si la construction n'avance plus (v3 : delai fixe de
    -- 6 min trop court, un T1 seul met ~7 min pour 2000 de masse)
    StallTimeout   = 120,  -- s sans progres avant de rendre les ingenieurs
    Assisters      = 4,    -- ingenieurs en renfort sur la pose
    -- economie minimale pour lancer l'amelioration vers le palier k :
    -- revenu masse/s >= cout masse / MassSeconds
    -- surplus energie/s >= entretien du palier suivant x EnergyMargin
    MassSeconds    = 600,
    RetryCooldown  = 10,   -- v19 : relance quasi immediate (etait 60)
    EnergyMargin   = 3.0,  -- v21 (Wafèlmolt) : etait 2.0, trop de coupures d'energie
    -- v21 : rythme des ameliorations freine (l'IA etait tres en avance sur les
    -- joueurs) et economie d'energie stable exigee
    MinEnergyStored  = 0.5, -- reserve d'energie au moins a moitie pleine
    -- v22 (Wafèlmolt, sceptique sur les minuteurs : M28 risquerait de rester
    -- bloque sans comprendre) : plus de delai fixe, seulement l'etat de l'eco
    UpgradeCooldown  = 0,
    ShortageCooldown = 0,   -- pas d'amelioration pendant une coupure / un compte a rebours
    -- v22 : ne pas (re)poser le Centre dans une zone tenue par l'ennemi
    ThreatRadius     = 60,  -- rayon de recherche d'unites ennemies armees
    ThreatCount      = 3,   -- a partir de 3 unites armees, la zone est jugee dangereuse
    AssistUpgrades   = false, -- plus d'ingenieurs en renfort sur les ameliorations
    BadSpotRadius  = 20,   -- rayon autour d'un emplacement rate (0 %) qu'on evite ensuite
    ReissueSeconds = 15,   -- ingenieur reserve inactif depuis 15 s -> on redonne l'ordre
    Debug          = false,
}
local PREFIX = '[EvolvingCapAI] '
local FACTION_PREFIX = { [1] = 'evu', [2] = 'eva', [3] = 'evr', [4] = 'evs' }

local job = {}        -- [armee] = { eng=, helpers=, bpId=, started= }
local lastSignal = {} -- [armee] = bool (pour ne logger qu'au changement)
local cooldown = {}   -- [armee] = heure avant laquelle on ne relance pas de pose
local inCapCheck = nil -- armee dont M28 execute CheckUnitCap en ce moment
local overcapLogged = {}
local lastCenter = {}  -- [armee] = avait un Centre fini au dernier passage
local researchUntil = {} -- [armee] = heure jusqu'a laquelle une recherche de palier est supposee en cours
local threatLogged = {}
local bestLevel = {}  -- [armee] = plus haut palier deja atteint (rattrapage apres destruction)
local seenLevel = {}
local lastLevelUp = {}  -- [armee] = heure du dernier palier atteint
local lastShortage = {} -- [armee] = derniere heure ou le Centre manquait d'energie
local badSpots = {}    -- [armee] = { {x,z}, ... } emplacements ou la pose n'a jamais demarre

local function dbg(msg) if CFG.Debug then LOG(PREFIX .. msg) end end

local function Valid(u) return u and not u.Dead and not u:BeenDestroyed() end

-- v21 (snapshot 07/12) : jamais -1 comme heure de fin. Le fil de remise a zero de M28
-- (M28Micro.ForkedResetMicroFlag) remet le drapeau a false s'il se reveille apres notre
-- reservation et trouve now > heure de fin : l'IA perdait ses ingenieurs de chantier du
-- Centre. Avec une heure future, il se rendort. Release la remet a now.
local RESERVE_MAX = 1200
local function Reserve(eng)
    eng.EVCProtected = true
    eng[M28UnitInfo.refbSpecialMicroActive] = true
    eng[M28UnitInfo.refiGameTimeMicroStarted] = GetGameTimeSeconds()
    eng[M28UnitInfo.refiGameTimeToResetMicroActive] = GetGameTimeSeconds() + RESERVE_MAX  -- jusqu'a liberation
    pcall(M28Engineer.ClearEngineerTracking, eng)
    IssueClearCommands({ eng })
end

local function Release(eng)
    if not Valid(eng) then return end
    eng.EVCProtected = nil
    eng[M28UnitInfo.refbSpecialMicroActive] = false
    eng[M28UnitInfo.refiGameTimeToResetMicroActive] = GetGameTimeSeconds()
    IssueClearCommands({ eng })
end

local function EndJob(i, why)
    local j = job[i]
    if not j then return end
    Release(j.eng)
    for _, h in j.helpers do Release(h) end
    if j.pos and j.frac < 0 and why ~= 'Centre fini' then
        badSpots[i] = badSpots[i] or {}
        table.insert(badSpots[i], { j.pos[1], j.pos[3] })
        LOG(PREFIX .. 'armee ' .. i .. ' : emplacement ' .. math.floor(j.pos[1]) .. ',' .. math.floor(j.pos[3])
            .. ' ecarte (la pose n\'a jamais demarre)')
    end
    job[i] = nil
    if why ~= 'Centre fini' then cooldown[i] = GetGameTimeSeconds() + CFG.RetryCooldown end
    LOG(PREFIX .. 'armee ' .. i .. ' : pose du Centre terminee (' .. why .. (j.reissued and (', ' .. j.reissued .. ' relance(s)') or '') .. ')')
end

local function GetCenter(brain)
    for _, u in brain:GetListOfUnits(categories.EVOCAP, false) or {} do
        if Valid(u) then
            u.EVCProtected = true -- jamais sacrifie par M28 pres du cap
            return u
        end
    end
    return nil
end

-- M28 (CheckUnitCap) detruit lui-meme des unites T1 quand il approche du cap :
-- il tuait l'ingenieur reserve (log v1 : "ingenieur perdu" a chaque pose) et
-- tuerait le Centre palier 1-3 (TECH1). On remplace a chaud la fonction de
-- M28Orders qu'il appelle, sans hook de fichier DLAI.
-- un chantier de Centre, une amelioration ou une recherche de palier est en
-- cours : le cap va monter, inutile que M28 detruise ses unites
local progressLogged = {}
local function CenterInProgress(i)
    if job[i] then return true end
    local brain = ArmyBrains[i]
    if not brain then return false end
    for _, u in brain:GetListOfUnits(categories.EVOCAP, false) or {} do
        if Valid(u) and (u:GetFractionComplete() < 1 or u:IsUnitState('Upgrading')) then return true end
    end
    if (researchUntil[i] or 0) > GetGameTimeSeconds() then return true end
    progressLogged[i] = nil
    return false
end

local function InstallKillGuard()
    local old = M28Orders.IssueTrackedKillUnit
    if not old then WARN(PREFIX .. 'IssueTrackedKillUnit introuvable, protection inactive') return end
    -- v18 (log game_28202355) : CheckUnitCap pose le drapeau refbTriedToKill
    -- AVANT d'appeler IssueTrackedKillUnit, et une unite deja marquee ne compte
    -- plus dans sa limite de 10 destructions par passage. Chaque refus laissait
    -- donc une unite vivante marquee ; des que la protection s'arretait (fin
    -- d'amelioration du Centre, fin de la fenetre de recherche), le passage
    -- suivant tuait d'un coup TOUTES les unites marquees (3 IA : ~600 unites
    -- en un tick, nouveau Centre palier 4 compris). Un refus efface maintenant
    -- ce drapeau : il ne laisse aucune trace.
    local TRIED = M28UnitInfo.refbTriedToKill or 'M28TryKill'
    local function Refuse(oUnit)
        if oUnit then oUnit[TRIED] = nil end
    end
    M28Orders.IssueTrackedKillUnit = function(oUnit, a, b, c, d)
        -- v18 : tout Centre est protege, y compris le palier qui vient de
        -- naitre d'une amelioration (nouvelle entite, pas encore marquee
        -- EVCProtected ; palier 4+ = STRUCTURE TECH2, que M28 detruit)
        if oUnit and (oUnit.EVCProtected or (not oUnit.Dead and EntityCategoryContains(categories.EVOCAP, oUnit))) then
            oUnit.EVCProtected = true
            dbg('M28 voulait detruire ' .. tostring(oUnit.UnitId) .. ' : protege')
            Refuse(oUnit)
            return
        end
        -- Centre detruit : le cap retombe au depart mais l'anti-blocage le tient
        -- au niveau du total d'unites. M28 se croit alors en permanence au cap et
        -- sacrifierait son armee 10 unites a la fois jusqu'au cap de depart.
        -- Tant que l'armee est au-dessus de sa cible, on refuse ces sacrifices
        -- (seulement ceux de CheckUnitCap) : elle ne peut de toute facon plus
        -- rien produire, et elle reconstruit son Centre.
        local i = inCapCheck
        if i and oUnit and not oUnit.Dead and oUnit:GetArmy() == i and CenterInProgress(i) then
            if not progressLogged[i] then
                progressLogged[i] = true
                LOG(PREFIX .. 'armee ' .. i .. ' : Centre en chantier / amelioration, M28 ne sacrifie pas ses unites')
            end
            Refuse(oUnit)
            return
        end
        if i and oUnit and not oUnit.Dead and oUnit:GetArmy() == i then
            local st = Cap.GetState(i)
            if st.active and st.cap and GetArmyUnitCostTotal(i) > st.cap then
                if not overcapLogged[i] then
                    overcapLogged[i] = true
                    LOG(PREFIX .. 'armee ' .. i .. ' : au-dessus du cap apres perte du Centre, M28 ne sacrifie pas ses unites')
                end
                Refuse(oUnit)
                return
            end
        end
        return old(oUnit, a, b, c, d)
    end
    local oldCheck = M28Overseer.CheckUnitCap
    if oldCheck then
        M28Overseer.CheckUnitCap = function(aiBrain, a, b, c)
            local prev = inCapCheck
            inCapCheck = aiBrain and aiBrain:GetArmyIndex()
            local ok, err = pcall(oldCheck, aiBrain, a, b, c)
            inCapCheck = prev
            if not ok then error(err, 0) end
        end
    else
        WARN(PREFIX .. 'CheckUnitCap introuvable : sacrifices apres perte du Centre non bloques')
    end
end

-- id du Centre palier 1 qu'un ingenieur de l'armee sait poser
local function BaseIdFor(brain, eng)
    local pref = FACTION_PREFIX[brain:GetFactionIndex()]
    local ids = { pref and (pref .. '0101') }
    for _, p in FACTION_PREFIX do table.insert(ids, p .. '0101') end
    for _, id in ids do
        if id and __blueprints[id] and eng:CanBuild(id) then return id end
    end
    return nil
end

-- ingenieurs disponibles, tries (tier le plus haut puis le plus proche de la base)
local function Engineers(brain, home)
    local list = {}
    local cat = categories.ENGINEER - categories.COMMAND - categories.SUBCOMMANDER - categories.POD
    for _, u in brain:GetListOfUnits(cat, false) or {} do
        if Valid(u) and u:GetFractionComplete() >= 1 and not u[M28UnitInfo.refbSpecialMicroActive]
           and not u:IsUnitState('Attached') and (u.EVCRestUntil or 0) <= GetGameTimeSeconds() then
            table.insert(list, u)
        end
    end
    local function score(u)
        local p = u:GetPosition()
        local d = VDist2(p[1], p[3], home[1], home[3])
        local t = (EntityCategoryContains(categories.TECH3, u) and 3)
               or (EntityCategoryContains(categories.TECH2, u) and 2) or 1
        -- v11 : la distance compte d'abord (un T3 a l'autre bout de la carte
        -- n'arrivait jamais), le tier ne vaut que 60 de distance par niveau
        return t * 60 - d
    end
    table.sort(list, function(a, b)
        local sa, sb = score(a), score(b)
        if sa ~= sb then return sa > sb end
        return a:GetEntityId() < b:GetEntityId()
    end)
    return list
end

-- emplacement libre en spirale autour de la base de depart
local function NearBadSpot(i, x, z)
    for _, b in badSpots[i] or {} do
        if VDist2(x, z, b[1], b[2]) < CFG.BadSpotRadius then return true end
    end
    return false
end

-- unites ennemies armees pres d'un point (deterministe, meme calcul partout)
local THREAT_CAT = (categories.MOBILE * (categories.DIRECTFIRE + categories.INDIRECTFIRE + categories.BOMBER + categories.GROUNDATTACK))
                 + (categories.STRUCTURE * categories.DEFENSE * (categories.DIRECTFIRE + categories.INDIRECTFIRE))
local function Threatened(brain, pos)
    local t = brain:GetUnitsAroundPoint(THREAT_CAT, pos, CFG.ThreatRadius, 'Enemy') or {}
    local n = 0
    for _, u in t do
        if not u.Dead then n = n + 1 if n >= CFG.ThreatCount then return true end end
    end
    return false
end

local function FindSpot(brain, bpId, home)
    local i = brain:GetArmyIndex()
    for r = 14, 70, 6 do
        for step = 0, 11 do
            local a = step * math.pi / 6
            local x, z = home[1] + r * math.cos(a), home[3] + r * math.sin(a)
            local pos = { x, GetSurfaceHeight(x, z), z }
            if not NearBadSpot(i, x, z) and brain:CanBuildStructureAt(bpId, pos) and not Threatened(brain, pos) then return pos end
        end
    end
    return nil
end

local function StartBuild(i, brain)
    local sx, sz = brain:GetArmyStartPos()
    local home = { sx, 0, sz }
    local engs = Engineers(brain, home)
    local builder, bpId = nil, nil
    for _, e in engs do
        bpId = BaseIdFor(brain, e)
        if bpId then builder = e break end
    end
    if not builder then dbg('armee ' .. i .. ' : aucun ingenieur ne sait poser le Centre') return end
    local pos = FindSpot(brain, bpId, home)
    if not pos then
        if not threatLogged[i] then
            threatLogged[i] = true
            LOG(PREFIX .. 'armee ' .. i .. ' : aucune place sure pour le Centre (zone tenue par l\'ennemi ou occupee), on attend')
        end
        return
    end
    threatLogged[i] = nil

    Reserve(builder)
    IssueBuildMobile({ builder }, pos, bpId, {})
    local helpers = {}
    for _, e in engs do
        if table.getn(helpers) >= CFG.Assisters then break end
        if e ~= builder then
            Reserve(e)
            IssueGuard({ e }, builder)
            table.insert(helpers, e)
        end
    end
    job[i] = { eng = builder, helpers = helpers, bpId = bpId, started = GetGameTimeSeconds(),
               lastProgress = GetGameTimeSeconds(), frac = -1, pos = pos, idleSince = {} }
    LOG(PREFIX .. 'armee ' .. i .. ' (' .. tostring(brain.Nickname) .. ') : cap bloquant, pose de ' .. bpId
        .. ' en ' .. math.floor(pos[1]) .. ',' .. math.floor(pos[3]))
end

-- Centre commence mais pas fini (pose abandonnee, ingenieurs tues...) :
-- on renvoie des ingenieurs le terminer au lieu de le laisser a l'abandon
local function StartFinish(i, brain, center, what)
    what = what or 'finir le Centre'
    if Threatened(brain, center:GetPosition()) then
        if not threatLogged[i] then
            threatLogged[i] = true
            LOG(PREFIX .. 'armee ' .. i .. ' : Centre inacheve sous la menace ennemie, on attend que la zone soit degagee')
        end
        return
    end
    threatLogged[i] = nil
    local engs = Engineers(brain, center:GetPosition())
    local team = {}
    for _, e in engs do
        if table.getn(team) > CFG.Assisters then break end
        Reserve(e)
        table.insert(team, e)
    end
    if table.getn(team) == 0 then dbg('armee ' .. i .. ' : aucun ingenieur pour finir le Centre') return end
    IssueRepair(team, center)
    local helpers = {}
    for k = 2, table.getn(team) do table.insert(helpers, team[k]) end
    job[i] = { eng = team[1], helpers = helpers, bpId = center.UnitId, started = GetGameTimeSeconds(),
               lastProgress = GetGameTimeSeconds(), frac = -1, idleSince = {} }
    LOG(PREFIX .. 'armee ' .. i .. ' : ' .. table.getn(team) .. ' ingenieur(s) envoyes ' .. what .. ' ('
        .. math.floor(center:GetFractionComplete() * 100) .. ' %)')
end

local function TryUpgrade(i, brain, center)
    if center:GetFractionComplete() < 1 or center:IsUnitState('Upgrading') then return end
    local bp = center:GetBlueprint()
    local nextId = bp.General.UpgradesTo
    if not nextId or nextId == '' or not __blueprints[nextId] then return end

    -- verrou ResearchMode -> lancer la recherche
    local RM = rawget(_G, 'RSR_Control')
    if RM and RM.BuildLocked and RM.BuildLocked(i, nextId) then
        if RM.OnBuy then
            RM.OnBuy({ army = i, id = 'U_' .. nextId, count = 1 })
            researchUntil[i] = GetGameTimeSeconds() + 30
            dbg('armee ' .. i .. ' : recherche U_' .. nextId .. ' demandee')
        end
        return
    end

    -- v21 : pas trop vite, et seulement avec une energie stable
    local now = GetGameTimeSeconds()
    if now - (lastLevelUp[i] or -1e9) < CFG.UpgradeCooldown then return end
    if (lastShortage[i] or -1e9) >= now - CFG.ShortageCooldown then return end
    if (brain:GetEconomyStoredRatio('ENERGY') or 0) < CFG.MinEnergyStored then return end

    -- economie (revenus par tick x 10 = par seconde)
    local nbp = __blueprints[nextId]
    local massIncome = brain:GetEconomyIncome('MASS') * 10
    local eSurplus = (brain:GetEconomyIncome('ENERGY') - brain:GetEconomyRequested('ENERGY')) * 10
    local needMass = (nbp.Economy.BuildCostMass or 0) / CFG.MassSeconds
    local upkeep = (nbp.Economy.MaintenanceConsumptionPerSecondEnergy or 0)
                 - (bp.Economy.MaintenanceConsumptionPerSecondEnergy or 0)
    -- v11 : l'amelioration consomme elle-meme de l'energie pendant sa duree
    -- (log game_28198653 : coupures juste apres chaque lancement)
    local bt = nbp.Economy.BuildTime or 1
    local drain = (nbp.Economy.BuildCostEnergy or 0) / math.max(bt, 1) * (center:GetBuildRate() or 1)
    local needE = upkeep * CFG.EnergyMargin + drain
    if massIncome < needMass or eSurplus < needE then
        dbg('armee ' .. i .. ' : eco insuffisante pour ' .. nextId .. ' (masse ' .. math.floor(massIncome)
            .. '/' .. math.floor(needMass) .. ', surplus E ' .. math.floor(eSurplus) .. '/' .. math.floor(needE) .. ')')
        return
    end
    IssueUpgrade({ center }, nextId)
    LOG(PREFIX .. 'armee ' .. i .. ' (' .. tostring(brain.Nickname) .. ') : amelioration vers ' .. nextId)
end

-- equipe du chantier (constructeur + renforts encore valides)
local function Team(j)
    local t = {}
    if Valid(j.eng) then table.insert(t, j.eng) end
    for _, h in j.helpers do if Valid(h) and h ~= j.eng then table.insert(t, h) end end
    return t
end

-- ajoute des ingenieurs frais au chantier jusqu'a la vitesse voulue
local function Recruit(i, brain, j, c, wantRate, wantCount)
    local team = Team(j)
    local rate = 0
    for _, e in team do rate = rate + (e:GetBuildRate() or 0) end
    local n = table.getn(team)
    if (rate >= wantRate and n >= CFG.MinTeam) or n >= CFG.MaxTeam then return 0 end
    local where = (c and c:GetPosition()) or j.pos
    if not where then return 0 end
    local added = 0
    for _, e in Engineers(brain, where) do
        if n >= CFG.MaxTeam or (rate >= wantRate and n >= math.max(CFG.MinTeam, wantCount or 0)) then break end
        -- sans Centre pose, le premier recrue doit savoir le poser ; les
        -- autres attendent qu'un constructeur soit designe
        local canLead = c or e:CanBuild(j.bpId)
        if Valid(j.eng) or canLead then
            Reserve(e)
            if c and c:GetFractionComplete() < 1 then IssueRepair({ e }, c)
            elseif Valid(j.eng) and e ~= j.eng then IssueGuard({ e }, j.eng) end
            if not Valid(j.eng) then
                j.eng = e
                if not c and j.pos then IssueBuildMobile({ e }, j.pos, j.bpId, {}) end
            else
                table.insert(j.helpers, e)
            end
            rate = rate + (e:GetBuildRate() or 0)
            n = n + 1
            added = added + 1
        end
    end
    return added
end

local function Tick(i, brain)
    local st = Cap.GetState(i)
    if not st.active then return end

    local now0 = GetGameTimeSeconds()
    if (st.level or 0) > (seenLevel[i] or 0) then lastLevelUp[i] = now0 end
    seenLevel[i] = st.level or 0
    if (st.level or 0) > (bestLevel[i] or 0) then bestLevel[i] = st.level end
    for _, u in brain:GetListOfUnits(categories.EVOCAP, false) or {} do
        if Valid(u) and (u.EVCOffline or (u.EVCUnpowered or 0) > 0) then lastShortage[i] = now0 end
    end

    local cap = GetArmyUnitCap(i)
    local blocked = cap > 0 and GetArmyUnitCostTotal(i) >= cap * CFG.SignalRatio
    if blocked ~= lastSignal[i] then
        lastSignal[i] = blocked
        LOG(PREFIX .. 'armee ' .. i .. ' : signal cap ' .. (blocked and 'BLOQUANT' or 'ok')
            .. ' (' .. GetArmyUnitCostTotal(i) .. '/' .. cap .. ', palier ' .. st.level .. ')')
    end

    -- pose en cours : surveiller
    local j = job[i]
    if j then
        local c = GetCenter(brain)
        local now = GetGameTimeSeconds()
        local frac = c and c:GetFractionComplete() or -1
        if frac > j.frac + 0.001 then
            if j.frac >= 0 and math.floor(frac * 4) > math.floor(j.frac * 4) then
                LOG(PREFIX .. 'armee ' .. i .. ' : Centre a ' .. math.floor(frac * 100) .. ' %')
            end
            j.frac, j.lastProgress = frac, now
        end
        -- v11 : un ingenieur reserve qui reste inactif (ordre perdu) est relance
        local team = { j.eng }
        for _, h in j.helpers do table.insert(team, h) end
        for _, e in team do
            if Valid(e) then
                local id = e:GetEntityId()
                if e:IsIdleState() then
                    j.idleSince[id] = j.idleSince[id] or now
                    if now - j.idleSince[id] >= CFG.ReissueSeconds then
                        j.idleSince[id] = nil
                        if c and frac < 1 then IssueRepair({ e }, c)
                        elseif e == j.eng and j.pos then IssueBuildMobile({ e }, j.pos, j.bpId, {})
                        elseif Valid(j.eng) then IssueGuard({ e }, j.eng) end
                        dbg('armee ' .. i .. ' : ingenieur inactif relance')
                        j.reissued = (j.reissued or 0) + 1
                    end
                else
                    j.idleSince[id] = nil
                end
            end
        end
        if c and frac >= 1 then EndJob(i, 'Centre fini') return end
        -- v19 : plus d'abandon. Constructeur mort : un renfort prend le relais.
        if not Valid(j.eng) then
            local t = Team(j)
            if t[1] then
                j.eng = t[1]
                if c and frac < 1 then IssueRepair({ j.eng }, c)
                elseif j.pos then IssueBuildMobile({ j.eng }, j.pos, j.bpId, {}) end
            end
        end
        -- pas de progres : releve de l'equipe par des ingenieurs frais
        if now - j.lastProgress > CFG.SwapSeconds then
            local old = Team(j)
            for _, e in old do
                Release(e)
                e.EVCRestUntil = now + CFG.RestSeconds
            end
            j.eng, j.helpers, j.lastProgress = nil, {}, now
            j.swaps = (j.swaps or 0) + 1
            LOG(PREFIX .. 'armee ' .. i .. ' : chantier bloque depuis ' .. CFG.SwapSeconds .. ' s (Centre a '
                .. math.max(0, math.floor(frac * 100)) .. ' %), releve de ' .. table.getn(old) .. ' ingenieur(s)')
        end
        -- renforts proportionnes au travail restant
        local bt = (__blueprints[j.bpId] and __blueprints[j.bpId].Economy.BuildTime) or 2000
        local remaining = bt * (1 - math.max(0, frac))
        local where = (c and c:GetPosition()) or j.pos
        if where and Threatened(brain, where) then
            -- chantier attaque : on rend la main plutot que d'envoyer des
            -- ingenieurs a la mort (repris quand la zone sera degagee)
            EndJob(i, 'chantier sous la menace ennemie')
            return
        end
        local added = Recruit(i, brain, j, c, remaining / CFG.TargetSeconds, CFG.MinTeam)
        if added > 0 then
            LOG(PREFIX .. 'armee ' .. i .. ' : +' .. added .. ' ingenieur(s) sur le chantier ('
                .. table.getn(Team(j)) .. ' au total, Centre a ' .. math.max(0, math.floor(frac * 100)) .. ' %)')
        end
        if not Valid(j.eng) and not c then
            -- personne pour poser : on rendra la main et on relancera vite
            EndJob(i, 'aucun ingenieur disponible')
        end
        return
    end

    if (cooldown[i] or 0) > GetGameTimeSeconds() then return end
    local center = GetCenter(brain)
    if not center and lastCenter[i] then
        lastCenter[i] = nil
        LOG(PREFIX .. 'armee ' .. i .. ' : Centre perdu, reconstruction au prochain blocage (immediat si au-dessus du cap)')
    end
    if center and center:GetFractionComplete() >= 1 then
        lastCenter[i] = true
        if overcapLogged[i] and GetArmyUnitCostTotal(i) <= (st.cap or 0) then overcapLogged[i] = nil end
    end
    -- un Centre inacheve se termine meme si le cap ne bloque plus
    if center and center:GetFractionComplete() < 1 and not center:IsUnitState('Upgrading') then
        local upgrading = false
        for _, u in brain:GetListOfUnits(categories.EVOCAP, false) or {} do
            if Valid(u) and u ~= center and u:IsUnitState('Upgrading') then upgrading = true end
        end
        -- apres une destruction, l'IA refait tous ses paliers : tant qu'elle
        -- rattrape son ancien niveau, les ingenieurs aident les ameliorations
        local catchingUp = (st.level or 0) < (bestLevel[i] or 0)
        if upgrading and not CFG.AssistUpgrades and not catchingUp then return end
        StartFinish(i, brain, center, upgrading and 'aider l\'amelioration' or nil)
        return
    end
    local ratio = cap > 0 and GetArmyUnitCostTotal(i) / cap or 0
    if not center then
        if ratio >= CFG.BuildEarlyRatio or GetGameTimeSeconds() >= CFG.BuildEarlySeconds then StartBuild(i, brain) end
    elseif ratio >= CFG.UpgradeRatio then
        TryUpgrade(i, brain, center)
    end
end

function Start()
    local n = 0
    for i, brain in ArmyBrains do
        if brain.M28AI and not brain:IsDefeated() and Cap.GetState(i).active then n = n + 1 end
    end
    LOG(PREFIX .. 'actif pour ' .. n .. ' IA M28')
    if n == 0 then return end
    InstallKillGuard()
    ForkThread(function()
        while true do
            for i, brain in ArmyBrains do
                if brain.M28AI and not brain:IsDefeated() then
                    local ok, err = pcall(Tick, i, brain)
                    if not ok then WARN(PREFIX .. 'erreur armee ' .. i .. ' : ' .. tostring(err)) end
                end
            end
            WaitSeconds(CFG.CheckSeconds)
        end
    end)
end
