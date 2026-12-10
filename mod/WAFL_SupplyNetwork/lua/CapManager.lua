--------------------------------------------------------------------------------
-- Evolving Unit Cap - logique sim (deterministe, identique chez tous les joueurs)
--
-- cap(armee) = depart + (lobby - depart) * ln(1+k) / ln(1+N) + part des allies morts
--   k = palier du Centre logistique (0 si aucun / detruit), N = palier max
-- Le gain de cap par palier diminue (ln) alors que le cout monte (x1.35).
-- Centre en penurie d'energie = palier 0 tant que l'energie ne revient pas.
--
-- Cohabitation LobbyPatch : on ne depasse JAMAIS le cap du lobby, donc son
-- watchdog (qui ne fait que redescendre les caps > lobby) ne nous contredit pas.
--------------------------------------------------------------------------------
local Config = import('/mods/WAFL_SupplyNetwork/lua/CapConfig.lua').Config
local PREFIX = '[EvolvingCap] '

local lobbyCap = {}   -- [armee] = cap du lobby (plafond)
local startCap = {}   -- [armee] = cap de depart
local level    = {}   -- [armee] = palier actuel (0..N)
local hasCenter = {} -- [armee] = possede un Centre (meme en construction)
local allowed  = {}  -- [armee] = cap autorise au dernier calcul (cible ou anti-blocage)
local active   = false
local capMode  = true   -- v23 : faux = Centre seul (reseau), le cap du lobby reste intact

local function dbg(msg) if Config.Debug then LOG(PREFIX .. msg) end end

-- part du cap des allies morts (meme regle que FAF / LobbyPatch.CapBound)
local function SharedBonus(i)
    if ScenarioInfo.Options.ShareUnitCap == 'none' then return 0 end
    local dead, alive = 0, 0
    for j, _ in lobbyCap do
        if j == i or IsAlly(i, j) then
            if ArmyBrains[j]:IsDefeated() then dead = dead + lobbyCap[j] else alive = alive + 1 end
        end
    end
    if alive > 0 and dead > 0 then return math.ceil(dead / alive) end
    return 0
end

local maxLevel = nil
local function MaxLevel()
    if not maxLevel then
        maxLevel = 1
        for _, bp in __blueprints do
            if bp.EvolvingCap and bp.EvolvingCap.MaxLevel then maxLevel = bp.EvolvingCap.MaxLevel break end
        end
    end
    return maxLevel
end

