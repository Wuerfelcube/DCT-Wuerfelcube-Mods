-- The defence games on the security terminal, without any engine calls (screen.lua draws them, tests/sim.lua plays
-- them). All of them run on a board of 24 ports (6 x 4).
--
--   firewall   (ransomware) Red attack packets arrive: click them before their time runs out, leave the blue
--              customers alone. Then the trace: the hackers' route flashes, click it in the same order to get the
--              stolen money back.
--   ipfilter   (DDoS) Every packet looks the same, only its address differs. Click the ones from the botnet's
--              subnet shown at the top, let the others through.
--   processes  (crypto mining) Processes start on the servers. Kill the miners (odd names such as svch0st.exe), keep
--              the real services. Miners stay until killed and drive the CPU load up.
--   backdoor   (data theft, and the port scan before an attack) Find the hidden backdoor. Every port you probe shows
--              how many steps away it is. Few probes, and the upload runs.
local M = {}
M.__index = M

M.COLS, M.ROWS = 6, 4
M.PORTS = M.COLS * M.ROWS

M.MINERS = { "svch0st.exe", "xmrig", "kworker-x", "cr0nd", "systemd-u", "lsass32.exe", "minerd", "ngnix", "sshd2",
             "explorer32", "dbus-dae", "c0inhive" }
M.SERVICES = { "svchost.exe", "nginx", "postgres", "sshd", "cron", "systemd", "backup.sh", "redis", "python3",
               "dockerd", "lsass.exe", "java", "dbus-daemon", "explorer.exe" }

local D = { easy = 0.75, normal = 1, hard = 1.3 }

-- kind: "firewall", "ipfilter", "processes", "backdoor"; strength 1..3; difficulty: "easy", "normal", "hard";
-- rnd: function() -> 0..1; bonus: firewall level 0..3 (an easier start)
function M.new(kind, strength, difficulty, rnd, bonus)
  strength = math.max(1, math.min(3, math.floor(tonumber(strength) or 1)))
  local d = D[difficulty] or 1
  bonus = math.max(0, math.min(3, math.floor(tonumber(bonus) or 0)))
  local g = setmetatable({
    kind = kind, rnd = rnd or math.random, strength = strength, d = d,
    stage = "connect", t = 0, stage_t = 0,
    ports = {},                   -- i -> packet { bad = true/false, life, left, label }
    flash = {},                   -- i -> { kind, left }
    hints = {},                   -- backdoor: i -> steps
    meter = 25 - 5 * bonus,       -- intrusion, load or upload, 0..100
    blocked = 0, target = 1,
    result = nil,                 -- "won", "lost", "aborted"
    traced = false,
    events = {},                  -- for sounds and messages; screen.lua empties it
    seq = {}, seq_at = 0,
  }, M)
  if kind == "ipfilter" then
    g.target = math.floor((6 + 3 * strength) * d + 0.5)
    g.spawn_every = math.max(0.5, (1.4 - 0.15 * strength) / d)
    g.bad_life = math.max(2, (4.2 - 0.5 * strength) / d)
    g.good_life, g.bad_share = 3.5, 0.5
    local a, b = 20 + math.floor(g.rnd() * 200), math.floor(g.rnd() * 240)
    g.subnet = a .. "." .. b
    g.lookalikes = { (a + 1) .. "." .. b, a .. "." .. (b + 10), b .. "." .. a, a .. "." .. (b + 1) }
  elseif kind == "processes" then
    g.target = math.floor((5 + 3 * strength) * d + 0.5)
    g.spawn_every = math.max(0.6, (1.5 - 0.15 * strength) / d)
    g.good_life, g.bad_share = 3.2, 0.45
    g.load_rate = (1.6 + 0.6 * strength) * d    -- % per s per running miner
    g.meter = 15 - 5 * bonus
  elseif kind == "backdoor" then
    g.door = math.floor(g.rnd() * M.PORTS) + 1
    g.probes = math.max(3, 6 - strength + ((d < 0.9) and 1 or 0) - ((d > 1.1) and 1 or 0) + ((bonus >= 2) and 1 or 0))
    g.used = 0
    g.time = (40 - 4 * strength) / d
    g.moves = (strength >= 3) and 1 or 0       -- professionals move the backdoor once
    g.meter = 0
  else
    g.kind = "firewall"
    g.target = math.floor((8 + 4 * strength) * d + 0.5)
    g.spawn_every = math.max(0.35, (1.05 - 0.15 * strength) / d)
    g.bad_life = math.max(1.1, (2.9 - 0.4 * strength) / d)
    g.good_life, g.bad_share = 2.6, 0.6
    g.trace_len = 3 + strength + ((d > 1.1) and 1 or 0)
  end
  g.meter = math.max(0, g.meter)
  g.next_spawn = 0.4
  return g
