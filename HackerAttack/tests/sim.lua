-- Tests the attack rules and the defence games outside the game: lua5.4 tests/sim.lua (from the mod folder).
package.path = "./?.lua;" .. package.path
local attack = require("attack")
local minigame = require("minigame")

local function check(cond, msg) if not cond then error("FAILED: " .. msg, 2) end print("ok  " .. msg) end

-- A hall: 30 racks in a row, 60 cm apart.
local racks, money, events, marked, fires, cats
local function hall(n)
  racks = {}
  for i = 1, n or 30 do racks[i] = { id = i, x = i * 60, y = 0, z = 0, on = true, alive = true } end
end
local function cfg(over)
  local c = { enabled = false, warnings = true, warn_seconds = 90, attack_minutes = 40, start_racks = 2,
    spread_seconds = 60, max_racks = 20, steal_per_minute = 2000, ransom = 60000, give_up_minutes = 15,
    wave_every = 30, wave_seconds = 12, upload_minutes = 5, breach_fine = 150000, fires = true, fire_chance = 4,
    lockout_seconds = 20, fail_spread = 2, safe_minutes = 10, randomness = 0 }
  for k, v in pairs(over or {}) do c[k] = v end
  attack.cfg = c
end

attack.env = {
  racks = function() return racks end,
  rack_valid = function(r) return r.alive end,
  rack_key = function(r) return "R" .. r.id end,
  pos = function(r) return r.x, r.y, r.z end,
  is_on = function(r) return r.on end,
  set_on = function(r, on) r.on = on end,
  steal = function(n, cat) local t = math.min(n, money); money = money - t; cats[cat or "?"] = (cats[cat or "?"] or 0) + t; return t end,
  pay = function(n) if money < n then return false end money = money - n; return true end,
  refund = function(n) money = money + n end,
  ignite = function(r) fires = fires + 1; return true end,
}
attack.view = {
  mark = function(r, style) marked[r.id] = style end,
  changed = function() end,
}
attack.emit = function(e) events[e] = (events[e] or 0) + 1 end

local function fresh(over, n)
  hall(n); cfg(over); attack.reset(); events, marked, money, fires, cats = {}, {}, 1000000, 0, {}
end
local function run(s) for _ = 1, math.floor(s * 2 + 0.5) do attack.tick(0.5) end end
local function off() local n = 0 for _, r in ipairs(racks) do if not r.on then n = n + 1 end end return n end
local function nmarked(style)
  local n = 0 for _, s in pairs(marked) do if not style or s == style then n = n + 1 end end return n
end

-- 1. Nothing while attacks are off
math.randomseed(1); fresh()
run(3600)
check(attack.attack == nil and next(events) == nil, "with attacks off nothing happens")

-- Ransomware ----------------------------------------------------------------------------------------------------
fresh()
local a = attack.start("ransomware", 2, "test")
check(a and events.attack == 1, "ransomware starts and is announced")
check(attack.count() == 3 and off() == 3 and nmarked("lock") == 3, "level 2 locks 3 racks at the start")
run(30)
check(1000000 - money == 6000 and a.stolen == 6000, "it steals 2000 $ per rack, minute and level (" .. (1000000 - money) .. ")")
for id, st in pairs(marked) do racks[id].on = true; break end
run(1)
check(off() == 3 and events.still_locked == 1, "a locked rack switched on goes off again")
run(60)
check(attack.count() == 4 and events.spread == 1, "a new rack every 48 s at level 2")
check(attack.pay_cost() == 120000, "ransom 60,000 x level 2")
check(attack.defend(true) and attack.attack == nil and off() == 0 and nmarked() == 0, "a won defence frees every rack")
check(money == 1000000 and events.defended == 1, "traced: the stolen money comes back")
run(20)
check(attack.attack == nil, "quiet time after an attack")

fresh()
a = attack.start("ransomware", 1, "test")
local n0 = attack.count()
check(attack.fail() and attack.count() == n0 + 2 and attack.locked_for() == 20, "a lost round: 2 more racks, terminal locked 20 s")
run(21)
check(attack.locked_for() == 0, "then the terminal can be used again")
money = 1000
check(not attack.pay_off() and events.no_money == 1, "no ransom without money")
money = 500000
check(attack.pay_off() and money == 440000 and off() == 0, "ransom paid frees the racks")

fresh({ give_up_minutes = 5 })
attack.start("ransomware", 1, "test")
run(5 * 60 + 1)
check(attack.attack == nil and events.left == 1 and off() == 0, "after 5 min the hackers leave")

fresh({ max_racks = 5, spread_seconds = 10, give_up_minutes = 60 })
attack.start("ransomware", 3, "test")
run(600)
check(attack.count() == 5, "never more than max_racks")
attack.calm()

fresh(nil, 3)
attack.start("ransomware", 1, "test")
for _, r in ipairs(racks) do r.alive = false end
run(2)
check(attack.attack == nil and events.nothing_left == 1, "when every held rack is demolished the attack ends")

