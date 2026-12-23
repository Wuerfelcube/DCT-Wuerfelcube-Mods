-- The rules of the reactors: how they heat up, when a malfunction starts, the emergency shutdown (SCRAM), the meltdown
-- and the clean-up. No engine calls here: main.lua hands in `env` (the game) and `view` (how it looks), so the rules can
-- be tested outside the game (tests/sim.lua).
local M = {
  cores = {},     -- reactor key -> state
  now = 0,        -- seconds of play since the mod started
  next_at = 0,    -- when the next malfunction is due
}

M.RETRY = 300   -- s: no reactor could take the malfunction, try again so much later

-- Filled by main.lua (or the test):
-- env: reactors(), valid(r), key(r), pos(r) -> x, y, z, load(r) -> 0..1, wear(r) -> 0..1, name(r),
--      fed_racks(r), racks_near(x, y, z, radius), rack_key(rack), rack_valid(rack), is_on(rack), set_on(rack, on),
--      pay(amount) -> true when paid, ignite(rack) -> true when a fire started (optional), random()
M.env = nil
-- view: show(core) after a change of level or state, clear(core)
M.view = nil
M.cfg = nil
M.emit = function() end      -- emit(event, core, ...)
M.changed = function() end   -- something worth saving changed

local function rnd() return (M.env.random or math.random)() end
local function wild() return math.max(0, math.min(1, (tonumber(M.cfg.randomness) or 50) / 100)) end
local function clamp01(v) v = tonumber(v) or 0; return math.max(0, math.min(1, v)) end

-- Level of a core: "ok", "warm" (warning), "critical", "molten"
function M.level(c)
  if c.molten then return "molten" end
  if c.heat >= M.cfg.critical_level then return "critical" end
  if c.heat >= M.cfg.warn_level then return "warm" end
  return "ok"
end

-- Time until the next malfunction: irregular (most gaps shorter than the average, now and then a very long one,
-- like the time between real failures), never less than the minimum gap.
function M.gap()
  local avg = (tonumber(M.cfg.malfunction_minutes) or 120) * 60
  local least = (tonumber(M.cfg.min_gap_minutes) or 20) * 60
  local f = math.min(5, -math.log(1 - rnd() * 0.999))      -- exponential, mean 1
  return math.max(least, avg * f)
end

function M.reset()
  for _, c in pairs(M.cores) do M.view.clear(c) end
  M.cores = {}
  M.next_at = M.now + M.gap()
end

-- The state of a reactor, made when first seen.
local function core_of(r)
  local key = M.env.key(r)
  local c = M.cores[key]
  if not c then
    c = { key = key, heat = 0, incident = false, molten = false, temper = 1, held = {}, level = "ok",
          scram_until = -1, safe_until = -1, said = {} }
    M.cores[key] = c
  end
  c.reactor = r
  return c
end

function M.core(r) return M.cores[M.env.key(r)] end

-- Keeps a rack switched off and remembers whether it was on. 1 when it switched it off now.
local function hold(c, rack)
  local env = M.env
  local k = env.rack_key(rack)
  local h = c.held[k]
  if not h then
    h = { rack = rack, was_on = env.is_on(rack) }
    c.held[k] = h
  end
  h.rack = rack
  if env.is_on(rack) then env.set_on(rack, false); return 1 end
  return 0
end

local function release(c)
  local env = M.env
  for _, h in pairs(c.held) do
    if h.was_on and env.rack_valid(h.rack) and not env.is_on(h.rack) then env.set_on(h.rack, true) end
  end
  c.held = {}
end

-- Every rack that the reactor feeds, and at a meltdown every rack in the blast radius, stays off.
-- Returns how many racks it switched off.
local function hold_all(c, near)
  local env = M.env
  local n = 0
  for _, rack in ipairs(env.fed_racks(c.reactor)) do n = n + hold(c, rack) end
  if near then
    local x, y, z = env.pos(c.reactor)
    for _, rack in ipairs(env.racks_near(x, y, z, M.cfg.blast_radius)) do n = n + hold(c, rack) end
  end
  return n
end

