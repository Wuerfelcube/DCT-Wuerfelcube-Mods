-- A clear warning banner at the top of the screen: what is happening, at which reactor, where it is and what to do.
-- Stays while a reactor is in trouble; short news (shut down, cleaned up, not enough money) shows for a few seconds.
-- Own UMG widget, only on this PC, visibility 3 (no mouse, no keys). See DCTModKit docs/ui.md.
local M = { on = true }

local NEWS_SECONDS = 8

local widget, parts = nil, nil     -- the widget of the world in play and its texts
local failed = false               -- building failed once in this world: don't try every tick
local serial = 0
local status = nil                 -- { tone, title, lines = { ... } } or nil
local news = nil                   -- { text, tone, till }
local shown = {}                   -- what the widget shows now, to change only what changed

-- sRGB hex to the engine's linear colour.
local function lin(hex, a)
  local function ch(i)
    local s = tonumber(hex:sub(i, i + 1), 16) / 255
    return s <= 0.04045 and s / 12.92 or ((s + 0.055) / 1.055) ^ 2.4
  end
  return { R = ch(1), G = ch(3), B = ch(5), A = a or 1 }
end

-- Tones: title colour and fill of the banner.
local TONES = {
  danger  = { title = lin("FF5A5A"), fill = lin("3A0606", 0.92) },
  warning = { title = lin("FFC43D"), fill = lin("2E2003", 0.92) },
  toxic   = { title = lin("7CFF5A"), fill = lin("0E2A06", 0.92) },
  info    = { title = lin("40BEFF"), fill = lin("06111F", 0.92) },
  success = { title = lin("34D378"), fill = lin("06111F", 0.92) },
}
local TEXT, SUBTLE = lin("F2F6FF"), lin("AABAD2")

local function new(class, outer)
  serial = serial + 1
  return StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer, FName("ReactorMeltdown_" .. class .. serial))
end

local function font()
  local ok, s = pcall(DCT.ui.style)
  return ok and s and s.font or nil
end

local function text(tree, size, face, color)
  local t = new("TextBlock", tree)
  local f = font()
  if f then t.Font.FontObject = f end
  pcall(function() t.Font.TypefaceFontName = FName(face) end)
  t.Font.Size = size
  t:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
  pcall(function() t:SetAutoWrapText(true) end)
  t:SetVisibility(3)
  return t
end

local function build()
  local pc = DCT.player()
  if not DCT.valid(pc) then return false end
  local w = new("UserWidget", pc)
  local tree = new("WidgetTree", w)
  w.WidgetTree = tree
  local canvas = new("CanvasPanel", tree)
  tree.RootWidget = canvas

  local panel = new("Border", tree)
  pcall(function()
    local brush = panel.Background
    brush.OutlineSettings.CornerRadii = { X = 12, Y = 12, Z = 12, W = 12 }
    brush.OutlineSettings.RoundingType = 0
    brush.OutlineSettings.Width = 2
    brush.OutlineSettings.Color.SpecifiedColor = lin("FFFFFF", 0.25)
    brush.TintColor.SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 }
    brush.DrawAs = 4
  end)
  panel:SetBrushColor(TONES.info.fill)
  pcall(function() panel:SetPadding({ Left = 24, Top = 14, Right = 24, Bottom = 16 }) end)
  panel:SetVisibility(3)

  local box = new("VerticalBox", tree)
  panel:SetContent(box)
  local p = { panel = panel, lines = {} }
  p.title = text(tree, 26, "Bold", TONES.info.title)
  box:AddChildToVerticalBox(p.title)
  for i = 1, 3 do
    local t = text(tree, 18, i == 3 and "SemiBold" or "Regular", i == 3 and TEXT or SUBTLE)
    local slot = box:AddChildToVerticalBox(t)
    pcall(function() slot:SetPadding({ Left = 0, Top = 6, Right = 0, Bottom = 0 }) end)
    p.lines[i] = t
  end
  p.news = text(tree, 17, "SemiBold", TEXT)
  local slot = box:AddChildToVerticalBox(p.news)
  pcall(function() slot:SetPadding({ Left = 0, Top = 10, Right = 0, Bottom = 0 }) end)

  local size = new("SizeBox", tree)
  pcall(function() size:SetMaxDesiredWidth(760) end)
  size:SetContent(panel)
  size:SetVisibility(3)
  local cs = canvas:AddChildToCanvas(size)
  cs:SetAnchors({ Minimum = { X = 0.5, Y = 0 }, Maximum = { X = 0.5, Y = 0 } })
  cs:SetAlignment({ X = 0.5, Y = 0 })
  cs:SetPosition({ X = 0, Y = 96 })
  cs:SetAutoSize(true)

  w:SetVisibility(1)
  w:AddToViewport(40)
  widget, parts, shown = w, p, {}
  return true
end

local function set_text(key, t, s)
  if shown[key] == s then return end
  shown[key] = s
  t:SetText(FText(s or ""))
  t:SetVisibility((s and s ~= "") and 3 or 1)
end

local function apply()
  local now = os.clock()
  if news and now > news.till then news = nil end
  local want = M.on and (status or news) and true or false
  if not want then
    if widget and shown.visible ~= false then shown.visible = false; pcall(function() widget:SetVisibility(1) end) end
    return
  end
  if failed then return end
  if not (widget and DCT.valid(widget)) then
    local ok, err = pcall(build)
    if not ok or not widget then
      failed = true
      if not ok then DCT.warn("warning banner: %s", tostring(err)) end
      return
    end
  end
  local ok, err = pcall(function()
    local p = parts
    local s = status or { tone = news.tone, title = news.text, lines = {} }
    local tone = TONES[s.tone] or TONES.info
    if shown.tone ~= s.tone then
      shown.tone = s.tone
      p.panel:SetBrushColor(tone.fill)
      p.title:SetColorAndOpacity({ SpecifiedColor = tone.title, ColorUseRule = 0 })
    end
    set_text("title", p.title, s.title)
    for i = 1, 3 do set_text("line" .. i, p.lines[i], s.lines[i]) end
    set_text("news", p.news, (status and news) and news.text or nil)
    if shown.visible ~= true then shown.visible = true; widget:SetVisibility(3) end
  end)
  if not ok then
    failed = true
    DCT.warn("warning banner: %s", tostring(err))
  end
end

-- The lasting state: { tone = "danger"|"warning"|"toxic"|"info", title = "...", lines = { up to 3 } }, or nil.
function M.set(s) status = s; apply() end

-- Short news for a few seconds, under the state or on its own.
function M.news(text, tone)
  news = { text = text, tone = tone or "info", till = os.clock() + NEWS_SECONDS }
  apply()
end

function M.tick() apply() end

-- A new world destroyed the widget: forget it, never touch it again.
function M.forget()
  widget, parts, shown, failed, status, news = nil, nil, {}, false, nil, nil
end

return M
