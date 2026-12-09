-- Test hors jeu (Lua 5.1) : equivalence et cout de SupplyManager.lua
--   lua5.1 tools/test_perf.lua <dossier du mod> <SupplyManager de reference (optionnel)>
-- 1. grande partie simulee (6 armees, ~2 000 unites mobiles, 150 relais) :
--    meme resultat (reserves, relais, energie) que la version de reference
-- 2. boucle en jeu (ForkThread / WaitTicks simules) : cycle de 10 ticks,
--    une armee par tick, memes reserves que le cycle d'un coup
-- 3. cout : appels moteur et temps Lua par cycle
local MODROOT, REF = ...
math.mod = math.mod or math.fmod
local function iterable(t) return setmetatable(t, { __call = function(self, _, k) return next(self, k) end }) end
function LOG(s) end
function WARN(s) print('WARN', s) end
Sync = {}
TICK = 0
function GetGameTick() return TICK end
function GetGameTimeSeconds() return TICK / 10 end
function Vector(x, y, z) return { x, y, z } end
function BuffBlueprint(b) end
function CreateAttachedEmitter(u) return { Destroy = function() end } end
function AttachBeamEntityToEntity(a, b, c) return { Destroy = function() end } end
function CreateLightParticle(u) end
function ArmyIsCivilian(i) return false end
function IssueClearCommands(l) end
function IsAlly(i, j) return (i <= 3) == (j <= 3) end

local Cat = {}
Cat.__add = function(a, b) return setmetatable({ t = function(u) return a.t(u) or b.t(u) end }, Cat) end
Cat.__sub = function(a, b) return setmetatable({ t = function(u) return a.t(u) and not b.t(u) end }, Cat) end
Cat.__mul = function(a, b) return setmetatable({ t = function(u) return a.t(u) and b.t(u) end }, Cat) end
categories = setmetatable({}, { __index = function(_, name)
    return setmetatable({ t = function(u) return u.cats[name] == true end }, Cat) end })
function EntityCategoryContains(c, u) return c.t(u) end

-- threads simules
local threads = {}
function ForkThread(f) table.insert(threads, { co = coroutine.create(f), wake = TICK }) end
function WaitTicks(n) coroutine.yield(n) end
local function RunTicks(n)
    for t = 1, n do
        TICK = TICK + 1
        for _, th in ipairs(threads) do
            if th.wake <= TICK and coroutine.status(th.co) ~= 'dead' then
                local ok, w = coroutine.resume(th.co)
                if not ok then error(w) end
                th.wake = TICK + (w or 1)
            end
        end
    end
end

local Buff = {}
function Buff.ApplyBuff(u, n) u.buff = n end
function Buff.RemoveBuff(u, n) u.buff = nil end
function Buff.HasBuff(u, n) return u.buff == n end
local function Load(file)
    local mods = {}
    local function imp(path)
        if path == '/lua/sim/Buff.lua' then return Buff end
        if mods[path] then return mods[path] end
        local f = MODROOT .. string.gsub(path, '^/mods/WAFL_SupplyNetwork', '')
        local env = setmetatable({ import = imp }, { __index = _G })
        mods[path] = env
        local chunk = assert(loadfile(f))
        setfenv(chunk, env)
        chunk()
        return env
    end
    local env = setmetatable({ import = imp }, { __index = _G })
    local chunk = assert(loadfile(file))
    setfenv(chunk, env)
    chunk()
    return env
end

-- partie simulee, generee de facon deterministe
CALLS = 0
local function World(seed)
    local rnd = seed
    local function R() rnd = math.mod(rnd * 1103515245 + 12345, 2147483648) return rnd / 2147483648 end
    local UNITS = {}
    local NEXTID = 0
    local all = {}
    local function Unit(army, id, cats, x, z, o)
        NEXTID = NEXTID + 1
        local c = {}
        for _, k in ipairs(cats) do c[k] = true end
        o = o or {}
        local bp = { BlueprintId = id, Economy = { BuildCostMass = o.mass or 54 }, Defense = { RegenRate = 2 },
                     SizeX = 0.6, SizeZ = 0.6, SupplyNetwork = o.sn, EvolvingCap = o.ec }
        local u = { army = army, cats = c, x = x, z = z, UnitId = id, eid = NEXTID, frac = 1, weapons = {} }
        for k = 1, (o.weapons or 0) do
            table.insert(u.weapons, { target = false, GetBlueprint = function() return { Damage = 25, RateOfFire = 1 } end,
                                      WeaponHasTarget = function(self) CALLS = CALLS + 1 return self.target end })
        end
        function u:GetBlueprint() CALLS = CALLS + 1 return bp end
        function u:GetPosition() CALLS = CALLS + 1 return { self.x, 0, self.z } end
        function u:GetWeaponCount() return table.getn(self.weapons) end
        function u:GetWeapon(i) CALLS = CALLS + 1 return self.weapons[i] end
        function u:GetFractionComplete() CALLS = CALLS + 1 return self.frac end
        function u:IsUnitState(s) CALLS = CALLS + 1 return self.state == s end
        function u:GetBuildRate() return 5 end
        function u:SetImmobile(b) end
        function u:TestCommandCaps(c) return false end
        function u:AddBuildRestriction(c) end
        function u:RemoveBuildRestriction(c) end
        function u:GetArmy() CALLS = CALLS + 1 return self.army end
        function u:GetEntityId() return tostring(self.eid) end
        function u:GetMaxHealth() return 100 end
        function u:GetHealth() return 100 end
        function u:AdjustHealth() end
        function u:SetRegenRate(r) end
        function u:SetFuelRatio(r) end
        if o.sn then
            function u:IsPowered() return true end
            function u:SNSetFlow(e) self.flowE = e end
        end
        UNITS[army] = UNITS[army] or {}
        table.insert(UNITS[army], u)
        table.insert(all, u)
        return u
    end
    local brains = {}
    for i = 1, 6 do
        local bx, bz = 100 + (i - 1) * 150, 100 + math.mod(i, 2) * 600
        Unit(i, 'evu0201', { 'STRUCTURE', 'EVOCAP' }, bx, bz, { ec = { Level = 5 } })
        for f = 1, 4 do Unit(i, 'ueb0101', { 'STRUCTURE', 'FACTORY' }, bx + f * 8, bz) end
        for r = 1, 25 do
            Unit(i, 'snu0201', { 'STRUCTURE', 'SUPPLYRELAY' }, bx + R() * 300 - 150, bz + r * 30,
                 { sn = { Tier = 2, Radius = 60, Throughput = 150 } })
        end
        for k = 1, 330 do
            local eng = k <= 30
            local u = Unit(i, eng and 'uel0105' or 'uel0303', eng and { 'MOBILE', 'LAND', 'ENGINEER', 'TECH1' } or { 'MOBILE', 'LAND', 'TECH3' },
                           bx + R() * 400 - 200, bz + R() * 900, { weapons = eng and 0 or 3, mass = eng and 50 or 900 })
            if not eng and R() < 0.4 then u.weapons[1].target = true end
            if eng and R() < 0.5 then u.state = 'Building' end
        end
        brains[i] = { BrainType = (i == 1 or i == 4) and 'Human' or 'AI', Nickname = 'P' .. i,
                      IsDefeated = function() return false end,
                      GetListOfUnits = function(self, cat)
                          local r = {}
                          for _, u in ipairs(UNITS[i]) do if not u.Dead and cat.t(u) then table.insert(r, u) end end
                          return r
                      end }
    end
    ArmyBrains = iterable(brains)
    ScenarioInfo = { type = 'skirmish', Options = {} }
    -- mouvement : chaque seconde, une unite sur trois avance
    local function Move(sec)
        for k, u in ipairs(all) do
            if u.cats.MOBILE and math.mod(k + sec, 3) == 0 then u.x = u.x + 4 end
        end
    end
    return all, Move
