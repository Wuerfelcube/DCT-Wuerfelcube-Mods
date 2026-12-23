-- Reactor Meltdown: reactors can have a malfunction and heat up. Shut them down in time (hold E, SCRAM), or the core
-- melts: the racks it feeds and every rack around go dark until the site is cleaned up (hold E, costs money).
-- The host (or the single player) runs the reactors; in co-op the guests see them and use SCRAM and clean-up too
-- (coop.lua). See README.md.
local core = require("core")
local look = require("look")
local texts = require("texts")
local sound = require("sound")
local coop = require("coop")
local alert = require("alert")
local countdown = require("countdown")

local DEFAULTS = {
  enabled = true, language = "auto",
  malfunction_minutes = 120, min_gap_minutes = 20, heat_minutes = 3, overload_from = 101, overload_minutes = 8, cool_minutes = 3,
  warn_level = 60, critical_level = 85,
  scram_hold_seconds = 3, scram_offline_seconds = 30, safe_minutes = 5,
  blast_radius = 2000, cleanup_hold_seconds = 8, cleanup_cost = 250000, fires = true,
  randomness = 50, sound = true, light = true, test_key = false, banner = true,
}

local function clamp(v, lo, hi, def)
  v = tonumber(v)
  if not v or v ~= v then return def end
  return math.max(lo, math.min(hi, v))
end

local cfg
local function read_settings()
  local c = DCT.config(DEFAULTS)
  c.malfunction_minutes = clamp(c.malfunction_minutes, 1, 10000, 120)
  c.min_gap_minutes = clamp(c.min_gap_minutes, 0, 10000, 20)
  c.heat_minutes = clamp(c.heat_minutes, 0.25, 600, 3)
  c.overload_from = clamp(c.overload_from, 50, 101, 101)
  c.overload_minutes = clamp(c.overload_minutes, 0.5, 600, 8)
  c.cool_minutes = clamp(c.cool_minutes, 0.1, 600, 3)
  c.critical_level = clamp(c.critical_level, 2, 99, 85)
  c.warn_level = clamp(c.warn_level, 1, c.critical_level - 1, 60)
  c.scram_hold_seconds = clamp(c.scram_hold_seconds, 0.2, 60, 3)
  c.scram_offline_seconds = clamp(c.scram_offline_seconds, 0, 3600, 30)
  c.safe_minutes = clamp(c.safe_minutes, 0, 600, 5)
  c.blast_radius = clamp(c.blast_radius, 0, 5000, 2000)
  c.cleanup_hold_seconds = clamp(c.cleanup_hold_seconds, 0.2, 120, 8)
  c.cleanup_cost = math.floor(clamp(c.cleanup_cost, 0, 1e9, 250000))
  c.randomness = clamp(c.randomness, 0, 100, 50)
  cfg = c
  core.cfg = c
  texts.lang = c.language
  sound.on = c.sound ~= false
  look.light = c.light ~= false
  alert.on = c.banner ~= false
end
read_settings()

-- The game's reactors ---------------------------------------------------------------------------------------------

local function addr(o)
  local ok, a = pcall(function() return o:GetAddress() end)
  return ok and a or nil
end

local function class_name(o)
  local ok, n = pcall(function() return o:GetClass():GetFName():ToString() end)
  return ok and n or ""
end

