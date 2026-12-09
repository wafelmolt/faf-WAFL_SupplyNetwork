local ROOT = ...
Description = { ['uel0001-isb'] = 'eco' }
local f = assert(io.open(ROOT .. '/hook/lua/ui/help/unitdescription.lua')) local src = f:read('*a') f:close()
assert(loadstring(src))()
print(Description['gel0001-snbatt2'], Description['gel0001-snrelay2'], Description['uel0001-isb'], Description['x-y'])
