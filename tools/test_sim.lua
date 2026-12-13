-- Test hors jeu de SupplyManager.lua (Lua 5.1, moteur simule)
local MODROOT = arg[1]
local function iterable(t) return setmetatable(t, { __call = function(self, _, k) return next(self, k) end }) end
math.mod = math.mod or math.fmod
local logs = {}
function LOG(s) table.insert(logs, s) print('LOG', s) end
function WARN(s) print('WARN', s) end
function ForkThread(f) end
Sync = {}
local TICK = 0
function GetGameTick() return TICK end
function GetGameTimeSeconds() return TICK / 10 end
function Vector(x, y, z) return { x, y, z } end
function BuffBlueprint(b) BUFFS = BUFFS or {} BUFFS[b.Name] = b end
function CreateAttachedEmitter(u) return { Destroy = function() end } end
function AttachBeamEntityToEntity(a, b, c) BEAMS = (BEAMS or 0) + 1 return { Destroy = function() BEAMS = BEAMS - 1 end } end
function CreateLightParticle(u) u.blinks = (u.blinks or 0) + 1 end
function ArmyIsCivilian(i) return false end
function IssueClearCommands(l) for _, u in ipairs(l) do u.cleared = (u.cleared or 0) + 1 end end
WARPS = {}
function Vector(x, y, z) return { x, y, z } end
function Warp(e, v) e.pos = v table.insert(WARPS, v) end
function IsAlly(i, j) return i == j end

-- categories
local Cat = {}
Cat.__add = function(a, b) return setmetatable({ t = function(u) return a.t(u) or b.t(u) end }, Cat) end
Cat.__sub = function(a, b) return setmetatable({ t = function(u) return a.t(u) and not b.t(u) end }, Cat) end
Cat.__mul = function(a, b) return setmetatable({ t = function(u) return a.t(u) and b.t(u) end }, Cat) end
categories = setmetatable({}, { __index = function(_, name)
    return setmetatable({ t = function(u) return u.cats[name] == true end }, Cat) end })
function EntityCategoryContains(c, u) return c.t(u) end

-- import
local mods = {}
local Buff = { applied = {} }
function Buff.ApplyBuff(u, n) u.buff = n end
function Buff.RemoveBuff(u, n) u.buff = nil end
function Buff.HasBuff(u, n) return u.buff == n end
function import(path)
    if path == '/lua/sim/Buff.lua' then return Buff end
    if path == '/lua/sim/entity.lua' then
        return { Entity = function(spec)
            return { BeenDestroyed = function(self) return self.gone == true end, Destroy = function(self) self.gone = true end }
        end }
    end
    if mods[path] then return mods[path] end
    local file = MODROOT .. string.gsub(path, '^/mods/WAFL_SupplyNetwork', '')
    local env = setmetatable({}, { __index = _G })
    mods[path] = env
    local f = assert(loadfile(file))
    setfenv(f, env)
    f()
    return env
end

