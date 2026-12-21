-- How a reactor in trouble looks: a warning beacon and a heat gauge, the flash of the meltdown, a glowing green
-- contaminated zone with smoke, and the E prompts (SCRAM, clean-up). Only on this PC and only for the world in play.
local M = { light = true }

local NEAR = 5000   -- cm: reactors farther from the player are not animated

-- Colours above 1 make the glow material shine (bloom).
local BEACON = { incident = { 6, 3, 0.2 }, warm = { 8, 5, 0.2 }, critical = { 9, 0.6, 0.05 } }
local LIGHT = { incident = { 1, 0.6, 0.1 }, warm = { 1, 0.75, 0.1 }, critical = { 1, 0.1, 0.03 }, molten = { 0.3, 1, 0.15 } }
local GREEN = { 0.8, 6, 0.4 }
local GREEN_DIM = { 0.15, 1.2, 0.1 }
local SMOKE = { 0.07, 0.07, 0.06 }
local GAUGE_BACK = { 0.05, 0.05, 0.05 }
local FLASH = { 10, 8, 4 }

local function group(c) return "reactor_" .. c.key end

-- The reactor's box in the world: middle and half size, in cm.
-- Not GetActorBounds: in the game an actor's bounds can reach up to the ceiling (cables and their trays count too), so
-- the effects sat at the ceiling. The box is made from the reactor's own meshes, and every size is checked against the
-- reactor's place: it stands on the floor and is at most about 4.5 m high. Same way as Server Fire 0.4.1.
local KSL = "/Script/Engine.Default__KismetSystemLibrary"
local MAX_H, MAX_HALF, NEAR_XY = 450, 300, 300   -- cm
local DEFAULT = { ex = 120, ey = 120, h = 260 }
local logged = {}

local function comp_box(ksl, c)
  if not DCT.valid(c) then return nil end
  local o, e = {}, {}
  local ok = pcall(function() ksl:GetComponentBounds(c, o, e, {}) end)
  if ok and o.X and e.X then return { x1 = o.X - e.X, y1 = o.Y - e.Y, z1 = o.Z - e.Z, x2 = o.X + e.X, y2 = o.Y + e.Y, z2 = o.Z + e.Z } end
  return nil
end

-- Fits the reactor: not far from its place, not taller than a reactor, not below the floor.
local function sane(b, l)
  if not b then return false end
  local h, hx, hy = b.z2 - b.z1, (b.x2 - b.x1) / 2, (b.y2 - b.y1) / 2
  local cx, cy = (b.x1 + b.x2) / 2, (b.y1 + b.y2) / 2
  return h > 30 and h <= MAX_H + 40 and hx > 10 and hx <= MAX_HALF and hy > 10 and hy <= MAX_HALF
    and (cx - l.X) ^ 2 + (cy - l.Y) ^ 2 <= NEAR_XY ^ 2 and b.z1 >= l.Z - 160 and b.z2 <= l.Z + MAX_H + 60
end

local function union(a, b)
  if not a then return b end
  return { x1 = math.min(a.x1, b.x1), y1 = math.min(a.y1, b.y1), z1 = math.min(a.z1, b.z1),
           x2 = math.max(a.x2, b.x2), y2 = math.max(a.y2, b.y2), z2 = math.max(a.z2, b.z2) }
end

-- The reactor's meshes: ArtMesh (its model) first, else every static mesh that fits the reactor.
local function mesh_box(a, l)
  local ksl = DCT.object(KSL)
  if not ksl then return nil end
  for _, name in ipairs({ "ArtMesh", "Body", "Mesh" }) do
    local ok, c = pcall(function() return a[name] end)
    if ok and c then
      local b = comp_box(ksl, c)
      if sane(b, l) then return b, name end
    end
  end
  local cls = DCT.object("/Script/Engine.StaticMeshComponent")
  local ok, list = pcall(function() return a:K2_GetComponentsByClass(cls) end)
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

local function box(a)
  local l = a:K2_GetActorLocation()
  local b, how = mesh_box(a, l)
  if not b then
    -- Only the parts that collide, if that fits
    local o, e = {}, {}
    local ok = pcall(function() a:GetActorBounds(true, o, e, false) end)
    if ok and o.X and e.X then
      local c = { x1 = o.X - e.X, y1 = o.Y - e.Y, z1 = o.Z - e.Z, x2 = o.X + e.X, y2 = o.Y + e.Y, z2 = o.Z + e.Z }
      if sane(c, l) then b, how = c, "collision" end
    end
  end
  if not b then
    b = { x1 = l.X - DEFAULT.ex, y1 = l.Y - DEFAULT.ey, z1 = l.Z, x2 = l.X + DEFAULT.ex, y2 = l.Y + DEFAULT.ey, z2 = l.Z + DEFAULT.h }
    how = "default"
  end
  b.z2 = math.min(b.z2, l.Z + MAX_H)   -- never above a reactor's height
  local out = { x = (b.x1 + b.x2) / 2, y = (b.y1 + b.y2) / 2, z = (b.z1 + b.z2) / 2,
                ex = (b.x2 - b.x1) / 2, ey = (b.y2 - b.y1) / 2, ez = (b.z2 - b.z1) / 2, floor = l.Z }
  local key = string.format("%d:%d", math.floor(l.X), math.floor(l.Y))
  if not logged[key] then
    logged[key] = true
    DCT.log("reactor at %.0f %.0f %.0f: effect box from %s, %.0f to %.0f cm high, %.0f x %.0f cm",
      l.X, l.Y, l.Z, how, b.z1 - l.Z, b.z2 - l.Z, out.ex * 2, out.ey * 2)
  end
  return out
