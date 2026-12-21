-- The rules of the fire: when one breaks out, how it grows, how it spreads and how it is put out.
-- No engine calls here: main.lua hands in `env` (the racks of the game) and `view` (how fires look), so the rules can be
-- tested outside the game (tests/sim.lua).
local M = {
  fires = {},     -- key -> fire
  safe = {},      -- key -> time until which a rack that was just put out can't burn again
  embers = {},    -- key -> { rack, at }: a fire that was put out but flares up again at `at`
  count = 0,
  now = 0,        -- seconds of play since the mod started
  next_check = 0,
}

M.CHECK = 10    -- s between rolls for a new fire

-- Filled by main.lua (or the test):
M.env = nil     -- racks(), valid(r), key(r), pos(r) -> x, y, z, is_on(r), set_on(r, on), hot(r), name(r), box(r), random()
M.view = nil    -- build(fire, hold_seconds, on_put_out), clear(fire)
M.cfg = nil
M.emit = function() end      -- emit(event, fire): "started", "spread", "grew", "out", "still_burning"
M.changed = function() end   -- the list of fires changed (for the save)

local function rnd() return (M.env.random or math.random)() end

-- How much chance plays a part: 0 (everything as set) to 1 (a lot).
local function wild() return math.max(0, math.min(1, (tonumber(M.cfg.randomness) or 60) / 100)) end

-- A time around `base`: with full randomness anywhere from 0.1 to 1.9 times as long.
local function vary(base)
  return base * math.max(0.1, 1 + wild() * 0.9 * (rnd() * 2 - 1))
end

-- How big a fire is when it breaks out on its own: mostly small, sometimes already bigger.
local function start_stage()
  local r, w = rnd(), wild()
  if r < 0.06 * w then return 3 end
  if r < 0.30 * w then return 2 end
  return 1
end

function M.hold(stage)
  local h = M.cfg.extinguish_seconds
  return (type(h) == "table" and tonumber(h[stage])) or ({ 2, 3.5, 5 })[stage]
end

function M.reset()
  M.fires, M.safe, M.embers, M.count, M.next_check = {}, {}, {}, 0, M.now + M.CHECK
end

function M.is_burning(rack)
  return M.fires[M.env.key(rack)] ~= nil
end

function M.fire_of(rack)
  return M.fires[M.env.key(rack)]
end

-- Sets a rack on fire. why: "started" (on its own), "spread", "spark", "rekindle", "restored" (from the save, silent)
-- or "test".
function M.ignite(rack, why, stage, was_on)
  local env = M.env
  if not env.valid(rack) then return nil end
  local key = env.key(rack)
  if M.fires[key] then return nil end
  if why ~= "test" then
    if M.count >= M.cfg.max_fires then return nil end
    if why ~= "rekindle" and M.safe[key] and M.safe[key] > M.now then return nil end
  end
  M.embers[key] = nil
  if not stage and why == "started" then stage = start_stage() end
  if was_on == nil then was_on = env.is_on(rack) end
  -- Every fire has its own temper: a fierce one grows faster and jumps more easily than a lazy one.
  local temper = math.max(0.3, 1 + wild() * 0.7 * (rnd() * 2 - 1))
  local fire = {
    key = key, rack = rack, stage = stage or 1, was_on = was_on, temper = temper,
    born = M.now, grow_at = M.now + math.max(8, vary(M.cfg.grow_seconds) / temper), spread_at = M.now + vary(M.cfg.spread_seconds),
    box = env.box(rack), warned_at = -1e9,
  }
  M.fires[key] = fire
  M.count = M.count + 1
  env.set_on(rack, false)
  M.view.build(fire, M.hold(fire.stage), M.put_out)
  if why ~= "restored" then
    local event = ({ spread = "spread", spark = "spread", rekindle = "rekindle" })[why] or "started"
    M.emit(event, fire)
  end
  M.changed()
  return fire
end

local function remove(fire)
  M.view.clear(fire)
  M.fires[fire.key] = nil
  M.count = M.count - 1
  M.changed()
end

-- A player held E long enough.
function M.put_out(fire)
  if M.fires[fire.key] ~= fire then return end
  remove(fire)
  M.safe[fire.key] = M.now + M.cfg.safe_seconds
  if fire.was_on and M.env.valid(fire.rack) then M.env.set_on(fire.rack, true) end
  M.emit("out", fire)
  -- Sometimes the embers were not quite out, and it flares up again a little later.
  if rnd() < (tonumber(M.cfg.rekindle_chance) or 0) / 100 then
    M.embers[fire.key] = { rack = fire.rack, at = M.now + 10 + rnd() * 50 }
  end
end

