-- Test hors jeu (Lua 5.1) : lignes de relais (PlanLine) et defenses (TryDefense)
-- de SupplyNetwork DLAI Compat v22.   python3 /tmp/run2.py test_lines.lua <AIManager.lua> x
local FILE = ...
math.mod = math.mod or math.fmod
function LOG(s) print(s) end
function WARN(s) print('WARN', s) end
function VDist2(a, b, c, d) return math.sqrt((a - c) ^ 2 + (b - d) ^ 2) end
local Cat = {}
local function C(f) return setmetatable({ t = f }, Cat) end
Cat.__add = function(a, b) return C(function(u) return a.t(u) or b.t(u) end) end
Cat.__sub = function(a, b) return C(function(u) return a.t(u) and not b.t(u) end) end
Cat.__mul = function(a, b) return C(function(u) return a.t(u) and b.t(u) end) end
categories = setmetatable({}, { __index = function(_, n) return C(function(u) return u.cats[n] == true end) end })
function EntityCategoryContains(c, u) return c.t(u) end
function import(path)
    if string.find(path, 'M28UnitInfo') then return setmetatable({}, { __index = function(_, k) return k end }) end
    return {}
end
NOW = 100
function GetGameTimeSeconds() return NOW end
function GetTerrainHeight() return 0 end
function GetSurfaceHeight() return 0 end
ISSUED = {}
function IssueClearCommands() end
function IssueBuildMobile(u, pos, id) table.insert(ISSUED, { pos = pos, id = id }) end
__blueprints = {
    sna0101 = { SupplyNetwork = { Radius = 35 } },
    uab2104 = { Categories = {}, Economy = { BuildCostMass = 80 }, cats = { STRUCTURE = true, DEFENSE = true, ANTIAIR = true, TECH1 = true } },
    uab2204 = { Economy = { BuildCostMass = 400 }, cats = { STRUCTURE = true, DEFENSE = true, ANTIAIR = true, TECH2 = true } },
    uab2304 = { Economy = { BuildCostMass = 2000 }, cats = { STRUCTURE = true, DEFENSE = true, ANTIAIR = true, TECH3 = true } },
    uab2101 = { Economy = { BuildCostMass = 60 }, cats = { STRUCTURE = true, DEFENSE = true, DIRECTFIRE = true, TECH1 = true } },
}
function EntityCategoryGetUnitList(c)
    local r = {}
    for id, bp in pairs(__blueprints) do if bp.cats and c.t(bp) then table.insert(r, id) end end
    table.sort(r)
    return r
end
local f = assert(io.open(FILE)) local src = f:read('*a') f:close()
src = src .. '\n_EXPORT = { PlanLine = PlanLine, TryDefense = TryDefense }\n'
local chunk = assert(loadstring(src, 'AIManager'))
local env = setmetatable({}, { __index = _G }) setfenv(chunk, env) chunk()
local X = env._EXPORT
local FAILED = false
local function check(n, ok) print((ok and 'OK   ' or 'ECHEC') .. ' ' .. n) if not ok then FAILED = true end end

local UNITS = {}
local brain = { GetFactionIndex = function() return 2 end,
    GetEconomyIncome = function(_, r) return 2 end,   -- 20 masse/s -> budget 2 400
    CanBuildStructureAt = function() return true end,
    GetListOfUnits = function(_, c) local r = {} for _, u in ipairs(UNITS) do if c.t(u) then table.insert(r, u) end end return r end }

-- ligne : noeud (Centre) en 0,0 de portee 100, cible a 300
local plan = X.PlanLine(2, brain, { n = { x = 0, z = 0, r = 100 }, t = { 300, 0, 'rassemblement', 1 }, d = 300 })
local xs = {}
for _, p in ipairs(plan) do table.insert(xs, string.format('%.1f', p.x)) end
print('places : ' .. table.concat(xs, ' '))
check('1re place a 85 % de la portee du Centre (85)', math.abs(plan[1].x - 85) < 0.01)
check('places suivantes espacees de 85 % d\'un relais T1 (29,75)', math.abs(plan[2].x - plan[1].x - 29.75) < 0.01 and plan[2].parent.r == 35)
check('4 places d\'avance au plus', table.getn(plan) == 4)
local short = X.PlanLine(2, brain, { n = { x = 0, z = 0, r = 100 }, t = { 50, 0, 'x', 1 }, d = 50 })
check('cible proche : une seule place, sur la cible', table.getn(short) == 1 and math.abs(short[1].x - 50) < 0.01)

-- defense : l'ingenieur vient de finir un relais en 100,100
local eng = { Dead = false, BeenDestroyed = function() return false end, CanBuild = function(_, id) return true end }
local j = { eng = eng, pos = { 100, 0, 100 }, bpId = 'sna0101' }
check('anti-air pose (meilleure abordable : T2 a 400 masse)', X.TryDefense(2, brain, j) and j.bpId == 'uab2204' and j.defense == 'anti-air')
check('a cote du relais (5 a 11)', VDist2(j.pos[1], j.pos[3], 100, 100) >= 5 and VDist2(j.pos[1], j.pos[3], 100, 100) <= 11)
-- anti-air deja la : defense au sol
table.insert(UNITS, { cats = { STRUCTURE = true, DEFENSE = true, ANTIAIR = true }, Dead = false, BeenDestroyed = function() return false end,
    GetPosition = function() return { 105, 0, 100 } end })
local j2 = { eng = eng, pos = { 100, 0, 100 }, bpId = 'sna0101' }
check('anti-air deja present : defense au sol', X.TryDefense(2, brain, j2) and j2.bpId == 'uab2101')
table.insert(UNITS, { cats = { STRUCTURE = true, DEFENSE = true, DIRECTFIRE = true }, Dead = false, BeenDestroyed = function() return false end,
    GetPosition = function() return { 95, 0, 100 } end })
local j3 = { eng = eng, pos = { 100, 0, 100 }, bpId = 'sna0101' }
check('les deux deja presents : rien', not X.TryDefense(2, brain, j3))
print(FAILED and 'RESULTAT : ECHECS' or 'RESULTAT : tout passe')
