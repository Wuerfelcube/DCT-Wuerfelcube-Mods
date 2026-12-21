-- How an attack looks: a glowing warning sign and blinking LEDs on every rack the attack holds (red: locked by
-- ransomware, violet: mining for the hackers, cyan: data flows out, orange: knocked out by a DDoS wave), and a beacon
-- on each security terminal (green when calm, yellow during a port scan, pulsing red during an attack).
-- Only on this PC and only for the world in play.
local M = { light = true }

local NEAR = 5000    -- cm: farther away nothing is animated

local RED = { 9, 0.3, 0.1 }
local YELLOW = { 8, 5, 0.2 }
local STYLE = {
  lock = { { 9, 0.3, 0.1 }, { 2.5, 0.05, 0.02 } },
  hijack = { { 5, 0.4, 9 }, { 1.2, 0.08, 2.5 } },
  source = { { 0.3, 6, 9 }, { 0.05, 1.5, 2.5 } },
  wave = { { 9, 3, 0.1 }, { 2.5, 0.8, 0.02 } },
}
local GREEN = { 0.3, 6, 0.6 }
local SCREEN_BACK = { 0.02, 0.0, 0.0 }

local marks = {}     -- rack key -> { a = actors, b = box, t }
local beacons = {}   -- terminal key -> { a, b, light }

-- The rack's box in the world: middle and half size, in cm.
-- Not GetActorBounds: in the game a rack's bounds reach up to the ceiling (cables and their trays count too), so the
-- marks sat at the ceiling. The box is made from the rack's own meshes, and every size is checked against the rack's
-- place: a rack stands on the floor and is at most about 2.6 m high. (Same way as Server Fire 0.4.1.)
local KSL = "/Script/Engine.Default__KismetSystemLibrary"
local MAX_H, MAX_HALF, NEAR_XY = 260, 130, 150   -- cm
local DEFAULT = { ex = 30, ey = 55, h = 200 }
local logged = {}

local function comp_box(ksl, c)
  if not DCT.valid(c) then return nil end
  local o, e = {}, {}
  local ok = pcall(function() ksl:GetComponentBounds(c, o, e, {}) end)
  if ok and o.X and e.X then return { x1 = o.X - e.X, y1 = o.Y - e.Y, z1 = o.Z - e.Z, x2 = o.X + e.X, y2 = o.Y + e.Y, z2 = o.Z + e.Z } end
  return nil
end

-- Fits the rack: not far from its place, not taller than a rack, not below the floor.
local function sane(b, l)
  if not b then return false end
  local h, hx, hy = b.z2 - b.z1, (b.x2 - b.x1) / 2, (b.y2 - b.y1) / 2
  local cx, cy = (b.x1 + b.x2) / 2, (b.y1 + b.y2) / 2
  return h > 20 and h <= MAX_H + 40 and hx > 5 and hx <= MAX_HALF and hy > 5 and hy <= MAX_HALF
    and (cx - l.X) ^ 2 + (cy - l.Y) ^ 2 <= NEAR_XY ^ 2 and b.z1 >= l.Z - 160 and b.z2 <= l.Z + MAX_H + 60
end

local function union(a, b)
  if not a then return b end
  return { x1 = math.min(a.x1, b.x1), y1 = math.min(a.y1, b.y1), z1 = math.min(a.z1, b.z1),
           x2 = math.max(a.x2, b.x2), y2 = math.max(a.y2, b.y2), z2 = math.max(a.z2, b.z2) }
end

-- The rack's meshes: ArtMesh (its model) first, else every static mesh that fits the rack.
local function mesh_box(rack, l)
  local ksl = DCT.object(KSL)
  if not ksl then return nil end
  for _, name in ipairs({ "ArtMesh", "Body", "Mesh" }) do
    local ok, c = pcall(function() return rack[name] end)
    if ok and c then
      local b = comp_box(ksl, c)
      if sane(b, l) then return b, name end
    end
  end
  local cls = DCT.object("/Script/Engine.StaticMeshComponent")
  local ok, list = pcall(function() return rack:K2_GetComponentsByClass(cls) end)
  if not (cls and ok and list) then return nil end
  local all
  for i = 1, #list do
    local c = list[i]
    if type(c) == "userdata" and c.get then c = c:get() end
    local b = comp_box(ksl, c)
    if sane(b, l) then all = union(all, b) end
  end
  if sane(all, l) then return all, "meshes" end
  return nil
