-- The monitor of the security terminal: a window with one of the defence games (minigame.lua), built from UMG widgets.
-- Only on this PC. Mouse and Esc come from main.lua (DCT.key), the clock too (tick every 50 ms).
local minigame = require("minigame")
local texts = require("texts")
local sound = require("sound")

local M = {}

local VISIBLE, NO_MOUSE, NO_MOUSE_SELF = 0, 3, 4
local CENTER = 2

local TILE_W, TILE_H, GAP = 136, 84, 10
local BAR_W = 330

local function rgba(r, g, b, a) return { R = r, G = g, B = b, A = a or 1 } end
-- linear colours (see docs/ui.md of the ModKit)
local C = {
  screen = rgba(0.002, 0.008, 0.004, 0.97),
  frame = rgba(0.02, 0.5, 0.08),
  frame_alarm = rgba(0.8, 0.03, 0.02),
  green = rgba(0.05, 1, 0.16),
  green_dim = rgba(0.02, 0.3, 0.06),
  text = rgba(0.75, 1, 0.8),
  muted = rgba(0.2, 0.45, 0.25),
  idle = rgba(0.004, 0.02, 0.008),
  idle_line = rgba(0.02, 0.12, 0.04),
  attack = rgba(0.75, 0.02, 0.01),
  attack_line = rgba(1, 0.2, 0.1),
  customer = rgba(0.01, 0.12, 0.6),
  customer_line = rgba(0.15, 0.45, 1),
  hit = rgba(0.05, 0.8, 0.12),
  packet = rgba(0.01, 0.08, 0.07),
  packet_line = rgba(0.05, 0.6, 0.5),
  near = rgba(0.9, 0.15, 0.0),
  mid = rgba(0.7, 0.45, 0.0),
  far = rgba(0.02, 0.15, 0.5),
  miss = rgba(0.35, 0.0, 0.0),
  wrong = rgba(1, 0.4, 0.0),
  show = rgba(1, 0.75, 0.02),
  ok = rgba(0.05, 0.8, 0.12),
  bar_back = rgba(0.01, 0.03, 0.015),
  red = rgba(1, 0.06, 0.03),
  button = rgba(0.01, 0.06, 0.02),
  button_hover = rgba(0.03, 0.2, 0.06),
  danger = rgba(0.35, 0.01, 0.01),
  danger_hover = rgba(0.6, 0.03, 0.02),
}

local state = nil       -- the open window: { widget, tree, game, ... }
local count = 0
local SESSION = string.format("%x", os.time()) .. "_"

local function new(class, outer)
  count = count + 1
  local o = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer,
    FName("HackerAttack_" .. SESSION .. class .. "_" .. count))
  if not DCT.valid(o) then error("could not create " .. class, 0) end
  return o
end

local function pad(l, t, r, b) return { Left = l, Top = t or l, Right = r or l, Bottom = b or t or l } end

local function sized(tree, child, w, h)
  local b = new("SizeBox", tree)
  if w then b:SetWidthOverride(w) end
  if h then b:SetHeightOverride(h) end
  b:SetContent(child)
  return b
end

local function text(tree, s, size, color, face)
  local t = DCT.ui.text(tree, s, size, color, face or "Regular")
  return { w = t, value = s, color = color }
end

local function set_text(t, s, color)
  if s ~= t.value then t.value = s; t.w:SetText(FText(s)) end
  if color and color ~= t.color then
    t.color = color
    t.w:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
  end
end

local function box(tree, fill, line, radius, width, padding)
  return DCT.ui.box(tree, fill, line, radius, width, padding)
end

local function add_h(row, child, left, fill)
  local slot = row:AddChildToHorizontalBox(child)
  slot:SetPadding(pad(left or 0, 0, 0, 0))
  slot:SetVerticalAlignment(CENTER)
  if fill then slot:SetSize({ SizeRule = 1, Value = 1 }) end
  return slot
end

local function add_v(col, child, top)
  local slot = col:AddChildToVerticalBox(child)
  slot:SetPadding(pad(0, top or 0, 0, 0))
  return slot
end

-- A bar: back box with a coloured box inside whose width follows the value.
local function bar(tree, color)
  local inner = box(tree, color, color, 4, 0, pad(0))
  local size = sized(tree, inner, 1, 14)
  local back = box(tree, C.bar_back, C.green_dim, 5, 1, pad(2))
  back:SetHorizontalAlignment(1)
  back:SetContent(size)
  return { back = sized(tree, back, BAR_W, 20), size = size, inner = inner, value = -1, color = color }
end

