local ROOT = ... local CIV = "/tmp/civ/x"
table.deepcopy = function(t) local r = {} for k, v in pairs(t) do r[k] = type(v) == 'table' and table.deepcopy(v) or v end return r end
table.getn = table.getn or function(t) return #t end
function LOG(s) end function WARN(s) print('WARN', s) end
-- iteration "for k, v in t do" de Supreme Commander
local mt = { __call = nil }
local last
function UnitBlueprint(t) last = t end
function Sound(t) return t end
local all = { Unit = {} }
local function load(path, id)
    local f = assert(io.open(path)) local src = f:read('*a') f:close()
    assert(loadstring(src))()
    last.BlueprintId = id
    all.Unit[id] = last
end
load(CIV .. '/units/UEC1902/UEC1902_unit.bp', 'uec1902')
all.Unit.uec1902.Display.MeshBlueprint = '/units/uec1902/uec1902_mesh'
for _, id in ipairs({ 'snu0101', 'snu0301', 'snu0401' }) do load(ROOT .. '/units/' .. id .. '/' .. id .. '_unit.bp', id) end
ModBlueprints = function() end
local f = assert(io.open(ROOT .. '/hook/lua/system/Blueprints.lua')) local src = f:read('*a') f:close()
-- "for k, v in t do" -> pairs
src = src:gsub('(for [%w_]+, [%w_]+ in )([^\n]-)( do)', function(a, e, b)
    if e:find('^i?pairs') then return a .. e .. b end
    return a .. 'pairs(' .. e .. ')' .. b
end)
assert(loadstring(src))()
ModBlueprints(all)
for _, id in ipairs({ 'snu0101', 'snu0301', 'snu0401' }) do
    local bp = all.Unit[id]
    print(id, 'scale', bp.Display.UniformScale, 'mesh', bp.Display.MeshBlueprint, 'size', bp.SizeX, 'fp', bp.Footprint.SizeX, 'skirt', bp.Physics.SkirtSizeX, bp.Physics.SkirtOffsetX, 'motion', bp.Physics.MotionType, 'cats', #bp.Categories, 'mass', bp.Economy.BuildCostMass)
end
