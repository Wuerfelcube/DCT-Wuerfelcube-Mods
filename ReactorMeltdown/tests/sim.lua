-- Tests the reactor rules outside the game: lua5.4 tests/sim.lua (from the mod folder).
package.path = "./?.lua;" .. package.path
local core = require("core")

local function check(cond, msg) if not cond then error("FAILED: " .. msg, 2) end print("ok  " .. msg) end

-- Two reactors far apart. Reactor A feeds racks 1-6, reactor B racks 7-10. Racks 11-12 stand near A but are fed by B.
local reactors, racks, money, fires
local function world()
  reactors = {
    { name = "A", x = 0, y = 0, z = 0, alive = true, load = 0.5, wear = 0 },
    { name = "B", x = 5000, y = 0, z = 0, alive = true, load = 0.5, wear = 0 },
  }
  racks = {}
  for i = 1, 12 do
    local feed = (i <= 6) and reactors[1] or reactors[2]
    local x = (i <= 6) and (2000 + i * 60) or ((i <= 10) and (6000 + i * 60) or (300 + i * 10))
    racks[i] = { id = i, x = x, y = 0, z = 0, on = true, alive = true, feed = feed }
  end
  money, fires = 1000000, 0
end

local events = {}
local shown = 0
core.env = {
  reactors = function() return reactors end,
  valid = function(r) return r.alive end,
  key = function(r) return r.name end,
  pos = function(r) return r.x, r.y, r.z end,
  load = function(r) return r.load end,
  wear = function(r) return r.wear end,
  name = function(r) return r.name end,
  fed_racks = function(r)
    local out = {}
    for _, k in ipairs(racks) do if k.alive and k.feed == r then out[#out + 1] = k end end
    return out
  end,
  racks_near = function(x, y, z, radius)
    local out = {}
    for _, k in ipairs(racks) do
      if k.alive and (k.x - x) ^ 2 + (k.y - y) ^ 2 <= radius ^ 2 then out[#out + 1] = k end
    end
    return out
  end,
  rack_key = function(k) return "r" .. k.id end,
  rack_valid = function(k) return k.alive end,
  is_on = function(k) return k.on end,
  set_on = function(k, on) k.on = on end,
  pay = function(n) if money >= n then money = money - n; return true end return false end,
  ignite = function(k) fires = fires + 1; return true end,
}
core.view = { show = function() shown = shown + 1 end, clear = function() end }
local auto_scram = false
core.emit = function(e, c) events[e] = (events[e] or 0) + 1; if auto_scram and e == "incident" then scram_next = c end end

local base = { enabled = false, malfunction_minutes = 120, min_gap_minutes = 20, heat_minutes = 3, overload_from = 90, overload_minutes = 8,
  cool_minutes = 3, warn_level = 60, critical_level = 85, scram_offline_seconds = 30, safe_minutes = 5,
  blast_radius = 600, cleanup_cost = 250000, fires = false, randomness = 0 }
local function cfg(over) local c = {} for k, v in pairs(base) do c[k] = v end for k, v in pairs(over or {}) do c[k] = v end core.cfg = c end
local function run(seconds) for _ = 1, math.floor(seconds * 2) do core.tick(0.5) end end
local function all_on(from, to) for i = from, to do if not racks[i].on then return false end end return true end
local function all_off(from, to) for i = from, to do if racks[i].on then return false end end return true end

-- 1. Normal load: nothing happens
math.randomseed(1); world(); cfg(); core.reset(); events = {}
run(600)
check(core.core(reactors[1]).heat == 0 and next(events) == nil, "at normal load a reactor stays cold")

-- 2. A malfunction heats the core, with warnings, and melts it
world(); cfg(); core.reset(); events = {}
local c = core.start_incident(reactors[1], "test")
check(c and c.incident and events.incident == 1, "a malfunction starts and is announced")
run(110)
check(c.level == "warm" and events.warm == 1, "warning after 110 s (" .. string.format("%.0f", c.heat) .. " %)")
run(45)
check(c.level == "critical" and events.critical == 1, "critical after 155 s (" .. string.format("%.0f", c.heat) .. " %)")
check(all_on(1, 12), "before the meltdown every rack runs")
run(30)
check(c.molten and events.meltdown == 1, "the core melts after about 3 min at half load")
check(all_off(1, 6), "the racks the reactor feeds go dark")
check(all_off(11, 12), "racks in the blast radius go dark, even when another reactor feeds them")
check(all_on(7, 10), "racks of the other reactor far away keep running")

-- 3. Racks stay off while molten
racks[2].on = true; run(1)
check(not racks[2].on and events.still_dark == 1, "a rack switched on again goes dark, with a message")

-- 4. Clean-up costs money and brings the racks back
money = 1000
check(core.clean_up(c) == false and c.molten and events.no_money == 1, "no clean-up without money")
money = 1000000
check(core.clean_up(c) and not c.molten and money == 750000, "clean-up costs 250,000")
check(all_on(1, 12), "after the clean-up every rack runs again")
check(core.start_incident(reactors[1], "started") == nil, "right after the clean-up no new malfunction")

-- 5. SCRAM ends a malfunction; the fed racks are off for 30 s
world(); cfg(); core.reset(); events = {}
c = core.start_incident(reactors[2], "test")
run(160)
check(c.level == "critical", "reactor B is critical")
check(core.scram(c) and not c.incident, "SCRAM ends the malfunction")
run(1)
check(all_off(7, 12), "after SCRAM the racks of B are off")
check(all_on(1, 6), "racks of A keep running")
run(30)
check(all_on(7, 12) and events.back_online == 1, "30 s after SCRAM they run again")
check(c.heat == 0 and c.level == "ok" and events.cooled == 1, "the core is cold again")

-- 6. A rack that was off before stays off after
world(); cfg(); core.reset(); events = {}
racks[3].on = false
c = core.start_incident(reactors[1], "test", 99)
run(5)
check(c.molten, "melts from 99 %")
core.clean_up(c)
check(not racks[3].on and racks[4].on, "a rack that was off before the meltdown stays off")

-- 7. Overload (when switched on) heats without a malfunction; worn reactors faster
world(); cfg(); core.reset(); events = {}
reactors[1].load = 1.0
run(8 * 60 - 10)
check(not core.core(reactors[1]).molten, "at full load not yet molten after < 8 min")
run(20)
check(core.core(reactors[1]).molten, "full load for 8 min melts the core")
world(); cfg(); core.reset()
reactors[1].load, reactors[1].wear = 1.0, 1.0
run(4 * 60 + 5)
check(core.core(reactors[1]).molten, "a worn reactor at full load melts twice as fast")

-- 8. Malfunctions break out on their own: rarely, irregularly, never closer than the minimum gap
world(); cfg({ enabled = true }); core.reset(); events = {}
math.randomseed(7); auto_scram = true
local starts, last_start = {}, nil
local plain_emit = core.emit
core.emit = function(e, c) if e == "incident" then starts[#starts + 1] = core.now end plain_emit(e, c) end
for _ = 1, 2 * 3600 * 50 do core.tick(0.5); if scram_next then core.scram(scram_next); scram_next = nil end end  -- 50 hours
core.emit = plain_emit; auto_scram = false
local gaps, least, most, sum = {}, math.huge, 0, 0
for i = 2, #starts do local g = (starts[i] - starts[i - 1]) / 60; gaps[#gaps + 1] = g; least = math.min(least, g); most = math.max(most, g); sum = sum + g end
check(starts[1] >= 20 * 60, string.format("no malfunction in the first 20 min after loading (first after %.0f min)", starts[1] / 60))
check(#starts >= 15 and #starts <= 40, "about one every 2 hours (" .. #starts .. " in 50 hours)")
check(least >= 20, string.format("never two within 20 min (shortest gap %.0f min)", least))
check(most >= 3 * least and most > 180, string.format("irregular: gaps from %.0f to %.0f min", least, most))

-- 9. With Server Fire, the blast sets racks on fire
world(); cfg({ fires = true }); core.reset(); events = {}
math.randomseed(3)
c = core.start_incident(reactors[1], "test", 99.9)
run(1)
check(c.molten and fires >= 1, "the blast starts fires (" .. fires .. ")")

-- 10. Save and load
world(); cfg(); core.reset(); events = {}
c = core.start_incident(reactors[1], "test", 99.9); run(1)
local c2 = core.start_incident(reactors[2], "test", 70)
local snap = core.snapshot()
check(#snap == 2, "both reactors are saved")
-- a new game start: the racks are on again
for _, k in ipairs(racks) do k.on = true end
racks[1].on = true
core.reset()
local n = core.restore(snap)
check(n == 2, "both come back after loading")
check(core.core(reactors[1]).molten and all_off(1, 6), "the molten core is molten again, its racks dark")
check(core.core(reactors[2]).incident and core.core(reactors[2]).heat == 70, "the hot core keeps its heat and malfunction")
core.clean_up(core.core(reactors[1]))
check(all_on(1, 6), "after loading and clean-up the racks run again")

-- 11. Demolished reactor lets go of its racks
world(); cfg(); core.reset()
c = core.start_incident(reactors[1], "test", 99.9); run(1)
reactors[1].alive = false; run(1)
check(all_on(1, 6) and core.core(reactors[2]) and next(core.cores) ~= nil and core.cores.A == nil,
  "a demolished molten reactor switches its racks back on")

-- 12. Calm all
world(); cfg(); core.reset()
core.start_incident(reactors[1], "test", 99.9); core.start_incident(reactors[2], "test", 50); run(1)
check(core.calm_all() == 2 and all_on(1, 12), "the emergency key calms every reactor")

print("all tests passed")
