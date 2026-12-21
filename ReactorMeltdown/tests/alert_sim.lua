-- Builds the warning banner with a fake UMG: lua5.4 tests/alert_sim.lua (from the mod folder).
package.path = "./?.lua;" .. package.path
local function check(c, m) if not c then error("FAILED: " .. m, 2) end print("ok  " .. m) end
local names, made, in_viewport = {}, 0, 0
local function widget(class)
  local w = { class = class, valid = true, Font = {}, Background = { OutlineSettings = { Color = {} }, TintColor = {} }, children = {} }
  local slot = setmetatable({}, { __index = function() return function() end end })
  return setmetatable(w, { __index = function(t, k)
    if k:find("^AddChildTo") then return function(self, c) table.insert(self.children, c); return slot end end
    if k == "SetText" then return function(self, s) self.text = s end end
    if k == "SetVisibility" then return function(self, v) self.vis = v end end
    if k == "AddToViewport" then return function() in_viewport = in_viewport + 1 end end
    return function() end
  end })
end
StaticFindObject = function(p) return p end
StaticConstructObject = function(cls, outer, name)
  local key = tostring(outer) .. "|" .. name
  assert(not names[key], "name used twice: " .. name)
  names[key] = true; made = made + 1
  return widget(cls)
end
FName = function(s) return s end
FText = function(s) return s end
local pc = { valid = true }
DCT = { player = function() return pc end, valid = function(o) return type(o) == "table" and o.valid end,
  ui = { style = function() return { font = "F" } end }, warn = function(f, ...) error(string.format(f, ...)) end }
local alert = require("alert")
alert.tick()
check(made == 0, "nothing is built while nothing happens")
alert.set({ tone = "danger", title = "KRITISCH", lines = { "Reaktor, 90 %", "in 20 s", "E halten" } })
check(in_viewport == 1 and made > 5, "the banner is built once something happens")
alert.news("Reaktor notabgeschaltet", "info")
alert.set({ tone = "info", title = "NOTABSCHALTUNG", lines = { "a" } })
alert.set(nil)
check(made < 20, "changes don't build it again (" .. made .. " widgets)")
alert.forget()
alert.set({ tone = "toxic", title = "KERNSCHMELZE", lines = {} })
check(in_viewport == 2, "a new world gets a new banner, with new names")
print("all tests passed")
