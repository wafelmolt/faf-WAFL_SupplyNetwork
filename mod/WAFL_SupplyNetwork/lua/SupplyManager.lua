--------------------------------------------------------------------------------
-- Supply Network - logique sim (deterministe, identique chez tous les joueurs)
--
-- Chaque seconde :
--   1. graphe de chaque armee (recalcule si change, au moins toutes les 5 s) :
--      le Centre logistique en ligne est la racine, un relais alimente est
--      relie s'il est dans le rayon d'un noeud relie. Usines et ACU
--      ravitaillent autour d'eux sans relayer.
--   2. reserve de chaque unite mobile soumise : consommation selon
--      l'activite (repos / mouvement / combat), recharge payee sur le debit
--      du noeud le plus proche (partage au prorata si sature).
--   3. niveau de penalite (5 niveaux) : buff FAF pour la cadence et la
--      vitesse, multiplicateurs propres pour la regen PV et bouclier.
--
-- Ordre de parcours : armees par index, unites dans l'ordre du moteur,
-- noeuds dans l'ordre d'insertion (relais tries par identifiant). Jamais
-- d'ordre de pairs() sur des cles d'entites.
--------------------------------------------------------------------------------
local Config = import('/mods/WAFL_SupplyNetwork/lua/SupplyConfig.lua').Config
local Buff = import('/lua/sim/Buff.lua')
local PREFIX = '[Supply] '

local active = false
local opt = {}
local providers = {}   -- armees non civiles (fournissent des noeuds), triees
local subject = {}     -- armees dont les unites sont soumises, triees
local isSubject = {}
local ally = {}        -- ally[i][j] = vrai si i peut se ravitailler chez j
local graph = {}       -- [i] = { nodes = {...}, ui = {...}, relays, connected, centre }
local dirty = {}
local lastGraph = {}
local centreSig = {}   -- signature de l'etat du Centre (palier / hors ligne)
local profiles = {}
local stats = {}
local EXEMPT = nil
local RELAY = nil
local EVOCAP = nil
local tick = 0

local function dbg(msg) if Config.Debug then LOG(PREFIX .. msg) end end

--------------------------------------------------------------------------------
-- Options de lobby
--------------------------------------------------------------------------------
local function Choice(raw, values, default)
    if raw == nil then return default end
    local s = tostring(raw)
    for i = 1, table.getn(values) do
        if values[i] == s then return s end
    end
    local n = tonumber(raw)
    if n ~= nil then
        n = math.floor(n + 0.5)
        if n >= 1 and n <= table.getn(values) then return values[n] end
    end
    return default
end

