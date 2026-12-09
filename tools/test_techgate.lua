-- Test hors jeu : ameliorations SN de niveau II/III bridees par la tech (hook Unit.OnWorkBegin)
local FILE = ...
function LOG(s) print(s) end
local Cat = {}
local function C(f) return setmetatable({ t = f }, Cat) end
Cat.__add = function(a, b) return C(function(u) return a.t(u) or b.t(u) end) end
Cat.__mul = function(a, b) return C(function(u) return a.t(u) and b.t(u) end) end
categories = setmetatable({}, { __index = function(_, n) return C(function(u) return u.cats[n] == true end) end })
function EntityCategoryContains(c, u) return c.t(u) end
moho = { unit_methods = {} }
BASECALLS = 0
Unit = { OnWorkBegin = function(self, work) BASECALLS = BASECALLS + 1 return true end, CreateEnhancement = function() end }
local src = assert(io.open(FILE)):read('*a')
src = string.gsub(src, 'for ([%w_]+), ([%w_]+) in ([^\n]-) do\n', function(a, b, c) return 'for ' .. a .. ', ' .. b .. ' in ipairs(' .. c .. ') do\n' end)
assert(loadstring(src))()
local FACT = {}
local brain = { GetListOfUnits = function(_, c) local r = {} for _, u in ipairs(FACT) do if c.t(u) then table.insert(r, u) end end return r end }
local acu = { GetAIBrain = function() return brain end, GetArmy = function() return 1 end, fails = 0 }
function acu:OnWorkFail() self.fails = self.fails + 1 end
setmetatable(acu, { __index = Unit })
local FAILED = false
local function check(n, ok) print((ok and 'OK   ' or 'ECHEC') .. ' ' .. n) if not ok then FAILED = true end end
check('niveau I libre', acu:OnWorkBegin('SNRelay1') == true and BASECALLS == 1)
check('niveau II refuse sans usine T2', acu:OnWorkBegin('SNBattery2') == false and acu.fails == 1)
table.insert(FACT, { cats = { FACTORY = true, STRUCTURE = true, TECH2 = true }, GetFractionComplete = function() return 1 end })
check('niveau II accepte avec usine T2', acu:OnWorkBegin('SNBattery2') == true)
check('niveau III refuse avec T2 seulement', acu:OnWorkBegin('SNRelay3') == false)
table.insert(FACT, { cats = { FACTORY = true, STRUCTURE = true, TECH3 = true }, GetFractionComplete = function() return 0.5 end })
check('usine T3 en construction : toujours refuse', acu:OnWorkBegin('SNRelay3') == false)
FACT[2].GetFractionComplete = function() return 1 end
check('niveau III accepte avec usine T3', acu:OnWorkBegin('SNRelay3') == true)
check('autres ameliorations intactes', acu:OnWorkBegin('AdvancedEngineering') == true)
print(FAILED and 'RESULTAT : ECHECS' or 'RESULTAT : tout passe')
