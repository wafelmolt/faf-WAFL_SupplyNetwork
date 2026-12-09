local ROOT = ...
table.deepcopy = function(t) local r = {} for k, v in pairs(t) do r[k] = type(v) == 'table' and table.deepcopy(v) or v end return r end
function LOG(s) print(s) end function WARN(s) print('WARN', s) end
ModBlueprints = function() end
-- extrait le bloc v10 seulement
local src = io.open(ROOT .. '/hook/lua/system/Blueprints.lua'):read('*a')
local a = string.find(src, '        local ACU_RELAY', 1, true)
local b = string.find(src, "LOG('[Supply] ameliorations Relais", 1, true)
local e = string.find(src, '\n', b)
local chunk = 'return function(all_bps)\n' .. string.sub(src, a, e) .. '\nend'
local f = assert(loadstring(chunk))()
local all = { Unit = {
  gel0001 = { Categories = { 'COMMAND', 'UEF' }, Enhancements = { Slots = { Back = {}, LCH = {}, RCH = {} },
      EnhancedSensors = { Icon = 'sre', Name = '<LOC x>Enhanced Sensor System', Slot = 'LCH', UpgradeEffectBones = { 'Torso' } },
      Shield1 = { Icon = 'ps1', Name = 'Shield', Slot = 'Back' },
      AdvancedEngineering = { Icon = 'aes', Name = '<LOC y>Tech 2 Engineering Suite', Slot = 'RCH' } } },
  gel0399 = { Categories = { 'SUBCOMMANDER' }, Enhancements = { Slots = { Back = {} }, Pod = { Icon = 'p', Name = 'Pod' } } },
  uel0101 = { Categories = { 'MOBILE' } },
} }
f(all)
local e = all.Unit.gel0001.Enhancements
assert(e.SNRelay1 and e.SNRelay3 and e.SNRelay3.Prerequisite == 'SNRelay2' and e.SNRelay1.Prerequisite == nil)
assert(e.SNRelay1.Icon == 'snrelay1' and e.SNRelay1.UpgradeEffectBones[1] == 'Torso' and e.SNRelay1.Slot == 'Back' and e.SNRelay2.BuildCostEnergy == 50000)
local s2 = all.Unit.gel0399.Enhancements
assert(s2.SNRelay2 and not s2.SNRelay3 and s2.SNRelay2.Icon == 'snrelay2')
assert(e.SNBattery1 and e.SNBattery3 and e.SNBattery1.Slot == 'RCH' and e.SNBattery2.Prerequisite == 'SNBattery1' and e.SNBattery1.Icon == 'snbatt1')
assert(s2.SNBattery2 and not s2.SNBattery3 and s2.SNBattery1.Slot == 'LCH')
print('OK injection des ameliorations (relais + batterie sur le bras d\'ingenierie)')