-- unites
local NEXTID = 0
local function Unit(army, id, cats, x, z, o)
    NEXTID = NEXTID + 1
    local c = {}
    for _, k in ipairs(cats) do c[k] = true end
    local u = { army = army, cats = c, x = x, z = z, UnitId = id, eid = NEXTID, hp = 100, frac = 1, fuel = 1 }
    o = o or {}
    local bp = { BlueprintId = id, Economy = { BuildCostMass = o.mass or 54 }, Defense = { RegenRate = 2 },
                 SizeX = o.size or 0.6, SizeZ = o.size or 0.6, SupplyNetwork = o.sn, EvolvingCap = o.ec, SNGauge = o.gauge }
    u.weapons = {}
    u.Trash = { items = {} }
    function u.Trash:Add(o) table.insert(self.items, o) end
    function u.Trash:Destroy() for _, o in ipairs(self.items) do o:Destroy() end self.items = {} end
    for k = 1, (o.weapons or 0) do
        table.insert(u.weapons, { target = false, GetBlueprint = function() return { Damage = 25, RateOfFire = 1 } end,
                                  WeaponHasTarget = function(self) return self.target end })
    end
    function u:GetBlueprint() return bp end
    function u:GetPosition() return { self.x, 0, self.z } end
    function u:GetWeaponCount() return table.getn(self.weapons) end
    function u:GetWeapon(i) return self.weapons[i] end
    function u:GetFractionComplete() return self.frac end
    function u:IsUnitState(s) return self.state == s end
    function u:GetBuildRate() return 5 end
    function u:SetImmobile(b) self.immobile = b end
    u.caps = { RULEUCC_Move = true, RULEUCC_Reclaim = true }
    function u:TestCommandCaps(c) return self.caps[c] == true end
    function u:RemoveCommandCap(c) self.caps[c] = nil end
    function u:AddCommandCap(c) self.caps[c] = true end
    function u:AddBuildRestriction(c) self.restricted = true end
    function u:RemoveBuildRestriction(c) self.restricted = false end
    function u:GetArmy() return self.army end
    function u:GetEntityId() return tostring(self.eid) end
    function u:GetMaxHealth() return 100 end
    function u:GetHealth() return self.hp end
    function u:AdjustHealth(_, d) self.hp = self.hp + d end
    function u:SetRegenRate(r) self.regen = (r or 0) * (self.SNRegenMult or 1) end
    function u:SetFuelRatio(r) self.fuel = r end
    if o.sn then
        u.powered = true
        function u:IsPowered() return self.powered end
        function u:SNSetFlow(e) self.flowE = e end
    end
    table.insert(UNITS[army], u)
    return u
end
UNITS = { {}, {} }
local function Brain(i, human)
    return { BrainType = human and 'Human' or 'AI', Nickname = 'P' .. i,
             IsDefeated = function() return false end,
             GetListOfUnits = function(self, cat)
                 local r = {}
                 for _, u in ipairs(UNITS[i]) do if not u.Dead and cat.t(u) then table.insert(r, u) end end
                 return r
             end }
end
ArmyBrains = iterable({ Brain(1, true), Brain(2, false) })
ScenarioInfo = { type = 'skirmish', Options = { SN_Grace = '0' } }

local MOB = { 'MOBILE', 'LAND', 'TECH1' }
local centre = Unit(1, 'evu0201', { 'STRUCTURE', 'EVOCAP' }, 100, 100, { ec = { Level = 2 } })
Unit(1, 'ueb0101', { 'STRUCTURE', 'FACTORY' }, 90, 90)
local R1 = Unit(1, 'snu0101', { 'STRUCTURE', 'SUPPLYRELAY' }, 145, 100, { sn = { Radius = 50, Throughput = 60 } })
local R2 = Unit(1, 'snu0101', { 'STRUCTURE', 'SUPPLYRELAY' }, 185, 100, { sn = { Radius = 50, Throughput = 60 } })
local R3 = Unit(1, 'snu0101', { 'STRUCTURE', 'SUPPLYRELAY' }, 400, 100, { sn = { Radius = 50, Throughput = 60 } })
local A = Unit(1, 'uel0201', MOB, 190, 100, { weapons = 1, gauge = true })
local B = Unit(1, 'uel0201', MOB, 500, 100, { weapons = 1, gauge = true })
B.weapons[1].target = true
local E = Unit(1, 'uel0105', { 'MOBILE', 'LAND', 'ENGINEER' }, 600, 100)
local AI = Unit(2, 'uel0201', MOB, 900, 900, { weapons = 1 })

local SM = import('/mods/WAFL_SupplyNetwork/lua/SupplyManager.lua')
SM.Start()
local function run(n) for k = 1, n do TICK = TICK + 10 SM.DebugStep() end end
local function check(name, ok) print((ok and 'OK   ' or 'ECHEC') .. ' ' .. name) if not ok then FAILED = true end end