local function ReadOptions()
    local o = ScenarioInfo.Options or {}
    opt.enabled   = Choice(o.SN_Enabled, { 'on', 'off' }, 'on') == 'on'
    opt.intensity = Choice(o.SN_Intensity, { 'normal', 'soft', 'punitive' }, 'normal')
    opt.autonomy  = tonumber(Choice(o.SN_Autonomy, { '1', '0.5', '2' }, '1')) or 1
    opt.grace     = 0  -- v3 : plus de delai de grace, l'ACU ravitaille autour d'elle
    opt.share     = Choice(o.SN_AllyShare, { 'yes', 'no' }, 'yes') == 'yes'
    opt.ai        = Choice(o.SN_AI, { 'yes', 'no' }, 'yes') == 'yes'
    -- v11 : multiplicateur de l'energie des relais (entretien + points fournis)
    opt.upkeep    = tonumber(Choice(o.SN_Upkeep, { '1', '0.5', '2', '4' }, '1')) or 1
    -- v23 : batterie des usines (points fournis au total avant d'etre vides)
    opt.factoryBattery = Config.FactoryBattery[Choice(o.SN_FactoryBattery, { 'standard', 'moyenne', 'grande' }, 'standard')]
end

--------------------------------------------------------------------------------
-- Categories (construites au demarrage, en ignorant celles qui n'existent pas)
--------------------------------------------------------------------------------
local function Cats(names)
    local c = nil
    for _, n in ipairs(names) do
        local x = categories[n]
        if x then c = c and (c + x) or x end
    end
    return c
end

--------------------------------------------------------------------------------
-- Profil par blueprint (cache) : exemption, facteur d'autonomie, masse, armes
--------------------------------------------------------------------------------
local function Profile(u)
    local bp = u:GetBlueprint()
    local id = bp.BlueprintId or u.UnitId
    local p = profiles[id]
    if p then return p end
    p = {}
    p.exempt = (EXEMPT and EntityCategoryContains(EXEMPT, u)) or false
    -- v11 : drones (POD, ou aerien rattache a un ACU) soumis, malgre AIR
    local parent = rawget(u, 'Parent')
    p.drone = EntityCategoryContains(categories.POD, u)
        or (EntityCategoryContains(categories.AIR, u) and type(parent) == 'table' and parent.GetBlueprint ~= nil
            and EntityCategoryContains(categories.COMMAND + categories.SUBCOMMANDER, parent))
    if p.drone and not EntityCategoryContains(categories.STRUCTURE, u) then
        p.exempt = false
        LOG(PREFIX .. 'drone soumis au ravitaillement : ' .. tostring(id))
    end
    -- v19 : l'ACU de soutien vit sur sa batterie (Wafèlmolt, 1/12) : ses
    -- propres activites la vident hors du reseau et il subit les penalites
    -- quand elle baisse. L'ACU reste totalement autonome.
    if Config.SacuOnBattery and EntityCategoryContains(categories.SUBCOMMANDER, u)
       and not EntityCategoryContains(categories.COMMAND, u) then
        p.exempt = false
        p.battery = true
    end
    p.gauge = bp.SNGauge == true
    local f = Config.TierFactor.T1
    if EntityCategoryContains(categories.EXPERIMENTAL, u) then f = Config.TierFactor.EXP
    elseif EntityCategoryContains(categories.TECH3, u) then f = Config.TierFactor.T3
    elseif EntityCategoryContains(categories.TECH2, u) then f = Config.TierFactor.T2 end
    if EntityCategoryContains(categories.NAVAL, u) then f = f * Config.NavalFactor end
    p.engineer = EntityCategoryContains(categories.ENGINEER, u) and not p.exempt
    if p.engineer then f = f * Config.EngineerFactor end
    local mass = math.max(Config.MinMass, (bp.Economy and bp.Economy.BuildCostMass) or 0)
    if p.drone then mass = math.max(mass, Config.DroneMass) end
    -- v11 : poids de ravitaillement sous-lineaire au-dela de WeightKnee de masse.
    -- Capacite et consommations sont toutes multipliees par poids / masse : les
    -- durees d'autonomie ne changent pas, mais un experimental ne demande plus
    -- au reseau que ~2 400 points au lieu de 20 000 (log game_28200236)
    local w = mass
    if mass > Config.WeightKnee then w = Config.WeightKnee * (mass / Config.WeightKnee) ^ Config.WeightExp end
    p.scale = w / mass
    p.capacity = w * f * opt.autonomy
    local size = ((bp.SizeX or 1) * (bp.SizeZ or 1)) ^ 0.25 / Config.SizeRef
    p.movePerDist = w * size / Config.MoveDistance
    p.idle = p.capacity / Config.IdleSeconds
    p.regen = (bp.Defense and bp.Defense.RegenRate) or 0
    if p.battery then
        -- memes durees d'autonomie qu'une unite normale, rapportees a la
        -- batterie de base : chaque amelioration allonge l'autonomie
        local k = Config.SacuBatteryByLevel[0] / p.capacity
        p.movePerDist = p.movePerDist * k
        p.idle = p.idle * k
        p.drain = k
    end
    p.weapons = {}
    p.dps = {}
    for i = 1, u:GetWeaponCount() do
        local w = u:GetWeapon(i)
        local wbp = w and w:GetBlueprint()
        if wbp and wbp.Label ~= 'DeathWeapon' and wbp.WeaponCategory ~= 'Death'
           and not wbp.DummyWeapon and not wbp.FireOnDeath then
            local dmg = (wbp.Damage or 0) * math.max(1, wbp.DoTPulses or 1)
            local salvo = math.max(1, wbp.MuzzleSalvoSize or 1) * math.max(1, wbp.ProjectilesPerOnFire or 1)
            local rof = wbp.RateOfFire or 1
            table.insert(p.weapons, i)
            table.insert(p.dps, dmg * salvo * rof * p.scale * (p.drain or 1))
        end
    end
    profiles[id] = p
    return p
end

--------------------------------------------------------------------------------
-- Buffs de penalite (cadence + vitesse). La regen passe par le hook
-- Unit:SetRegenRate (hook/lua/sim/Unit.lua) car le buff Regen de FAF
-- ajoute un % des PV max au lieu de multiplier.
--------------------------------------------------------------------------------
local function Soft(m)
    if opt.intensity == 'soft' then return 1 - (1 - m) / 2 end
    return m
end

local function LevelDef(lv)
    local d = Config.Levels[lv]
    return { rof = Soft(d.rof), regen = Soft(d.regen), shield = Soft(d.shield), speed = Soft(d.speed) }
end

local function BuffName(lv) return 'SNPenalty' .. lv end

local function DefineBuffs()
    for lv = 2, table.getn(Config.Levels) do
        local d = LevelDef(lv)
        BuffBlueprint {
            Name = BuffName(lv),
            DisplayName = 'Ravitaillement',
            BuffType = 'SUPPLYPENALTY',
            Stacks = 'REPLACE',
            Duration = -1,
            Affects = {
                -- FAF : RateOfFire multiplie le DELAI entre deux tirs
                RateOfFire = { Add = 0, Mult = 1 / d.rof },
                MoveMult = { Add = 0, Mult = d.speed },
            },
        }
    end
end

local function SetRegenFactor(u, f, p)
    if u.SNRegenMult == f then return end
    u.SNRegenMult = f
    pcall(function() u:SetRegenRate(u.SNBaseRegen or p.regen) end)
end

-- bouclier : enveloppe par instance de SetShieldRegenRate (ResearchMode
-- l'appelle directement avec son bonus : on garde sa valeur comme base)
local function SetShieldFactor(u, f)
    local sh = u.MyShield
    if not sh then return end
    if sh.SNMult == f then return end
    pcall(function()
        if not sh.SNWrapped then
            local orig = sh.SetShieldRegenRate
            if not orig then return end
            sh.SNOrig = orig
            sh.SNBase = sh.RegenRate or 0
            sh.SetShieldRegenRate = function(self, rate)
                self.SNBase = rate
                return self.SNOrig(self, rate * (self.SNMult or 1))
            end
            sh.SNWrapped = true
        end
        sh.SNMult = f
        sh.SNOrig(sh, (sh.SNBase or 0) * f)
    end)
end

local function SetSmoke(u, on)
    if on and not u.SNSmoke then
        pcall(function()
            u.SNSmoke = CreateAttachedEmitter(u, -1, u:GetArmy(), Config.SmokeBlueprint)
        end)
    elseif not on and u.SNSmoke then
        pcall(function() u.SNSmoke:Destroy() end)
        u.SNSmoke = nil
    end
end

-- v23 : debit de ravitaillement d'un commandant ralenti sous DrainSlowBelow %
-- de batterie (meme formule que le vidage). Les ACU de soutien gardent un
-- debit minimal plus avantageux (SacuFlowFloor) pour inciter a les employer.
function FlowFactor(floor, ratio)
    if not floor then return 1 end   -- usines : debit inchange
    local low = Config.DrainSlowBelow - 100 * ratio
    if low <= 0 then return 1 end
    local f = 1 / (1 + Config.DrainSlowK * low)
    if f < floor then f = floor end
    return f
end

local function LevelOf(res)
    for lv = 1, table.getn(Config.Levels) do
        if res >= Config.Levels[lv].Min then return lv end
    end
    return table.getn(Config.Levels)
end

-- jauge (carburant moteur) : au moins 1 %, sinon le moteur declencherait
-- OnRunOutOfFuel (logique des avions)
-- v23 : la barre de construction du moteur masque la jauge. Pendant un
-- travail, la reserve est publiee (id, ratio) pour la jauge UI
-- (lua/ui/BatteryBars.lua). API pour d'autres modules (usines) :
-- SupplyManager.PublishGauge(u, ratio 0-1).
local gaugeOut = {}
function PublishGauge(u, r)
    if not (u:IsUnitState('Building') or u:IsUnitState('Repairing') or u:IsUnitState('Upgrading')
            or u:IsUnitState('Reclaiming') or u:IsUnitState('Capturing')) then return end
    local a = u:GetArmy()
    gaugeOut[a] = gaugeOut[a] or {}
    table.insert(gaugeOut[a], { u:GetEntityId(), r })
end

local function SetGauge(u, res)
    if not u.SNGauge then return end
    local r = math.max(0.01, math.floor(res + 0.5) / 100)
    if r ~= u.SNGaugeRatio then
        u.SNGaugeRatio = r
        pcall(function() u:SetFuelRatio(r) end)
    end
    pcall(PublishGauge, u, r)
end

-- ingenieur a 0 % : en rade (immobile, aucune action possible)
local LOCK_CAPS = { 'RULEUCC_Move', 'RULEUCC_Patrol', 'RULEUCC_Guard', 'RULEUCC_Repair',
                    'RULEUCC_Reclaim', 'RULEUCC_Capture', 'RULEUCC_Attack', 'RULEUCC_Teleport' }

local function LockEngineer(u, on)
    if on == (u.SNLocked == true) then return end
    u.SNLocked = on
    if on then
        u.SNRemovedCaps = {}
        pcall(function() IssueClearCommands({ u }) end)
        pcall(function() u:SetImmobile(true) end)
        for _, c in ipairs(LOCK_CAPS) do
            local ok, has = pcall(function() return u:TestCommandCaps(c) end)
            if ok and has then
                pcall(function() u:RemoveCommandCap(c) end)
                table.insert(u.SNRemovedCaps, c)
            end
        end
        pcall(function() u:AddBuildRestriction(categories.ALL) end)
        dbg('armee ' .. u:GetArmy() .. ' : ingenieur ' .. u.UnitId .. ' en rade')
    else
        pcall(function() u:SetImmobile(false) end)
        for _, c in ipairs(u.SNRemovedCaps or {}) do pcall(function() u:AddCommandCap(c) end) end
        u.SNRemovedCaps = nil
        pcall(function() u:RemoveBuildRestriction(categories.ALL) end)
    end
end

local function ApplyLevel(u, p, res)
    SetGauge(u, res)
    local lv = LevelOf(res)
    -- v19 : l'ACU de soutien (p.battery) prend les penalites progressives
    -- d'une unite de combat, jamais l'immobilisation des ingenieurs vides
    if p.engineer and not p.battery then
        -- pas de penalite progressive : tout ou rien
        LockEngineer(u, lv == table.getn(Config.Levels))
        SetSmoke(u, lv == table.getn(Config.Levels))
        u.SNLevel = lv
        return
    end
    if lv ~= (u.SNLevel or 1) then
        if u.SNBuff and Buff.HasBuff(u, u.SNBuff) then Buff.RemoveBuff(u, u.SNBuff) end
        u.SNBuff = nil
        if lv > 1 then
            u.SNBuff = BuffName(lv)
            Buff.ApplyBuff(u, u.SNBuff)
        end
        local d = LevelDef(lv)
        SetRegenFactor(u, d.regen, p)
        SetShieldFactor(u, d.shield)
        SetSmoke(u, lv == table.getn(Config.Levels))
        u.SNLevel = lv
    end
    if opt.intensity == 'punitive' and lv == table.getn(Config.Levels) then
        local maxh = u:GetMaxHealth()
        local h = u:GetHealth()
        local loss = maxh * Config.PunitiveDecay
        local floor = maxh * Config.PunitiveFloor
        if h - loss > floor then u:AdjustHealth(u, -loss) end
    end
end

--------------------------------------------------------------------------------
-- Relais : alimentation (hysteresis) et effets
--------------------------------------------------------------------------------
local function UpdateRelayPower(r)
    local powered = (r.IsPowered == nil) or r:IsPowered()
    if powered then
        r.SNUnpowered = 0
        r.SNPowered = (r.SNPowered or 0) + 1
    else
        r.SNPowered = 0
        r.SNUnpowered = (r.SNUnpowered or 0) + 1
    end
    if r.SNOffline then
        if r.SNPowered >= Config.PoweredChecks then
            r.SNOffline = false
            return true
        end
    elseif r.SNUnpowered >= Config.UnpoweredChecks then
        r.SNOffline = true
        return true
    end
    return false
end

-- v19 : le faisceau est confie aux poubelles des DEUX batiments (via un
-- enrobage tolerant au double appel). Avant, un relais detruit ou remplace par
-- son amelioration laissait son faisceau en place, l'ancre detruite : le bout
-- du faisceau partait a l'origine de la carte (trait fin hors champ, video du
-- 1/12).
local function BeamHolder(beam)
    local h = { beam = beam }
    h.Destroy = function(self)
        local b = self.beam
        self.beam = nil
        if b then pcall(function() b:Destroy() end) end
    end
    return h
end

local function ClearBeam(r)
    local pa = r.SNBeamParent
    if pa and pa.SNChildBeams then pa.SNChildBeams[r:GetEntityId()] = nil end
    if r.SNBeamHolder then r.SNBeamHolder:Destroy()
    elseif r.SNBeam then pcall(function() r.SNBeam:Destroy() end) end
    r.SNBeam = nil
    r.SNBeamHolder = nil
    r.SNBeamParent = nil
end

local function KeepBeam(r, parent)
    local h = BeamHolder(r.SNBeam)
    r.SNBeamHolder = h
    if r.Trash then r.Trash:Add(h) end
    if parent.Trash then parent.Trash:Add(h) end
    -- reference forte cote parent (les poubelles peuvent etre faibles)
    parent.SNChildBeams = parent.SNChildBeams or {}
    parent.SNChildBeams[r:GetEntityId()] = h
end

-- v16 : point d'accroche invisible au-dessus du batiment (faisceau en hauteur)
local EntityClass = nil
local function Anchor(u)
    local a = u.SNAnchor
    if a and not a:BeenDestroyed() then return a end
    EntityClass = EntityClass or import('/lua/sim/entity.lua').Entity
    local bp = u:GetBlueprint()
    local h = math.max(Config.BeamMinHeight, (bp.SizeY or 1) * Config.BeamHeightFactor)
    a = EntityClass({ Owner = u })
    -- v20 : plus d'attache au bone (AttachBoneTo + SetParentOffset) : le rendu
    -- faisait alterner l'ancre entre sa place et l'origine de la carte (video
    -- du 1/12, 16 h 17). Les noeuds a faisceau (Centre, relais, noeud
    -- logistique) sont fixes : l'ancre est posee une fois pour toutes.
    local p = u:GetPosition()
    Warp(a, Vector(p[1], p[2] + h, p[3]))
    if u.Trash then u.Trash:Add(a) end
    u.SNAnchor = a
    return a
end

local function BeamBp(r)
    local fac = string.upper((r:GetBlueprint().SupplyNetwork or {}).Faction or '')
    return (Config.BeamBlueprints or {})[fac] or Config.BeamBlueprint
end

local function SetBeam(r, parent)
    if parent == nil then ClearBeam(r) return end
    if r.SNBeam and r.SNBeamParent == parent and not parent.Dead then return end
    ClearBeam(r)
    local ok = pcall(function()
        r.SNBeam = AttachBeamEntityToEntity(Anchor(parent), -1, Anchor(r), -1, r:GetArmy(), BeamBp(r))
        r.SNBeamParent = parent
    end)
    if ok and r.SNBeam then KeepBeam(r, parent) return end
    if not ok then
        -- secours : ancien faisceau au pied des batiments
        pcall(function()
            r.SNBeam = AttachBeamEntityToEntity(parent, 0, r, 0, r:GetArmy(), Config.BeamBlueprint)
            r.SNBeamParent = parent
        end)
        if r.SNBeam then KeepBeam(r, parent) end
    end
end

local function Blink(r)
    pcall(function() CreateLightParticle(r, 0, r:GetArmy(), 4, 8, 'glow_03', 'ramp_red_02') end)
end

-- v12 : relais en service : N eclairs (N = tier) puis 2 s de pause, pour lire
-- le tier de pres sans selectionner (modele commun aux tiers)
local function TierLight(r)
    local t = (r:GetBlueprint().SupplyNetwork or {}).Tier or 1
    local sec = math.floor(GetGameTick() / 10)
    if math.mod(sec, t + 2) < t then
        pcall(function() CreateLightParticle(Anchor(r), -1, r:GetArmy(), 2 + t, 6, 'glow_03', 'ramp_blue_02') end)
    end
end

--------------------------------------------------------------------------------
-- Graphe d'une armee
--------------------------------------------------------------------------------
local function EntityNum(u) return tonumber(u:GetEntityId()) or 0 end

local function Finished(u) return not u.Dead and u:GetFractionComplete() >= 1 end

local function RebuildGraph(i)
    local brain = ArmyBrains[i]
    local nodes, ui = {}, {}
    local roots = {}     -- noeuds qui relaient (Centre, relais relies)
    local hasCentre = false

    if EVOCAP then
        -- v6 : Centre en construction (ou hors ligne) = chantier ravitaille
        -- localement, sans relayer : les ingenieurs qui le construisent hors de
        -- portee des usines tombaient en panne (log game_28199136)
        for _, u in ipairs(brain:GetListOfUnits(EVOCAP, false) or {}) do
            if not u.Dead and not (Finished(u) and not u.EVCOffline) then
                local p = u:GetPosition()
                table.insert(nodes, { army = i, x = p[1], y = p[2], z = p[3], unit = u,
                                      r = Config.CentreSiteRadius, cap = Config.CentreSiteThroughput })
            end
        end
        for _, u in ipairs(brain:GetListOfUnits(EVOCAP, false) or {}) do
            if Finished(u) and not u.EVCOffline then
                local lv = (u:GetBlueprint().EvolvingCap or {}).Level or 1
                local p = u:GetPosition()
                local n = { army = i, x = p[1], y = p[2], z = p[3], unit = u,
                            r = Config.CentreRadius + Config.CentreRadiusPerLevel * lv,
                            cap = Config.CentreThroughput + Config.CentreThroughputPerLevel * lv, link = true }
                table.insert(nodes, n)
                table.insert(roots, n)
                table.insert(ui, { p[1], p[2], p[3], n.r, 1, 'c' })
                hasCentre = true
                break
            end
        end
    end

    -- v23 : les usines ne sont plus des noeuds fixes (ni racine, ni relais) :
    -- batterie limitee, voir Begin() et la boucle des batteries
    -- relais, tries par identifiant d'entite
    local relays = {}
    for _, u in ipairs(brain:GetListOfUnits(RELAY, false) or {}) do
        if Finished(u) then table.insert(relays, u) end
    end
    table.sort(relays, function(a, b) return EntityNum(a) < EntityNum(b) end)

    local linked = {}
    local nRelays = table.getn(relays)
    -- v12 : depot avance (T4) = racine, relie d'office s'il est alimente
    for k = 1, nRelays do
        local r = relays[k]
        local sn = r:GetBlueprint().SupplyNetwork or {}
        if sn.Root and not r.SNOffline then
            local p = r:GetPosition()
            local node = { army = i, x = p[1], y = p[2], z = p[3], unit = r, relay = true, link = true, root = true,
                           r = sn.Radius or 100, cap = sn.Throughput or 1500 }
            linked[k] = node
            table.insert(roots, node)
            table.insert(nodes, node)
            ClearBeam(r)
        end
    end
    local changed = true
    while changed do
        changed = false
        for k = 1, nRelays do
            local r = relays[k]
            if not linked[k] and not r.SNOffline then
                local p = r:GetPosition()
                for _, n in ipairs(roots) do
                    local dx, dz = p[1] - n.x, p[3] - n.z
                    if dx * dx + dz * dz <= n.r * n.r then
                        local sn = r:GetBlueprint().SupplyNetwork or {}
                        local node = { army = i, x = p[1], y = p[2], z = p[3], unit = r, relay = true, link = true,
                                       r = sn.Radius or 50, cap = sn.Throughput or 60 }
                        linked[k] = node
                        table.insert(roots, node)
                        table.insert(nodes, node)
                        SetBeam(r, n.unit)
                        changed = true
                        break
                    end
                end
            end
        end
    end

    local nLinked = 0
    for k = 1, nRelays do
        local r = relays[k]
        local p = r:GetPosition()
        local sn = r:GetBlueprint().SupplyNetwork or {}
        r.SNConnected = linked[k] ~= nil
        if r.SNConnected then nLinked = nLinked + 1 else
            ClearBeam(r)
            if r.SNSetFlow then r:SNSetFlow(0) end
        end
        table.insert(ui, { p[1], p[2], p[3], sn.Radius or 50, r.SNConnected and 1 or 0, 'r' })
    end

    graph[i] = { nodes = nodes, ui = ui, relays = nRelays, connected = nLinked, centre = hasCentre }
    dirty[i] = false
    lastGraph[i] = tick
    dbg('armee ' .. i .. ' : reseau recalcule, ' .. nLinked .. '/' .. nRelays .. ' relais relies, Centre '
        .. (hasCentre and 'en ligne' or 'absent ou hors ligne'))
end

-- appele par la classe du relais (pose, fin de construction, mort)
function MarkDirty(i)
    dirty[i] = true
end

-- niveau de l'amelioration « Relais de commandement » (SNRelay1..3) d'un ACU /
-- SACU. LegacyACU garde chaque amelioration d'un commandant sous son nom
-- dans SimUnitEnhancements[id] (plusieurs par emplacement) ; en vanilla,
-- seule la derniere de l'emplacement y figure : on garde donc aussi le
-- niveau note par le hook de CreateEnhancement (hook/lua/sim/Unit.lua).
local function EnhLevel(u, prefix, noted)
    local lv = noted or 0
    local t = rawget(_G, 'SimUnitEnhancements')
    local e = t and t[u.EntityId or u:GetEntityId()]
    if e then
        for k = 3, 1, -1 do
            local name = prefix .. k
            local found = e[name] ~= nil
            if not found then for _, v in pairs(e) do if v == name then found = true end end end
            if found then
                if k > lv then lv = k end
                break
            end
        end
    end
    return lv
end

function RelayLevel(u) return EnhLevel(u, 'SNRelay', u.SNRelayLevel) end
-- v18 : amelioration « Batterie de commandement » (SNBattery1..3)
function BatteryLevel(u) return EnhLevel(u, 'SNBattery', u.SNBatteryLevel) end

local function CentreSignature(brain)
    if not EVOCAP then return '' end
    local s = ''
    for _, u in ipairs(brain:GetListOfUnits(EVOCAP, false) or {}) do
        if Finished(u) then
            s = s .. ((u:GetBlueprint().EvolvingCap or {}).Level or 0) .. (u.EVCOffline and 'x' or 'o')
        end
    end
    return s
end

--------------------------------------------------------------------------------
-- Boucle principale
--
-- v14 (log game_28200958, ralentissements en fin de partie) : le cycle d'une
-- seconde est etale sur plusieurs ticks au lieu d'un seul :
--   tick 0      : alimentation des relais, graphes, noeuds, grille (Begin)
--   ticks 1..n  : reserves des unites, une ou deux armees par tick (Army)
--   tick n+1    : recharge au prorata, energie, penalites, UI (Finish)
-- Chaque unite est toujours echantillonnee une fois toutes les 10 ticks, les
-- consommations par seconde restent justes. Moins d'allocations par unite
-- (tableaux paralleles, liste des noeuds voisins recalculee seulement pour
-- les unites d'un noeud sature), profil et fin de construction gardes sur
-- l'unite (moins d'appels moteur).
--------------------------------------------------------------------------------
local cyc = nil   -- etat du cycle en cours

local function Begin()
    tick = GetGameTick()
    local graceOn = GetGameTimeSeconds() < opt.grace

    -- 1. alimentation des relais, graphes, liste des noeuds
    local nodes = {}
    local acuUi = {}
    local acus = {}
    for _, i in ipairs(providers) do
        local brain = ArmyBrains[i]
        if brain and not brain:IsDefeated() then
            for _, r in ipairs(brain:GetListOfUnits(RELAY, false) or {}) do
                if Finished(r) then
                    if UpdateRelayPower(r) then
                        dirty[i] = true
                        LOG(PREFIX .. 'armee ' .. i .. ' : relais ' .. r.UnitId .. ' '
                            .. (r.SNOffline and 'hors ligne (penurie d\'energie)' or 'de nouveau en ligne'))
                    end
                    if r.SNOffline or r.SNConnected == false then Blink(r) else TierLight(r) end
                end
            end
            local sig = CentreSignature(brain)
            if sig ~= centreSig[i] then centreSig[i] = sig dirty[i] = true end
            if dirty[i] or graph[i] == nil or tick - (lastGraph[i] or 0) >= Config.GraphTicks then
                RebuildGraph(i)
            end
            for _, n in ipairs(graph[i].nodes) do
                if not n.unit.Dead then
                    n.demand = 0
                    n.pdemand = 0
                    table.insert(nodes, n)
                else
                    dirty[i] = true
                end
            end
            for _, acu in ipairs(brain:GetListOfUnits(categories.COMMAND + categories.SUBCOMMANDER, false) or {}) do
                if not acu.Dead and acu:GetFractionComplete() >= 1 then
                    table.insert(acus, { acu = acu, army = i })
                end
            end
            -- v23 : usines = petites batteries (pas de regeneration hors reseau)
            for _, f in ipairs(brain:GetListOfUnits(categories.FACTORY * categories.STRUCTURE, false) or {}) do
                if not f.Dead and Finished(f) then
                    table.insert(acus, { acu = f, army = i, factory = true })
                end
            end
        end
    end

    -- grille spatiale des noeuds fixes (Centre, relais, usines)
    local C = Config.CellSize
    local grid = {}
    local function AddToGrid(k, n)
        n.r2 = n.r * n.r
        for cx = math.floor((n.x - n.r) / C), math.floor((n.x + n.r) / C) do
            for cz = math.floor((n.z - n.r) / C), math.floor((n.z + n.r) / C) do
                local key = cx * 4096 + cz
                local cell = grid[key]
                if not cell then cell = {} grid[key] = cell end
                table.insert(cell, k)
            end
        end
    end
    for k, n in ipairs(nodes) do AddToGrid(k, n) end

    -- v18 : commandants = batteries. Dans la portee d'un noeud fixe (de
    -- l'armee ou d'un allie) : recharge, ne ravitaille pas. Sinon : noeud
    -- dont le debit est borne par ce qui reste dans la batterie.
    local acuReq = {}
    local batteryE = {}
    for _, a in ipairs(acus) do
        local acu, i = a.acu, a.army
        local p = acu:GetPosition()
        local lv, blv = 0, 0
        if not a.factory then lv, blv = RelayLevel(acu), BatteryLevel(acu) end
        local r, thr, bcap, regen, flowFloor
        if a.factory then
            r, thr, bcap, regen = Config.FactoryRadius, Config.FactoryThroughput, opt.factoryBattery, 0
        elseif EntityCategoryContains(categories.COMMAND, acu) then
            lv, blv = math.min(lv, 3), math.min(blv, 3)
            r, thr, bcap = Config.AcuRadiusByLevel[lv], Config.AcuThroughputByLevel[lv], Config.AcuBatteryByLevel[blv]
            regen = (Config.AcuBatteryRegenByLevel or {})[blv] or 0
            flowFloor = 0
        else
            lv, blv = math.min(lv, 2), math.min(blv, 2)
            r, thr, bcap = Config.SacuRadiusByLevel[lv], Config.SacuThroughputByLevel[lv], Config.SacuBatteryByLevel[blv]
            regen = (Config.SacuBatteryRegenByLevel or {})[blv] or 0
            flowFloor = Config.SacuFlowFloor
        end
        local stock = acu.SNBattery
        if stock == nil then stock = bcap end          -- pleine au depart
        if stock > bcap then stock = bcap end
        acu.SNBattery, acu.SNBatteryCap = stock, bcap
        -- v23 : jauge UI des usines (visible pendant la production)
        if a.factory then pcall(PublishGauge, acu, stock / bcap) end
        if acu.SNGauge == nil then acu.SNGauge = acu:GetBlueprint().SNGauge == true end
        -- noeud fixe le plus proche qui couvre le commandant
        local best, bestD2 = nil, nil
        local cell = grid[math.floor(p[1] / C) * 4096 + math.floor(p[3] / C)]
        if cell then
            local al = ally[i] or {}
            for _, k in ipairs(cell) do
                local n = nodes[k]
                -- une usine ne se recharge que sur un noeud relie (Centre, relais)
                if (n.army == i or al[n.army]) and (not a.factory or (n.link and not n.battery)) then
                    local dx, dz = p[1] - n.x, p[3] - n.z
                    local d2 = dx * dx + dz * dz
                    if d2 <= n.r2 and (bestD2 == nil or d2 < bestD2) then best, bestD2 = k, d2 end
                end
            end
        end
        local supplying = false
        if best or graceOn then
            acu.SNBatteryCharging = best ~= nil
            if best then
                local want = math.min(bcap * Config.RefillPct / 100, bcap - stock)
                if want > 0 then
                    nodes[best].demand = (nodes[best].demand or 0) + want
                    table.insert(acuReq, { acu = acu, k = best, want = want })
                end
                -- v23 : un commandant qui recharge reste ravitailleur ; les
                -- unites qu'un noeud fixe couvre sont servies par ce dernier
                -- (Centre en construction = noeud fixe de rayon 30 : l'ACU
                -- ne ravitaillait plus personne hors de ce rayon)
                if not a.factory and stock > 0 then
                    supplying = true
                    local n = { army = i, x = p[1], y = p[2], z = p[3], unit = acu, demand = 0,
                                r = r, cap = math.min(thr * FlowFactor(flowFloor, stock / bcap), stock), acu = true, battery = true }
                    table.insert(nodes, n)
                    AddToGrid(table.getn(nodes), n)
                end
            end
        else
            acu.SNBatteryCharging = false
            -- v22 : recharge partout, payee en energie sur le stock de l'armee
            if regen > 0 and stock < bcap then
                local brain = ArmyBrains[i]
                local per = Config.EnergyPerPoint * opt.upkeep
                local ok, ratio = pcall(brain.GetEconomyStoredRatio, brain, 'ENERGY')
                if ok and ratio and ratio >= Config.BatteryRegenMinStorage then
                    local want = math.min(regen, bcap - stock)
                    local ok2, got = pcall(brain.TakeResource, brain, 'ENERGY', want * per)
                    if ok2 and got and got > 0 then
                        if per > 0 then stock = math.min(bcap, stock + got / per) else stock = math.min(bcap, stock + want) end
                        acu.SNBattery = stock
                        batteryE[i] = (batteryE[i] or 0) + got
                    end
                end
            end
            if stock > 0 then
                supplying = true
                local n = { army = i, x = p[1], y = p[2], z = p[3], unit = acu, demand = 0,
                            r = r, cap = math.min(thr * FlowFactor(flowFloor, stock / bcap), stock), acu = true, battery = true }
                table.insert(nodes, n)
                AddToGrid(table.getn(nodes), n)
            end
        end
        acuUi[i] = acuUi[i] or {}
        table.insert(acuUi[i], { p[1], p[2], p[3], r, supplying and 1 or 0, a.factory and 'f' or 'a', acu:GetEntityId(),
                                 math.floor(100 * stock / bcap) })
    end

    -- demandes de recharge et unites vues : tableaux paralleles (v14)
    cyc = { graceOn = graceOn, nodes = nodes, grid = grid, acuUi = acuUi, acuReq = acuReq, acus = acus, batteryE = batteryE,
            nReq = 0, reqU = {}, reqK = {}, reqWant = {}, reqX = {}, reqZ = {}, reqA = {}, reqP = {},
            nSeen = 0, seenU = {}, seenP = {}, seenA = {} }
end

-- noeuds (de l'armee ou allies) qui couvrent le point, du plus proche au plus
-- loin, a egalite par indice (v14 : recalcule seulement pour les unites d'un
-- noeud sature, au lieu d'une liste creee pour chaque unite)
local function Covering(c, i, x, z)
    local C = Config.CellSize
    local cell = c.grid[math.floor(x / C) * 4096 + math.floor(z / C)]
    local list = {}
    if not cell then return list end
    local al = ally[i]
    for _, k in ipairs(cell) do
        local n = c.nodes[k]
        if n.army == i or al[n.army] then
            local dx, dz = x - n.x, z - n.z
            local d2 = dx * dx + dz * dz
            if d2 <= n.r2 then table.insert(list, { k = k, d2 = d2 }) end
        end
    end
    table.sort(list, function(a, b) if a.d2 ~= b.d2 then return a.d2 < b.d2 end return a.k < b.k end)
    return list
end

-- 2. reserves d'une armee
local function Army(i)
    local c = cyc
    if not c then return end
    local brain = ArmyBrains[i]
    if not brain or brain:IsDefeated() then return end
    local graceOn = c.graceOn
    local nodes, grid = c.nodes, c.grid
    local C = Config.CellSize
    local st = { total = 0, out = 0, low = 0, dry = 0, sum = 0 }
    stats[i] = st
    local al = ally[i]
    for _, u in ipairs(brain:GetListOfUnits(categories.MOBILE, false) or {}) do
        -- une unite deja suivie est forcement terminee (pas d'appel moteur)
        if not u.Dead and (u.SNProfile or u:GetFractionComplete() >= 1) then
            local p = u.SNProfile
            if not p then
                p = Profile(u)
                u.SNProfile = p
            end
            if not p.exempt then
                local pos = u:GetPosition()
                local x, z = pos[1], pos[3]
                local cap = p.capacity
                local stock = u.SNStock or cap
                if p.battery then
                    -- batterie initialisee par Begin (commandants)
                    cap = u.SNBatteryCap or Config.SacuBatteryByLevel[0]
                    stock = u.SNBattery or cap
                end
                local attached = u:IsUnitState('Attached')
                if not attached and not graceOn then
                    local d = 0
                    if u.SNX then
                        local dx, dz = x - u.SNX, z - u.SNZ
                        local dist = math.sqrt(dx * dx + dz * dz)
                        if dist < Config.TeleportGuard then d = d + dist * p.movePerDist end
                    end
                    local dps = 0
                    local pd = p.dps
                    -- v14 : armes gardees sur l'unite (meme objet pendant toute sa vie)
                    local ws = u.SNWeapons
                    if not ws then
                        ws = {}
                        for k, wi in ipairs(p.weapons) do ws[k] = u:GetWeapon(wi) or false end
                        u.SNWeapons = ws
                    end
                    for k = 1, table.getn(ws) do
                        local w = ws[k]
                        if w and w:WeaponHasTarget() then dps = dps + pd[k] end
                    end
                    if dps > 0 then d = d + dps * Config.CombatPerDps else d = d + p.idle end
                    if p.engineer and (u:IsUnitState('Building') or u:IsUnitState('Repairing')
                       or u:IsUnitState('Reclaiming') or u:IsUnitState('Capturing')) then
                        d = d + (u:GetBuildRate() or 0) * Config.WorkPerBuildRate * p.scale * (p.drain or 1)
                    end
                    -- vidage ralenti sous DrainSlowBelow % de batterie
                    local low = Config.DrainSlowBelow - 100 * stock / cap
                    if low > 0 then d = d / (1 + Config.DrainSlowK * low) end
                    stock = stock - d
                    if stock < 0 then stock = 0 end
                end
                u.SNX, u.SNZ = x, z

                -- noeud le plus proche qui couvre l'unite
                local best, bestD2 = nil, nil
                local bestB, bestBD2 = nil, nil   -- v23 : noeud batterie (commandant)
                if p.battery then
                    -- la recharge passe par la batterie (Begin / Finish)
                    if not graceOn then u.SNBattery = stock end
                    attached = true
                end
                if not attached then
                    local cell = grid[math.floor(x / C) * 4096 + math.floor(z / C)]
                    if cell then
                        for _, k in ipairs(cell) do
                            local n = nodes[k]
                            if n.army == i or al[n.army] then
                                local dx, dz = x - n.x, z - n.z
                                local d2 = dx * dx + dz * dz
                                if d2 <= n.r2 then
                                    if n.battery then
                                        if bestBD2 == nil or d2 < bestBD2 then bestB, bestBD2 = k, d2 end
                                    elseif bestD2 == nil or d2 < bestD2 then
                                        best, bestD2 = k, d2
                                    end
                                end
                            end
                        end
                    end
                    if not best then best = bestB end
                end
                u.SNSupplied = best ~= nil
                if p.battery then
                    u.SNSupplied = u.SNBatteryCharging == true
                    if graceOn then stock = cap end
                elseif graceOn then
                    stock = cap
                elseif best then
                    local want = math.min(cap * Config.RefillPct / 100, cap - stock)
                    if want > 0 then
                        nodes[best].demand = nodes[best].demand + want
                        local q = c.nReq + 1
                        c.nReq = q
                        c.reqU[q], c.reqK[q], c.reqWant[q], c.reqX[q], c.reqZ[q], c.reqA[q] = u, best, want, x, z, i
                        -- v19 : ingenieurs sur le chantier du Centre servis en premier
                        local prio = false
                        if p.engineer and u:IsUnitState('Building') then
                            local ok, f = pcall(u.GetFocusUnit, u)
                            prio = ok and f ~= nil and not f.Dead and EntityCategoryContains(EVOCAP, f)
                        end
                        c.reqP[q] = prio
                        if prio then nodes[best].pdemand = (nodes[best].pdemand or 0) + want end
                    end
                end
                u.SNStock = stock
                u.SNCap = cap
                u.SNReserve = 100 * stock / cap
                u.SNGauge = p.gauge
                local s = c.nSeen + 1
                c.nSeen = s
                c.seenU[s], c.seenP[s], c.seenA[s] = u, p, i

                st.total = st.total + 1
                if not u.SNSupplied then st.out = st.out + 1 end
                st.sum = st.sum + u.SNReserve
            end
        end
    end
end

-- 3. recharge, energie, penalites, UI
local function Finish()
    local c = cyc
    if not c then return end
    cyc = nil
    local nodes = c.nodes
    local graceOn = c.graceOn

    -- recharge au prorata du debit des noeuds
    for _, n in ipairs(nodes) do n.used = math.min(n.demand, n.cap) end
    local short, nShort = {}, 0
    for q = 1, c.nReq do
        local n = nodes[c.reqK[q]]
        local ratio = 1
        if n.demand > n.cap then
            -- v19 : demande prioritaire (chantier du Centre) servie d'abord
            local pd = n.pdemand or 0
            if c.reqP[q] then
                ratio = math.min(1, n.cap / pd)
            else
                local rest = n.demand - pd
                ratio = rest > 0 and math.max(0, math.min(1, (n.cap - pd) / rest)) or 0
            end
        end
        local u = c.reqU[q]
        local want = c.reqWant[q]
        local got = want * ratio
        u.SNStock = math.min(u.SNCap, u.SNStock + got)
        if got < want then
            nShort = nShort + 1
            short[nShort] = q
            c.reqWant[q] = want - got   -- manque
        end
    end
    -- v11 : le manque d'un noeud sature est pris sur les autres noeuds qui
    -- couvrent l'unite (du plus proche au plus loin) : densifier les relais
    -- sur une zone augmente vraiment le debit disponible
    for s = 1, nShort do
        local q = short[s]
        local others = Covering(c, c.reqA[q], c.reqX[q], c.reqZ[q])
        if table.getn(others) > 1 then
            local u = c.reqU[q]
            local missing = c.reqWant[q]
            local home = c.reqK[q]
            for _, o in ipairs(others) do
                if missing <= 0 then break end
                local n = nodes[o.k]
                local free = n.cap - n.used
                if o.k ~= home and free > 0 then
                    local take = math.min(free, missing)
                    n.used = n.used + take
                    missing = missing - take
                    u.SNStock = math.min(u.SNCap, u.SNStock + take)
                end
            end
        end
    end
    for q = 1, c.nReq do
        local u = c.reqU[q]
        u.SNReserve = 100 * u.SNStock / u.SNCap
    end
    -- v18 : batteries des commandants
    for _, q in ipairs(c.acuReq or {}) do
        local n = nodes[q.k]
        local ratio = 1
        if n.demand > n.cap then ratio = n.cap / n.demand end
        local acu = q.acu
        if not acu.Dead then acu.SNBattery = math.min(acu.SNBatteryCap, acu.SNBattery + q.want * ratio) end
    end
    for _, n in ipairs(nodes) do
        if n.battery and not n.unit.Dead then
            n.unit.SNBattery = math.max(0, n.unit.SNBattery - (n.used or 0))
        end
    end
    for _, a in ipairs(c.acus or {}) do
        local acu = a.acu
        if not acu.Dead then SetGauge(acu, 100 * acu.SNBattery / acu.SNBatteryCap) end
    end
    -- energie des relais : entretien de base + points fournis x EnergyPerPoint
    local flow = {}
    for _, n in ipairs(nodes) do
        if n.relay and not n.unit.Dead then
            flow[n.army] = (flow[n.army] or 0) + n.used
            if n.unit.SNSetFlow then n.unit:SNSetFlow(n.used * Config.EnergyPerPoint * opt.upkeep) end
        end
    end

    -- penalites
    for s = 1, c.nSeen do
        local u = c.seenU[s]
        if not u.Dead then
            local res = u.SNReserve
            ApplyLevel(u, c.seenP[s], res)
            local st = stats[c.seenA[s]]
            if st then
                if res < 50 then st.low = st.low + 1 end
                if res <= 0 then st.dry = st.dry + 1 end
            end
        end
    end

    -- etat pour l'UI (chaque joueur ne lit que son armee)
    Sync.SupplyNetwork = Sync.SupplyNetwork or {}
    for _, i in ipairs(providers) do
        local g = graph[i]
        local st = stats[i] or { total = 0, out = 0, low = 0, dry = 0 }
        if g then
            Sync.SupplyNetwork[i] = { out = st.out, low = st.low, dry = st.dry, total = st.total,
                                      relays = g.relays, connected = g.connected, centre = g.centre,
                                      nodes = g.ui, acu = c.acuUi[i], gauges = gaugeOut[i] or {}, grace = graceOn and math.ceil(opt.grace - GetGameTimeSeconds()) or 0 }
        end
    end

    gaugeOut = {}

    -- resume periodique dans le log (pour les essais)
    if math.mod(math.floor(tick / 10), Config.StatsSeconds) == 0 then
        for _, i in ipairs(subject) do
            local st, g = stats[i], graph[i]
            if st and g and st.total > 0 then
                LOG(PREFIX .. 'armee ' .. i .. ' : ' .. st.total .. ' unites, ' .. st.out .. ' hors reseau, '
                    .. st.low .. ' sous 50 %, ' .. st.dry .. ' epuisees, reserve moyenne '
                    .. math.floor(st.sum / st.total) .. ' % ; relais ' .. g.connected .. '/' .. g.relays
                    .. ', Centre ' .. (g.centre and 'en ligne' or 'absent ou hors ligne')
                    .. ', debit des relais ' .. math.floor(flow[i] or 0) .. ' pts/s ('
                    .. math.floor((flow[i] or 0) * Config.EnergyPerPoint * opt.upkeep) .. ' E/s)'
                    .. (((c.batteryE or {})[i] or 0) > 0 and (', recharge des batteries ' .. math.floor(c.batteryE[i]) .. ' E/s') or ''))
            end
        end
    end
end

-- cycle complet d'un coup (tests hors jeu)
local function Step()
    Begin()
    for _, i in ipairs(subject) do Army(i) end
    Finish()
end

local function Safe(f, a)
    local ok, err = pcall(f, a)
    if not ok then WARN(PREFIX .. 'erreur : ' .. tostring(err)) end
end

local function Loop()
    -- armees soumises reparties sur au plus CheckTicks - 2 ticks
    local n = table.getn(subject)
    local slots = math.max(1, math.min(n, Config.CheckTicks - 2))
    local per = math.ceil(n / slots)
    while true do
        local start = GetGameTick()
        Safe(Begin)
        local k = 1
        while k <= n do
            WaitTicks(1)
            for m = k, math.min(n, k + per - 1) do Safe(Army, subject[m]) end
            k = k + per
        end
        WaitTicks(1)
        Safe(Finish)
        WaitTicks(math.max(1, Config.CheckTicks - (GetGameTick() - start)))
    end
end

--------------------------------------------------------------------------------
-- API pour les patchs IA
--------------------------------------------------------------------------------
-- etat du reseau d'une armee : noeuds (x, z, r, relie), stats
function GetState(i)
    return { active = active and opt.enabled, subject = isSubject[i] == true,
             graph = graph[i], stats = stats[i], grace = opt.grace }
end

-- reserve d'une unite (100 si non soumise)
function GetReserve(u)
    return u.SNReserve or 100
end

function IsActive() return active and opt.enabled end
function GetUpkeep() return opt.upkeep or 1 end
-- v18 : batterie d'un commandant en % (nil si pas encore vue)
function GetBattery(u)
    if not u.SNBatteryCap then return nil end
    return 100 * u.SNBattery / u.SNBatteryCap, u.SNBatteryCharging == true
end

function Start()
    ReadOptions()
    if Config.SkirmishOnly and ScenarioInfo.type ~= 'skirmish' then
        LOG(PREFIX .. 'partie non-skirmish, mod inactif')
        return
    end
    if not opt.enabled then
        LOG(PREFIX .. 'desactive dans le lobby')
        return
    end
    EXEMPT = Cats({ 'STRUCTURE', 'COMMAND', 'SUBCOMMANDER', 'AIR',
                    'INSIGNIFICANTUNIT', 'SATELLITE', 'UNTARGETABLE', 'SUPPLYRELAY' })
    RELAY = categories.SUPPLYRELAY
    EVOCAP = categories.EVOCAP
    if not RELAY then
        WARN(PREFIX .. 'categorie SUPPLYRELAY introuvable, mod inactif')
        return
    end
    if not EVOCAP then
        WARN(PREFIX .. 'categorie EVOCAP (Centre logistique) introuvable : aucun reseau')
    end
    DefineBuffs()
    for i, brain in ArmyBrains do
        if not ArmyIsCivilian(i) then
            table.insert(providers, i)
            local isAI = brain.BrainType ~= 'Human'
            if opt.ai or not isAI then
                table.insert(subject, i)
                isSubject[i] = true
            end
        end
    end
    table.sort(providers)
    table.sort(subject)
    for _, i in ipairs(providers) do
        ally[i] = {}
        for _, j in ipairs(providers) do
            ally[i][j] = (j ~= i) and opt.share and IsAlly(i, j) or false
        end
    end
    active = true
    LOG(PREFIX .. 'actif : intensite ' .. opt.intensity .. ', autonomie x' .. opt.autonomy
        .. ', energie des relais x' .. opt.upkeep .. ', grace ' .. (opt.grace / 60) .. ' min, partage allies ' .. tostring(opt.share)
        .. ', IA soumises ' .. tostring(opt.ai) .. ' (' .. table.getn(subject) .. '/' .. table.getn(providers) .. ' armees)')
    ForkThread(Loop)
end

-- tests hors jeu uniquement (tools/test_sim.py)
function DebugStep() Step() end