end

local function check(name, ok) print((ok and 'OK   ' or 'ECHEC') .. ' ' .. name) if not ok then FAILED = true end end
local SECONDS = 30

-- 1. reference : cycle d'un coup (DebugStep)
local function RunStep(file)
    threads = {} TICK = 0 CALLS = 0
    local all, Move = World(42)
    local SM = Load(file)
    SM.Start()
    threads = {}  -- pas de boucle : DebugStep a la main
    local t0 = os.clock()
    for s = 1, SECONDS do TICK = TICK + 10 Move(s) SM.DebugStep() end
    return all, os.clock() - t0, CALLS
end

local NEW = MODROOT .. '/lua/SupplyManager.lua'
local allN, tN, cN = RunStep(NEW)
local nMob = 0
for _, u in ipairs(allN) do if u.cats.MOBILE then nMob = nMob + 1 end end
print(string.format('partie simulee : %d unites mobiles, 150 relais, 6 armees, %d s', nMob, SECONDS))
print(string.format('nouvelle version : %.1f ms Lua par cycle, %d appels moteur par cycle', 1000 * tN / SECONDS, cN / SECONDS))
if REF then
    local allR, tR, cR = RunStep(REF)
    print(string.format('reference        : %.1f ms Lua par cycle, %d appels moteur par cycle', 1000 * tR / SECONDS, cR / SECONDS))
    local diff, nd = 0, 0
    for k, u in ipairs(allN) do
        local v = allR[k]
        if u.SNReserve or v.SNReserve then
            local d = math.abs((u.SNReserve or -1) - (v.SNReserve or -1))
            if d > 1e-6 then nd = nd + 1 end
            if d > diff then diff = d end
        end
        if (u.flowE or 0) ~= (v.flowE or 0) then nd = nd + 1 end
        if (u.SNConnected or false) ~= (v.SNConnected or false) then nd = nd + 1 end
    end
    check('memes reserves, relais et energie que la reference (ecart max ' .. string.format('%.2g', diff) .. ')', nd == 0)
end

-- 2. boucle en jeu : un cycle tous les 10 ticks, etale
threads = {} TICK = 0 CALLS = 0
local allL, MoveL = World(42)
local SML = Load(NEW)
SML.Start()
-- trace des ticks ou la boucle travaille
local busy = {}
for i = 1, 6 do
    local b = ArmyBrains[i]
    local f = b.GetListOfUnits
    b.GetListOfUnits = function(self, cat) busy[TICK] = (busy[TICK] or 0) + 1 return f(self, cat) end
end
-- la boucle demarre au tick 1 ; on avance seconde par seconde, mouvement avant le cycle
RunTicks(0)
for s = 1, SECONDS do MoveL(s) RunTicks(10) end
local ticksBusy, maxPerTick = 0, 0
for t, n in pairs(busy) do ticksBusy = ticksBusy + 1 end
print(string.format('boucle en jeu : travail reparti sur %d ticks en %d s', ticksBusy, SECONDS))
check('travail etale (au moins 7 ticks sur 10 utilises)', ticksBusy >= SECONDS * 7)
local diff = 0
for k, u in ipairs(allL) do
    local v = allN[k]
    if u.SNReserve and v.SNReserve then diff = math.max(diff, math.abs(u.SNReserve - v.SNReserve)) end
end
check('boucle etalee : memes reserves que le cycle d\'un coup (ecart max ' .. string.format('%.2g', diff) .. ')', diff < 1e-6)
print(FAILED and 'RESULTAT : ECHECS' or 'RESULTAT : tout passe')