end

function M.box(rack)
  local l = rack:K2_GetActorLocation()
  local b, how = mesh_box(rack, l)
  if not b then
    -- Only the parts that collide, if that fits
    local o, e = {}, {}
    local ok = pcall(function() rack:GetActorBounds(true, o, e, false) end)
    if ok and o.X and e.X then
      local c = { x1 = o.X - e.X, y1 = o.Y - e.Y, z1 = o.Z - e.Z, x2 = o.X + e.X, y2 = o.Y + e.Y, z2 = o.Z + e.Z }
      if sane(c, l) then b, how = c, "collision" end
    end
  end
  if not b then
    b = { x1 = l.X - DEFAULT.ex, y1 = l.Y - DEFAULT.ey, z1 = l.Z, x2 = l.X + DEFAULT.ex, y2 = l.Y + DEFAULT.ey, z2 = l.Z + DEFAULT.h }
    how = "default"
  end
  b.z2 = math.min(b.z2, l.Z + MAX_H)   -- never above a rack's height
  local out = { x = (b.x1 + b.x2) / 2, y = (b.y1 + b.y2) / 2, z = (b.z1 + b.z2) / 2,
                ex = (b.x2 - b.x1) / 2, ey = (b.y2 - b.y1) / 2, ez = (b.z2 - b.z1) / 2 }
  local key = string.format("%d:%d", math.floor(l.X), math.floor(l.Y))
  if not logged[key] then
    logged[key] = true
    DCT.log("rack at %.0f %.0f %.0f: mark box from %s, %.0f to %.0f cm high, %.0f x %.0f cm",
      l.X, l.Y, l.Z, how, b.z1 - l.Z, b.z2 - l.Z, out.ex * 2, out.ey * 2)
  end
  return out
end

local function shape(kind, at, size, color, g, rot)
  return DCT.shape(kind, at, size, { glow = true, color = color, solid = false, shadow = false, group = g, rot = rot })
end

