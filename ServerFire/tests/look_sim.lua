-- Runs the fire's look outside the game with a fake engine: lua5.4 tests/look_sim.lua (from the mod folder).
package.path = "./?.lua;" .. package.path
local function check(c, m) if not c then error("FAILED: " .. m, 2) end print("ok  " .. m) end

local alive, made, moves, bad = 0, 0, 0, 0
local groups = {}
local function actor(group)
  local a = { valid = true, group = group }
  alive, made = alive + 1, made + 1
  function a:K2_SetActorTransform(t)
    moves = moves + 1
    for _, v in pairs({ t.Translation.X, t.Translation.Y, t.Translation.Z, t.Scale3D.X, t.Scale3D.Y, t.Scale3D.Z,
      t.Rotation.X, t.Rotation.Y, t.Rotation.Z, t.Rotation.W }) do
      if v ~= v or v == math.huge or v == -math.huge then bad = bad + 1 end
    end
    local q = t.Rotation
    if math.abs(q.X ^ 2 + q.Y ^ 2 + q.Z ^ 2 + q.W ^ 2 - 1) > 1e-6 then bad = bad + 1 end
    self.t = t
  end
  function a:K2_DestroyActor() if self.valid then self.valid = false; alive = alive - 1 end end
  groups[group] = groups[group] or {}
  table.insert(groups[group], a)
  return a
end
local light_c = { SetMobility = function() end, SetLightColor = function() end, SetAttenuationRadius = function() end,
  SetCastShadows = function() end, SetIntensity = function(self, v) self.i = v end }
DCT = {
  shape = function(_, _, _, o) return actor(o.group) end,
  block = function(_, _, _, _, _, _, o) return actor(o.group) end,
  prompt = function() return { remove = function() end } end,
  valid = function(a) return a ~= nil and a.valid == true end,
  blocks_clear = function(g) for _, a in ipairs(groups[g] or {}) do a:K2_DestroyActor() end groups[g] = nil end,
  warn = function(...) print("WARN", string.format(...)) end,
  object = function(path)
    if path:find("KismetSystemLibrary") then
      return { GetComponentBounds = function(_, c, o, e) local b = c.b; o.X, o.Y, o.Z, e.X, e.Y, e.Z = b[1], b[2], b[3], b[4], b[5], b[6] end }
    end
    return {}
  end,
  log = function() end,
  world = function() return { SpawnActor = function() local a = actor("light"); a.PointLightComponent = light_c; return a end } end,
  player = function() return { Pawn = { valid = true, K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end } } end,
  language = function() return "de" end,
}
package.loaded.texts = { get = function(k) return k end }
local look = require("look")

math.randomseed(7)
local fire = { key = "1:2:3", stage = 1, box = { x = 0, y = 0, z = 100, ex = 30, ey = 50, ez = 100 } }
look.build(fire, 2, function() end)
local n1 = alive
local function frames(n) for _ = 1, n do look.step(0.05); look.animate({ fire }) end end
frames(40)
check(moves > n1 * 30 and bad == 0, "stage 1 moves every frame with sane values (" .. n1 .. " actors)")

-- A flame's foot stays where it stands while it sways
local f
for _, p in ipairs(fire.parts) do if p.kind == "flame" then f = p break end end
local feet = {}
for _ = 1, 20 do
  frames(1)
  local t = f.a.t
  local q = t.Rotation
  local ax = 2 * (q.X * q.Z + q.W * q.Y)          -- the cone's axis: the up vector turned by q
  local ay = 2 * (q.Y * q.Z - q.W * q.X)
  local az = 1 - 2 * (q.X ^ 2 + q.Y ^ 2)
  local h = t.Scale3D.Z * 100
  feet[#feet + 1] = { t.Translation.X - ax * h / 2, t.Translation.Y - ay * h / 2, t.Translation.Z - az * h / 2 }
end
local ok = true
for _, p in ipairs(feet) do
  if math.abs(p[1] - f.x) > 0.01 or math.abs(p[2] - f.y) > 0.01 or math.abs(p[3] - f.z) > 0.01 then ok = false end
end
check(ok, "a swaying flame keeps its foot on the rack")
local hs = {}
for _ = 1, 30 do frames(1); hs[#hs + 1] = f.a.t.Scale3D.Z end
table.sort(hs)
check(hs[#hs] / hs[1] > 1.2, "flames change height (x" .. string.format("%.2f", hs[#hs] / hs[1]) .. ")")

-- Smoke rises, embers rise
local smoke
for _, p in ipairs(fire.parts) do if p.kind == "smoke" then smoke = p break end end
local z0 = smoke.a.t.Translation.Z
frames(10)
check(smoke.a.t.Translation.Z > z0 or (smoke.born > look.t - 0.6), "smoke rises")

-- Stage 3: the old flames die down, the new ones grow in, nothing is left behind
fire.stage = 3
look.build(fire, 5, function() end)
local during = alive
frames(30)
check(alive < during, "the parts of stage 1 die down and go (" .. during .. " -> " .. alive .. ")")
frames(200)
check(bad == 0, "no broken values at stage 3 (" .. alive .. " actors)")

-- Put out: steam, then everything goes
look.clear(fire)
frames(5)
local steam = 0
for _, a in ipairs(groups[fire.group] or {}) do if a.valid then steam = steam + 1 end end
check(steam >= 8, "steam rises where the fire was")
frames(60)
check(alive == 0, "after putting out, no actor is left (" .. alive .. ")")
check(groups[fire.group] == nil, "the ModKit's list of shapes is cleaned up")
print(string.format("%d actors made, %d moves", made, moves))

-- The rack's box: the actor's bounds reach the ceiling in the game (cables), the fire must sit on the rack
local function comp(b) return { valid = true, b = b } end
local function rack(t)
  t.K2_GetActorLocation = function() return { X = 1000, Y = 500, Z = 0 } end
  t.GetActorBounds = function(_, only_colliding, o, e)   -- to the ceiling at 600 cm
    o.X, o.Y, o.Z, e.X, e.Y, e.Z = 1000, 500, 300, 40, 60, 300
  end
  t.K2_GetComponentsByClass = function() return t.list or {} end
  return t
end
local b1 = look.box(rack({ ArtMesh = comp({ 1000, 500, 100, 30, 55, 100 }) }))
check(math.abs(b1.z + b1.ez - 200) < 0.01 and math.abs(b1.z - b1.ez) < 0.01, "the box comes from the rack's model, not up to the ceiling")
local b2 = look.box(rack({ list = { comp({ 1000, 500, 90, 30, 55, 90 }), comp({ 1000, 500, 400, 20, 20, 200 }), comp({ 1010, 500, 100, 30, 50, 100 }) } }))
check(math.abs(b2.z + b2.ez - 200) < 0.01, "without ArtMesh: the meshes that fit the rack, the cable to the ceiling left out")
local b3 = look.box(rack({}))
check(b3.z + b3.ez <= 260 and b3.z - b3.ez >= -0.01, "nothing fits: a rack-sized box on the floor (top " .. (b3.z + b3.ez) .. " cm)")
print("all look tests passed")

