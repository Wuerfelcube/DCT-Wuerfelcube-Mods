-- Server Fire: racks catch fire, the fire grows and spreads to neighbouring racks until a player puts it out (hold E).
-- The host (or the single player) runs the fire; in co-op the guests see it and put it out too (coop.lua). See README.md.
local fire = require("fire")
local look = require("look")
local texts = require("texts")
local sound = require("sound")
local coop = require("coop")

local DEFAULTS = {
  enabled = true, language = "auto",
  fire_minutes = 20, hot_weight = 5, grow_seconds = 45,
  spread_seconds = 20, spread_chance = 25, spread_radius = 150, max_fires = 12,
  extinguish_seconds = { 2, 3.5, 5 }, safe_seconds = 120,
  randomness = 60, spark_chance = 10, rekindle_chance = 15,
  sound = true, light = true, test_key = false,
}

local function clamp(v, lo, hi, def)
  v = tonumber(v)
  if not v or v ~= v then return def end
  return math.max(lo, math.min(hi, v))
end

local cfg
local function read_settings()
  local c = DCT.config(DEFAULTS)
  c.fire_minutes = clamp(c.fire_minutes, 0.5, 10000, 20)
  c.hot_weight = clamp(c.hot_weight, 1, 1000, 5)
  c.grow_seconds = clamp(c.grow_seconds, 1, 36000, 45)
  c.spread_seconds = clamp(c.spread_seconds, 1, 36000, 20)
  c.spread_chance = clamp(c.spread_chance, 0, 100, 25)
  c.spread_radius = clamp(c.spread_radius, 10, 5000, 150)
  c.max_fires = math.floor(clamp(c.max_fires, 1, 200, 12))
  c.safe_seconds = clamp(c.safe_seconds, 0, 36000, 120)
  c.randomness = clamp(c.randomness, 0, 100, 60)
  c.spark_chance = clamp(c.spark_chance, 0, 100, 10)
  c.rekindle_chance = clamp(c.rekindle_chance, 0, 100, 15)
  if type(c.extinguish_seconds) ~= "table" then c.extinguish_seconds = DEFAULTS.extinguish_seconds end
  for i = 1, 3 do c.extinguish_seconds[i] = clamp(c.extinguish_seconds[i], 0.2, 60, DEFAULTS.extinguish_seconds[i]) end
  cfg = c
  fire.cfg = c
  texts.lang = c.language
  sound.on = c.sound ~= false
  look.light = c.light ~= false
end
read_settings()

-- The game's racks, as the fire rules see them -------------------------------------------------------------------

-- Causes of a slow rack that mean heat or an overloaded power supply.
local HOT = {
  power_overloaded = true, cooling_overloaded = true, no_cooling = true, cooling_failure = true,
  splitter_overloaded = true, air_filter = true, coolant_loop = true,
}

local function name_of(rack)
  local ok, custom = pcall(function() return DCT.value(rack.CustomRackName) end)
  if ok and type(custom) == "string" and custom ~= "" then return custom end
  local okn, n = pcall(function() return DCT.value(rack:GetRackName()) end)
  return okn and type(n) == "string" and n ~= "" and n or "Rack"
end

local function pos_of(rack)
  local l = rack:K2_GetActorLocation()
  return l.X, l.Y, l.Z
end

fire.env = {
  racks = function() return DCT.find_all("DCTServerRack") end,
  valid = function(r) return DCT.valid(r) end,
  -- The rack's place: its name changes with every game start, its place does not.
  key = function(r)
    local x, y, z = pos_of(r)
    return string.format("%d:%d:%d", math.floor(x / 10 + 0.5), math.floor(y / 10 + 0.5), math.floor(z / 10 + 0.5))
  end,
  pos = pos_of,
  is_on = function(r)
    local ok, on = pcall(function() return r.bPoweredOn == true end)
    return ok and on
  end,
  set_on = function(r, on)
    local ok, err = pcall(function() r:SetPoweredOn(on) end)
    if not ok then DCT.warn("could not switch %s %s: %s", name_of(r), on and "on" or "off", tostring(err)) end
  end,
  hot = function(r)
    local ok, info = pcall(DCT.rack, r)
    if not ok or not info then return false end
    return info.status == "psu_overloaded" or (info.cause ~= nil and HOT[info.cause] == true)
  end,
  name = name_of,
  box = function(r) return look.box(r) end,
}

fire.view = {
  build = function(f, hold, on_put_out)
    local ok, err = pcall(look.build, f, hold, function(x)
      on_put_out(x)
    end)
    if not ok then DCT.warn("fire look: %s", tostring(err)) end
  end,
  clear = function(f) pcall(look.clear, f) end,
}

-- Message and sound for what happened, on this PC.
local SOUNDS = { started = "alarm.wav", spread = "alarm.wav", rekindle = "alarm.wav", out = "extinguish.wav" }
local EVENTS = { started = true, spread = true, rekindle = true, grew = true, out = true, still_burning = true }
local function announce(event, name)
  if not EVENTS[event] then return end
  texts.say(event, name)
  if SOUNDS[event] then sound.play(SOUNDS[event]) end
end

fire.emit = function(event, f)
  local name = name_of(f.rack)
  announce(event, name)
  coop.event(event, name)
end

-- Fires are kept with the save -----------------------------------------------------------------------------------

DCT.save_data()                -- starts the watch, so that fires are written with every save
local active = false           -- a game is running and the saved fires are back
local saved_fires = nil

