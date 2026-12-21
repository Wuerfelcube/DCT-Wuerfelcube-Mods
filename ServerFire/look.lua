-- How a fire looks, and how it moves: flames that lick, sway and pulse, tongues of flame that break off and rise,
-- glowing embers, a column of smoke that drifts with the air, a flickering light, steam when it is put out, and the E
-- prompt to put it out. Built from the engine's basic shapes (DCT.shape), only on this PC and only for the world in play.
local M = { light = true, t = 0 }

local FLAMES = { 4, 8, 14 }         -- flames on top, per stage
local SIDE = { 0, 3, 8 }            -- flames licking out of the sides
local TONGUES = { 2, 5, 9 }         -- tongues of flame that break off and rise
local EMBERS = { 4, 10, 18 }        -- glowing sparks
local SMOKE = { 3, 6, 10 }          -- puffs in the smoke column
local HEIGHT = { 45, 80, 130 }      -- cm
local WIDTH = { 22, 32, 44 }        -- cm
local LIGHT = { 2500, 6000, 12000 } -- intensity
local FADE = 0.8                    -- s a flame needs to grow in or die down
local FULL, NEAR = 2500, 5000       -- cm: closer fires move every frame, farther ones every third, beyond not at all

-- Colours above 1 make the glow material shine brighter (bloom). Shapes of one colour share a material.
local FLAME_COLORS = { { 7.0, 1.6, 0.08 }, { 8.0, 4.0, 0.3 }, { 5.0, 0.5, 0.03 } }   -- orange, yellow, red
local TONGUE_COLOR = { 9.0, 3.2, 0.2 }
local EMBER_COLORS = { { 12.0, 5.0, 0.4 }, { 10.0, 2.5, 0.1 } }
local BED_COLOR = { 6.0, 0.9, 0.02 }                                                      -- the glowing core
local SMOKE_COLORS = { { 0.04, 0.04, 0.04 }, { 0.08, 0.08, 0.08 }, { 0.14, 0.14, 0.14 } }  -- dark near the fire
local STEAM_COLOR = { 0.75, 0.75, 0.78 }

local TAU = math.pi * 2
local function rnd(a, b) return a + math.random() * (b - a) end
local function smooth(u) u = math.max(0, math.min(1, u)); return u * u * (3 - 2 * u) end
-- Every build gets its own group, so that the parts of the stage before can die down on their own.
local serial = 0
local function group(fire) return fire.group or ("fire_" .. fire.key) end

-- The rack's box in the world: middle and half size, in cm.
-- Not GetActorBounds: in the game a rack's bounds reach up to the ceiling (cables and their trays count too), so the
-- fire sat at the ceiling. The box is made from the rack's own meshes, and every size is checked against the rack's
-- place: a rack stands on the floor and is at most about 2.6 m high.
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
    DCT.log("rack at %.0f %.0f %.0f: fire box from %s, %.0f to %.0f cm high, %.0f x %.0f cm",
      l.X, l.Y, l.Z, how, b.z1 - l.Z, b.z2 - l.Z, out.ex * 2, out.ey * 2)
  end
  return out
end

-- Moves, turns and sizes an actor in one call. Sizes in cm (the basic shapes are 100 cm). q: rotation as a quaternion.
local split = false   -- K2_SetActorTransform failed once: move and size in two calls, without leaning
local function put(a, x, y, z, sx, sy, sz, q)
  local scale = { X = math.max(sx, 0.01) / 100, Y = math.max(sy, 0.01) / 100, Z = math.max(sz, 0.01) / 100 }
  if not split then
    local ok, err = pcall(function()
      a:K2_SetActorTransform({
        Translation = { X = x, Y = y, Z = z }, Rotation = q or { X = 0, Y = 0, Z = 0, W = 1 }, Scale3D = scale,
      }, false, {}, true)
    end)
    if ok then return end
    split = true
    DCT.warn("K2_SetActorTransform: %s; moving the flames without leaning", tostring(err))
  end
  pcall(function()
    a:K2_SetActorLocation({ X = x, Y = y, Z = z }, false, {}, true)
    a:SetActorScale3D(scale)
  end)
