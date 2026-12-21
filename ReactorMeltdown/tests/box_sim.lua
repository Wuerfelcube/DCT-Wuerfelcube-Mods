-- Checks where the reactor's effects sit, with a fake engine: lua5.4 tests/box_sim.lua (from the mod folder).
package.path = "./?.lua;" .. package.path
local function check(c, m) if not c then error("FAILED: " .. m, 2) end print("ok  " .. m) end
local function comp(o, e) return { valid = true, o = o, e = e } end
local ksl = { GetComponentBounds = function(_, c, o, e) o.X, o.Y, o.Z = c.o[1], c.o[2], c.o[3]; e.X, e.Y, e.Z = c.e[1], c.e[2], c.e[3] end }
DCT = {
  object = function(p) if p:find("Kismet") then return ksl end return {} end,
  valid = function(c) return type(c) == "table" and c.valid end,
  log = function(f, ...) print("  log: " .. string.format(f, ...)) end,
}
local look = require("look")
-- The reactor stands at z = 0. Its actor bounds reach the ceiling at 800 cm (cables).
local function reactor(art)
  return {
    K2_GetActorLocation = function() return { X = 1000, Y = 500, Z = 0 } end,
    GetActorBounds = function(_, only, o, e) o.X, o.Y, o.Z = 1000, 500, 400; e.X, e.Y, e.Z = 150, 150, 400 end,
    ArtMesh = art,
    K2_GetComponentsByClass = function() return {} end,
  }
end
local b = look.box(reactor(comp({ 1000, 500, 130 }, { 110, 90, 130 })))
check(math.abs(b.z + b.ez - 260) < 1, "top of the effects at the reactor's mesh (260 cm), not at the ceiling")
check(b.floor == 0, "the floor ring sits at the reactor's foot")
b = look.box(reactor(comp({ 1000, 500, 400 }, { 150, 150, 400 })))   -- the mesh is too tall too: default box
check(b.z + b.ez <= 450, "too tall a mesh is not used: at most 4.5 m (" .. (b.z + b.ez) .. ")")
print("all tests passed")