-- vrai si l'armee possede deja un autre Centre et que 'unit' est un palier 1
-- (une amelioration cree le palier suivant pendant que l'ancien existe : permis)
function IsDuplicate(unit)
    if unit:GetBlueprint().EvolvingCap.Level ~= 1 then return false end
    local brain = unit:GetAIBrain()
    for _, u in brain:GetListOfUnits(categories.EVOCAP, false) or {} do
        if u ~= unit and not u.Dead then return true end
    end
    return false
end

-- bloque la pose d'un nouveau Centre tant qu'on en a un
local function UpdateRestriction(i, hasOne)
    if hasOne then AddBuildRestriction(i, categories.EVOCAPBASE)
    else RemoveBuildRestriction(i, categories.EVOCAPBASE) end
end

-- Delai de grace (en verifications) avant coupure : base + stockages d'energie
local function Grace(u)
    local n = math.min(u.EVCEStorageCount or 0, Config.EnergyStorageMaxCount)
    return Config.UnpoweredChecks + Config.EnergyStorageGraceBonus * n
end

-- periodic = vrai seulement pour la boucle d'une seconde : les compteurs ne
-- bougent qu'a ce rythme (les rafraichissements ponctuels ne les touchent pas)
local function HighestLevel(brain, periodic)
    local best = 0
    local units = brain:GetListOfUnits(categories.EVOCAP, false) or {}
    local hasOne = false
    local info = nil
    for _, u in units do
        if not u.Dead then hasOne = true end
        if not u.Dead and u:GetFractionComplete() >= 1 then
            -- penurie d'energie avec hysteresis : hors ligne apres Grace(u)
            -- verifications non alimentees de suite, de retour apres PoweredChecks
            if periodic then
                local powered = not (u.IsPowered and not u:IsPowered())
                if powered then
                    u.EVCUnpowered = 0
                    u.EVCPowered = (u.EVCPowered or 0) + 1
                else
                    u.EVCPowered = 0
                    u.EVCUnpowered = (u.EVCUnpowered or 0) + 1
                end
                if u.EVCOffline then
                    if u.EVCPowered >= Config.PoweredChecks then
                        u.EVCOffline = false
                        LOG(PREFIX .. 'armee ' .. brain:GetArmyIndex() .. ' : Centre de nouveau en ligne')
                    end
                elseif u.EVCUnpowered >= Grace(u) then
                    u.EVCOffline = true
                    LOG(PREFIX .. 'armee ' .. brain:GetArmyIndex() .. ' : Centre hors ligne (penurie d\'energie, delai ' .. Grace(u) .. ' s)')
                end
            end
            local lv = u:GetBlueprint().EvolvingCap.Level or 0
            if not u.EVCOffline then
                if lv > best then best = lv end
            end
            -- etat pour la barre de compte a rebours (en secondes)
            local secs = Config.CheckTicks / 10
            local unp, pow = u.EVCUnpowered or 0, u.EVCPowered or 0
            if u.EVCOffline then
                if pow > 0 then
                    info = { state = 'recover', left = (Config.PoweredChecks - pow) * secs,
                             total = Config.PoweredChecks * secs }
                else
                    info = { state = 'offline' }
                end
            elseif unp > 0 then
                info = { state = 'countdown', left = (Grace(u) - unp) * secs, total = Grace(u) * secs,
                         storages = math.min(u.EVCEStorageCount or 0, Config.EnergyStorageMaxCount) }
            end
        end
    end
    return best, hasOne, info
end

local function Target(i)
    -- v23 (Wafèlmolt) : le Centre de base (palier 1) ne releve plus le cap,
    -- seules ses ameliorations le font : palier 1 = cap de depart,
    -- palier max = cap du lobby, courbe ln entre les deux
    local lv = math.max(0, (level[i] or 0) - 1)
    local ratio = math.log(1 + lv) / math.log(1 + math.max(1, MaxLevel() - 1))
    local cap = startCap[i] + math.floor((lobbyCap[i] - startCap[i]) * ratio)
    return math.min(cap, lobbyCap[i]) + SharedBonus(i)
end

function Refresh(i, periodic)
    if not active or not lobbyCap[i] then return end
    local brain = ArmyBrains[i]
    if not brain or brain:IsDefeated() then return end
    local lv, hasOne, power = HighestLevel(brain, periodic)
    if hasOne ~= hasCenter[i] then
        hasCenter[i] = hasOne
        UpdateRestriction(i, hasOne)
    end
    if lv ~= level[i] then
        LOG(PREFIX .. 'armee ' .. i .. ' : palier ' .. tostring(level[i]) .. ' -> ' .. lv)
        level[i] = lv
    end
    Sync.EvolvingCap = Sync.EvolvingCap or {}
    if not capMode then
        Sync.EvolvingCap[i] = { level = lv, cap = false, power = power or false, show = Config.ShowCountdown }
        return
    end
    local cap = Target(i)
    -- Anti-blocage : le Centre a CapCost = 0, mais le moteur refuse toute
    -- construction si (unites + cout) > cap. Apres une destruction, l'armee
    -- peut etre AU-DESSUS du cap : on ne descend alors pas plus bas que le
    -- total actuel. Une unite qui coute du cap reste impossible a lancer
    -- (total + 1 > cap), seul le Centre (cout 0) passe. Le cap rejoint la
    -- cible au fur et a mesure que des unites meurent.
    local total = GetArmyUnitCostTotal(i)
    if total > cap then
        dbg('armee ' .. i .. ' au-dessus du cap (' .. total .. ' > ' .. cap .. '), cap tenu a ' .. total)
        cap = total
    end
    allowed[i] = cap
    if GetArmyUnitCap(i) ~= cap then
        dbg('armee ' .. i .. ' cap ' .. GetArmyUnitCap(i) .. ' -> ' .. cap)
        SetArmyUnitCap(i, cap)
    end
    Sync.EvolvingCap[i] = { level = lv, cap = cap, power = power or false,
                           show = Config.ShowCountdown }
end

-- etat d'une armee (pour les patchs IA) : palier, cap cible, Centre present
function GetState(i)
    return { active = active and lobbyCap[i] ~= nil, level = level[i] or 0,
             cap = capMode and lobbyCap[i] and Target(i) or nil, lobbyCap = lobbyCap[i],
             maxLevel = MaxLevel(), capMode = capMode, hasCenter = hasCenter[i] == true }
end

-- appele par le script du batiment (fin de construction / d'upgrade / mort)
function OnBuildingChanged(unit)
    local i = unit:GetArmy()
    ForkThread(function() WaitTicks(1) Refresh(i) end)
end

local function Loop()
    while true do
        WaitTicks(Config.CheckTicks)
        for i, _ in lobbyCap do Refresh(i, true) end
    end
end

-- Tout appel a SetArmyUnitCap qui depasse le cap autorise est ramene a ce
-- cap (Dark Legacy v99 remet 1 000 000 toutes les 10 s pendant 2 min, et le
-- LobbyPatch le ramene seulement au cap du lobby). Les mods qui gardent une
-- copie locale de la fonction sont rattrapes par le recalcul periodique.
local function InstallCapGuard()
    local _Set = SetArmyUnitCap
    SetArmyUnitCap = function(army, cap)
        local i = army
        if type(i) ~= 'number' then
            local b = GetArmyBrain(army)
            i = b and b:GetArmyIndex()
        end
        if active and i and allowed[i] and type(cap) == 'number' and cap > allowed[i] then
            dbg('SetArmyUnitCap(' .. i .. ', ' .. cap .. ') ramene a ' .. allowed[i])
            cap = allowed[i]
        end
        return _Set(army, cap)
    end
end

-- capOn = faux : le Centre existe (racine du reseau) mais ne regle pas le cap
function Start(capOn)
    capMode = capOn ~= false
    if Config.SkirmishOnly and ScenarioInfo.type ~= 'skirmish' then
        LOG(PREFIX .. 'partie non-skirmish, mod inactif')
        return
    end
    local lobby = tonumber(ScenarioInfo.Options.UnitCap)
    for i, brain in ArmyBrains do
        local isAI = brain.BrainType ~= 'Human'
        -- un patch de compatibilite IA peut prendre en charge certaines IA
        -- (ex. EvolvingCap DLAI Compat pour M28/DLAI) : elles jouent alors
        -- avec les paliers comme les humains
        local managed = rawget(_G, 'EVC_AIManaged')
        local exempt = Config.ExemptAI and isAI and not (managed and managed(brain))
        if ArmyIsCivilian(i) == false and not exempt then
            lobbyCap[i] = lobby or GetArmyUnitCap(i)
            startCap[i] = math.floor(lobbyCap[i] * Config.StartRatio)
            level[i] = 0
        end
    end
    active = true
    if capMode then InstallCapGuard() end
    for i, _ in lobbyCap do Refresh(i, true) end
    LOG(PREFIX .. 'actif - cap lobby : ' .. tostring(lobby) .. ', depart : '
        .. tostring(lobby and math.floor(lobby * Config.StartRatio)))
    ForkThread(Loop)
end