local function set_bar(b, v, color)
  v = math.max(0, math.min(1, v))
  local w = math.floor(v * (BAR_W - 6) + 0.5)
  if w ~= b.value then b.value = w; b.size:SetWidthOverride(math.max(1, w)); b.inner:SetVisibility(w > 0 and NO_MOUSE or 2) end
  if color and color ~= b.color then b.color = color; b.inner:SetBrushColor(color) end
end

local function button(tree, label, fill, hover)
  local t = text(tree, label, 15, C.text, "SemiBold")
  local b = box(tree, fill, C.green_dim, 8, 1, pad(18, 0))
  b:SetVerticalAlignment(CENTER)
  b:SetHorizontalAlignment(CENTER)
  b:SetContent(t.w)
  b:SetVisibility(VISIBLE)
  return { box = b, label = t, fill = fill, hover = hover, state = "fill", outer = sized(tree, b, nil, 42) }
end

local function build(pc, s)
  local w = new("UserWidget", pc)
  local tree = new("WidgetTree", w)
  w.WidgetTree = tree
  s.tree = tree
  local canvas = new("CanvasPanel", tree)
  tree.RootWidget = canvas

  local shade = new("Border", tree)
  shade:SetBrushColor(rgba(0, 0.002, 0.001, 0.75))
  local slot = canvas:AddChildToCanvas(shade)
  slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
  slot:SetOffsets(pad(0))

  local col = new("VerticalBox", tree)
  s.window = box(tree, C.screen, s.training and C.frame or C.frame_alarm, 14, 3, pad(26, 22))
  s.window:SetContent(col)
  slot = canvas:AddChildToCanvas(s.window)
  slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
  slot:SetAlignment({ X = 0.5, Y = 0.5 })
  slot:SetAutoSize(true)

  -- head
  local head = new("HorizontalBox", tree)
  add_h(head, text(tree, texts.get("screen_title") .. " // " .. texts.get("game_" .. s.kind), 24, C.green, "Bold").w, 0, true)
  s.clock = text(tree, "", 17, C.text, "SemiBold")
  add_h(head, s.clock.w, 16)
  add_v(col, head)
  s.who = text(tree, "", 15, C.muted)
  add_v(col, s.who.w, 2)
  s.hint = text(tree, "", 17, C.text, "SemiBold")
  add_v(col, s.hint.w, 14)

  -- bars
  local bars = new("HorizontalBox", tree)
  local function bar_block(label)
    local v = new("VerticalBox", tree)
    local line = new("HorizontalBox", tree)
    local name = text(tree, label, 13, C.muted, "SemiBold")
    add_h(line, name.w, 0, true)
    local val = text(tree, "", 13, C.text, "SemiBold")
    add_h(line, val.w, 8)
    add_v(v, line)
    local b = bar(tree, C.green)
    add_v(v, b.back, 4)
    return v, b, val, name
  end
  local v1, b1, t1 = bar_block(texts.get("bar1_" .. s.kind))
  local v2, b2, t2, n2 = bar_block(texts.get("bar2_" .. s.kind))
  add_h(bars, v1, 0)
  add_h(bars, v2, 40)
  s.bar_in, s.val_in, s.bar_block, s.val_block, s.name_block = b1, t1, b2, t2, n2
  add_v(col, bars, 14)

  -- ports
  s.tiles = {}
  local grid = new("VerticalBox", tree)
  for r = 1, minigame.ROWS do
    local row = new("HorizontalBox", tree)
    for c = 1, minigame.COLS do
      local i = (r - 1) * minigame.COLS + c
      local inner = new("VerticalBox", tree)
      local port = text(tree, string.format("PORT %d", s.port_numbers[i]), 13, C.muted, "SemiBold")
      add_v(inner, port.w)
      local label = text(tree, "", 15, C.text, "Bold")
      add_v(inner, label.w, 4)
      local tb = box(tree, C.green, C.green, 2, 0, pad(0))
      local tsize = sized(tree, tb, 1, 5)
      local tholder = new("HorizontalBox", tree)
      add_h(tholder, tsize, 0)
      add_v(inner, tholder, 8)
      local b = box(tree, C.idle, C.idle_line, 8, 1.5, pad(10, 8))
      b:SetContent(inner)
      b:SetVisibility(VISIBLE)
      add_h(row, sized(tree, b, TILE_W, TILE_H), c > 1 and GAP or 0)
      s.tiles[i] = { box = b, port = port, label = label, tsize = tsize, tbar = tb, kind = false, w = -1 }
    end
    add_v(grid, row, r > 1 and GAP or 0)
  end
  add_v(col, grid, 18)

  s.message = text(tree, "", 15, C.text)
  add_v(col, s.message.w, 14)

  -- buttons
  local foot = new("HorizontalBox", tree)
  add_h(foot, new("HorizontalBox", tree), 0, true)
  s.buttons = {}
  if not s.training and s.pay and s.pay > 0 then
    local rb = button(tree, texts.get(s.pay_label or "btn_ransom", texts.money(s.pay)), C.danger, C.danger_hover)
    rb.fn = function() if s.on_pay and s.on_pay() then M.close() end end
    add_h(foot, rb.outer, 0)
    s.buttons[#s.buttons + 1] = rb
  end
  local cb = button(tree, texts.get("btn_close"), C.button, C.button_hover)
  cb.fn = function() M.close() end
  add_h(foot, cb.outer, 10)
  s.buttons[#s.buttons + 1] = cb
  add_v(col, foot, 14)
  return w
end

local function library() return DCT.object("/Script/UMG.Default__WidgetBlueprintLibrary") end

function M.is_open() return state ~= nil end

-- True while a round is being played (not while the result is shown).
function M.is_playing() return state ~= nil and state.game.stage ~= "done" end

-- opts: game ("firewall", "ipfilter", "processes", "backdoor"), strength, difficulty, bonus (firewall level),
-- training, who (text of the second line), pay (amount or nil), pay_label (text key), on_pay() -> true when paid,
-- on_result(result, traced), done_key (text key of the message after a win, without "_training")
function M.open(opts)
  if state then return false end
  local pc = DCT.player()
  if not DCT.valid(pc) then return false end
  if pc.bShowMouseCursor == true then return false end   -- a menu of the game or of a mod is open
  local s = {
    training = opts.training, pay = opts.pay, pay_label = opts.pay_label, on_result = opts.on_result,
    on_pay = opts.on_pay, strength = opts.strength or 1, who_text = opts.who, done_key = opts.done_key,
    game = minigame.new(opts.game or "firewall", opts.strength or 1, opts.difficulty or "normal", nil, opts.bonus),
    port_numbers = {}, closing = nil, reported = false,
  }
  s.kind = s.game.kind
  local used = {}
  for i = 1, minigame.PORTS do
    local n
    repeat n = 1024 + math.random(0, 64000) until not used[n]
    used[n] = true
    s.port_numbers[i] = n
  end
  local ok, w = pcall(build, pc, s)
  if not ok then
    DCT.warn("terminal screen: %s", tostring(w))
    return false
  end
  s.widget, s.pc = w, pc
  state = s
  local ok2, err = pcall(function()
    w.bIsFocusable = true
    w:SetVisibility(NO_MOUSE_SELF)
    w:AddToViewport(60)
    library():SetInputMode_UIOnlyEx(pc, w, 0, true)
    pc.bShowMouseCursor = true
  end)
  if not ok2 then
    DCT.warn("terminal screen: %s", tostring(err))
    M.close()
    return false
  end
  M.paint()
  return true
end

local function report(s)
  if s.reported then return end
  s.reported = true
  if s.on_result then
    local ok, err = pcall(s.on_result, s.game.result, s.game.traced)
    if not ok then DCT.warn("terminal result: %s", tostring(err)) end
  end
end

function M.close()
  local s = state
  if not s then return end
  state = nil
  if s.game.stage ~= "done" then s.game:abort() end
  report(s)
  local pc = s.pc
  if DCT.valid(pc) then
    pcall(function() pc.bShowMouseCursor = false end)
    pcall(function() library():SetInputMode_GameOnly(pc, true) end)
  end
  if DCT.valid(s.widget) then pcall(function() s.widget:RemoveFromParent() end) end
end

-- A new world destroyed the widgets: forget them without touching them, give the keys back later.
function M.forget()
  if state then
    local s = state
    state = nil
    if s.game.stage ~= "done" then s.game:abort() end
    report(s)
  end
end

local COLORS = {
  attack = { C.attack, C.attack_line }, customer = { C.customer, C.customer_line },
  packet = { C.packet, C.packet_line },
  hit = { C.hit, C.green }, miss = { C.miss, C.red }, wrong = { C.wrong, C.wrong },
  show = { C.show, C.show }, ok = { C.ok, C.green },
  near = { C.near, C.show }, mid = { C.mid, C.mid }, far = { C.far, C.customer_line },
}

local LOOK_TEXT = { attack = "pk_attack", customer = "pk_customer", hit = "pk_blocked", miss = "pk_missed",
                    show = "pk_route", ok = "pk_ok" }

local function hint_key(g)
  local stage = g.stage
  if stage == "play" or stage == "probe" then return "hint_" .. g.kind end
  return "hint_" .. stage
end

function M.paint()
  local s = state
  if not s then return end
  local g = s.game
  -- texts
  set_text(s.hint, texts.get(hint_key(g)))
  local who = s.training and texts.get("who_training") or (s.who_text or "")
  if g.kind == "ipfilter" then who = who .. "   //   " .. texts.get("subnet", g.subnet) end
  set_text(s.who, who)
  local tl = g:time_left()
  set_text(s.clock, tl and string.format("%.1f s", tl) or "")
  local m = math.floor(g.meter + 0.5)
  set_bar(s.bar_in, g.meter / 100, m >= 70 and C.red or (m >= 40 and C.wrong or C.green))
  set_text(s.val_in, m .. " %")
  local share, numbers, tracing = g:progress()
  set_bar(s.bar_block, share, tracing and C.show or (g.kind == "backdoor" and C.customer_line or C.green))
  set_text(s.val_block, numbers)
  set_text(s.name_block, texts.get(tracing and "bar2_trace" or ("bar2_" .. g.kind)))
  -- ports
  for i, t in ipairs(s.tiles) do
    local kind, left, label = g:port(i)
    if kind ~= t.kind or label ~= t.text then
      if kind ~= t.kind then
        local c = COLORS[kind] or { C.idle, C.idle_line }
        t.box:SetBrushColor(c[1])
        pcall(function() t.box.Background.OutlineSettings.Color.SpecifiedColor = c[2] end)
        t.port.w:SetColorAndOpacity({ SpecifiedColor = kind and C.text or C.muted, ColorUseRule = 0 })
      end
      t.kind, t.text = kind, label
      local shown = label
      if not shown then
        if kind == "wrong" then shown = texts.get((g.stage == "play" or g.stage == "done") and #g.seq == 0 and "pk_wrong_" .. g.kind or "pk_lost")
        elseif kind == "show" and g.kind == "backdoor" then shown = texts.get("pk_door")
        elseif kind == "ok" and g.kind == "backdoor" then shown = texts.get("pk_found")
        elseif kind == "hit" and g.kind == "processes" then shown = texts.get("pk_killed")
        elseif LOOK_TEXT[kind] then shown = texts.get(LOOK_TEXT[kind])
        else shown = "" end
      end
      set_text(t.label, shown)
    end
    local w = (left > 0) and math.floor(left * (TILE_W - 22) + 0.5) or 0
    if w ~= t.w then
      t.w = w
      t.tsize:SetWidthOverride(math.max(1, w))
      t.tbar:SetVisibility(w > 0 and NO_MOUSE or 2)
      if kind == "attack" then t.tbar:SetBrushColor(left < 0.35 and C.show or C.text)
      elseif kind == "customer" then t.tbar:SetBrushColor(C.customer_line)
      else t.tbar:SetBrushColor(C.packet_line) end
    end
  end
  -- buttons
  for _, b in ipairs(s.buttons) do
    local st = b.box:IsHovered() and "hover" or "fill"
    if st ~= b.state then b.state = st; b.box:SetBrushColor(b[st]) end
  end
  -- messages
  if g.stage == "done" then
    local key = g.result == "lost" and "msg_lost" or (g.traced and "msg_traced" or (s.done_key or "msg_won"))
    if s.training then key = (g.result == "lost" and "msg_lost" or "msg_won") .. "_training" end
    if g.result ~= "aborted" then set_text(s.message, texts.get(key), g.result == "lost" and C.red or C.green) end
  elseif g.moved then
    set_text(s.message, texts.get("msg_moved"), C.show)
  end
end

local SOUNDS = { hit = "blip.wav", probe = "blip.wav", wrong = "error.wav", miss = "error.wav", moved = "error.wav",
                 stage_play = "connect.wav", stage_probe = "connect.wav", goal = "trace.wav" }

-- Every 50 ms from main.lua.
function M.tick(dt)
  local s = state
  if not s then return end
  if not DCT.valid(s.widget) then M.forget(); return end
  local g = s.game
  g:update(dt)
  local last_sound = nil
  for _, e in ipairs(g.events) do if SOUNDS[e] then last_sound = SOUNDS[e] end end
  g.events = {}
  if last_sound then sound.play(last_sound) end
  if g.stage == "done" and not s.closing then
    s.closing = 2.8
    report(s)
    sound.play(g.result == "lost" and "lose.wav" or "win.wav")
  end
  M.paint()
  if s.closing then
    s.closing = s.closing - dt
    if s.closing <= 0 then M.close() end
  end
end

-- Left mouse button.
function M.click()
  local s = state
  if not s then return end
  for i, t in ipairs(s.tiles) do
    if DCT.valid(t.box) and t.box:IsHovered() then s.game:click(i); M.paint(); return end
  end
  for _, b in ipairs(s.buttons) do
    if DCT.valid(b.box) and b.box:IsHovered() then b.fn(); return end
  end
end

return M