-- A malfunction: the core heats up fast until a player shuts the reactor down or it melts.
function M.start_incident(r, why, heat)
  if not M.env.valid(r) then return nil end
  local c = core_of(r)
  if c.molten or c.incident then return nil end
  if why ~= "test" and (c.safe_until > M.now or c.scram_until > M.now) then return nil end
  c.incident = true
  M.next_at = math.max(M.next_at, M.now + M.gap())   -- the next one only after a new gap
  c.temper = math.max(0.4, 1 + wild() * 0.6 * (rnd() * 2 - 1))   -- some malfunctions are worse than others
  if heat then c.heat = math.max(c.heat, heat) end
  M.emit("incident", c)
  M.view.show(c)
  M.changed()
  return c
end

-- Emergency shutdown: a player held E. Ends the malfunction; the core cools down fast, and for a while the racks
-- the reactor feeds have no power.
function M.scram(c)
  if M.cores[c.key] ~= c or c.molten then return false end
  c.incident = false
  c.scram_until = M.now + M.cfg.scram_offline_seconds
  c.safe_until = M.now + M.cfg.safe_minutes * 60
  hold_all(c, false)
  M.emit("scram", c)
  M.view.show(c)
  M.changed()
  return true
end

-- The core melts: everything the reactor feeds and every rack around goes dark until the site is cleaned up.
function M.melt(c)
  if c.molten then return end
  c.molten, c.incident, c.heat = true, false, 100
  c.level = "molten"
  local n = hold_all(c, true)
  -- With Server Fire: the blast sets racks around on fire.
  local burning = 0
  if M.cfg.fires and M.env.ignite then
    local x, y, z = M.env.pos(c.reactor)
    for _, rack in ipairs(M.env.racks_near(x, y, z, M.cfg.blast_radius)) do
      if rnd() < 0.5 and M.env.ignite(rack) then burning = burning + 1 end
    end
  end
  M.emit("meltdown", c, n, burning)
  M.view.show(c)
  M.changed()
end

-- A player held E long enough on a molten reactor.
function M.clean_up(c)
  if M.cores[c.key] ~= c or not c.molten then return false end
  local cost = math.floor(tonumber(M.cfg.cleanup_cost) or 0)
  if cost > 0 and not M.env.pay(cost) then
    M.emit("no_money", c, cost)
    return false
  end
  c.molten, c.heat, c.incident, c.level = false, 0, false, "ok"
  c.safe_until = M.now + M.cfg.safe_minutes * 60
  c.said = {}
  release(c)
  M.emit("cleaned", c, cost)
  M.view.show(c)
  M.changed()
  return true
end

-- Test key and emergency switch: every malfunction ends, every core is cold and clean.
function M.calm_all()
  local n = 0
  for _, c in pairs(M.cores) do
    if c.molten or c.incident or c.heat > 0 then n = n + 1 end
    c.molten, c.incident, c.heat, c.level, c.said, c.scram_until = false, false, 0, "ok", {}, -1
    release(c)
    M.view.show(c)
  end
  M.changed()
  return n
end

-- Heat in % per second.
local function rate(c)
  local cfg, env = M.cfg, M.env
  local load = clamp01(env.load(c.reactor) or 0.5)
  local wear = clamp01(env.wear(c.reactor) or 0)
  if c.scram_until > M.now then return -100 / 30 end              -- control rods in: cold in 30 s
  if c.incident then
    return 100 / (cfg.heat_minutes * 60) * (0.5 + load) * (1 + wear) * c.temper
  end
  local over = (tonumber(cfg.overload_from) or 101) / 100
  if load > over and over < 1 then
    return 100 / (cfg.overload_minutes * 60) * (load - over) / (1 - over) * (1 + wear)
  end
  return -100 / (cfg.cool_minutes * 60)
end

-- For the countdown in the banner: % per second right now.
function M.rate(c) return rate(c) end