end

M.box = box

local function gauge_color(heat)
  if heat >= 85 then return { 9, 0.5, 0.05 } end
  if heat >= 60 then return { 8, 4, 0.2 } end
  return { 1, 5, 0.5 }
end

local function add_light(c, b, color, radius)
  if not M.light then return end
  local ok, err = pcall(function()
    local cls = DCT.object("/Script/Engine.PointLight")
    local a = DCT.world():SpawnActor(cls, { X = b.x, Y = b.y, Z = b.z + b.ez + 120 }, { Pitch = 0, Yaw = 0, Roll = 0 })
    if not DCT.valid(a) then return end
    local l = a.PointLightComponent
    l:SetMobility(2)
    l:SetLightColor({ R = color[1], G = color[2], B = color[3], A = 1 }, true)
    l:SetAttenuationRadius(radius)
    l:SetCastShadows(false)
    l:SetIntensity(8000)
    c.look.light = { a = a, c = l }
  end)
  if not ok then
    DCT.warn("no reactor light: %s", tostring(err))
    M.light = false
  end
end

local function add_prompt(c, target, action, hold, fn)
  local texts = require("texts")
  local ok, handle = pcall(DCT.prompt, target, { action = action, name = texts.get("reactor"), hold = hold, fn = fn })
  if ok then c.look.prompt = handle else DCT.warn("no prompt at the reactor: %s", tostring(handle)) end
end