-- Every reactor: the game's Mini Reactor and reactors of other mods (Mega Reactor), found by the name of what was built.
local reactor_list, reactor_list_at = {}, -1e9
local function find_reactors()
  local now = os.clock()
  if now - reactor_list_at < 3 then return reactor_list end
  reactor_list_at = now
  local out, seen = {}, {}
  local function add(a)
    local k = addr(a)
    if k and not seen[k] and DCT.valid(a) then seen[k] = true; out[#out + 1] = a end
  end
  local ok, built = pcall(DCT.built)
  if ok and type(built) == "table" then
    for _, item in ipairs(built) do
      local n = (item.name or "") .. " " .. class_name(item.actor)
      if n:lower():find("reactor", 1, true) then add(item.actor) end
    end
  end
  if #out == 0 then
    for _, a in ipairs(DCT.find_all("BP_DCT_MiniReactor_C")) do add(a) end
  end
  reactor_list = out
  return out
end

local function pos_of(a)
  local l = a:K2_GetActorLocation()
  return l.X, l.Y, l.Z
end

local function place_key(a)
  local x, y, z = pos_of(a)
  return string.format("%d:%d:%d", math.floor(x / 10 + 0.5), math.floor(y / 10 + 0.5), math.floor(z / 10 + 0.5))
end

-- How busy a reactor is, 0..1. The game's way of asking is not known for sure, so several are tried; the first that
-- works is kept and written to the log.
local load_way = nil
local LOAD_WAYS = {
  { "GetLoadRatio()", function(r) return r:GetLoadRatio() end },
  { "LoadRatio", function(r) return r.LoadRatio end },
  { "Runtime.LoadRatio", function(r) return r.Runtime.LoadRatio end },
  { "GetLoadKW()/CapacityKW", function(r) return r:GetLoadKW() / r.CapacityKW end },
  { "Runtime.LoadKW/CapacityKW", function(r) return r.Runtime.LoadKW / r.CapacityKW end },
  { "Runtime.DemandKW/CapacityKW", function(r) return r.Runtime.DemandKW / r.CapacityKW end },
}
local function load_of(r)
  local function try(way)
    local ok, v = pcall(way[2], r)
    v = ok and tonumber(v) or nil
    if v and v == v and v >= 0 and v < 100 then return v end
    return nil
  end
  if load_way then
    local v = try(load_way)
    if v then return math.min(1, v) end
  end
  for _, way in ipairs(LOAD_WAYS) do
    local v = try(way)
    if v then
      if load_way ~= way then DCT.log("reactor load read with %s", way[1]) end
      load_way = way
      return math.min(1, v)
    end
  end
  return nil     -- core.lua takes 50 %
end

-- How worn a reactor is, 0 (new) .. 1, from the game's Condition.
local function wear_of(r)
  local ok, c = pcall(function() return r.Condition end)
  c = ok and tonumber(c) or nil
  if not c or c ~= c then return 0 end
  if c > 1.001 then c = c / 100 end
  return math.max(0, math.min(1, 1 - c))
end

local function own_name(r)
  if not DCT.valid(r) then return nil end
  for _, f in ipairs({ "CustomName", "DisplayName" }) do
    local ok, n = pcall(function() return DCT.value(r[f]) end)
    if ok and type(n) == "string" and n ~= "" then return n end
  end
  return nil
end
local function reactor_name(r) return own_name(r) or texts.get("reactor") end

-- Racks ----------------------------------------------------------------------------------------------------------

local function racks() return DCT.find_all("DCTServerRack") end

-- The device a power device gets its power from.
local function upstream(dev)
  for _, f in ipairs({ "InputSource", "PowerSource" }) do
    local ok, s = pcall(function() return dev[f] end)
    if ok and DCT.valid(s) then return s end
  end
  return nil
end

-- Racks fed by a reactor: follow each rack's power cable back through distributors and transformers. Kept a few
-- seconds, because it walks every rack.
local fed_cache = {}
local function fed_racks(reactor)
  local ra = addr(reactor)
  local now = os.clock()
  local c = fed_cache[ra]
  if c and now - c.at < 3 then return c.list end
  local list = {}
  for _, rack in ipairs(racks()) do
    if DCT.valid(rack) then
      local ok, src = pcall(function() return rack.PowerSource end)
      local dev = ok and DCT.valid(src) and src or nil
      for _ = 1, 12 do
        if not dev then break end
        if addr(dev) == ra then list[#list + 1] = rack; break end
        dev = upstream(dev)
      end
    end
  end
  fed_cache[ra] = { at = now, list = list }
  return list
end

local function racks_near(x, y, z, radius)
  local out, r2 = {}, radius * radius
  for _, rack in ipairs(racks()) do
    if DCT.valid(rack) then
      local rx, ry, rz = pos_of(rack)
      if (rx - x) ^ 2 + (ry - y) ^ 2 <= r2 and math.abs(rz - z) < 400 then out[#out + 1] = rack end
    end
  end
  return out
end

local function rack_name(rack)
  local ok, custom = pcall(function() return DCT.value(rack.CustomRackName) end)
  if ok and type(custom) == "string" and custom ~= "" then return custom end
  local okn, n = pcall(function() return DCT.value(rack:GetRackName()) end)
  return okn and type(n) == "string" and n ~= "" and n or "Rack"
end

core.env = {
  reactors = find_reactors,
  valid = function(r) return DCT.valid(r) end,
  key = place_key,
  pos = pos_of,
  load = load_of,
  wear = wear_of,
  name = reactor_name,
  fed_racks = fed_racks,
  racks_near = racks_near,
  rack_key = place_key,
  rack_valid = function(r) return DCT.valid(r) end,
  is_on = function(r)
    local ok, on = pcall(function() return r.bPoweredOn == true end)
    return ok and on
  end,
  set_on = function(r, on)
    local ok, err = pcall(function() r:SetPoweredOn(on) end)
    if not ok then DCT.warn("could not switch %s %s: %s", rack_name(r), on and "on" or "off", tostring(err)) end
  end,
  pay = function(amount) return DCT.spend_money(amount, "power") end,
}

-- With Server Fire 0.2.1 or newer: the blast sets racks on fire.
local function server_fire()
  if not cfg.fires or not DCT.is_loaded("ServerFire") then return nil end
  local api = DCT.import("ServerFire")
  return api and api.ignite or nil
end
core.env.ignite = function(rack)
  local ignite = server_fire()
  if not ignite then return false end
  local ok, yes = pcall(ignite, rack)
  return ok and yes == true
end

core.view = {
  show = function(c)
    local ok, err = pcall(look.show, c, {
      scram = { hold = cfg.scram_hold_seconds, fn = function() core.scram(c) end },
      clean = { hold = cfg.cleanup_hold_seconds, fn = function() core.clean_up(c) end },
    })
    if not ok then DCT.warn("reactor look: %s", tostring(err)) end
  end,
  clear = function(c) pcall(look.clear, c) end,
}

-- Message and sound for what happened, on this PC. name: "" for a reactor without a name of its own.
local function announce(event, name, heat, a, b)
  if name == nil or name == "" then name = texts.get("reactor") end
  local NEWS = { scram = "info", back_online = "success", cooled = "success", no_money = "danger", cleaned = "success",
    still_dark = "warning" }
  if NEWS[event] then
    local args = ({ scram = { name, a or 0 }, no_money = { texts.money(a or 0) }, cleaned = { name, texts.money(a or 0) } })[event] or { name }
    alert.news(texts.get(event, table.unpack(args)), NEWS[event])
  end
  if event == "incident" then
    texts.say("incident", name)
  elseif event == "warm" then
    texts.say("warm", name, heat); sound.play("alarm.wav")
  elseif event == "critical" or event == "critical_again" then
    texts.say("critical", name, heat); sound.play("alarm.wav")
  elseif event == "meltdown" then
    texts.say("meltdown", name, a or 0); sound.play("meltdown.wav")
    if (b or 0) > 0 then DCT.after(2500, function() texts.say("blast_fire", b); alert.news(texts.get("blast_fire", b), "danger") end) end
  elseif event == "scram" then
    texts.say("scram", name, a or 0); sound.play("scram.wav")
  elseif event == "back_online" then
    texts.say("back_online", name)
  elseif event == "cooled" then
    texts.say("cooled", name)
  elseif event == "still_dark" then
    texts.say("still_dark", name)
  elseif event == "no_money" then
    texts.say("no_money", texts.money(a or 0))
  elseif event == "cleaned" then
    texts.say("cleaned", name, texts.money(a or 0))
  end
end

core.emit = function(event, c, a, b)
  local name = own_name(c.reactor) or ""
  local heat = math.floor(c.heat + 0.5)
  if event == "meltdown" then c.flash = true end    -- the look shows the flash once, right after this
  if event == "scram" then a = math.floor(cfg.scram_offline_seconds) end
  announce(event, name, heat, a, b)
  coop.event(event, name, heat, a, b)
end

-- Kept with the save ---------------------------------------------------------------------------------------------

DCT.save_data()                -- starts the watch, so that the reactors are written with every save
local active = false
local saved = nil

core.changed = function()
  if not active then return end
  local data = DCT.save_data()
  if data then data.reactors = DCT.json.array(core.snapshot()) end
end

local function host()
  return DCT.game_state() ~= nil and DCT.has_authority()
end

-- Co-op ------------------------------------------------------------------------------------------------------------

-- What a guest sees: the host's reactors in trouble, by the host's key.
local mirror = {}

-- A guest may not know everything that was built, so power devices of any kind at the right place count too.
local function reactor_at(key)
  return coop.find_at(find_reactors(), key, 40) or coop.find_at(DCT.find_all("DCTUtilityActor"), key, 40)
end

local LEVELS = { ok = true, warm = true, critical = true, molten = true }

local function mirror_state(fields)
  local scram_hold, clean_hold = fields[2] or 3, fields[3] or 8
  core.cfg.blast_radius = fields[1] or core.cfg.blast_radius       -- the host's zone, for the ring on the floor
  core.cfg.cleanup_cost = fields[4] or core.cfg.cleanup_cost       -- the host's price, for the prompt
  local seen = {}
  for i = 5, #fields do
    local key, heat, level, flags = tostring(fields[i]):match("^(.-),(%d+),(%a+),(%a*)$")
    if key and LEVELS[level] then
      seen[key] = true
      local c = mirror[key]
      if c and not DCT.valid(c.reactor) then core.view.clear(c); mirror[key], c = nil, nil end
      if not c then
        local r = reactor_at(key)
        if r then c = { key = key, reactor = r }; mirror[key] = c end
      end
      if c then
        c.heat = tonumber(heat)
        local shown = level .. flags
        if c.shown ~= shown then
          if level == "molten" and c.shown and not c.molten then c.flash = true end
          c.shown, c.level, c.molten = shown, level, level == "molten"
          c.incident = flags:find("i", 1, true) ~= nil
          c.scram_until = flags:find("s", 1, true) and core.now + 1 or -1
          c.hold = c.molten and clean_hold or scram_hold
          c.ask = function()
            local what = c.molten and "clean" or "scram"
            if coop.once(what .. key, 1) then coop.request(what, key) end
          end
          local ok, err = pcall(look.show, c, { scram = { hold = scram_hold, fn = c.ask }, clean = { hold = clean_hold, fn = c.ask } })
          if not ok then DCT.warn("reactor look: %s", tostring(err)) end
        end
      end
    end
  end
  for key, c in pairs(mirror) do
    if not seen[key] then core.view.clear(c); mirror[key] = nil end
  end
end

coop.start({
  id = "RM", name = "Reactor Meltdown", version = DCT.mod.version,
  language = function() return cfg.language end,
  snapshot = function()
    if not active then return nil end
    local list = {}
    for key, c in pairs(core.cores) do
      if c.molten or c.incident or c.level ~= "ok" then
        -- heat in steps of 2 %, so that a heating reactor does not send all the time
        list[#list + 1] = string.format("%s,%d,%s,%s%s", key, math.floor(c.heat / 2 + 0.5) * 2, c.level,
          c.incident and "i" or "", c.scram_until > core.now and "s" or "")
      end
    end
    table.sort(list)
    return { cfg.blast_radius, cfg.scram_hold_seconds, cfg.cleanup_hold_seconds, cfg.cleanup_cost, table.unpack(list) }
  end,
  on_state = mirror_state,
  on_event = function(name, args) announce(name, args[1], args[2] or 0, args[3], args[4]) end,
  on_request = function(name, args)
    local c = active and core.cores[args[1]]
    if not c then return end
    if name == "scram" and c.scram_until <= core.now then core.scram(c)
    elseif name == "clean" then core.clean_up(c) end
  end,
  targets = function()
    local out = {}
    for key, c in pairs(mirror) do
      if c.look and c.look.prompt then out[#out + 1] = { id = key, box = c.look.b, hold = c.hold, fn = c.ask } end
    end
    return out
  end,
})

DCT.on("map_loaded", function()
  active, saved = false, nil
  mirror = {}
  coop.reset()
  core.reset()
  pcall(DCT.blocks_clear)
  sound.forget()
  alert.forget()
  countdown.forget()
  reactor_list, reactor_list_at, fed_cache = {}, -1e9, {}
end)

DCT.on("save_loaded", function()
  local data = DCT.save_data()
  saved = data and data.reactors or nil
end)

DCT.on("game_ready", function()
  read_settings()
  core.reset()
  DCT.after(3000, function()
    reactor_list_at = -1e9
    local list = find_reactors()
    DCT.log("%d reactor(s) found", #list)
    for _, r in ipairs(list) do
      DCT.log("  %s at %s: load %s, condition %s, %d rack(s) fed", class_name(r), place_key(r),
        tostring(load_of(r)), tostring(select(2, pcall(function() return r.Condition end))), #fed_racks(r))
    end
    if host() then
      local n = core.restore(saved)
      if n > 0 then DCT.toast(texts.get("restored", n), "warning") end
    end
    saved = nil
    active = true
    core.changed()
  end)
end)

DCT.on("data_reloaded", read_settings)    -- Ctrl+F7

-- The warning banner ----------------------------------------------------------------------------------------------

local RANK = { incident = 1, warm = 2, critical = 3, molten = 4 }
local banner_clock = 0  -- s, counted by the banner timer itself (os.clock is CPU time in the game)

local function player_view()
  local ok, x, y, yaw = pcall(function()
    local pc = DCT.player()
    local cam = pc.PlayerCameraManager
    if DCT.valid(cam) then
      local l = cam:GetCameraLocation()
      return l.X, l.Y, cam:GetCameraRotation().Yaw
    end
    local pawn = pc.Pawn
    if not DCT.valid(pawn) then return nil end
    local l = pawn:K2_GetActorLocation()
    return l.X, l.Y, pc:GetControlRotation().Yaw
  end)
  if ok and x then return x, y, tonumber(yaw) or 0 end
  return nil
end

-- "25 m rechts von dir"
local function where(r)
  local px, py, yaw = player_view()
  if not px or not DCT.valid(r) then return nil end
  local x, y = pos_of(r)
  local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2) / 100
  if d < 4 then return texts.get("b_here") end
  local a = (math.deg(math.atan(y - py, x - px)) - yaw + 540) % 360 - 180
  local side = math.abs(a) <= 35 and "b_ahead" or math.abs(a) >= 145 and "b_behind" or a > 0 and "b_right" or "b_left"
  return texts.get(side, math.floor(d + 0.5))
end

local function seconds(v) return (string.format("%.1f", v):gsub("%.0$", "")) end

local function banner(dt)
  banner_clock = banner_clock + dt
  local worst, worst_rank, worst_d, troubled = nil, 0, math.huge, 0
  local px, py = player_view()
  for _, list in ipairs({ core.cores, mirror }) do
    for key, c in pairs(list) do
      local scrammed = (c.scram_until or -1) > core.now
      local rank = c.molten and 4 or scrammed and 0.5 or c.incident and math.max(1, RANK[c.level] or 0) or RANK[c.level] or 0
      -- countdown: the host knows the exact heating, a guest measures it
      local exact = nil
      if list == core.cores and not c.molten then
        local ok, r = pcall(core.rate, c)
        exact = ok and r or nil
      end
      c.eta = (not c.molten and not scrammed) and countdown.update(key, banner_clock, c.heat or 0, exact) or nil
      if rank > 0 and DCT.valid(c.reactor) then
        troubled = troubled + 1
        local d = 0
        if px then local x, y = pos_of(c.reactor); d = (x - px) ^ 2 + (y - py) ^ 2 end
        if rank > worst_rank or (rank == worst_rank and d < worst_d) then worst, worst_rank, worst_d = c, rank, d end
      end
    end
  end
  if not worst then alert.set(nil); return end
  local c = worst
  local name = own_name(c.reactor) or texts.get("reactor")
  local here = where(c.reactor) or ""
  local more = troubled > 1 and texts.get("b_more", troubled - 1) or ""
  local heat = math.floor((c.heat or 0) + 0.5)
  if c.molten then
    alert.set({ tone = "toxic", title = texts.get("b_molten") .. more,
      lines = { texts.get("b_place", name, here),
                texts.get("b_dark", math.floor((core.cfg.blast_radius or 0) / 100 + 0.5)),
                texts.get("b_do_clean", seconds(c.hold or cfg.cleanup_hold_seconds), texts.money(core.cfg.cleanup_cost or 0)) } })
  elseif (c.scram_until or -1) > core.now then
    alert.set({ tone = "info", title = texts.get("b_scram") .. more,
      lines = { texts.get("b_place_heat", name, heat, here), texts.get("b_scram_info") } })
  else
    local eta = c.eta and texts.get("b_eta", c.eta) or nil
    local title = ({ critical = "b_critical", warm = "b_warm" })[c.level] or "b_incident"
    alert.set({ tone = c.level == "critical" and "danger" or "warning", title = texts.get(title) .. more,
      lines = { texts.get("b_place_heat", name, heat, here), eta or texts.get(c.incident and "b_rising" or "b_falling"),
                texts.get("b_do_scram", seconds(c.hold or cfg.scram_hold_seconds)) } })
  end
end

-- The clock -------------------------------------------------------------------------------------------------------

local RULES_MS, LOOK_MS = 500, 100
local banner_wait = 0

DCT.every(RULES_MS, function()
  if not active or not host() then return end
  core.tick(RULES_MS / 1000)
end)

DCT.every(LOOK_MS, function()
  if not active then return end
  look.animate(core.cores, LOOK_MS / 1000)
  if next(mirror) then look.animate(mirror, LOOK_MS / 1000) end
  banner_wait = banner_wait - 1
  if banner_wait <= 0 then
    banner_wait = 3
    local ok, err = pcall(banner, 3 * LOOK_MS / 1000)
    if not ok then DCT.warn("banner: %s", tostring(err)) end
    alert.tick()
  end
end)

-- Test keys -------------------------------------------------------------------------------------------------------

-- The reactor the player looks at, or the nearest one within 8 m of where the look ends.
local function aimed_reactor()
  local ok, actor, info = pcall(DCT.aim, {})
  if not ok then return nil end
  info = info or {}
  local list = find_reactors()
  for _, r in ipairs(list) do
    if (info.placed and addr(info.placed) == addr(r)) or (actor and addr(actor) == addr(r)) then return r end
  end
  local at = info.location
  if not at then return nil end
  local best, best_d = nil, 800 ^ 2
  for _, r in ipairs(list) do
    local x, y = pos_of(r)
    local d = (x - at.X) ^ 2 + (y - at.Y) ^ 2
    if d < best_d then best, best_d = r, d end
  end
  return best
end

-- Ctrl+Shift+K: a malfunction at the reactor you look at, starting at 80 %.
DCT.key("K", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key or not active or not host() then return end
  local r = aimed_reactor()
  if not r then DCT.toast(texts.get("no_reactor"), "info"); return end
  if not core.start_incident(r, "test", 80) then DCT.toast(texts.get("busy"), "info") end
end)

-- Ctrl+Shift+L: every reactor cold and clean, every rack back on (in case something goes wrong).
DCT.key("L", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key or not active or not host() then return end
  local n = core.calm_all()
  DCT.toast(texts.get("calm", n), "success")
end)

DCT.log("Reactor Meltdown %s loaded", DCT.mod.version)