run(1)
check('R1 et R2 relies, R3 isole', R1.SNConnected and R2.SNConnected and not R3.SNConnected)
check('2 rayons visuels', BEAMS == 2)
check('ancres posees au-dessus des relais (sans attache)', R1.SNAnchor and R1.SNAnchor.pos and R1.SNAnchor.pos[1] == 145 and R1.SNAnchor.pos[2] >= 1.5)
check('A dans le reseau', A.SNSupplied == true)
check('B hors reseau', B.SNSupplied == false)
check('ingenieur soumis, hors reseau', E.SNReserve ~= nil and E.SNSupplied == false)
E.state = 'Reclaiming'
run(29)
print('B apres 30 s de tir : ' .. string.format('%.1f', B.SNReserve) .. ' %, niveau ' .. tostring(B.SNLevel) .. ', jauge ' .. B.fuel)
check('B se vide en combat (~50 % a 30 s)', B.SNReserve > 40 and B.SNReserve < 55)
check('A pleine', A.SNReserve == 100)
run(60)
check('B epuisee apres ~85 s (vidage ralenti sous 20 %)', B.SNReserve == 0 and B.SNLevel == 38 and B.buff == 'SNPenalty38')
check('B regen a 0', (B.regen or 0) == 0)
check('jauge B au minimum 1 %', B.fuel == 0.01)
check('IA ennemie soumise (option par defaut)', AI.SNReserve ~= nil and AI.SNReserve < 100)
-- B rentre dans la portee de R2
B.x, B.z = 200, 100
B.weapons[1].target = false
run(1)
check('B se recharge (+10 %/s)', B.SNReserve > 9 and B.SNReserve < 11)
run(10)
check('B pleine apres 11 s, penalite levee', B.SNReserve == 100 and B.buff == nil and B.SNLevel == 1)
-- saturation : 30 chars vides autour de R2
local tanks = {}
for k = 1, 30 do local t = Unit(1, 'uel0201', MOB, 190, 100 + k * 0.1, { weapons = 1 }) t.SNStock = 0 table.insert(tanks, t) end
run(1)
print('debit R2 : energie demandee ' .. tostring(R2.flowE) .. ' E/s, reserve char ' .. string.format('%.2f', tanks[1].SNReserve))
check('R2 sature : 60 pts/s (1200 E/s, 20 E/pt en v11)', R2.flowE == 1200)
-- v11 : le manque est pris sur les autres noeuds qui couvrent les chars
local got = 0
for _, t in ipairs(tanks) do got = got + t.SNStock end
print('points recus par les 30 chars : ' .. string.format('%.1f', got))
check('debordement sur les noeuds voisins (> 60 pts recus)', got > 60.5)
-- coupure d'energie de R1 : R2 doit tomber aussi apres 10 s
R1.powered = false
run(11)
check('R1 hors ligne, R2 coupe derriere lui', R1.SNOffline and not R2.SNConnected)
check('R1 clignote', (R1.blinks or 0) > 0)
-- Centre hors ligne : plus rien de relie
R1.powered = true run(6)
check('R1 de retour', not R1.SNOffline and R2.SNConnected)
centre.EVCOffline = true run(1)
check('Centre hors ligne : aucun relais relie', not R1.SNConnected and not R2.SNConnected)
-- ingenieur qui recupere hors reseau : capacite 54 x 4 = 216 pts, travail 5 BP x 0,2 = 1 pt/s
print('ingenieur a ' .. math.floor(TICK / 10) .. ' s : ' .. string.format('%.1f', E.SNReserve) .. ' %')
run(130)
print('ingenieur apres ' .. math.floor(TICK / 10) .. ' s de recuperation : ' .. string.format('%.1f', E.SNReserve) .. ' %')
check('ingenieur en rade a 0 % (immobile, sans ordres, sans construction)', E.SNReserve == 0 and E.immobile and not E.caps.RULEUCC_Move and E.restricted and (E.cleared or 0) > 0)
E.x, E.z = 92, 92 E.state = nil run(1)
check('ingenieur recharge : debloque', not E.immobile and E.caps.RULEUCC_Move and E.restricted == false)
-- ACU : relais integre, niveau = amelioration Relais de commandement (25 / 40 / 55 / 70)
local acu = Unit(1, 'uel0001', { 'MOBILE', 'LAND', 'COMMAND', 'ENGINEER' }, 700, 100)
acu.EntityId = acu:GetEntityId()
SimUnitEnhancements = { [acu.EntityId] = { Back = 'SNRelay2', SNRelay1 = 'SNRelay1', SNRelay2 = 'SNRelay2', LCH = 'x' } }
local C1 = Unit(1, 'uel0201', MOB, 750, 100, { weapons = 1 }) C1.SNStock = 0
run(1)
check('ACU exempte', acu.SNReserve == nil)
check('char a 50 de l\'ACU (Relais de commandement II, portee 55) recharge', C1.SNSupplied == true and C1.SNReserve > 0)
SimUnitEnhancements = { [acu.EntityId] = { LCH = 'a', RCH = 'b', Back = 'c' } } run(1)
check('autres ameliorations seulement (portee 25) : hors reseau', C1.SNSupplied == false)
-- Centre en construction : chantier local (rayon 30), ne relaie pas
local site = Unit(1, 'evu0101', { 'STRUCTURE', 'EVOCAP' }, 300, 300, { ec = { Level = 1 } }) site.frac = 0.4
local E2 = Unit(1, 'uel0105', { 'MOBILE', 'LAND', 'ENGINEER' }, 320, 300) E2.SNStock = 0
centre.EVCOffline = nil run(6)
check('ingenieur sur le chantier du Centre ravitaille', E2.SNSupplied == true and E2.SNReserve > 0)
-- v11 : experimental (20 000 masse) : poids 2 400, meme autonomie relative
local X = Unit(1, 'url0402', { 'MOBILE', 'LAND', 'EXPERIMENTAL' }, 1500, 1500, { weapons = 1, mass = 20000, size = 6 })
run(1)
print('experimental : capacite ' .. string.format('%.0f', X.SNCap) .. ' pts')
check('experimental : capacite ~7 200 pts (poids 2 400 x 3), plus 60 000', X.SNCap > 7000 and X.SNCap < 7400)
-- v11 : drone (POD, aerien) soumis, masse plancher 200
local D = Unit(1, 'uea0003', { 'MOBILE', 'AIR', 'POD' }, 1600, 1600, { weapons = 1, mass = 0 })
run(1)
check('drone soumis (masse plancher 200, poids ~152)', D.SNReserve ~= nil and math.abs(D.SNCap - 151.6) < 0.1)
local P = Unit(1, 'uaa0101', { 'MOBILE', 'AIR' }, 1600, 1600, { weapons = 1 })
run(1)
check('avion ordinaire toujours exempte', P.SNReserve == nil)
-- v12 : depot avance (racine) loin de tout, sans Centre a portee
local DEP = Unit(1, 'snu0401', { 'STRUCTURE', 'SUPPLYRELAY', 'SUPPLYDEPOT' }, 1200, 200, { sn = { Tier = 4, Radius = 100, Throughput = 1500, Root = true } })
local F = Unit(1, 'uel0201', MOB, 1250, 200, { weapons = 1 }) F.SNStock = 0
local RL = Unit(1, 'snu0101', { 'STRUCTURE', 'SUPPLYRELAY' }, 1290, 200, { sn = { Tier = 1, Radius = 35, Throughput = 60 } })
SM.MarkDirty(1) run(2)
check('depot avance relie sans Centre', DEP.SNConnected == true)
check('relais relie par le depot', RL.SNConnected == true)
check('char ravitaille par le depot', F.SNSupplied == true and F.SNReserve > 0)
-- v18 : batterie du commandant
local acuB = Unit(1, 'uel0001', { 'MOBILE', 'LAND', 'COMMAND', 'ENGINEER' }, 2000, 2000)
acuB.EntityId = acuB:GetEntityId()
SimUnitEnhancements = { [acuB.EntityId] = { Back = 'SNRelay1', SNRelay1 = 'SNRelay1' } }
local T1 = Unit(1, 'uel0201', MOB, 2020, 2000, { weapons = 1 }) T1.SNStock = 0
local T2 = Unit(1, 'uel0201', MOB, 2025, 2000, { weapons = 1 }) T2.SNStock = 0
run(1)
print('batterie ACU apres 1 s : ' .. string.format('%.1f', acuB.SNBattery) .. ' / ' .. acuB.SNBatteryCap)
check('batterie ACU pleine au depart (9 000) puis entamee par les chars', acuB.SNBatteryCap == 9000 and acuB.SNBattery < 9000 and acuB.SNBattery > 8980)
check('ACU hors reseau ravitaille (debit 120 au niveau I)', T1.SNReserve > 0 and T2.SNReserve > 0)
check('ACU sans reserve propre (exempte)', acuB.SNReserve == nil)
-- batterie vide : plus de ravitaillement
acuB.SNBattery = 0 T1.SNStock = 0 run(1)
check('batterie vide : chars non ravitailles', T1.SNSupplied == false and T1.SNReserve < 1)
-- dans la portee d'un relais (R2 en 185,100, portee 50) : recharge, ne ravitaille pas
acuB.x, acuB.z = 200, 100
local T3 = Unit(1, 'uel0201', MOB, 255, 100, { weapons = 1 }) T3.SNStock = 0
run(1)
print('batterie ACU dans le reseau : ' .. string.format('%.1f', acuB.SNBattery))
check('ACU dans le reseau : recharge sa batterie', acuB.SNBattery > 0 and acuB.SNBatteryCharging == true)
check('ACU dans le reseau : ne ravitaille pas (char a 55 de lui, hors relais)', T3.SNSupplied == false)
-- v23 : ACU dans le rayon d'un chantier du Centre (noeud fixe de rayon 30) :
-- recharge, mais ravitaille encore les unites hors de ce rayon
local siteB = Unit(1, 'evu0101', { 'STRUCTURE', 'EVOCAP' }, 4000, 4000, { ec = { Level = 1 } }) siteB.frac = 0.3
local acuC = Unit(1, 'uel0001', { 'MOBILE', 'LAND', 'COMMAND', 'ENGINEER' }, 4020, 4000)
acuC.EntityId = acuC:GetEntityId()
SimUnitEnhancements = { [acuC.EntityId] = { Back = 'SNRelay1', SNRelay1 = 'SNRelay1' } }
acuC.SNBattery = 3000
local EF = Unit(1, 'uel0105', { 'MOBILE', 'LAND', 'ENGINEER' }, 4040, 4000) EF.SNStock = 0
local EN = Unit(1, 'uel0105', { 'MOBILE', 'LAND', 'ENGINEER' }, 4005, 4000) EN.SNStock = 0
SM.MarkDirty(1) run(2)
check('ACU sur chantier : recharge', acuC.SNBatteryCharging == true)
check('ACU sur chantier : ravitaille quand meme l\'ingenieur hors du rayon 30', EF.SNSupplied == true and EF.SNReserve > 0)
check('ingenieur couvert par le chantier : servi', EN.SNSupplied == true and EN.SNReserve > 0)
-- amelioration Batterie de commandement II
SimUnitEnhancements = { [acuB.EntityId] = { SNBattery1 = 'SNBattery1', SNBattery2 = 'SNBattery2' } } run(1)
check('Batterie de commandement II : capacite 36 000', acuB.SNBatteryCap == 36000)
-- ACU de soutien : 1 000 au depart
local sacu = Unit(1, 'uel0301', { 'MOBILE', 'LAND', 'SUBCOMMANDER', 'ENGINEER' }, 3000, 3000)
sacu.EntityId = sacu:GetEntityId()
run(1)
check('ACU de soutien : batterie 3 000 (' .. tostring(sacu.SNBattery) .. ')', sacu.SNBatteryCap == 3000 and sacu.SNBattery > 2990)
-- v19 : l'ACU de soutien vit sur sa batterie, l'ACU reste autonome
check('ACU toujours exempte (pas de reserve)', acu.SNReserve == nil)
check('ACU de soutien : reserve = batterie', sacu.SNReserve and math.abs(sacu.SNReserve - sacu.SNBattery / 30) < 0.01)
local b0 = sacu.SNBattery
run(60)
local idle = (b0 - sacu.SNBattery) / 60
check(string.format('ACU de soutien a l\'arret hors reseau : %.2f pts/s (~15 min pour 3 000)', idle), idle > 2.8 and idle < 3.8)
sacu.SNBattery = 300
run(1)
check('ACU de soutien a 10 % : penalites appliquees', sacu.buff ~= nil and not sacu.SNLocked)
sacu.SNBattery = 0
run(1)
check('ACU de soutien vide : penalites, jamais immobilise', sacu.buff ~= nil and not sacu.immobile and not sacu.SNLocked)
check('ACU jamais penalise', acu.buff == nil)
-- v19 : un relais detruit emporte son faisceau, meme si plus personne ne le
-- parcourt (trait vers l'origine de la carte, video du 1/12)
local before = BEAMS
local R5 = Unit(1, 'snu0101', { 'STRUCTURE', 'SUPPLYRELAY' }, 100, 140, { sn = { Radius = 50, Throughput = 60 } })
run(30)
local withR5 = BEAMS
R5.Dead = true
R5.Trash:Destroy()
run(30)
check('relais detruit : son faisceau disparait (' .. tostring(before) .. ' -> ' .. tostring(withR5) .. ' -> ' .. tostring(BEAMS) .. ')',
      withR5 == before + 1 and BEAMS == before)
-- et le parent detruit emporte le faisceau de l'enfant (double destruction sans erreur)
local R6 = Unit(1, 'snu0101', { 'STRUCTURE', 'SUPPLYRELAY' }, 100, 60, { sn = { Radius = 50, Throughput = 60 } })
run(30)
local h = R6.SNBeamHolder
local ok = pcall(function() h:Destroy() h:Destroy() R6.Trash:Destroy() end)
check('double destruction du faisceau sans erreur', ok and BEAMS == before)
-- v19 : ingenieurs sur le chantier du Centre servis en premier par un noeud sature
local site = Unit(1, 'evu0101', { 'STRUCTURE', 'EVOCAP' }, 5000, 5000)
site.frac = 0.2
local fac = Unit(1, 'ueb0101', { 'STRUCTURE', 'FACTORY' }, 5010, 5000)
local engs = {}
for k = 1, 12 do
    local e = Unit(1, 'uel0105', { 'MOBILE', 'LAND', 'ENGINEER' }, 5000 + k, 5005)
    e.state = 'Building'
    e.focus = (k <= 3) and site or fac
    function e:GetFocusUnit() return self.focus end
    table.insert(engs, e)
end
run(2)
for _, e in ipairs(engs) do e.SNStock = e.SNCap * 0.2 end
run(1)
local pr, ot = 0, 0
for k, e in ipairs(engs) do if k <= 3 then pr = pr + e.SNReserve else ot = ot + e.SNReserve end end
check(string.format('chantier du Centre prioritaire (%.0f %% contre %.0f %%)', pr / 3, ot / 9), pr / 3 > ot / 9)
-- v22 : recharge partout payee en energie (20 E par point), stock d'energie > 10 %
local EST = { stored = 50000, max = 100000, taken = 0 }
for _, b in ipairs({ ArmyBrains[1] }) do
    b.GetEconomyStoredRatio = function(self, r) return EST.stored / EST.max end
    b.TakeResource = function(self, r, amt) local g = math.min(amt, EST.stored) EST.stored = EST.stored - g EST.taken = EST.taken + g return g end
end
local acuR = Unit(1, 'uel0001', { 'MOBILE', 'LAND', 'COMMAND', 'ENGINEER' }, 9000, 9000)
acuR.EntityId = acuR:GetEntityId()
run(1)
acuR.SNBattery = 1000
run(10)
check(string.format('ACU hors reseau : recharge 25 pts/s payee en energie (%.0f pts, %.0f E)', acuR.SNBattery, EST.taken),
      math.abs(acuR.SNBattery - 1250) < 1 and EST.taken >= 5000)
EST.stored = 5000  -- 5 % du stock : pas de recharge
local b1 = acuR.SNBattery
run(5)
check('stock d\'energie sous 10 % : pas de recharge', acuR.SNBattery == b1)
EST.stored = 50000
-- l'ACU vide recharge et soutient un groupe au prix de l'energie
local g2 = Unit(1, 'uel0201', MOB, 9010, 9000, { weapons = 1 }) g2.SNStock = 0
acuR.SNBattery = 0
run(1)
check('ACU vide : la recharge payee ravitaille le groupe', g2.SNReserve > 0)
EST.stored = 0
acuR.SNBattery = 0 g2.SNStock = 0
run(1)
check('ACU vide sans energie : groupe non ravitaille', g2.SNSupplied == false and g2.SNReserve < 1)
-- v23 : courbe douce validee le 13/12 (41 niveaux, paliers de 2,5 %)
local Cfg = import('/mods/WAFL_SupplyNetwork/lua/SupplyConfig.lua').Config or import('/mods/WAFL_SupplyNetwork/lua/SupplyConfig.lua')
local L = Cfg.Levels
local function at(res)
    for i = 1, table.getn(L) do
        if res >= L[i].Min then return L[i] end
    end
end
check('courbe : 38 niveaux, dernier = epuise (Min -1)', table.getn(L) == 38 and L[38].Min == -1)
check('courbe : pleine efficacite des 75 %', at(100).speed == 1 and at(75).rof == 1 and at(75).regen == 1)
check('courbe : vitesse 0,486 a 10 %, 0,1 a 1 %, 0 a 0 %, descente progressive', at(10).speed == 0.486 and at(5).speed == 0.272 and at(1).speed == 0.1 and at(0.5).speed == 0.1 and at(0).speed == 0)
check('courbe : cadence douce sans palier, plancher 0,16', at(9.9).rof == 0.164 and at(1).rof == 0.16)
check('courbe : cadence jamais sous 0,16 ni speed non monotone', at(0).rof == 0.16 and at(0.5).rof == 0.16)
local mono = true
for i = 2, table.getn(L) do
    if L[i].rof > L[i - 1].rof or L[i].speed > L[i - 1].speed or L[i].regen > L[i - 1].regen or L[i].shield > L[i - 1].shield then mono = false end
end
check('courbe : monotone decroissante', mono)
local k = Cfg.DrainSlowK
check('vidage : x1 a 20 %, x5 a 1 % (+400 %)', Cfg.DrainSlowBelow == 20 and math.abs(1 / (1 + k * (20 - 1)) - 0.2) < 1e-9)
check('debit commandant : ACU x0,2 a 1 %, SACU plancher 0,5, x1 au-dessus de 20 %, usine inchangee', math.abs(SM.FlowFactor(0, 0.01) - 0.2) < 1e-9 and SM.FlowFactor(Cfg.SacuFlowFloor, 0.01) == 0.5 and SM.FlowFactor(0, 0.5) == 1 and SM.FlowFactor(nil, 0.01) == 1)
check('regen/bouclier : seuils inchanges', at(80).regen == 1 and at(60).regen == 0.5 and at(45).regen == 0 and at(55).shield == 1 and at(40).shield == 0.5 and at(20).shield == 0)
-- v23 : usine = batterie limitee (portee 17, debit 20), recharge seulement reliee au reseau
local fB = Unit(1, 'ueb0101', { 'STRUCTURE', 'FACTORY' }, 12000, 12000)
local gF = Unit(1, 'uel0201', MOB, 12010, 12000, { weapons = 1 }) gF.SNStock = 0
run(1)
check('usine hors reseau : batterie pleine (1500)', fB.SNBatteryCap == 1500 and fB.SNBattery <= 1500)
check('usine hors reseau : ravitaille a portee 10', gF.SNReserve > 0)
local gFar = Unit(1, 'uel0201', MOB, 12030, 12000, { weapons = 1 }) gFar.SNStock = 0
run(1)
check('usine : rien au-dela de 17', gFar.SNReserve < 1)
fB.SNBattery = 0 gF.SNStock = 0
run(3)
check('usine vide : ne ravitaille plus', gF.SNReserve < 1)
local fC = Unit(1, 'ueb0101', { 'STRUCTURE', 'FACTORY' }, 120, 110)  -- dans le Centre (100,100)
run(1) fC.SNBattery = 0 run(5)
check('usine dans le reseau : se recharge (' .. string.format('%.0f', fC.SNBattery) .. ')', fC.SNBattery > 0)
local R7 = Unit(1, 'snu0101', { 'STRUCTURE', 'SUPPLYRELAY' }, 12000, 12040, { sn = { Radius = 50, Throughput = 60 } })
run(1) check('usine ne relaie pas : relais voisin non relie', not R7.SNConnected)
print(FAILED and 'RESULTAT : ECHECS' or 'RESULTAT : tout passe')