function M.put_out_all()
  local list = {}
  for _, f in pairs(M.fires) do list[#list + 1] = f end
  for _, f in ipairs(list) do M.put_out(f) end
  M.embers = {}
  return #list
end

-- A new fire breaks out now and then, more likely in racks that run hot.
local function roll_new_fire()
  if not M.cfg.enabled then return end
  local p = M.CHECK / (M.cfg.fire_minutes * 60)
  if rnd() >= p or M.count >= M.cfg.max_fires then return end
  local env, total, pool = M.env, 0, {}
  for _, r in ipairs(env.racks()) do
    if env.valid(r) and env.is_on(r) and not M.fires[env.key(r)] then
      local w = env.hot(r) and M.cfg.hot_weight or 1
      total = total + w
      pool[#pool + 1] = { r = r, w = w }
    end
  end
  if total <= 0 then return end
  local pick = rnd() * total
  for _, e in ipairs(pool) do
    pick = pick - e.w
    if pick <= 0 then return M.ignite(e.r, "started") end
  end
end

local function neighbours(fire, racks, radius)
  local env, out = M.env, {}
  local fx, fy, fz = env.pos(fire.rack)
  local r2 = (radius or M.cfg.spread_radius) ^ 2
  for _, r in ipairs(racks) do
    if env.valid(r) and not M.fires[env.key(r)] then
      local x, y, z = env.pos(r)
      if (x - fx) ^ 2 + (y - fy) ^ 2 <= r2 and math.abs(z - fz) < 150 then out[#out + 1] = r end
    end
  end
  return out
end

function M.tick(dt)
  M.now = M.now + dt
  local env = M.env
  local list = {}
  for _, f in pairs(M.fires) do list[#list + 1] = f end
  table.sort(list, function(a, b) return a.born < b.born end)

  local catch, racks = {}, nil
  for _, fire in ipairs(list) do
    if not env.valid(fire.rack) then
      remove(fire)                                    -- demolished while burning
    else
      if env.is_on(fire.rack) then                    -- somebody switched it on again
        env.set_on(fire.rack, false)
        if M.now - fire.warned_at > 15 then fire.warned_at = M.now; M.emit("still_burning", fire) end
      end
      if fire.stage < 3 and M.now >= fire.grow_at then
        fire.stage = fire.stage + 1
        fire.grow_at = M.now + math.max(8, vary(M.cfg.grow_seconds) / fire.temper)
        M.view.build(fire, M.hold(fire.stage), M.put_out)
        M.emit("grew", fire)
        M.changed()
      end
      if fire.stage >= 2 and M.now >= fire.spread_at then
        fire.spread_at = M.now + vary(M.cfg.spread_seconds)
        racks = racks or env.racks()
        local chance = M.cfg.spread_chance / 100 * (fire.stage >= 3 and 1.5 or 1) * fire.temper
        for _, r in ipairs(neighbours(fire, racks)) do
          if rnd() < chance then catch[#catch + 1] = { r = r, why = "spread" } end
        end
        -- Flying sparks: now and then a rack farther away catches fire, up to three times the spread distance.
        if rnd() < (tonumber(M.cfg.spark_chance) or 0) / 100 * (fire.stage >= 3 and 1.5 or 1) then
          local far = neighbours(fire, racks, M.cfg.spread_radius * 3)
          if #far > 0 then catch[#catch + 1] = { r = far[math.floor(rnd() * #far) + 1], why = "spark" } end
        end
      end
    end
  end
  for _, c in ipairs(catch) do M.ignite(c.r, c.why) end

  for key, e in pairs(M.embers) do
    if not env.valid(e.rack) then M.embers[key] = nil
    elseif M.now >= e.at then
      M.embers[key] = nil
      M.ignite(e.rack, "rekindle", 1)
    end
  end

  if M.now >= M.next_check then
    M.next_check = M.now + M.CHECK
    roll_new_fire()
  end
end

-- For the save: what burns, by the rack's place.
function M.snapshot()
  local out = {}
  for key, f in pairs(M.fires) do out[#out + 1] = { key = key, stage = f.stage, was_on = f.was_on } end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- After loading: lights the saved fires again. Returns how many.
function M.restore(saved)
  if type(saved) ~= "table" then return 0 end
  local by_key = {}
  for _, r in ipairs(M.env.racks()) do if M.env.valid(r) then by_key[M.env.key(r)] = r end end
  local n = 0
  for _, s in ipairs(saved) do
    local r = by_key[s.key]
    local stage = math.max(1, math.min(3, math.tointeger(tonumber(s.stage)) or 1))
    if r and M.ignite(r, "restored", stage, s.was_on == true) then n = n + 1 end
  end
  return n
end

return M