-- Builds the look for the core's state. acts: { scram = { hold, fn }, clean = { hold, fn } }
function M.show(c, acts)
  M.clear(c)
  local core = require("core")
  local texts = require("texts")
  local b = box(c.reactor)
  c.look = { b = b, t = 0 }
  local g = group(c)
  local top = b.z + b.ez
  local lvl = c.molten and "molten" or c.level
  local troubled = c.incident or lvl ~= "ok"

  if lvl == "molten" then
    -- Molten core: a glowing green blob in the reactor, a ring on the floor around the contaminated zone, smoke.
    local r = math.max(b.ex, b.ey) * 0.7
    c.look.blob = DCT.shape("Sphere", { b.x, b.y, b.z + b.ez * 0.4 }, { r * 2, r * 2, b.ez * 1.4 },
      { glow = true, color = GREEN, solid = false, shadow = false, group = g })
    local radius = core.cfg.blast_radius
    if radius > 50 then
      local floor = (b.floor or (b.z - b.ez)) + 2
      local n = math.max(16, math.min(96, math.floor(radius / 25)))
      local len = math.max(30, 2 * math.pi * radius / n * 0.6)   -- dashes along the ring
      for i = 1, n do
        local a = i / n * math.pi * 2
        DCT.shape("Cube", { b.x + math.cos(a) * radius, b.y + math.sin(a) * radius, floor }, { 30, len, 3 },
          { glow = true, color = GREEN_DIM, solid = false, shadow = false, group = g, rot = { yaw = math.deg(a) } })
      end
    end
    c.look.motes, c.look.smoke = {}, {}
    for i = 1, 10 do
      local a = DCT.shape("Sphere", { b.x, b.y, top }, { 12, 12, 12 }, { glow = true, color = GREEN, solid = false, shadow = false, group = g })
      c.look.motes[#c.look.motes + 1] = { a = a, t = i / 10, x = (math.random() * 2 - 1) * b.ex * 1.6, y = (math.random() * 2 - 1) * b.ey * 1.6 }
    end
    for i = 1, 5 do
      local a = DCT.shape("Sphere", { b.x, b.y, top + 50 }, { 90, 90, 90 }, { solid = false, shadow = false, color = SMOKE, group = g })
      c.look.smoke[#c.look.smoke + 1] = { a = a, t = i / 5, x = b.x + (math.random() - 0.5) * b.ex, y = b.y + (math.random() - 0.5) * b.ey }
    end
    if c.flash then
      c.flash = nil
      c.look.flash = { a = DCT.shape("Sphere", { b.x, b.y, b.z }, { 100, 100, 100 }, { glow = true, color = FLASH, solid = false, shadow = false, group = g }), t = 0 }
    end
    add_light(c, b, LIGHT.molten, math.max(1500, core.cfg.blast_radius * 2.5))
  elseif troubled then
    -- Warning beacon on top and a heat gauge beside it.
    local key = (lvl == "ok") and "incident" or lvl
    c.look.beacon = DCT.shape("Sphere", { b.x, b.y, top + 45 }, { 50, 50, 50 }, { glow = true, color = BEACON[key], solid = false, shadow = false, group = g })
    c.look.beacon_size = 50
    local gx, gy = b.x, b.y - b.ey - 25
    local foot = (b.floor or (b.z - b.ez)) + 20                      -- the gauge stands on the floor beside the reactor
    DCT.shape("Cube", { gx, gy, foot + 100 }, { 16, 16, 204 }, { color = GAUGE_BACK, solid = false, shadow = false, group = g })
    c.look.gauge = { a = DCT.shape("Cube", { gx, gy - 2, foot }, { 18, 18, 100 }, { glow = true, color = gauge_color(c.heat), solid = false, shadow = false, group = g }),
                     x = gx, y = gy - 2, base = foot, color = gauge_color(c.heat) }
    add_light(c, b, LIGHT[key], 1400)
  end

  -- The prompt sits on an invisible box a bit bigger than the reactor.
  local can_scram = troubled and not c.molten and c.scram_until <= core.now
  if c.molten or can_scram then
    local pad = 10
    local target = DCT.block(b.x - b.ex - pad, b.y - b.ey - pad, b.z - b.ez, b.x + b.ex + pad, b.y + b.ey + pad, b.z + b.ez + pad,
      { hidden = true, solid = false, group = g })
    if c.molten then
      local cost = core.cfg.cleanup_cost
      local label = texts.get("prompt_clean")
      if cost > 0 then label = label .. " (" .. texts.money(cost) .. " $)" end
      add_prompt(c, target, label, acts.clean.hold, acts.clean.fn)
    else
      add_prompt(c, target, texts.get("prompt_scram"), acts.scram.hold, acts.scram.fn)
    end
  end
end

function M.clear(c)
  local l = c.look
  if l then
    if l.prompt then pcall(l.prompt.remove) end
    if l.light and DCT.valid(l.light.a) then pcall(function() l.light.a:K2_DestroyActor() end) end
  end
  c.look = nil
  DCT.blocks_clear(group(c))
end

local function player_at()
  local ok, l = pcall(function()
    local pawn = DCT.player().Pawn
    return DCT.valid(pawn) and pawn:K2_GetActorLocation() or nil
  end)
  return ok and l or nil
end

local function scale(a, x, y, z) pcall(function() a:SetActorScale3D({ X = x, Y = y, Z = z }) end) end
local function move(a, x, y, z) pcall(function() a:K2_SetActorLocation({ X = x, Y = y, Z = z }, false, {}, false) end) end

-- Pulsing beacon and light, the gauge, rising smoke and motes, the flash. dt in seconds.
function M.animate(cores, dt)
  local p = player_at()
  for _, c in pairs(cores) do
    local l = c.look
    if l and (not p or (l.b.x - p.X) ^ 2 + (l.b.y - p.Y) ^ 2 < NEAR * NEAR) then
      l.t = l.t + dt
      local b = l.b
      local top = b.z + b.ez
      -- faster pulse the hotter the core
      local speed = c.molten and 1.2 or (1 + c.heat / 25)
      local pulse = 0.5 + 0.5 * math.sin(l.t * speed * math.pi * 2)
      if l.beacon and DCT.valid(l.beacon) then
        local s = (0.7 + 0.5 * pulse) * l.beacon_size / 100
        scale(l.beacon, s, s, s)
      end
      if l.gauge and DCT.valid(l.gauge.a) then
        local h = math.max(2, c.heat * 2)
        scale(l.gauge.a, 0.18, 0.18, h / 100)
        move(l.gauge.a, l.gauge.x, l.gauge.y, l.gauge.base + h / 2)
      end
      if l.light and DCT.valid(l.light.a) then
        pcall(function() l.light.c:SetIntensity(1500 + 9000 * pulse) end)
      end
      if l.blob and DCT.valid(l.blob) then
        local k = 0.9 + 0.15 * pulse
        local r = math.max(b.ex, b.ey) * 0.7
        scale(l.blob, r * 2 * k / 100, r * 2 * k / 100, b.ez * 1.4 * k / 100)
      end
      for _, m in ipairs(l.motes or {}) do
        m.t = (m.t + dt / 4) % 1
        if DCT.valid(m.a) then move(m.a, b.x + m.x, b.y + m.y, b.z - b.ez + m.t * (b.ez * 2 + 120)) end
      end
      for _, s in ipairs(l.smoke or {}) do
        s.t = (s.t + dt / 5) % 1
        if DCT.valid(s.a) then
          local grow = 0.6 + s.t * 2.2
          move(s.a, s.x, s.y, top + 30 + s.t * 180)
          scale(s.a, grow, grow, grow)
        end
      end
      if l.flash then
        l.flash.t = l.flash.t + dt
        local f = l.flash
        if f.t > 1.6 then
          if DCT.valid(f.a) then scale(f.a, 0.001, 0.001, 0.001) end   -- gone with the group at the next clear
          l.flash = nil
        elseif DCT.valid(f.a) then
          local s = (f.t < 0.4) and (f.t / 0.4 * 12) or (12 * (1 - (f.t - 0.4) / 1.2))
          scale(f.a, s, s, s * 0.8)
        end
      end
    end
  end
end

return M