end

local function shape(fire, mesh, color, glow)
  return DCT.shape(mesh, { fire.box.x, fire.box.y, fire.box.z }, { 1, 1, 1 },
    { glow = glow, solid = false, shadow = false, color = color, group = group(fire) })
end

-- A cone standing on (x, y, z), leaning by theta toward phi (radians), w wide and h high.
local function cone_at(a, x, y, z, w, h, theta, phi)
  local s, c = math.sin(theta / 2), math.cos(theta / 2)
  local q = { X = -math.sin(phi) * s, Y = math.cos(phi) * s, Z = 0, W = c }
  local ax, ay, az = math.sin(theta) * math.cos(phi), math.sin(theta) * math.sin(phi), math.cos(theta)
  put(a, x + ax * h / 2, y + ay * h / 2, z + az * h / 2, w, w, h, q)
end

-- Parts -----------------------------------------------------------------------------------------------------------

local function new_flame(fire, x, y, z, w, h, lean, dir)
  return {
    kind = "flame", a = shape(fire, "Cone", FLAME_COLORS[math.random(#FLAME_COLORS)], true),
    x = x, y = y, z = z, w = w, h = h, lean = lean, dir = dir,
    f = rnd(1.4, 3.2), p1 = rnd(0, TAU), p2 = rnd(0, TAU), p3 = rnd(0, TAU),
  }
end

-- Particles that live a while and start again somewhere else: tongues, embers, smoke.
local function respawn(fire, p)
  local b, s = fire.box, fire.stage
  local top = b.z + b.ez
  p.born = M.t
  p.x = b.x + rnd(-0.8, 0.8) * b.ex
  p.y = b.y + rnd(-0.8, 0.8) * b.ey
  if p.kind == "tongue" then
    p.life, p.z, p.w, p.h, p.up = rnd(0.4, 0.8), top + HEIGHT[s] * 0.3, WIDTH[s] * rnd(0.4, 0.6), HEIGHT[s] * rnd(0.4, 0.7), HEIGHT[s] * rnd(0.9, 1.4)
  elseif p.kind == "ember" then
    p.life, p.z, p.size, p.up = rnd(0.8, 1.8), top + rnd(0, HEIGHT[s] * 0.5), rnd(2.5, 5), rnd(60, 140)
    p.wob, p.wf = rnd(10, 30), rnd(1.5, 4)
  else -- smoke
    p.life, p.z, p.up = rnd(3, 6) * (fire.rise or 4) / 4, top + HEIGHT[s] * 0.3, rnd(130, 200) + s * 25   -- stays well below a hall ceiling
    p.s0, p.s1 = 35 + s * 15, rnd(130, 180) + s * 40
  end
end

local function new_particle(fire, kind, mesh, color, glow)
  local p = { kind = kind, a = shape(fire, mesh, color, glow) }
  respawn(fire, p)
  p.born = M.t - rnd(0, p.life)   -- start somewhere in their life, so they don't all move in step
  return p
end

local function add_light(fire)
  if not M.light then return end
  local b = fire.box
  local ok, err = pcall(function()
    local cls = DCT.object("/Script/Engine.PointLight")
    local a = DCT.world():SpawnActor(cls, { X = b.x, Y = b.y, Z = b.z + b.ez + 60 }, { Pitch = 0, Yaw = 0, Roll = 0 })
    if not DCT.valid(a) then return end
    local c = a.PointLightComponent
    c:SetMobility(2)
    c:SetLightColor({ R = 1, G = 0.42, B = 0.08, A = 1 }, true)
    c:SetAttenuationRadius(900)
    c:SetCastShadows(false)
    c:SetIntensity(LIGHT[fire.stage])
    fire.light = { a = a, c = c }
  end)
  if not ok then
    DCT.warn("no fire light: %s", tostring(err))
    M.light = false   -- don't try again for every fire
  end
end

-- Build -----------------------------------------------------------------------------------------------------------

-- Builds the look for fire.stage. Calls on_put_out(fire) when a player held E long enough. The flames of the stage
-- before die down while the new ones grow in.
function M.build(fire, hold_seconds, on_put_out)
  M.clear(fire, "stage")
  local b, s = fire.box, fire.stage
  fire.flick = fire.flick or rnd(0.3, 0.8)                 -- how wildly this fire flickers
  fire.rise = fire.rise or rnd(3, 5.5)                     -- how slowly its smoke rises
  fire.wind = fire.wind or rnd(0, TAU)                     -- where the air carries the smoke
  fire.windspeed = fire.windspeed or rnd(15, 60)           -- cm/s
  fire.grown = M.t
  serial = serial + 1
  fire.group = "fire_" .. fire.key .. "_" .. serial
  fire.parts = {}
  local parts = fire.parts
  local top = b.z + b.ez

  -- The glowing core on top of the rack
  parts[#parts + 1] = { kind = "bed", a = shape(fire, "Cylinder", BED_COLOR, true), p1 = rnd(0, TAU) }
  for _ = 1, FLAMES[s] do
    parts[#parts + 1] = new_flame(fire, b.x + rnd(-0.8, 0.8) * b.ex, b.y + rnd(-0.8, 0.8) * b.ey, top - 4,
      WIDTH[s] * rnd(0.7, 1.3), HEIGHT[s] * rnd(0.6, 1.4), rnd(0.03, 0.12), rnd(0, TAU))
  end
  -- Out of the sides, leaning outward
  for _ = 1, SIDE[s] do
    local side = math.random(4)
    local x, y, dir = b.x, b.y, 0
    if side == 1 then x, dir = b.x + b.ex + 2, 0 elseif side == 2 then x, dir = b.x - b.ex - 2, math.pi
    elseif side == 3 then y, dir = b.y + b.ey + 2, math.pi / 2 else y, dir = b.y - b.ey - 2, -math.pi / 2 end
    if side <= 2 then y = b.y + rnd(-0.8, 0.8) * b.ey else x = b.x + rnd(-0.8, 0.8) * b.ex end
    parts[#parts + 1] = new_flame(fire, x, y, b.z - b.ez + rnd(0.2, 1.6) * b.ez, WIDTH[s] * 0.8,
      HEIGHT[s] * rnd(0.5, 1.0), rnd(0.25, 0.45), dir)
  end
  for _ = 1, TONGUES[s] do parts[#parts + 1] = new_particle(fire, "tongue", "Cone", TONGUE_COLOR, true) end
  for _ = 1, EMBERS[s] do
    parts[#parts + 1] = new_particle(fire, "ember", "Sphere", EMBER_COLORS[math.random(#EMBER_COLORS)], true)
  end
  for i = 1, SMOKE[s] do
    parts[#parts + 1] = new_particle(fire, "smoke", "Sphere", SMOKE_COLORS[(i % #SMOKE_COLORS) + 1], false)
  end
  if not fire.light then add_light(fire) end
  M.pose(fire, 0)

  -- The prompt sits on an invisible box a bit bigger than the rack, so looking at the rack shows "Put out fire".
  local pad = 8
  local box = DCT.block(b.x - b.ex - pad, b.y - b.ey - pad, b.z - b.ez, b.x + b.ex + pad, b.y + b.ey + pad, b.z + b.ez + pad,
    { hidden = true, solid = false, group = group(fire) })
  fire.target = box
  local texts = require("texts")
  local ok, handle = pcall(DCT.prompt, box, {
    action = texts.get("prompt"), name = texts.get("name"), hold = hold_seconds,
    fn = function() on_put_out(fire) end,
  })
  if ok then fire.prompt = handle else DCT.warn("no prompt for the fire: %s", tostring(handle)) end
end

-- Parts that die down, then go: { parts, at, steam }
local dying = {}

local function destroy(a)
  if DCT.valid(a) then pcall(function() a:K2_DestroyActor() end) end
end

-- how: "stage" (a new stage follows: the old flames die down), "now" (gone at once), else the fire was put out: the
-- flames die down and steam rises.
function M.clear(fire, how)
  if fire.prompt then pcall(fire.prompt.remove); fire.prompt = nil end
  if fire.target then destroy(fire.target); fire.target = nil end
  local parts = fire.parts or {}
  fire.parts = {}
  if how ~= "stage" and fire.light then
    if how == "now" then destroy(fire.light.a); fire.light = nil
    else dying[#dying + 1] = { light = fire.light, at = M.t, stage = fire.stage }; fire.light = nil end
  end
  if how == "now" then
    for _, p in ipairs(parts) do destroy(p.a) end
    if fire.group then DCT.blocks_clear(fire.group) end
    return
  end
  local d = { parts = parts, at = M.t, fire = fire, group = fire.group }
  if how ~= "stage" then
    -- Steam from the extinguisher
    local ok = pcall(function()
      local b = fire.box
      for i = 1, 8 do
        d.parts[#d.parts + 1] = {
          kind = "steam", a = shape(fire, "Sphere", STEAM_COLOR, false),   -- still in the old group
          x = b.x + rnd(-1, 1) * b.ex, y = b.y + rnd(-1, 1) * b.ey, z = b.z + b.ez * rnd(-0.2, 1.1),
          up = rnd(80, 180), s1 = rnd(70, 140), delay = i * 0.06,
        }
      end
    end)
    if not ok then DCT.warn("no steam") end
  end
  dying[#dying + 1] = d
end

-- Motion ----------------------------------------------------------------------------------------------------------

local function pose_flame(fire, p, g)
  local t, fl = M.t, fire.flick or 0.5
  local wave = 0.6 * math.sin(TAU * p.f * t + p.p1) + 0.4 * math.sin(TAU * p.f * 2.3 * t + p.p2)
  local h = p.h * g * (1 + fl * 0.55 * wave)
  local w = p.w * g * (1 + 0.12 * math.sin(TAU * p.f * 1.7 * t + p.p3))
  local theta = p.lean + fl * 0.12 * math.sin(TAU * p.f * 0.6 * t + p.p3)
  local phi = p.dir + 0.6 * math.sin(0.7 * t + p.p1)
  cone_at(p.a, p.x, p.y, p.z, w, h, theta, phi)
end

local function pose_particle(fire, p, g)
  local u = (M.t - p.born) / p.life
  if u >= 1 then respawn(fire, p); u = 0 end
  local s = fire.stage
  if p.kind == "tongue" then
    local k = (1 - u) * g
    cone_at(p.a, p.x, p.y, p.z + u * p.up, p.w * k, p.h * k, 0.05, fire.wind)
  elseif p.kind == "ember" then
    local k = (u < 0.7 and 1 or (1 - u) / 0.3) * g
    local age = M.t - p.born
    local x = p.x + math.cos(fire.wind) * fire.windspeed * age + p.wob * math.sin(p.wf * age * TAU)
    local y = p.y + math.sin(fire.wind) * fire.windspeed * age + p.wob * math.cos(p.wf * age * TAU * 0.7)
    put(p.a, x, y, p.z + p.up * age, p.size * k, p.size * k, p.size * k)
  else -- smoke: rises, drifts with the air, swells, and thins out at the end
    local age = M.t - p.born
    local k = smooth(u / 0.1) * (u < 0.8 and 1 or (1 - u) / 0.2) * g
    local size = (p.s0 + (p.s1 - p.s0) * u) * k
    local drift = fire.windspeed * age * (0.5 + u)
    local x = p.x + math.cos(fire.wind) * drift + 15 * math.sin(age * 1.3 + p.born)
    local y = p.y + math.sin(fire.wind) * drift + 15 * math.cos(age * 1.1 + p.born)
    put(p.a, x, y, p.z + p.up * u, size, size, size * 0.85)
  end
end

-- Puts every part of a fire where it belongs at this moment. g: 0 to 1, how far the fire has grown in.
function M.pose(fire, g)
  if g == nil then g = smooth((M.t - (fire.grown or 0)) / FADE) end
  local b = fire.box
  for _, p in ipairs(fire.parts or {}) do
    if DCT.valid(p.a) then
      if p.kind == "flame" then pose_flame(fire, p, g)
      elseif p.kind == "bed" then
        local k = g * (0.92 + 0.08 * math.sin(TAU * 1.3 * M.t + p.p1))
        put(p.a, b.x, b.y, b.z + b.ez + 1, b.ex * 1.7 * k, b.ey * 1.7 * k, 4)
      else pose_particle(fire, p, g) end
    end
  end
  if fire.light and DCT.valid(fire.light.a) then
    local n = 0.75 + 0.15 * math.sin(TAU * 1.7 * M.t + (fire.wind or 0)) + 0.1 * math.sin(TAU * 4.3 * M.t)
    pcall(function() fire.light.c:SetIntensity(LIGHT[fire.stage] * n * math.max(g, 0.3)) end)
  end
end

local function player_at()
  local ok, l = pcall(function()
    local pawn = DCT.player().Pawn
    return DCT.valid(pawn) and pawn:K2_GetActorLocation() or nil
  end)
  return ok and l or nil
end

local frame = 0
local here = nil

-- Moves the clock on and lets dying flames, steam and lights fade. Call once per frame, before animate().
function M.step(dt)
  M.t = M.t + dt
  frame = frame + 1
  here = player_at()
  for i = #dying, 1, -1 do
    local d = dying[i]
    local u = (M.t - d.at) / FADE
    if d.light then
      if u >= 1 then destroy(d.light.a); table.remove(dying, i)
      else pcall(function() d.light.c:SetIntensity(LIGHT[d.stage] * (1 - u)) end) end
    else
      local steam_done = true
      local g = 1 - smooth(u)
      for _, p in ipairs(d.parts) do
        if DCT.valid(p.a) then
          if p.kind == "steam" then
            local v = (M.t - d.at - p.delay) / 1.6
            if v < 1 then
              steam_done = false
              local k = v < 0 and 0 or smooth(v / 0.2) * (v < 0.6 and 1 or (1 - v) / 0.4)
              put(p.a, p.x, p.y, p.z + p.up * math.max(v, 0), p.s1 * k, p.s1 * k, p.s1 * k * 0.8)
            else destroy(p.a) end
          elseif u < 1 and d.fire then
            if p.kind == "flame" then pose_flame(d.fire, p, g)
            elseif p.kind == "bed" then destroy(p.a)
            else pose_particle(d.fire, p, g) end
          else
            destroy(p.a)
          end
        end
      end
      if u >= 1 and steam_done then
        for _, p in ipairs(d.parts) do destroy(p.a) end
        if d.group then pcall(DCT.blocks_clear, d.group) end   -- also drops them from the ModKit's list
        table.remove(dying, i)
      end
    end
  end
end

-- Animates the fires (a table of fires). Fires far from the player move less often or not at all.
function M.animate(fires)
  for _, fire in pairs(fires) do
    local b = fire.box
    local d2 = here and ((b.x - here.X) ^ 2 + (b.y - here.Y) ^ 2) or 0
    if d2 < FULL * FULL or (d2 < NEAR * NEAR and frame % 3 == 0) then M.pose(fire) end
  end
end

-- A new world: its actors are gone.
function M.forget() dying = {}; here = nil end

return M
