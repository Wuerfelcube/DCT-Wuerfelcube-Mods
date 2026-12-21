-- A panel at the right edge of the screen while a port scan or an attack runs: what is happening, which racks are hit,
-- what to do, and where the nearest security terminal is. Built from UMG widgets, only on this PC, never takes the
-- mouse. main.lua calls M.show(info) about four times a second and M.hide() when all is calm.
local texts = require("texts")

local M = {}

local NO_MOUSE, HIDDEN = 3, 1
local WIDTH = 440

local function rgba(r, g, b, a) return { R = r, G = g, B = b, A = a or 1 } end
local C = {
  back = rgba(0.004, 0.006, 0.01, 0.9),
  red = rgba(1, 0.06, 0.03), yellow = rgba(1, 0.55, 0.02),
  text = rgba(0.9, 0.93, 1), muted = rgba(0.4, 0.48, 0.62), green = rgba(0.1, 0.9, 0.25),
}

local ui = nil           -- { widget, frame, title, what, racks, todo, way }
local big = nil          -- the alarm in the middle of the screen: { widget, frame, title, body, todo, left }
M.ok = nil               -- true: a panel was built; false: building failed, main.lua falls back to messages
local count = 0
local SESSION = string.format("%x", os.time()) .. "_"

local function new(class, outer)
  count = count + 1
  local o = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer,
    FName("HackerAttackHud_" .. SESSION .. class .. "_" .. count))
  if not DCT.valid(o) then error("could not create " .. class, 0) end
  return o
end

local function line(tree, col, size, color, face, top)
  local t = DCT.ui.text(tree, "", size, color, face or "Regular")
  pcall(function() t:SetAutoWrapText(true) end)
  local slot = col:AddChildToVerticalBox(t)
  slot:SetPadding({ Left = 0, Top = top or 0, Right = 0, Bottom = 0 })
  return { w = t, value = "", color = color }
end

local function set(t, s, color)
  s = s or ""
  if s ~= t.value then t.value = s; t.w:SetText(FText(s)) end
  if color and color ~= t.color then
    t.color = color
    t.w:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
  end
end

local function build()
  local pc = DCT.player()
  if not DCT.valid(pc) then return nil end
  local w = new("UserWidget", pc)
  local tree = new("WidgetTree", w)
  w.WidgetTree = tree
  local canvas = new("CanvasPanel", tree)
  tree.RootWidget = canvas
  local col = new("VerticalBox", tree)
  local frame = DCT.ui.box(tree, C.back, C.red, 10, 2, { Left = 16, Top = 12, Right = 16, Bottom = 14 })
  frame:SetContent(col)
  local size = new("SizeBox", tree)
  size:SetWidthOverride(WIDTH)
  size:SetContent(frame)
  local slot = canvas:AddChildToCanvas(size)
  slot:SetAnchors({ Minimum = { X = 1, Y = 0 }, Maximum = { X = 1, Y = 0 } })
  slot:SetAlignment({ X = 1, Y = 0 })
  slot:SetPosition({ X = -24, Y = 140 })
  slot:SetAutoSize(true)
  local u = { widget = w, frame = frame, outline = C.red }
  u.title = line(tree, col, 20, C.red, "Bold")
  u.what = line(tree, col, 15, C.text, "Regular", 6)
  u.racks = line(tree, col, 15, C.text, "Regular", 4)
  u.todo = line(tree, col, 16, C.yellow, "SemiBold", 10)
  u.way = line(tree, col, 15, C.text, "Regular", 4)
  w:SetVisibility(NO_MOUSE)
  w:AddToViewport(90)
  return u
end

-- The alarm: a big box in the middle of the screen, a little above the centre, for a few seconds.
local function build_big()
  local pc = DCT.player()
  if not DCT.valid(pc) then return nil end
  local w = new("UserWidget", pc)
  local tree = new("WidgetTree", w)
  w.WidgetTree = tree
  local canvas = new("CanvasPanel", tree)
  tree.RootWidget = canvas
  local col = new("VerticalBox", tree)
  local frame = DCT.ui.box(tree, rgba(0.03, 0.0, 0.0, 0.93), C.red, 14, 4, { Left = 30, Top = 20, Right = 30, Bottom = 22 })
  frame:SetContent(col)
  local size = new("SizeBox", tree)
  size:SetWidthOverride(760)
  size:SetContent(frame)
  local slot = canvas:AddChildToCanvas(size)
  -- top edge at 34 % of the screen height: below the banner of Reactor Meltdown (at most about 330 px at 1080p)
  slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.34 }, Maximum = { X = 0.5, Y = 0.34 } })
  slot:SetAlignment({ X = 0.5, Y = 0 })
  slot:SetAutoSize(true)
  local b = { widget = w, frame = frame, outline = C.red }
  b.title = line(tree, col, 40, C.red, "Bold")
  b.body = line(tree, col, 20, C.text, "Regular", 10)
  b.todo = line(tree, col, 24, C.yellow, "Bold", 14)
  w:SetVisibility(NO_MOUSE)
  w:AddToViewport(95)
  return b
end

