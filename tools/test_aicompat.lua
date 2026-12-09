-- Test hors jeu (Lua 5.1) : regroupement des cibles et tri des ingenieurs de
-- SupplyNetwork DLAI Compat (AIManager.lua), contre une version de reference
--   lua5.1 tools/test_aicompat.lua <AIManager.lua> <AIManager.lua de reference>
local NEW, REF = ...
math.mod = math.mod or math.fmod
function LOG(s) end
function WARN(s) print('WARN', s) end
function VDist2(a, b, c, d) CALLS = CALLS + 1 return math.sqrt((a - c) ^ 2 + (b - d) ^ 2) end
CALLS = 0
function GetGameTimeSeconds() return 1200 end
local Cat = {}
Cat.__add = function(a, b) return setmetatable({ t = function(u) return a.t(u) or b.t(u) end }, Cat) end
Cat.__sub = function(a, b) return setmetatable({ t = function(u) return a.t(u) and not b.t(u) end }, Cat) end
Cat.__mul = function(a, b) return setmetatable({ t = function(u) return a.t(u) and b.t(u) end }, Cat) end
categories = setmetatable({}, { __index = function(_, name)
    return setmetatable({ t = function(u) return u.cats[name] == true end }, Cat) end })
function EntityCategoryContains(c, u) return c.t(u) end
function import(path)
    if string.find(path, 'M28UnitInfo') then return { refbSpecialMicroActive = 'M28Micro' } end
    return {}
end

local function Load(file)
    local f = assert(io.open(file)) local src = f:read('*a') f:close()
    src = src .. '\n_EXPORT = { Targets = Targets, Engineers = Engineers }\n'
    local chunk = assert(loadstring(src, file))
    local env = setmetatable({}, { __index = _G })
    setfenv(chunk, env)
    chunk()
    return env._EXPORT
end

local rnd = 7
local function R() rnd = math.mod(rnd * 1103515245 + 12345, 2147483648) return rnd / 2147483648 end
local units = {}
for k = 1, 400 do
    -- groupes serres et unites isolees
    local gx, gz = math.floor(R() * 12) * 80, math.floor(R() * 12) * 80
    local u = { cats = { MOBILE = true, LAND = true }, x = gx + R() * 40, z = gz + R() * 40, eid = k,
                SNSupplied = (R() < 0.3) }
    if k <= 40 then u.cats.ENGINEER = true end
    function u:GetPosition() CALLS = CALLS + 1 return { self.x, 0, self.z } end
    function u:BeenDestroyed() return false end
    function u:GetBlueprint() return { Physics = { MotionType = 'RULEUMT_Land' } } end
    function u:GetFractionComplete() return 1 end
    function u:IsUnitState() return false end
    function u:GetEntityId() return tostring(self.eid) end
    table.insert(units, u)
end
local brain = { GetListOfUnits = function(self, cat)
    local r = {} for _, u in ipairs(units) do if cat.t(u) then table.insert(r, u) end end return r end }

local function check(name, ok) print((ok and 'OK   ' or 'ECHEC') .. ' ' .. name) if not ok then FAILED = true end end
local N, O = Load(NEW), Load(REF)
CALLS = 0 local tn = N.Targets(1, brain, {}) local cn = CALLS
CALLS = 0 local to = O.Targets(1, brain, {}) local co = CALLS
print(string.format('cibles : %d (reference %d), appels %d (reference %d)', table.getn(tn), table.getn(to), cn, co))
local ok = true
for _, t in ipairs(tn) do
    local found = false
    for _, o in ipairs(to) do if o[1] == t[1] and o[2] == t[2] and o[3] == t[3] then found = true end end
    if not found then ok = false end
end
check('chaque groupe retenu est un groupe de la reference (meme taille)', ok)
ok = true
for _, o in ipairs(to) do
    local near = false
    for _, t in ipairs(tn) do if VDist2(o[1], o[2], t[1], t[2]) <= 30 then near = true end end
    if not near then ok = false end
end
check('chaque groupe de la reference est couvert (moins de 30)', ok)
check('moins d\'appels', cn < co)

local en = N.Engineers(brain, 500, 500)
local eo = O.Engineers(brain, 500, 500, false)
ok = table.getn(en) == table.getn(eo)
for k = 1, table.getn(en) do if en[k] ~= eo[k] then ok = false end end
check('ingenieurs : meme ordre (' .. table.getn(en) .. ')', ok)
print(FAILED and 'RESULTAT : ECHECS' or 'RESULTAT : tout passe')