fire.changed = function()
  if not active then return end
  local data = DCT.save_data()
  if data then data.fires = DCT.json.array(fire.snapshot()) end
end

local function host()
  return DCT.game_state() ~= nil and DCT.has_authority()
end

-- Co-op ------------------------------------------------------------------------------------------------------------

-- What a guest sees: the host's fires, by the host's key of the rack.
local mirror = {}

local function mirror_state(fields)
  local hold = { fields[1], fields[2], fields[3] }
  local seen, racks = {}, nil
  for i = 4, #fields do
    local key, stage = tostring(fields[i]):match("^(.-),(%d)$")
    stage = tonumber(stage)
    if key and stage >= 1 and stage <= 3 then
      seen[key] = true
      local f = mirror[key]
      if f and not DCT.valid(f.rack) then look.clear(f); mirror[key], f = nil, nil end
      if not f then
        racks = racks or DCT.find_all("DCTServerRack")
        local rack = coop.find_at(racks, key)         -- nil: not here yet, the next round finds it
        if rack then
          f = { key = key, rack = rack, stage = 0, box = look.box(rack) }
          mirror[key] = f
        end
      end
      if f and f.stage ~= stage then
        f.stage, f.hold = stage, hold[stage] or 3
        fire.view.build(f, f.hold, function() if coop.once("out" .. key, 1) then coop.request("out", key) end end)
      end
    end
  end
  for key, f in pairs(mirror) do
    if not seen[key] then fire.view.clear(f); mirror[key] = nil end
  end
end

coop.start({
  id = "SF", name = "Server Fire", version = DCT.mod.version,
  language = function() return cfg.language end,
  snapshot = function()
    if not active then return nil end
    local out = { fire.hold(1), fire.hold(2), fire.hold(3) }
    for _, f in ipairs(fire.snapshot()) do out[#out + 1] = f.key .. "," .. f.stage end
    return out
  end,
  on_state = mirror_state,
  on_event = function(name, args) announce(name, tostring(args[1] or "Rack")) end,
  on_request = function(name, args)
    local f = name == "out" and active and fire.fires[args[1]]
    if f then fire.put_out(f) end
  end,
  targets = function()
    local out = {}
    for key, f in pairs(mirror) do
      out[#out + 1] = { id = key, box = f.box, hold = f.hold,
        fn = function() if coop.once("out" .. key, 1) then coop.request("out", key) end end }
    end
    return out
  end,
})

DCT.on("map_loaded", function()
  active, saved_fires = false, nil
  mirror = {}
  coop.reset()
  fire.reset()
  pcall(DCT.blocks_clear)
  look.forget()
  sound.forget()
end)

DCT.on("save_loaded", function()
  local data = DCT.save_data()
  saved_fires = data and data.fires or nil
end)

DCT.on("game_ready", function()
  read_settings()
  fire.reset()
  -- Give the racks a moment to get their places and power after loading.
  DCT.after(3000, function()
    if host() then
      local n = fire.restore(saved_fires)
      if n > 0 then DCT.toast(texts.get("restored", n), "warning") end
    end
    saved_fires = nil
    active = true
    fire.changed()
  end)
end)

DCT.on("data_reloaded", read_settings)    -- Ctrl+F7

-- The clock -------------------------------------------------------------------------------------------------------

local RULES_MS, LOOK_MS = 500, 50    -- the look moves 20 times a second

DCT.every(RULES_MS, function()
  if not active or not host() then return end
  fire.tick(RULES_MS / 1000)
end)

DCT.every(LOOK_MS, function()
  look.step(LOOK_MS / 1000)
  if next(mirror) then look.animate(mirror) end
  if active and fire.count > 0 then look.animate(fire.fires) end
end)

-- Test keys -------------------------------------------------------------------------------------------------------

-- The rack the player looks at, also when the look ends on a burning rack's invisible prompt box.
local function aimed_rack()
  local ok, actor, info = pcall(DCT.aim, {})
  if not ok then return nil end
  info = info or {}
  if info.placed and DCT.rack(info.placed) then return info.placed end
  if actor and DCT.rack(actor) then return actor end
  local at = info.location
  if not at then return nil end
  local best, best_d = nil, 200 ^ 2
  for _, r in ipairs(DCT.find_all("DCTServerRack")) do
    if DCT.valid(r) then
      local x, y = pos_of(r)
      local d = (x - at.X) ^ 2 + (y - at.Y) ^ 2
      if d < best_d then best, best_d = r, d end
    end
  end
  return best
end

-- Ctrl+Shift+F: set the rack you look at on fire.
DCT.key("F", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key or not active or not host() then return end
  local r = aimed_rack()
  if not r then DCT.toast(texts.get("no_rack"), "info"); return end
  fire.ignite(r, "test")
end)

-- Ctrl+Shift+G: put out every fire at once (in case something goes wrong).
DCT.key("G", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key or not active or not host() then return end
  local n = fire.put_out_all()
  DCT.log("put out %d fire(s)", n)
end)

-- For other mods (Reactor Meltdown): DCT.import("ServerFire").ignite(rack) sets a rack on fire. True when it burns now.
DCT.export({
  ignite = function(rack)
    if not active or not host() or not DCT.valid(rack) then return false end
    return fire.ignite(rack, "spark") ~= nil
  end,
})

DCT.log("Server Fire %s loaded", DCT.mod.version)