-- A rack the attack holds: a glowing "!" above it, and LEDs on its sides. style: see STYLE.
function M.mark(key, rack, style)
  if marks[key] and marks[key].style == style then return end
  M.unmark(key)
  local col = STYLE[style] or STYLE.lock
  local RED, RED_DIM = col[1], col[2]
  local ok, err = pcall(function()
    local b = M.box(rack)
    local g = "hack_" .. key
    local top = b.z + b.ez
    local m = { g = g, b = b, t = math.random() * 2, leds = {}, style = style }
    DCT.shape("Cube", { b.x, b.y, top + 30 }, { 56, 56, 26 }, { color = SCREEN_BACK, solid = false, shadow = false, group = g })
    m.screen = shape("Cube", { b.x, b.y, top + 30 }, { 60, 60, 4 }, RED_DIM, g)
    m.bang = shape("Cube", { b.x, b.y, top + 92 }, { 12, 12, 42 }, RED, g)
    m.dot = shape("Cube", { b.x, b.y, top + 62 }, { 12, 12, 10 }, RED, g)
    for i = 1, 4 do
      local z = b.z - b.ez + (i / 5) * b.ez * 2
      m.leds[#m.leds + 1] = shape("Sphere", { b.x + b.ex + 2, b.y, z }, { 6, 6, 6 }, RED, g)
      m.leds[#m.leds + 1] = shape("Sphere", { b.x - b.ex - 2, b.y, z }, { 6, 6, 6 }, RED, g)
    end
    marks[key] = m
  end)
  if not ok then DCT.warn("rack mark: %s", tostring(err)) end
end

function M.unmark(key)
  if marks[key] then
    marks[key] = nil
  end
  DCT.blocks_clear("hack_" .. key)
end

function M.unmark_all()
  for key in pairs(marks) do DCT.blocks_clear("hack_" .. key) end
  marks = {}
end

local function add_light(t, at, color)
  if not M.light then return end
  local ok, err = pcall(function()
    local a = DCT.world():SpawnActor(DCT.object("/Script/Engine.PointLight"), at, { Pitch = 0, Yaw = 0, Roll = 0 })
    if not DCT.valid(a) then return end
    local l = a.PointLightComponent
    l:SetMobility(2)
    l:SetLightColor({ R = color[1], G = color[2], B = color[3], A = 1 }, true)
    l:SetAttenuationRadius(900)
    l:SetCastShadows(false)
    l:SetIntensity(4000)
    t.light = { a = a, c = l }
  end)
  if not ok then DCT.warn("no terminal light: %s", tostring(err)); M.light = false end
end

-- The beacon on a terminal, b: its box. state: nil (calm), "scan" or "alarm".
function M.beacon(key, b, state)
  local alarm = state
  local old = beacons[key]
  if old and old.alarm == alarm then return end
  M.unbeacon(key)
  local ok, err = pcall(function()
    local g = "term_" .. key
    local at = { b.x, b.y, b.z + b.ez + 18 }
    local t = { g = g, b = b, alarm = alarm, t = 0, at = at }
    t.a = shape("Sphere", at, { 14, 14, 14 }, (state == "alarm" and RED) or (state == "scan" and YELLOW) or GREEN, g)
    if state then
      -- a column of light above the desk, so the terminal is easy to find in the hall
      local col = state == "alarm" and RED or YELLOW
      t.pillar = shape("Cylinder", { at[1], at[2], at[3] + 160 }, { 10, 10, 300 }, col, g)
      t.pillar_at = at
    end
    if state == "alarm" then add_light(t, { X = at[1], Y = at[2], Z = at[3] + 30 }, { 1, 0.08, 0.03 }) end
    if state == "scan" then add_light(t, { X = at[1], Y = at[2], Z = at[3] + 30 }, { 1, 0.6, 0.05 }) end
    beacons[key] = t
  end)
  if not ok then DCT.warn("terminal beacon: %s", tostring(err)) end
end

function M.unbeacon(key)
  local t = beacons[key]
  if t and t.light and DCT.valid(t.light.a) then pcall(function() t.light.a:K2_DestroyActor() end) end
  beacons[key] = nil
  DCT.blocks_clear("term_" .. key)
end

function M.beacon_keys()
  local out = {}
  for k in pairs(beacons) do out[#out + 1] = k end
  return out
end

-- A new world: the shapes are gone with it.
function M.forget() marks, beacons = {}, {} end

local function player_at()
  local ok, l = pcall(function()
    local pawn = DCT.player().Pawn
    return DCT.valid(pawn) and pawn:K2_GetActorLocation() or nil
  end)
  return ok and l or nil
end

local function scale(a, x, y, z) pcall(function() a:SetActorScale3D({ X = x, Y = y, Z = z }) end) end

local function near(p, b) return not p or (b.x - p.X) ^ 2 + (b.y - p.Y) ^ 2 < NEAR * NEAR end

-- Blinking: every 100 ms.
function M.animate(dt)
  local p = player_at()
  for _, m in pairs(marks) do
    if near(p, m.b) then
      m.t = m.t + dt
      local on = (m.t * 2) % 1 < 0.55
      local s = on and 1 or 0.001
      if DCT.valid(m.bang) then scale(m.bang, 0.12, 0.12, 0.42 * s) end
      if DCT.valid(m.dot) then scale(m.dot, 0.12, 0.12, 0.1 * s) end
      for i, led in ipairs(m.leds) do
        local lit = ((m.t * 6 + i * 0.37) % 1) < 0.5
        if DCT.valid(led) then local k = lit and 0.06 or 0.001; scale(led, k, k, k) end
      end
    end
  end
  for _, t in pairs(beacons) do
    if near(p, t.b) then
      t.t = t.t + dt
      local pulse = 0.5 + 0.5 * math.sin(t.t * (t.alarm and 3 or 0.8) * math.pi * 2)
      local s = (t.alarm and (0.12 + 0.1 * pulse) or (0.1 + 0.04 * pulse))
      if DCT.valid(t.a) then scale(t.a, s, s, s) end
      if t.pillar and DCT.valid(t.pillar) then local w = 0.06 + 0.08 * pulse; scale(t.pillar, w, w, 3) end
      if t.light and DCT.valid(t.light.a) then pcall(function() t.light.c:SetIntensity(1000 + 7000 * pulse) end) end
    end
  end
end

return M