-- Shows the alarm for `seconds`. scan: yellow instead of red. Returns false when it could not be shown.
function M.alert(title, body, todo, seconds, scan)
  if not big or not DCT.valid(big.widget) then
    big = nil
    local ok, b = pcall(build_big)
    if not ok or not b then
      DCT.warn("alarm box could not be built: %s", tostring(b))
      M.ok = false
      return false
    end
    big = b
    DCT.log("alarm box built")
  end
  local color = scan and C.yellow or C.red
  if color ~= big.outline then
    big.outline = color
    pcall(function() big.frame.Background.OutlineSettings.Color.SpecifiedColor = color end)
  end
  set(big.title, title, color)
  set(big.body, body)
  set(big.todo, todo)
  big.left = seconds or 7
  big.t = 0
  pcall(function() big.widget:SetVisibility(NO_MOUSE) end)
  return true
end

-- Blinks the alarm's frame and hides it when its time is up. dt in seconds.
function M.tick(dt)
  if not big or not big.left then return end
  if not DCT.valid(big.widget) then big = nil; return end
  big.left = big.left - dt
  big.t = big.t + dt
  local on = (big.t * 2.5) % 1 < 0.6
  pcall(function() big.frame:SetBrushColor(on and rgba(0.12, 0.0, 0.0, 0.95) or rgba(0.03, 0.0, 0.0, 0.93)) end)
  if big.left <= 0 then
    big.left = nil
    pcall(function() big.widget:SetVisibility(HIDDEN) end)
  end
end

function M.alert_hide()
  if big and big.left and DCT.valid(big.widget) then
    big.left = nil
    pcall(function() big.widget:SetVisibility(HIDDEN) end)
  end
end

-- Words for a direction relative to where the player looks: deg in -180..180, positive to the right.
local function side(deg)
  local a = math.abs(deg)
  if a <= 22.5 then return texts.get("dir_ahead") end
  if a >= 157.5 then return texts.get("dir_behind") end
  local right = deg > 0
  if a < 67.5 then return texts.get(right and "dir_ahead_right" or "dir_ahead_left") end
  if a <= 112.5 then return texts.get(right and "dir_right" or "dir_left") end
  return texts.get(right and "dir_behind_right" or "dir_behind_left")
end

-- "23 m, rechts vorne" for a place { x, y } from the player.
function M.way(at, player, yaw)
  if not at or not player then return nil end
  local dx, dy = at.x - player.X, at.y - player.Y
  local d = math.sqrt(dx * dx + dy * dy) / 100
  if d < 2.5 then return texts.get("dir_here") end
  local rel = math.deg(math.atan(dy, dx)) - (yaw or 0)
  rel = (rel + 180) % 360 - 180
  return texts.get("dir_way", math.floor(d + 0.5), side(rel))
end

-- info: { state = "attack" / "scan", kind, strength, racks, stolen, upload, scan_left, left, lock, has_terminal,
--         terminal_way, rack_way }
function M.show(info)
  if not ui or not DCT.valid(ui.widget) then
    ui = nil
    local ok, u = pcall(build)
    if not ok or not u then
      if M.ok ~= false then DCT.warn("info panel could not be built: %s", tostring(u)) end
      M.ok = false
      return
    end
    ui = u
    M.ok = true
    DCT.log("info panel built")
  end
  local scan = info.state == "scan"
  local color = scan and C.yellow or C.red
  if color ~= ui.outline then
    ui.outline = color
    pcall(function() ui.frame.Background.OutlineSettings.Color.SpecifiedColor = color end)
  end
  -- title and what happens
  if scan then
    set(ui.title, texts.get("hud_scan_title"), color)
    set(ui.what, texts.get("hud_scan_what", math.ceil(info.scan_left or 0)))
    set(ui.racks, "")
  else
    set(ui.title, texts.get("hud_title", texts.get("kind_" .. info.kind):upper()), color)
    local what = texts.get("hud_what_" .. info.kind)
    if info.kind == "breach" and info.upload then what = what .. " " .. texts.get("hud_upload", math.floor(info.upload)) end
    if (info.stolen or 0) > 0 then what = what .. " " .. texts.get("hud_damage", texts.money(info.stolen)) end
    set(ui.what, what)
    local racks = ""
    if (info.racks or 0) > 0 then
      racks = texts.get("hud_racks_" .. info.kind, info.racks)
      if info.rack_way then racks = racks .. " " .. texts.get("hud_nearest", info.rack_way) end
    elseif info.kind == "ddos" then
      racks = texts.get("hud_racks_ddos_none")
    end
    set(ui.racks, racks)
  end
  -- what to do
  if not info.has_terminal then
    set(ui.todo, texts.get("hud_build"), C.yellow)
    set(ui.way, texts.get("hud_build_where"))
  elseif (info.lock or 0) > 0 then
    set(ui.todo, texts.get("hud_locked", math.ceil(info.lock)), C.yellow)
    set(ui.way, info.terminal_way and texts.get("hud_terminal", info.terminal_way) or "")
  else
    set(ui.todo, texts.get(scan and "hud_todo_scan" or "hud_todo"), C.yellow)
    set(ui.way, info.terminal_way and texts.get("hud_terminal", info.terminal_way) or "")
  end
  if not ui.shown then ui.shown = true; pcall(function() ui.widget:SetVisibility(NO_MOUSE) end) end
end

function M.hide()
  if ui and ui.shown and DCT.valid(ui.widget) then
    ui.shown = false
    pcall(function() ui.widget:SetVisibility(HIDDEN) end)
  end
end

-- A new world destroyed the widgets.
function M.forget() ui, big = nil, nil end

return M
