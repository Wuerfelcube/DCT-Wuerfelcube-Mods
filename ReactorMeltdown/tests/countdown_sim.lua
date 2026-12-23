-- Checks the meltdown countdown: lua5.4 tests/countdown_sim.lua (from the mod folder).
package.path = "./?.lua;" .. package.path
local cd = require("countdown")
local function check(c, m) if not c then error("FAILED: " .. m, 2) end print("ok  " .. m) end
math.randomseed(5)

local function run(name, guest)
  cd.forget()
  local heat, t, last, ups, first, real = 40, 0, nil, 0, nil, nil
  while heat < 100 do
    local rate = 0.55 * (0.7 + math.random() * 0.6)          -- the load jumps around: +-30 %
    heat = heat + rate * 0.3; t = t + 0.3
    local seen = guest and math.floor(heat / 2 + 0.5) * 2 or heat   -- a guest gets the heat in 2 % steps
    local eta = cd.update("r", t, math.min(seen, 99.9), not guest and rate or nil)
    if eta then
      first = first or { t = t, eta = eta }
      if last and eta > last then ups = ups + 1 end
      last = eta
    end
  end
  real = t - first.t
  print(string.format("  %s: first shown %d s at %.0f s, really %.0f s, went up %d times", name, first.eta, first.t, real, ups))
  check(ups == 0, name .. ": the countdown never goes up when the heating stays the same on average")
  check(math.abs(first.eta - real) <= 15, name .. ": the first number is close to the real time")
  check(last <= 3, name .. ": it reaches the end together with the core")
end
run("host", false)
run("guest", true)

-- The heating really slows down a lot: the countdown moves up, once.
cd.forget()
local heat, t, ups, last = 50, 0, 0, nil
for i = 1, 200 do
  local rate = i < 60 and 1 or 0.3
  heat = heat + rate * 0.3; t = t + 0.3
  local eta = cd.update("r", t, heat, rate)
  if last and eta > last then ups = ups + 1 end
  last = eta
end
check(ups >= 1 and ups <= 3, "when the heating really slows down, the countdown follows (" .. ups .. " step(s) up)")
check(cd.update("r", t + 0.3, heat, -1) == nil, "no countdown while the core cools")
print("all tests passed")
