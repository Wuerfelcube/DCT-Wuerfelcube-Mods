-- The rules of the hacker attacks. No engine calls here: main.lua hands in `env` (the game) and `view` (how it
-- looks), so the rules can be tested outside the game (tests/sim.lua).
--
-- Four kinds of attack, one at a time:
--   ransomware  racks are locked (off), more every minute, money flows to the hackers. Defence game: firewall.
--   ddos        waves of traffic knock a share of the racks out for a few seconds, customers pay less. Game: IP filter.
--   breach      data flows out of two racks; at 100 % the company pays a fine for the leak. Game: find the backdoor.
--   cryptojack  racks keep running but mine for the hackers: power costs, heat, sometimes a fire (with Server Fire).
--               Game: kill the processes.
-- Before an attack a port scan can warn the player: closing the hole at the terminal in time stops the attack.
-- The firewall of the company can be upgraded: fewer and weaker attacks, an easier start in the games.
local M = {
  attack = nil,   -- the running attack, or nil
  scan = nil,     -- a warning before an attack: { kind, strength, ends_at }
  firewall = 0,   -- upgrade level 0..3
  now = 0,        -- seconds of play since the mod started
  next_check = 0,
  safe_until = 0, -- no new attack or scan before this
}

M.CHECK = 10       -- s between rolls for a new attack
M.STEAL_EVERY = 5  -- s between two withdrawals of money
M.KINDS = { "ransomware", "ddos", "breach", "cryptojack" }
M.GAME = { ransomware = "firewall", ddos = "ipfilter", breach = "backdoor", cryptojack = "processes" }
M.FIREWALL_PRICES = { 50000, 150000, 400000 }
M.MAX_FIREWALL = 3

-- Filled by main.lua (or the test):
-- env: racks(), rack_valid(rack), rack_key(rack), pos(rack) -> x, y, z, is_on(rack), set_on(rack, on),
--      steal(amount, category) -> amount really taken, pay(amount) -> true when paid, refund(amount),
--      ignite(rack) -> true when a fire started (optional), random()
M.env = nil
-- view: mark(rack, style or nil) with style "lock", "hijack", "source", "wave"; changed() after any change
M.view = nil
M.cfg = nil
M.emit = function() end      -- emit(event, ...)
M.changed = function() end   -- something worth saving changed

local function rnd() return (M.env.random or math.random)() end
local function wild() return math.max(0, math.min(1, (tonumber(M.cfg.randomness) or 50) / 100)) end
local function num(k, def) return tonumber(M.cfg[k]) or def end

local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

-- Racks the attack holds: locked ones (ransomware) or hijacked ones (cryptojack).
function M.count()
  local a = M.attack
  if not a then return 0 end
  return count(a.racks)
end

-- What paying the hackers off costs, 0 when the kind can't be paid off.
function M.pay_cost()
  local a = M.attack
  if not a then return 0 end
  if a.kind == "ransomware" then return math.floor(num("ransom", 60000) * a.strength) end
  if a.kind == "ddos" then return math.floor(num("ransom", 60000) * a.strength * 0.5) end   -- an anti-DDoS service
  return 0
end

-- Holds a rack for the attack. Ransomware switches it off, the others leave it running.
local function take(a, rack)
  local env = M.env
  local k = env.rack_key(rack)
  if a.racks[k] then return false end
  local lock = a.kind == "ransomware" and M.cfg.switch_off ~= false
  a.racks[k] = { rack = rack, was_on = env.is_on(rack), lock = lock }
  if lock and env.is_on(rack) then env.set_on(rack, false) end
  M.view.mark(rack, lock and "lock" or (a.kind == "breach" and "source" or "hijack"))
  return true
end

local function release_wave(a)
  local env = M.env
  for _, w in pairs(a.wave or {}) do
    if env.rack_valid(w.rack) then
      if w.was_on and not env.is_on(w.rack) then env.set_on(w.rack, true) end
      if not a.racks[env.rack_key(w.rack)] then M.view.mark(w.rack, nil) end
    end
  end
  a.wave = {}
