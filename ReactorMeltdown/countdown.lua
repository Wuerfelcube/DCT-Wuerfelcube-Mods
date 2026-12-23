-- The countdown to the meltdown in the banner. It counts down by itself, one second per second, and only follows the
-- measured heating when that is clearly different, so that the number does not jump up and down.
-- Time comes from the caller (seconds since the mod started), not os.clock: in the game that is CPU time.
local M = {}

local WINDOW = 10      -- s of heat samples for a guest's estimate
local MIN_SPAN = 6     -- s of samples before a guest's estimate counts
local JUMP = 5         -- s: with 30 % (down) or 50 % (up), the size of a change the countdown jumps for
local UP_AFTER = 4     -- s the core must heat clearly slower before the countdown is moved up
local DOWN_AFTER = 1.5 -- s the core must heat clearly faster before the countdown jumps down
local SMOOTH = 4       -- s: the host's exact heating is averaged over about this long
local SETTLE = 2       -- s of heating before the first number is shown

local state = {}       -- key -> { samples, shown, at, up }

-- How fast the heat rises, in % per second, by a straight line through the samples.
local function slope(s)
  local n = #s
  if n < 2 or s[n].t - s[1].t < MIN_SPAN then return nil end
  local mt, mh = 0, 0
  for _, p in ipairs(s) do mt, mh = mt + p.t, mh + p.h end
  mt, mh = mt / n, mh / n
  local num, den = 0, 0
  for _, p in ipairs(s) do num = num + (p.t - mt) * (p.h - mh); den = den + (p.t - mt) ^ 2 end
  return den > 0 and num / den or nil
end

-- now: seconds; heat: 0..100; rate: the exact % per second if known (host), else nil (guest).
-- Returns whole seconds to the meltdown, or nil when the core is not heating.
function M.update(key, now, heat, rate)
  local st = state[key]
  if not st or now - (st.at or now) > 5 then st = { samples = {} }; state[key] = st end
  local dt = st.at and (now - st.at) or 0
  st.at = now
  local s = st.samples
  s[#s + 1] = { t = now, h = heat }
  while #s > 1 and now - s[1].t > WINDOW do table.remove(s, 1) end

  if rate and rate <= 0 then st.rate = nil end      -- cooling now: no countdown, start over when it heats again
  if rate and rate > 0 then
    st.n = (st.n or 0) + 1
    local k = math.min(1, math.max(dt / SMOOTH, 1 / st.n))   -- a plain mean at first
    st.rate = st.rate and (st.rate * (1 - k) + rate * k) or rate
  elseif not rate then
    local m = slope(s)                                -- a guest: measured, also averaged
    if m then
      st.n = (st.n or 0) + 1
      local k = math.min(1, math.max(dt / SMOOTH, 1 / st.n))
      st.rate = st.rate and (st.rate * (1 - k) + m * k) or m
      if m <= 0 then st.rate = nil end
    end
  end
  local r = st.rate
  if not r or r <= 0.05 or heat >= 100 then
    st.shown, st.up, st.down, st.since, st.n = nil, 0, 0, nil, nil
    return nil
  end
  st.since = st.since or now
  if not st.shown and now - st.since < SETTLE then return nil end

  local raw = (100 - heat) / r
  if not st.shown then
    st.shown = raw
  else
    -- Counts down by itself, a bit slower or faster to catch up with the measured time: never up for small changes.
    st.shown = st.shown - dt * math.max(0.5, math.min(1.5, st.shown / raw))
    if raw < st.shown * 0.7 - JUMP then
      st.down, st.up = (st.down or 0) + dt, 0         -- much faster: jump when it stays so
      if st.down >= DOWN_AFTER then st.shown, st.down = raw, 0 end
    elseif raw > st.shown * 1.5 + JUMP then
      st.up, st.down = (st.up or 0) + dt, 0           -- much slower: jump when it stays so a bit longer
      if st.up >= UP_AFTER then st.shown, st.up = raw, 0 end
    else
      st.up, st.down = 0, 0
    end
  end
  st.shown = math.max(st.shown, 1)
  return math.ceil(st.shown)
end

function M.forget(key)
  if key then state[key] = nil else state = {} end
end

return M