-- Picks a reactor for a malfunction: busy and worn ones more often.
local function roll_incident(list)
  local env, total, pool = M.env, 0, {}
  for _, r in ipairs(list) do
    local c = core_of(r)
    if not c.molten and not c.incident and c.safe_until <= M.now and c.scram_until <= M.now then
      local w = (0.2 + clamp01(env.load(r) or 0.5)) * (1 + 2 * clamp01(env.wear(r) or 0))
      total = total + w
      pool[#pool + 1] = { r = r, w = w }
    end
  end
  if total <= 0 then M.next_at = M.now + M.RETRY; return end
  local pick = rnd() * total
  for _, e in ipairs(pool) do
    pick = pick - e.w
    if pick <= 0 then return M.start_incident(e.r, "started") end
  end
end

local ORDER = { ok = 0, warm = 1, critical = 2, molten = 3 }

function M.tick(dt)
  M.now = M.now + dt
  local env = M.env
  local list = {}
  for _, r in ipairs(env.reactors()) do if env.valid(r) then list[#list + 1] = r end end
  local seen = {}
  for _, r in ipairs(list) do
    local c = core_of(r)
    seen[c.key] = true
    if c.molten then
      local n = hold_all(c, true)                     -- racks switched on again or newly connected
      if n > 0 and M.now - (c.said.dark or -1e9) > 15 then c.said.dark = M.now; M.emit("still_dark", c) end
    else
      local before = c.heat
      c.heat = math.max(0, math.min(100, c.heat + rate(c) * dt))
      if c.scram_until > M.now then
        hold_all(c, false)
      elseif next(c.held) then
        release(c)
        M.emit("back_online", c)
        M.changed()
      end
      if c.heat >= 100 then
        M.melt(c)
      else
        local lvl = M.level(c)
        if lvl ~= c.level then
          local up = ORDER[lvl] > ORDER[c.level]
          c.level = lvl
          if lvl == "critical" then c.said.critical = M.now end
          if up then M.emit(lvl, c) elseif lvl == "ok" and before > 0 then M.emit("cooled", c) end
          M.view.show(c)
          M.changed()
        elseif lvl == "critical" and M.now - (c.said.critical or -1e9) > 12 then
          c.said.critical = M.now
          M.emit("critical_again", c)
        end
        if c.incident and c.heat <= 0 then c.incident = false end
      end
    end
  end
  -- Demolished reactors: let go of their racks.
  for key, c in pairs(M.cores) do
    if not seen[key] then
      release(c)
      M.view.clear(c)
      M.cores[key] = nil
      M.changed()
    end
  end

  if M.now >= M.next_at then
    if M.cfg.enabled then roll_incident(list) else M.next_at = M.now + M.gap() end
  end
end

-- For the save: every core that is not cold and clean, by the reactor's place.
function M.snapshot()
  local out = {}
  for key, c in pairs(M.cores) do
    if c.molten or c.incident or c.heat > 0.5 or next(c.held) then
      local held = {}
      for k, h in pairs(c.held) do held[#held + 1] = { key = k, was_on = h.was_on } end
      table.sort(held, function(a, b) return a.key < b.key end)
      out[#out + 1] = { key = key, heat = math.floor(c.heat * 10 + 0.5) / 10, incident = c.incident, molten = c.molten,
        held = held }
    end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- After loading. Returns how many cores came back hot or molten.
function M.restore(saved)
  if type(saved) ~= "table" then return 0 end
  local env = M.env
  local by_key, racks_by_key = {}, {}
  for _, r in ipairs(env.reactors()) do if env.valid(r) then by_key[env.key(r)] = r end end
  local n = 0
  for _, s in ipairs(saved) do
    local r = by_key[s.key]
    if r then
      local c = core_of(r)
      c.heat = math.max(0, math.min(100, tonumber(s.heat) or 0))
      c.incident = s.incident == true
      if type(s.held) == "table" and #s.held > 0 then
        if not next(racks_by_key) then
          local x, y, z = env.pos(r)
          for _, rack in ipairs(env.racks_near(x, y, z, 1e7)) do racks_by_key[env.rack_key(rack)] = rack end
        end
        for _, h in ipairs(s.held) do
          local rack = racks_by_key[h.key]
          if rack then c.held[h.key] = { rack = rack, was_on = h.was_on == true } end
        end
      end
      if s.molten == true then
        c.molten, c.level = true, "molten"
        hold_all(c, true)
      else
        c.level = M.level(c)
      end
      M.view.show(c)
      n = n + 1
    end
  end
  return n
end

return M