end

local function release_all(a)
  local env = M.env
  release_wave(a)
  for _, l in pairs(a.racks) do
    if env.rack_valid(l.rack) then
      if l.lock and l.was_on and not env.is_on(l.rack) then env.set_on(l.rack, true) end
      M.view.mark(l.rack, nil)
    end
  end
  a.racks = {}
end

-- Racks the attack can still take, nearest to the ones it has first (the hackers move through the network).
-- At the start: running racks at random.
local function pick(a, n)
  local env = M.env
  local free = {}
  for _, rack in ipairs(env.racks()) do
    if env.rack_valid(rack) and not a.racks[env.rack_key(rack)] then free[#free + 1] = rack end
  end
  local got = 0
  if next(a.racks) == nil then
    local running = {}
    for _, r in ipairs(free) do if env.is_on(r) then running[#running + 1] = r end end
    local pool = #running > 0 and running or free
    while got < n and #pool > 0 do
      local i = math.min(#pool, math.floor(rnd() * #pool) + 1)
      take(a, table.remove(pool, i))
      got = got + 1
    end
    return got
  end
  for _ = 1, n do
    if #free == 0 then break end
    local best_d, best_i = math.huge, 1
    for i, r in ipairs(free) do
      local x, y, z = env.pos(r)
      for _, l in pairs(a.racks) do
        if env.rack_valid(l.rack) then
          local lx, ly, lz = env.pos(l.rack)
          local d = (x - lx) ^ 2 + (y - ly) ^ 2 + (z - lz) ^ 2
          if d < best_d then best_d, best_i = d, i end
        end
      end
    end
    take(a, table.remove(free, best_i))
    got = got + 1
  end
  return got
end

local function spread_seconds(a)
  return num("spread_seconds", 60) / (0.75 + 0.25 * a.strength) * a.temper
end

local function any_rack()
  for _, r in ipairs(M.env.racks()) do if M.env.rack_valid(r) then return true end end
  return false
end

local function enabled_kinds()
  local out = {}
  local weights = { ransomware = 35, ddos = 25, breach = 20, cryptojack = 20 }
  for _, k in ipairs(M.KINDS) do
    if M.cfg["kind_" .. k] ~= false then out[#out + 1] = { kind = k, w = weights[k] } end
  end
  return out
end

local function roll_kind()
  local list = enabled_kinds()
  local total = 0
  for _, e in ipairs(list) do total = total + e.w end
  if total <= 0 then return nil end
  local x = rnd() * total
  for _, e in ipairs(list) do
    x = x - e.w
    if x <= 0 then return e.kind end
  end
  return list[#list].kind
end

-- How strong a new attack is: more racks, stronger hackers; a better firewall keeps the strong ones out.
local function roll_strength()
  local n = 0
  for _, r in ipairs(M.env.racks()) do if M.env.rack_valid(r) then n = n + 1 end end
  local s = (n >= 60) and 3 or ((n >= 20) and 2 or 1)
  local w = wild()
  local x = rnd()
  if x < 0.3 * w then s = s - 1 elseif x > 1 - 0.3 * w then s = s + 1 end
  s = s - math.floor(M.firewall / 2)
  return math.max(1, math.min(3, s))
end

-- A new attack. kind: one of M.KINDS; strength 1 (script kiddies) .. 3 (professionals). Returns the attack or nil.
function M.start(kind, strength, why)
  if M.attack or not any_rack() then return nil end
  kind = M.GAME[kind] and kind or "ransomware"
  strength = math.max(1, math.min(3, math.floor(tonumber(strength) or 1)))
  M.scan = nil
  local a = {
    kind = kind, strength = strength, why = why or "started", started = M.now,
    racks = {}, wave = {}, stolen = 0, owed = 0, said = {}, upload = 0,
    temper = math.max(0.5, 1 + wild() * 0.5 * (rnd() * 2 - 1)),
    lock_until = -1, fails = 0,
  }
  a.next_spread = M.now + spread_seconds(a)
  a.next_wave = M.now + 3
  a.ends_at = M.now + num("give_up_minutes", 15) * 60
  M.attack = a
  local n = 0
  if kind == "ransomware" or kind == "cryptojack" then
    n = pick(a, math.max(1, math.floor(num("start_racks", 2) * (0.5 + 0.5 * strength) + 0.5)))
  elseif kind == "breach" then
    n = pick(a, 2)
  end
  M.emit("attack", a, n)
  M.view.changed()
  M.changed()
  return a
end

-- A port scan: the attack comes in warn_seconds unless the player closes the hole at the terminal.
function M.start_scan(kind, strength)
  if M.attack or M.scan or not any_rack() then return nil end
  M.scan = { kind = kind or roll_kind() or "ransomware", strength = strength or roll_strength(),
             ends_at = M.now + num("warn_seconds", 90) }
  M.emit("scan", M.scan, math.floor(num("warn_seconds", 90)))
  M.view.changed()
  return M.scan
end

-- The player closed the hole in time (won the backdoor game during a scan).
function M.patch()
  if not M.scan then return false end
  M.scan = nil
  M.safe_until = M.now + num("safe_minutes", 10) * 60
  M.emit("patched")
  M.view.changed()
  return true
end

local function finish(event, ...)
  local a = M.attack
  if not a then return end
  release_all(a)
  M.attack = nil
  M.safe_until = M.now + num("safe_minutes", 10) * 60
  M.emit(event, a, ...)
  M.view.changed()
  M.changed()
end

-- The player won the game. traced: the hackers were traced back too, the stolen money comes back.
function M.defend(traced)
  local a = M.attack
  if not a then return false end
  local back = 0
  if traced and a.stolen > 0 then
    back = a.stolen
    M.env.refund(back)
  end
  finish("defended", traced and true or false, back)
  return true
end

-- A big wave of a DDoS: share of the racks off for wave_seconds.
local function wave(a, share)
  local env = M.env
  release_wave(a)
  local list = {}
  for _, r in ipairs(env.racks()) do
    if env.rack_valid(r) and env.is_on(r) and not a.racks[env.rack_key(r)] then list[#list + 1] = r end
  end
  local n = math.min(#list, math.max(1, math.floor(#list * share + 0.5)))
  for _ = 1, n do
    local i = math.min(#list, math.floor(rnd() * #list) + 1)
    local r = table.remove(list, i)
    local off = M.cfg.switch_off ~= false
    a.wave[env.rack_key(r)] = { rack = r, was_on = off }
    if off then env.set_on(r, false) end
    M.view.mark(r, "wave")
  end
  a.wave_until = M.now + num("wave_seconds", 12)
  return n
end

local function wave_share(a) return 0.1 + 0.07 * a.strength end

-- The player lost the game: the terminal is locked for a while and the attack gets worse.
function M.fail()
  local a = M.attack
  if not a then return false end
  a.fails = a.fails + 1
  local lockout = num("lockout_seconds", 20)
  a.lock_until = M.now + lockout
  local n = 0
  if a.kind == "ransomware" or a.kind == "cryptojack" then
    n = pick(a, math.floor(num("fail_spread", 2)))
  elseif a.kind == "ddos" then
    n = wave(a, wave_share(a) * 2)
  elseif a.kind == "breach" then
    a.upload = math.min(99, a.upload + 20)
    n = 20
  end
  M.emit("failed", a, n, math.floor(lockout))
  M.view.changed()
  M.changed()
  return true
end

-- Lost the backdoor game during a scan: the attack starts at once.
function M.scan_failed()
  local s = M.scan
  if not s then return nil end
  M.scan = nil
  return M.start(s.kind, s.strength, "scan")
end

-- Seconds until the terminal can be used again after a lost round, 0 when it can.
function M.locked_for()
  local a = M.attack
  if not a then return 0 end
  return math.max(0, a.lock_until - M.now)
end

function M.pay_off()
  local a = M.attack
  if not a then return false end
  local cost = M.pay_cost()
  if cost <= 0 then return false end
  if not M.env.pay(cost) then
    M.emit("no_money", a, cost)
    return false
  end
  finish("paid_off", cost)
  return true
end

-- Next firewall level: price, or nil at the top.
function M.firewall_price()
  if M.firewall >= M.MAX_FIREWALL then return nil end
  return M.FIREWALL_PRICES[M.firewall + 1]
end

function M.buy_firewall()
  local price = M.firewall_price()
  if not price then return false end
  if not M.env.pay(price) then M.emit("no_money_firewall", nil, price); return false end
  M.firewall = M.firewall + 1
  M.emit("firewall", nil, M.firewall)
  M.changed()
  return true
end

-- Test key and emergency switch.
function M.calm()
  local had = M.attack ~= nil or M.scan ~= nil
  M.scan = nil
  if M.attack then finish("calmed") else M.view.changed() end
  return had
end

function M.reset()
  M.attack, M.scan, M.next_check, M.safe_until = nil, nil, M.now + M.CHECK, 0
  M.firewall = 0
end

local function steal(a, per_minute, category, dt)
  a.owed = a.owed + per_minute / 60 * dt
  a.steal_t = (a.steal_t or 0) + dt
  if a.steal_t >= M.STEAL_EVERY then
    a.steal_t = 0
    local want = math.floor(a.owed)
    if want > 0 then
      local took = M.env.steal(want, category) or 0
      a.stolen = a.stolen + took
      a.owed = a.owed - want
    end
  end
end

local function tick_attack(a, dt)
  local env = M.env
  -- Racks it holds: locked ones stay off; demolished ones are forgotten.
  for k, l in pairs(a.racks) do
    if not env.rack_valid(l.rack) then
      a.racks[k] = nil
    elseif l.lock and env.is_on(l.rack) then
      env.set_on(l.rack, false)
      if M.now - (a.said.on or -1e9) > 15 then a.said.on = M.now; M.emit("still_locked", a) end
    end
  end
  local per = num("steal_per_minute", 2000) * a.strength
  if a.kind == "ransomware" then
    steal(a, per * count(a.racks), "other", dt)
  elseif a.kind == "cryptojack" then
    steal(a, per * 0.75 * count(a.racks), "power", dt)
    -- hot racks: now and then one catches fire (with Server Fire)
    if env.ignite and M.cfg.fires ~= false then
      local chance = num("fire_chance", 4) / 100 / 60 * dt
      for _, l in pairs(a.racks) do
        if rnd() < chance and env.ignite(l.rack) then M.emit("fire", a) end
      end
    end
  elseif a.kind == "ddos" then
    steal(a, per * 3, "sales", dt)
    for k, w in pairs(a.wave) do
      if w.was_on and env.rack_valid(w.rack) and env.is_on(w.rack) and M.now < (a.wave_until or 0) then env.set_on(w.rack, false) end
      if not env.rack_valid(w.rack) then a.wave[k] = nil end
    end
    if next(a.wave) and M.now >= (a.wave_until or 0) then release_wave(a) end
    if M.now >= a.next_wave then
      a.next_wave = M.now + num("wave_every", 30) * a.temper
      local n = wave(a, wave_share(a))
      if n > 0 then M.emit("wave", a, n) end
    end
  elseif a.kind == "breach" then
    local before = a.upload
    a.upload = math.min(100, a.upload + 100 / (num("upload_minutes", 5) * 60) * (0.7 + 0.3 * a.strength) * dt)
    for _, mark in ipairs({ 50, 80 }) do
      if before < mark and a.upload >= mark then M.emit("upload", a, mark) end
    end
    if a.upload >= 100 then
      local fine = math.floor(num("breach_fine", 150000) * a.strength)
      local paid = env.steal(fine, "other") or 0
      finish("leaked", paid)
      return
    end
  end
  -- More racks.
  if (a.kind == "ransomware" or a.kind == "cryptojack") and M.now >= a.next_spread then
    a.next_spread = M.now + spread_seconds(a)
    if M.count() < num("max_racks", 20) then
      local n = pick(a, 1)
      if n > 0 then M.emit("spread", a, M.count()); M.view.changed(); M.changed() end
    end
  end
  if (a.kind ~= "ddos") and next(a.racks) == nil and M.now - a.started > 1 then
    finish("nothing_left")       -- every rack it held was demolished
  elseif M.now >= a.ends_at then
    finish("left", a.stolen)
  elseif not a.said.half and M.now - a.started >= 30 then
    a.said.half = true
    M.emit("reminder", a)
  end
end

function M.tick(dt)
  M.now = M.now + dt
  if M.attack then tick_attack(M.attack, dt) end

  local s = M.scan
  if s and M.now >= s.ends_at then
    M.scan = nil
    M.start(s.kind, s.strength, "scan")
  end

  if M.now >= M.next_check then
    M.next_check = M.now + M.CHECK
    local minutes = num("attack_minutes", 40) * (1 + 0.4 * M.firewall)
    if not M.attack and not M.scan and M.cfg.enabled and M.now >= M.safe_until
      and rnd() < M.CHECK / (minutes * 60) then
      local kind = roll_kind()
      if kind then
        -- the firewall sees a scan before most attacks; a better one before more
        local warn = M.cfg.warnings ~= false and rnd() < 0.5 + 0.15 * M.firewall
        if warn then M.start_scan(kind, roll_strength()) else M.start(kind, roll_strength(), "started") end
      end
    end
  end
end

-- For the save.
function M.snapshot()
  local out = { firewall = M.firewall }
  local a = M.attack
  if a then
    local racks = {}
    for k, l in pairs(a.racks) do racks[#racks + 1] = { key = k, was_on = l.was_on } end
    table.sort(racks, function(x, y) return x.key < y.key end)
    out.attack = { kind = a.kind, strength = a.strength, stolen = a.stolen, temper = a.temper, fails = a.fails,
      upload = math.floor(a.upload * 10) / 10, elapsed = math.floor(M.now - a.started),
      left = math.floor(a.ends_at - M.now), racks = racks }
  end
  return out
end

-- After loading. Returns how many racks the attack holds again (or 1 for an attack that holds none).
function M.restore(s)
  if type(s) ~= "table" then return 0 end
  M.firewall = math.max(0, math.min(M.MAX_FIREWALL, math.floor(tonumber(s.firewall) or 0)))
  local sa = s.attack
  if type(sa) ~= "table" or M.attack then return 0 end
  local env = M.env
  local by_key = {}
  for _, r in ipairs(env.racks()) do if env.rack_valid(r) then by_key[env.rack_key(r)] = r end end
  local kind = M.GAME[sa.kind] and sa.kind or "ransomware"
  local a = {
    kind = kind, strength = math.max(1, math.min(3, math.floor(tonumber(sa.strength) or 1))), why = "restored",
    started = M.now - (tonumber(sa.elapsed) or 0), racks = {}, wave = {}, stolen = tonumber(sa.stolen) or 0, owed = 0,
    said = { half = true }, upload = tonumber(sa.upload) or 0,
    temper = tonumber(sa.temper) or 1, lock_until = -1, fails = tonumber(sa.fails) or 0,
  }
  a.ends_at = M.now + math.max(60, tonumber(sa.left) or 300)
  a.next_spread = M.now + spread_seconds(a)
  a.next_wave = M.now + 10
  M.attack = a
  for _, l in ipairs(type(sa.racks) == "table" and sa.racks or {}) do
    local rack = by_key[l.key]
    if rack then
      take(a, rack)
      a.racks[l.key].was_on = l.was_on == true
    end
  end
  if kind ~= "ddos" and next(a.racks) == nil then M.attack = nil; return 0 end
  M.view.changed()
  return math.max(1, count(a.racks))
end

return M