-- DDoS ----------------------------------------------------------------------------------------------------------
fresh()
a = attack.start("ddos", 2, "test")
check(a and attack.count() == 0 and off() == 0, "DDoS holds no rack at the start")
run(4)
check(events.wave == 1 and off() == 7 and nmarked("wave") == 7, "a wave knocks out 24 % of the racks (" .. off() .. ")")
racks[next(marked)].on = true
run(1)
check(off() == 7, "racks of a wave stay off during the wave")
run(12)
check(off() == 0 and nmarked() == 0, "after 12 s they run again")
check(cats.sales and cats.sales > 0, "lost sales: " .. (cats.sales or 0) .. " $")
check(attack.pay_cost() == 60000, "the anti-DDoS service costs half the ransom")
attack.fail()
check(off() == 14, "a lost round: a double wave (" .. off() .. ")")
check(attack.defend(false) and off() == 0, "defended: every rack back on")

-- Data theft ----------------------------------------------------------------------------------------------------
fresh()
a = attack.start("breach", 1, "test")
check(nmarked("source") == 2 and off() == 0, "two racks leak data, they keep running")
run(155)
check(events.upload == 1 and a.upload >= 50, "upload warning at 50 % (" .. math.floor(a.upload) .. " %)")
attack.fail()
check(a.upload >= 70, "a lost round: upload +20 %")
run(120)
check(attack.attack == nil and events.leaked == 1 and money == 1000000 - 150000, "at 100 %: a fine of 150,000")
check(nmarked() == 0, "no marks after the leak")
fresh()
attack.start("breach", 3, "test")
run(60)
check(attack.defend(false) and money == 1000000, "fended off in time: no fine")

-- Crypto mining -------------------------------------------------------------------------------------------------
fresh()
a = attack.start("cryptojack", 2, "test")
check(attack.count() == 3 and off() == 0 and nmarked("hijack") == 3, "mining: 3 racks hijacked, they keep running")
run(40)
check(cats.power == 6000, "power costs: 2000 x 0.75 x level 2 x 3 racks per minute (" .. (cats.power or 0) .. " in 40 s)")
fresh({ fire_chance = 100, give_up_minutes = 60 })
attack.start("cryptojack", 3, "test")
run(120)
check(fires > 0 and events.fire, "hot mining racks catch fire with Server Fire (" .. fires .. ")")
fresh({ fires = false, fire_chance = 100 })
attack.start("cryptojack", 3, "test")
run(120)
check(fires == 0, "no fires when switched off")

-- Port scan -----------------------------------------------------------------------------------------------------
fresh()
local s = attack.start_scan("ddos", 2)
check(s and events.scan == 1 and attack.attack == nil, "a port scan warns first")
check(attack.patch() and attack.scan == nil and events.patched == 1, "closing the hole stops it")
run(100)
check(attack.attack == nil, "and no attack follows")
fresh()
attack.start_scan("breach", 1)
run(91)
check(attack.attack and attack.attack.kind == "breach", "a scan left alone becomes the attack after 90 s")
fresh()
attack.start_scan("cryptojack", 2)
check(attack.scan_failed() and attack.attack.kind == "cryptojack", "a lost scan game starts it at once")

-- Firewall ------------------------------------------------------------------------------------------------------
fresh()
check(attack.firewall_price() == 50000, "level 1 costs 50,000")
check(attack.buy_firewall() and attack.firewall == 1 and money == 950000, "bought")
attack.buy_firewall(); attack.buy_firewall()
check(attack.firewall == 3 and attack.firewall_price() == nil and not attack.buy_firewall(), "level 3 is the top")
money = 10
attack.firewall = 1
check(not attack.buy_firewall() and attack.firewall == 1, "not without money")

local function count_attacks(level)
  fresh({ enabled = true, attack_minutes = 5, safe_minutes = 0, warnings = false })
  attack.firewall = level
  math.randomseed(7)
  for _ = 1, 4 * 7200 do
    attack.tick(0.5)
    if attack.attack and attack.now - attack.attack.started > 20 then attack.defend(false) end
  end
  return events.attack or 0
end
local n_0, n_3 = count_attacks(0), count_attacks(3)
check(n_0 >= 30, "attacks on their own (" .. n_0 .. " in 4 hours at 5 min)")
check(n_3 < n_0 * 0.6, "firewall level 3: fewer attacks (" .. n_3 .. ")")

fresh({ enabled = true, attack_minutes = 5, safe_minutes = 0 })
math.randomseed(9)
local kinds = {}
for _ = 1, 4 * 7200 do
  attack.tick(0.5)
  if attack.attack then kinds[attack.attack.kind] = true; attack.defend(false) end
end
check(kinds.ransomware and kinds.ddos and kinds.breach and kinds.cryptojack, "all four kinds happen")
check((events.scan or 0) > 0, "with scans before some of them (" .. (events.scan or 0) .. ")")

