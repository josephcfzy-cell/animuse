-- 环绕运动：选择第一条可写顶层图层；可在 if 中加上 and obj.name == "指定名称"
local a = animuse
local id
for _, obj in ipairs(a.layers) do
  if obj.writable and obj.topLevel and a.canKey(obj.id,"y") and a.canKey(obj.id,"x") then id = obj.id; break end
end
assert(id)
local start = a.frame
local steps = math.min(2*a.fps, a.last-start)
assert(steps >= 2)
local x, y = a.get(id, "x", start), a.get(id, "y", start)
for i = 0, steps do
  local angle = 2*math.pi*i / steps
  a.key(id, "x", start+i, x+80*(math.cos(angle)-1))
  a.key(id, "y", start+i, y+80*math.sin(angle))
end