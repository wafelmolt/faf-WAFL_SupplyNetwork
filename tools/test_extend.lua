local FILE = ...
math.mod = math.mod or math.fmod
function LOG(s) print(s) end
function WARN(s) end
function VDist2(a, b, c, d) return math.sqrt((a - c) ^ 2 + (b - d) ^ 2) end
local Cat = {}
Cat.__add = function(a, b) return setmetatable({}, Cat) end
Cat.__sub = Cat.__add Cat.__mul = Cat.__add
categories = setmetatable({}, { __index = function() return setmetatable({}, Cat) end })
function import(path)
    if string.find(path, 'M28UnitInfo') then return setmetatable({}, { __index = function(_, k) return k end }) end
    return {}
end
NOW = 0
function GetGameTimeSeconds() return NOW end
function IssueClearCommands() end
local f = assert(io.open(FILE)) local src = f:read('*a') f:close()
src = src .. '\n_EXPORT = { WatchJob = WatchJob }\n'
local chunk = assert(loadstring(src, 'AIManager'))
local env = setmetatable({}, { __index = _G }) setfenv(chunk, env) chunk()
local W = env._EXPORT.WatchJob
local function Eng(x, state)
    return { x = x, state = state, Dead = false,
        GetPosition = function(s) return { s.x, 0, 0 } end,
        IsUnitState = function(s, st) return s.state == st end,
        IsIdleState = function(s) return s.state == nil end,
        BeenDestroyed = function() return false end }
end
local brain = { GetListOfUnits = function() return {} end }
env.RelayDoneAt = env.RelayDoneAt
local ok = true
-- 1 : constructeur : jamais coupe tant qu'il construit (jusqu'a 600 s)
local e = Eng(2, 'Building')
local j = { eng = e, pos = { 0, 0, 0 }, bpId = 'x', started = 0, timeout = 90 }
for t = 1, 400 do NOW = t W(1, brain, j) if j.done then break end end
print('constructeur coupe ?', j.done, 'prolonge', j.extended) ok = ok and not j.done
-- 2 : en route qui avance : prolonge ; puis bloque : coupe
local e2 = Eng(1000, 'Moving')
local j2 = { eng = e2, pos = { 0, 0, 0 }, bpId = 'x', started = 0, timeout = 90 }
for t = 1, 300 do NOW = t if t < 200 then e2.x = e2.x - 2 end W(1, brain, j2) if j2.done then break end end
print('en route : fin a', NOW, j2.done, 'prolonge', j2.extended) ok = ok and j2.done and NOW > 200
print(ok and 'OK' or 'ECHEC')