fresh({ enabled = true, attack_minutes = 5, safe_minutes = 0, kind_ddos = false, kind_breach = false, kind_cryptojack = false })
math.randomseed(10)
kinds = {}
for _ = 1, 7200 do
  attack.tick(0.5)
  if attack.attack then kinds[attack.attack.kind] = true; attack.defend(false) end
end
check(kinds.ransomware and not kinds.ddos and not kinds.breach, "kinds can be switched off")

-- Save and load -------------------------------------------------------------------------------------------------
fresh()
attack.firewall = 2
a = attack.start("cryptojack", 2, "test")
run(20)
local snap = attack.snapshot()
check(snap.firewall == 2 and snap.attack.kind == "cryptojack" and #snap.attack.racks == 3, "saved with kind, racks, firewall")
attack.reset(); marked = {}
check(attack.restore(snap) == 3 and nmarked("hijack") == 3 and attack.firewall == 2, "loaded again")
attack.calm()
fresh()
a = attack.start("breach", 1, "test")
run(100)
snap = attack.snapshot()
attack.reset()
attack.restore(snap)
check(attack.attack.kind == "breach" and math.abs(attack.attack.upload - snap.attack.upload) < 0.2, "the upload is kept")

-- The defence games ---------------------------------------------------------------------------------------------

local r = math.random

-- A player: clicks a bad packet after about `react` seconds, a good one now and then by mistake.
local function play(g, react, mistake)
  local p_hit = 0.05 / react
  for _ = 1, 20 * 300 do
    g:update(0.05)
    if g.stage == "done" then break end
    if g.stage == "play" then
      for i = 1, minigame.PORTS do
        local pk = g.ports[i]
        if pk and pk.bad and r() < p_hit then g:click(i) end
        if pk and not pk.bad and r() < mistake then g:click(i) end
      end
    elseif g.stage == "trace" then
      for k = g.seq_at + 1, #g.seq do g:click(g.seq[k]) end
    elseif g.stage == "probe" and r() < 0.05 / react then
      -- probe a port that fits every hint so far
      local fits = {}
      for i = 1, minigame.PORTS do
        if not g.hints[i] then
          local ok = true
          for j, h in pairs(g.hints) do if minigame.steps(i, j) ~= h then ok = false end end
          if ok then fits[#fits + 1] = i end
        end
      end
      g:click(fits[math.min(#fits, math.floor(r() * #fits) + 1)])
    end
  end
  return g
end

math.randomseed(11)
local g = play(minigame.new("firewall", 2, "normal", r), 0.6, 0)
check(g.result == "won" and g.traced, "firewall: a good player wins and traces")
g = play(minigame.new("firewall", 2, "normal", r), 1000, 0)
check(g.result == "lost", "firewall: doing nothing loses")

for _, kind in ipairs({ "firewall", "ipfilter", "processes" }) do
  local spam = 0
  for k = 1, 50 do
    math.randomseed(200 + k)
    if play(minigame.new(kind, 1, "normal", r), 0.05, 1).result == "lost" then spam = spam + 1 end
  end
  check(spam >= 40, kind .. ": clicking everything blindly loses (" .. spam .. " of 50)")
end

g = minigame.new("ipfilter", 2, "normal", r)
for _ = 1, 200 do g:update(0.05) end
local good, bad = 0, 0
for i = 1, minigame.PORTS do
  local p = g.ports[i]
  if p then
    local mine = p.label:sub(1, #g.subnet + 1) == g.subnet .. "."
    if p.bad == mine then good = good + 1 else bad = bad + 1 end
  end
end
check(good > 0 and bad == 0, "ipfilter: exactly the botnet's packets carry its subnet (" .. g.subnet .. ")")

g = minigame.new("processes", 1, "normal", r)
for _ = 1, 400 do g:update(0.05) end
check(g.result == "lost", "processes: miners left alone drive the load to 100 %")
for _, n in ipairs(minigame.MINERS) do for _, m in ipairs(minigame.SERVICES) do assert(n ~= m) end end
check(true, "no miner has the name of a real service")

g = minigame.new("backdoor", 3, "normal", function() return 0.5 end)
g.stage = "probe"
g:click(1); g:click(2); g:click(3)
check(g.moved and next(g.hints) == nil, "backdoor: level 3 moves the door after the 3rd probe")

-- Win rates per game, level and reaction time
for _, kind in ipairs({ "firewall", "ipfilter", "processes", "backdoor" }) do
  for _, react in ipairs({ 1.0, 1.5 }) do
    local line = {}
    for lvl = 1, 3 do
      local wins = 0
      for k = 1, 200 do
        math.randomseed(1000 * lvl + k)
        if play(minigame.new(kind, lvl, "normal", r), react, 0.002).result == "won" then wins = wins + 1 end
      end
      line[#line + 1] = string.format("L%d %3d %%", lvl, wins // 2)
      if react == 1.0 and lvl == 1 then check(wins >= 120, kind .. " level 1 can be won (" .. wins // 2 .. " %)") end
    end
    print(string.format("    %-9s reaction %.1f s: %s", kind, react, table.concat(line, "  ")))
  end
end

print("all tests passed")
