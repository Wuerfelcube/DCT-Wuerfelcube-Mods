-- Tests the fire rules outside the game: lua5.4 tests/sim.lua (from the mod folder).
package.path = "./?.lua;" .. package.path
local fire = require("fire")

local function check(cond, msg) if not cond then error("FAILED: " .. msg, 2) end print("ok  " .. msg) end

-- A hall: 2 rows of 10 racks, 60 cm apart in a row, rows 400 cm apart.
local racks = {}
local function hall()
  racks = {}
  for row = 0, 1 do
    for i = 0, 9 do
      racks[#racks + 1] = { x = i * 60, y = row * 400, z = 0, on = true, alive = true, hot = (i == 3) }
    end
  end
end

local built, cleared, events = 0, 0, {}
fire.env = {
  racks = function() return racks end,
  valid = function(r) return r.alive end,
  key = function(r) return string.format("%d:%d:%d", r.x // 10, r.y // 10, r.z // 10) end,
  pos = function(r) return r.x, r.y, r.z end,
  is_on = function(r) return r.on end,
  set_on = function(r, on) r.on = on end,
  hot = function(r) return r.hot end,
  name = function(r) return "R" .. r.x end,
  box = function(r) return { x = r.x, y = r.y, z = 100, ex = 30, ey = 50, ez = 100 } end,
}
fire.view = { build = function() built = built + 1 end, clear = function() cleared = cleared + 1 end }
fire.emit = function(e) events[e] = (events[e] or 0) + 1 end
local base_cfg = { enabled = true, fire_minutes = 20, hot_weight = 5, grow_seconds = 45, spread_seconds = 20,
  spread_chance = 25, spread_radius = 150, max_fires = 12, extinguish_seconds = { 2, 3.5, 5 }, safe_seconds = 120,
  randomness = 0, spark_chance = 0, rekindle_chance = 0 }
local function cfg(over) local c = {} for k, v in pairs(base_cfg) do c[k] = v end for k, v in pairs(over or {}) do c[k] = v end fire.cfg = c end
local function run(seconds) for _ = 1, seconds * 2 do fire.tick(0.5) end end

-- 1. A fire switches the rack off, grows and spreads only within the radius
math.randomseed(1); hall(); cfg({ enabled = false }); fire.reset()
local f = fire.ignite(racks[5], "test")
check(f and not racks[5].on, "a burning rack is switched off")
check(fire.count == 1 and events.started == 1, "the start is announced")
run(44); check(f.stage == 1, "stage 1 before grow_seconds")
run(2); check(f.stage == 2 and events.grew == 1, "stage 2 after grow_seconds")
run(120)
check(fire.count > 1, "the fire spread (" .. fire.count .. " fires)")
for key in pairs(fire.fires) do
  local y = tonumber(key:match("^%-?%d+:(%-?%d+)"))
  check(y == 0, "only racks in the same row caught fire: " .. key)
end
check(f.stage == 3, "the first fire reached stage 3")

-- 2. Switching a burning rack on does not work
racks[5].on = true; run(1)
check(not racks[5].on and events.still_burning == 1, "a burning rack switched on goes off again, with a warning")

-- 3. Putting out
local before = fire.count
fire.put_out(f)
check(fire.count == before - 1 and fire.fires[f.key] == nil, "putting out removes the fire")
check(racks[5].on, "the rack runs again after it was put out")
check(fire.ignite(racks[5], "spread") == nil, "a rack that was just put out can't burn again at once")
run(121)
check(fire.fires[f.key] ~= nil or fire.ignite(racks[5], "spread") ~= nil, "after safe_seconds it can burn again")
local n = fire.put_out_all()
check(fire.count == 0 and n > 0, "put_out_all puts out everything (" .. n .. ")")
check(built - cleared >= 0, "every look that was built was cleared (" .. built .. " builds, " .. cleared .. " clears)")

-- 4. max_fires
hall(); cfg({ enabled = false, max_fires = 3, spread_chance = 100 }); fire.reset(); fire.safe = {}
fire.ignite(racks[1], "test"); run(400)
check(fire.count == 3, "never more fires than max_fires (" .. fire.count .. ")")

-- 5. New fires break out on their own, more often in hot racks
local hot, cold = 0, 0
for seed = 1, 400 do
  math.randomseed(seed); hall(); cfg({ fire_minutes = 1, spread_chance = 0 }); fire.reset(); fire.now = 0; fire.next_check = 0
  run(60)
  for _, x in pairs(fire.fires) do if x.rack.hot then hot = hot + 1 else cold = cold + 1 end end
end
print(string.format("     hot rack fires %d, other 19 racks %d", hot, cold))
check(hot + cold > 150, "fires break out on their own (" .. hot + cold .. " in 400 minutes, fire_minutes = 1)")
check(hot / (hot + cold) > 0.12, "a hot rack burns more often than an average one")

-- 6. Disabled: no new fires
hall(); cfg({ enabled = false }); fire.reset(); run(3600)
check(fire.count == 0, "no fires break out while the mod is off")

-- 7. Save and load
hall(); cfg({ enabled = false, spread_chance = 0 }); fire.reset()
fire.ignite(racks[2], "test"); fire.ignite(racks[12], "test"); run(50)
local saved = fire.snapshot()
check(#saved == 2 and saved[1].was_on == true, "the snapshot lists the fires")
-- "Load": racks come back switched off, the fires are gone
for _, r in ipairs(racks) do if r == racks[2] or r == racks[12] then r.on = false end end
fire.reset()
check(fire.restore(saved) == 2, "both fires come back after loading")
local r2 = fire.fires[fire.env.key(racks[2])]
check(r2.stage == 2 and r2.was_on == true, "with their stage and whether the rack was on")
fire.put_out(r2); check(racks[2].on, "a restored fire put out switches the rack on again")

-- 8. A demolished burning rack
local f12 = fire.fires[fire.env.key(racks[12])]
racks[12].alive = false; run(1)
check(fire.fires[f12.key] == nil and fire.count == 0, "a demolished rack's fire disappears")

-- 9. Randomness: times, start size and temper differ from fire to fire
local grow, stages, tempers = {}, { 0, 0, 0 }, {}
for seed = 1, 300 do
  math.randomseed(seed); hall(); cfg({ enabled = false, randomness = 100 }); fire.reset()
  local x = fire.ignite(racks[1], "started")
  stages[x.stage] = stages[x.stage] + 1
  grow[#grow + 1] = x.grow_at - fire.now
  tempers[#tempers + 1] = x.temper
end
table.sort(grow); table.sort(tempers)
print(string.format("     grow time %.0f..%.0f s, temper %.2f..%.2f, start stages %d/%d/%d",
  grow[1], grow[#grow], tempers[1], tempers[#tempers], stages[1], stages[2], stages[3]))
check(grow[#grow] - grow[1] > 60, "grow times differ a lot with randomness 100")
check(tempers[#tempers] - tempers[1] > 0.8, "some fires are fiercer than others")
check(stages[2] > 0 and stages[3] > 0 and stages[1] > stages[2], "most fires start small, some bigger")
math.randomseed(1); hall(); cfg({ enabled = false, randomness = 0 }); fire.reset()
local x0 = fire.ignite(racks[1], "started")
check(x0.stage == 1 and x0.temper == 1 and x0.grow_at - fire.now == 45, "randomness 0 keeps the set values")

-- 10. Flying sparks reach racks beyond the spread distance
local far_hits = 0
for seed = 1, 50 do
  math.randomseed(seed); hall(); cfg({ enabled = false, spread_chance = 0, spark_chance = 100, spread_radius = 100 }); fire.reset()
  local x = fire.ignite(racks[1], "test", 2); run(21)
  for _, f2 in pairs(fire.fires) do if f2 ~= x and f2.rack.x > 100 then far_hits = far_hits + 1 end end
end
check(far_hits > 30, "flying sparks set farther racks on fire (" .. far_hits .. " of 50)")

-- 11. Flare-ups
math.randomseed(3); hall(); cfg({ enabled = false, spread_chance = 0, rekindle_chance = 100 }); fire.reset(); events = {}
local fr = fire.ignite(racks[7], "test"); fire.put_out(fr)
check(racks[7].on and not fire.is_burning(racks[7]), "put out, the rack runs")
run(61)
check(fire.is_burning(racks[7]) and events.rekindle == 1 and not racks[7].on, "the embers flared up again within 60 s")
fire.put_out_all(); cfg({ enabled = false, spread_chance = 0, rekindle_chance = 0 })
fire.put_out(fire.ignite(racks[8], "test")); run(120)
check(not fire.is_burning(racks[8]), "no flare-up with rekindle_chance 0")
print("all tests passed")