end

local function event(g, e) g.events[#g.events + 1] = e end

local function pick(g, list)
  return list[math.min(#list, math.floor(g.rnd() * #list) + 1)]
end

local function ip(g, prefix)
  return prefix .. "." .. math.floor(g.rnd() * 250) .. "." .. math.floor(g.rnd() * 250)
end

local function spawn(g)
  local free = {}
  for i = 1, M.PORTS do if not g.ports[i] and not g.flash[i] then free[#free + 1] = i end end
  if #free == 0 then return end
  local i = pick(g, free)
  local bad = g.rnd() < g.bad_share
  local p = { bad = bad }
  if g.kind == "firewall" then
    p.life = bad and g.bad_life * (0.85 + 0.3 * g.rnd()) or g.good_life
  elseif g.kind == "ipfilter" then
    p.life = bad and g.bad_life * (0.85 + 0.3 * g.rnd()) or g.good_life
    if bad then
      p.label = ip(g, g.subnet)
    else
      local other = g.rnd() < 0.5 and pick(g, g.lookalikes)
        or (math.floor(g.rnd() * 220) + 20) .. "." .. math.floor(g.rnd() * 250)
      if other == g.subnet then other = g.lookalikes[1] end
      p.label = ip(g, other)
    end
  elseif g.kind == "processes" then
    p.life = (not bad) and g.good_life * (0.8 + 0.4 * g.rnd()) or nil
    p.label = bad and pick(g, M.MINERS) or pick(g, M.SERVICES)
  end
  p.left = p.life
  g.ports[i] = p
end

local function set_stage(g, s)
  g.stage, g.stage_t = s, 0
  event(g, "stage_" .. s)
end

local function finish(g, result)
  g.result = result
  g.ports = {}
  set_stage(g, "done")
end

local function start_trace(g)
  g.ports = {}
  g.seq, g.seq_at = {}, 0
  local last = nil
  for _ = 1, g.trace_len do
    local i
    repeat i = math.floor(g.rnd() * M.PORTS) + 1 until i ~= last and i <= M.PORTS
    g.seq[#g.seq + 1] = i
    last = i
  end
  set_stage(g, "trace_show")
end

local SHOW_ON, SHOW_GAP = 0.65, 0.25
M.TRACE_TIME = 10

local function steps(a, b)
  local ax, ay = (a - 1) % M.COLS, (a - 1) // M.COLS
  local bx, by = (b - 1) % M.COLS, (b - 1) // M.COLS
  return math.abs(ax - bx) + math.abs(ay - by)
end
M.steps = steps

function M:update(dt)
  if self.stage == "done" then return end
  self.t = self.t + dt
  self.stage_t = self.stage_t + dt
  for i, f in pairs(self.flash) do
    f.left = f.left - dt
    if f.left <= 0 then self.flash[i] = nil end
  end

  if self.stage == "connect" then
    if self.stage_t >= 3 then set_stage(self, self.kind == "backdoor" and "probe" or "play") end
  elseif self.stage == "play" then
    self.next_spawn = self.next_spawn - dt
    while self.next_spawn <= 0 do
      spawn(self)
      self.next_spawn = self.next_spawn + self.spawn_every * (1 - 0.3 * self.blocked / self.target)
    end
    local miners = 0
    for i, p in pairs(self.ports) do
      if p.life then
        p.left = p.left - dt
        if p.left <= 0 then
          self.ports[i] = nil
          if p.bad then
            self.meter = self.meter + 10
            self.flash[i] = { kind = "miss", left = 0.5 }
            event(self, "miss")
          end
        end
      elseif p.bad then
        miners = miners + 1
      end
    end
    if self.kind == "processes" then self.meter = self.meter + miners * self.load_rate * dt end
    if self.meter >= 100 then self.meter = 100; finish(self, "lost") end
  elseif self.stage == "probe" then
    self.meter = math.min(100, self.stage_t / self.time * 100)
    if self.meter >= 100 then finish(self, "lost") end
  elseif self.stage == "trace_show" then
    local step = SHOW_ON + SHOW_GAP
    local n = math.floor(self.stage_t / step) + 1
    local within = self.stage_t - (n - 1) * step
    if n <= #self.seq and within < SHOW_ON then
      local f = self.flash[self.seq[n]]
      if not f or f.kind ~= "show" then
        self.flash[self.seq[n]] = { kind = "show", left = SHOW_ON - within }
        event(self, "show")
      end
    end
    if n > #self.seq then set_stage(self, "trace") end
  elseif self.stage == "trace" then
    if self.stage_t >= M.TRACE_TIME then finish(self, "won") end   -- fended off, but not traced
  end
end

-- The player clicked port i.
function M:click(i)
  if i < 1 or i > M.PORTS then return end
  if self.stage == "play" then
    local p = self.ports[i]
    if not p then return end
    self.ports[i] = nil
    if p.bad then
      self.blocked = self.blocked + 1
      self.meter = math.max(0, self.meter - (self.kind == "processes" and 4 or 2))
      self.flash[i] = { kind = "hit", left = 0.35 }
      event(self, "hit")
      if self.blocked >= self.target then
        event(self, "goal")
        if self.kind == "firewall" then start_trace(self) else finish(self, "won") end
      end
    else
      self.meter = self.meter + 25
      self.flash[i] = { kind = "wrong", left = 0.6 }
      event(self, "wrong")
      if self.meter >= 100 then self.meter = 100; finish(self, "lost") end
    end
  elseif self.stage == "probe" then
    if self.hints[i] then return end
    self.used = self.used + 1
    if i == self.door then
      event(self, "goal")
      finish(self, "won")
      self.flash[i] = { kind = "ok", left = 3 }
      return
    end
    self.hints[i] = steps(i, self.door)
    event(self, "probe")
    if self.moves > 0 and self.used == 3 then
      -- the hackers notice and move the backdoor one step
      self.moves = 0
      local x, y = (self.door - 1) % M.COLS, (self.door - 1) // M.COLS
      local options = {}
      for _, dxy in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local nx, ny = x + dxy[1], y + dxy[2]
        local j = ny * M.COLS + nx + 1
        if nx >= 0 and nx < M.COLS and ny >= 0 and ny < M.ROWS and not self.hints[j] then options[#options + 1] = j end
      end
      if #options > 0 then
        self.door = pick(self, options)
        self.hints = {}
        self.moved = true
        event(self, "moved")
      end
    end
    if self.used >= self.probes then
      finish(self, "lost")
      self.flash[self.door] = { kind = "show", left = 3 }   -- where it was
    end
  elseif self.stage == "trace" then
    local want = self.seq[self.seq_at + 1]
    if i == want then
      self.seq_at = self.seq_at + 1
      self.flash[i] = { kind = "ok", left = 0.3 }
      event(self, "hit")
      if self.seq_at >= #self.seq then
        self.traced = true
        finish(self, "won")
      end
    else
      self.flash[i] = { kind = "wrong", left = 0.6 }
      event(self, "wrong")
      finish(self, "won")      -- fended off, but not traced
    end
  end
end

function M:abort()
  if self.stage ~= "done" then finish(self, "aborted") end
end

-- What a port shows: a look ("attack", "customer", "packet", "hit", "miss", "wrong", "show", "ok", "near", "mid",
-- "far" or nil), how much time it has left (0..1, 0 for no bar) and its label (nil: by the look).
function M:port(i)
  local f = self.flash[i]
  if f then return f.kind, 0, nil end
  local h = self.hints[i]
  if h then return (h <= 1 and "near") or (h <= 3 and "mid") or "far", 0, tostring(h) end
  local p = self.ports[i]
  if p then
    if self.kind == "firewall" then return p.bad and "attack" or "customer", math.max(0, p.left / p.life), nil end
    if self.kind == "ipfilter" then return "packet", math.max(0, p.left / p.life), p.label end
    return "packet", 0, p.label
  end
  return nil, 0, nil
end

-- Seconds left in the stage, for the clock on the screen.
function M:time_left()
  if self.stage == "connect" then return math.max(0, 3 - self.stage_t) end
  if self.stage == "trace" then return math.max(0, M.TRACE_TIME - self.stage_t) end
  if self.stage == "probe" then return math.max(0, self.time - self.stage_t) end
  return nil
end

-- The second bar: share 0..1, its numbers, and true while it shows the trace.
function M:progress()
  if self.kind == "backdoor" then
    local left = self.probes - self.used
    return left / self.probes, left .. " / " .. self.probes, false
  end
  if #self.seq > 0 then
    return self.seq_at / #self.seq, self.seq_at .. " / " .. #self.seq, true
  end
  return self.blocked / self.target, self.blocked .. " / " .. self.target, false
end

return M
