-- Hacker Attack: hackers break in now and then (ransomware, DDoS, data theft, crypto mining). Fend them off at the
-- security terminal, a desk with a monitor you build yourself, by winning the defence game on its screen. A port
-- scan can warn you before an attack. See README.md. The host (or the single player) runs the attacks; in co-op every
-- player sees them and can fend them off at a terminal (coop.lua).
local attack = require("attack")
local look = require("look")
local screen = require("screen")
local texts = require("texts")
local sound = require("sound")
local coop = require("coop")
local hud = require("hud")

local TERMINAL = "SecurityTerminal"   -- id of the buildable (buildables/terminal.json): never change it

local DEFAULTS = {
  enabled = true, language = "auto", difficulty = "normal", warnings = true, warn_seconds = 90,
  kind_ransomware = true, kind_ddos = true, kind_breach = true, kind_cryptojack = true,
  attack_minutes = 40, start_racks = 2, spread_seconds = 60, max_racks = 20,
  steal_per_minute = 2000, ransom = 60000, give_up_minutes = 15,
  wave_every = 30, wave_seconds = 12, upload_minutes = 5, breach_fine = 150000, fires = true, fire_chance = 4,
  lockout_seconds = 20, fail_spread = 2, safe_minutes = 10, switch_off = true, alarm_repeat = 60,
  randomness = 50, sound = true, light = true, test_key = false,
}

local function clamp(v, lo, hi, def)
  v = tonumber(v)
  if not v or v ~= v then return def end
  return math.max(lo, math.min(hi, v))
end

local cfg
local function read_settings()
  local c = DCT.config(DEFAULTS)
  c.attack_minutes = clamp(c.attack_minutes, 1, 10000, 40)
  c.warn_seconds = clamp(c.warn_seconds, 15, 600, 90)
  c.start_racks = math.floor(clamp(c.start_racks, 1, 50, 2))
  c.spread_seconds = clamp(c.spread_seconds, 5, 3600, 60)
  c.max_racks = math.floor(clamp(c.max_racks, 1, 500, 20))
  c.steal_per_minute = clamp(c.steal_per_minute, 0, 1e7, 2000)
  c.ransom = math.floor(clamp(c.ransom, 0, 1e9, 60000))
  c.give_up_minutes = clamp(c.give_up_minutes, 1, 600, 15)
  c.wave_every = clamp(c.wave_every, 5, 600, 30)
  c.wave_seconds = clamp(c.wave_seconds, 2, 120, 12)
  c.upload_minutes = clamp(c.upload_minutes, 0.5, 120, 5)
  c.breach_fine = math.floor(clamp(c.breach_fine, 0, 1e9, 150000))
  c.fire_chance = clamp(c.fire_chance, 0, 100, 4)
  if c.difficulty ~= "easy" and c.difficulty ~= "hard" then c.difficulty = "normal" end
  c.lockout_seconds = clamp(c.lockout_seconds, 0, 600, 20)
  c.fail_spread = math.floor(clamp(c.fail_spread, 0, 50, 2))
  c.safe_minutes = clamp(c.safe_minutes, 0, 600, 10)
  c.randomness = clamp(c.randomness, 0, 100, 50)
  c.alarm_repeat = clamp(c.alarm_repeat, 0, 3600, 60)
  cfg = c
  attack.cfg = c
  texts.lang = c.language
  sound.on = c.sound ~= false
  look.light = c.light ~= false
end
read_settings()

local active = false      -- a game is running and its save is read
local function active_game() return active end

local function addr(o)
  local ok, a = pcall(function() return o:GetAddress() end)
  return ok and a or nil
end

local function pos_of(a)
  local l = a:K2_GetActorLocation()
  return l.X, l.Y, l.Z
end

local function place_key(a)
  local x, y, z = pos_of(a)
  return string.format("%d:%d:%d", math.floor(x / 10 + 0.5), math.floor(y / 10 + 0.5), math.floor(z / 10 + 0.5))
end

local function host()
  return DCT.game_state() ~= nil and DCT.has_authority()
end

-- The game ------------------------------------------------------------------------------------------------------

attack.env = {
  racks = function() return DCT.find_all("DCTServerRack") end,
  rack_valid = function(r) return DCT.valid(r) end,
  rack_key = place_key,
  pos = pos_of,
  is_on = function(r)
    local ok, on = pcall(function() return r.bPoweredOn == true end)
    return ok and on
  end,
  set_on = function(r, on)
    local ok, err = pcall(function() r:SetPoweredOn(on) end)
    if not ok then DCT.warn("could not switch a rack %s: %s", on and "on" or "off", tostring(err)) end
  end,
  -- Takes what is there, up to the amount. Returns what it took.
  steal = function(amount, category)
    local have = math.floor(tonumber(DCT.money()) or 0)
    local take = math.min(amount, math.max(0, have))
    if take > 0 and DCT.spend_money(take, category or "other") then return take end
    return 0
  end,
  pay = function(amount) return DCT.spend_money(amount, "other") end,
  refund = function(amount) pcall(DCT.add_money, amount, "other") end,
}

-- With Server Fire 0.2.1 or newer: mining racks can catch fire.
attack.env.ignite = function(rack)
  if not DCT.is_loaded("ServerFire") then return false end
  local api = DCT.import("ServerFire")
  if not api or not api.ignite then return false end
  local ok, yes = pcall(api.ignite, rack)
  return ok and yes == true
end

-- What is going on, for the prompts and the monitor: from the rules on the host, from the host's snapshot on a guest.
-- { attack = { id, kind, strength, wait, cost } or nil, scan = { id, strength } or nil, difficulty }

local mirror = nil      -- guest: { attack, scan, difficulty, terms = { { key, yaw }, ... } }
local last_id = 0
local function id_of(t)
  if not t.id then last_id = last_id + 1; t.id = last_id end
  return t.id
end

local function situation()
  if not host() then return mirror or {} end
  local a, s = attack.attack, attack.scan
  return {
    attack = a and { id = id_of(a), kind = a.kind, strength = a.strength, wait = attack.locked_for(), cost = attack.pay_cost(),
                     stolen = a.stolen, upload = a.kind == "breach" and a.upload or nil } or nil,
    scan = s and { id = id_of(s), strength = s.strength, left = math.max(0, s.ends_at - attack.now) } or nil,
    difficulty = cfg.difficulty,
  }
end

-- What a player did at the monitor. On the host at once, from a guest as a request. True when it worked (host only).
local function carry_out(what, id, more)
  local a, s = attack.attack, attack.scan
  if what == "won" and a and a.id == id then return attack.defend(more == true)
  elseif what == "lost" and a and a.id == id then return attack.fail()
  elseif what == "pay" and a and a.id == id then return attack.pay_off()
  elseif what == "patched" and s and s.id == id then return attack.patch()
  elseif what == "scan_lost" and s and s.id == id then attack.scan_failed(); return true
  elseif what == "firewall" and id == attack.firewall + 1 then return attack.buy_firewall()
  end
  return false
end

local function act(what, id, more)
  if host() then return carry_out(what, id, more) end
  coop.request(what, id, more)
  return false
end

-- Security terminals ---------------------------------------------------------------------------------------------

local terms = {}        -- place key -> { id, prompt, action, box }
local use_terminal      -- below

-- Every terminal: { key, id, x, y, z, yaw }. A guest takes the host's list.
local function terminals()
  local out = {}
  if not host() then
    for _, t in ipairs(mirror and mirror.terms or {}) do
      local x, y, z = t.key:match("^(%-?%d+):(%-?%d+):(%-?%d+)$")
      if x then out[#out + 1] = { key = t.key, id = t.key .. "/" .. t.yaw, x = x * 10, y = y * 10, z = z * 10, yaw = t.yaw } end
    end
    return out
  end
  local ok, list = pcall(DCT.placed, TERMINAL)
  if not ok or type(list) ~= "table" then return out end
  for _, a in ipairs(list) do
    if DCT.valid(a) then
      local x, y, z = pos_of(a)
      local okr, rot = pcall(function() return a:K2_GetActorRotation() end)
      out[#out + 1] = { key = place_key(a), id = addr(a), x = x, y = y, z = z, yaw = okr and rot and tonumber(rot.Yaw) or 0 }
    end
  end
  return out
end

local function prompt_action()
  local now = situation()
  if now.attack then return texts.get("prompt_defend") end
  if now.scan then return texts.get("prompt_patch") end
  return texts.get("prompt_open")
end

local function beacon_state()
  local now = situation()
  if now.attack then return "alarm" end
  if now.scan then return "scan" end
  return nil
end

-- The terminal's box from its model (desk 76 x 150 cm, 150 cm high), turned with the object.
local function terminal_box(t)
  local c, s = math.abs(math.cos(math.rad(t.yaw))), math.abs(math.sin(math.rad(t.yaw)))
  local hx, hy = 38, 75
  return { x = t.x, y = t.y, z = t.z + 75, ex = hx * c + hy * s, ey = hx * s + hy * c, ez = 75 }
end

local function drop_terminal(key)
  local t = terms[key]
  if t and t.prompt then pcall(t.prompt.remove) end
  terms[key] = nil
  DCT.blocks_clear("termbox_" .. key)
  look.unbeacon(key)
end

-- One press can come from the game's prompt and from the key watch of a guest.
local function press_terminal() if coop.once("terminal", 0.7) then use_terminal() end end

-- Keeps one invisible box with the E prompt and one beacon on every terminal. Every 2 s and after changes.
local function refresh_terminals()
  local seen = {}
  local action, state = prompt_action(), beacon_state()
  for _, p in ipairs(terminals()) do
    local key = p.key
    seen[key] = true
    local t = terms[key]
    if t and t.id ~= p.id then drop_terminal(key); t = nil end
    if not t then
      t = { id = p.id, box = terminal_box(p) }
      terms[key] = t
      local ok, err = pcall(function()
        local b = t.box
        local pad = 8
        local box = DCT.block(b.x - b.ex - pad, b.y - b.ey - pad, b.z - b.ez, b.x + b.ex + pad, b.y + b.ey + pad,
          b.z + b.ez + pad, { hidden = true, solid = false, group = "termbox_" .. key })
        t.action = action
        t.prompt = DCT.prompt(box, { action = action, name = texts.get("terminal"), fn = press_terminal })
      end)
      if not ok then DCT.warn("no prompt at the terminal: %s", tostring(err)) end
    end
    if t.prompt and t.action ~= action then
      t.action = action
      pcall(t.prompt.text, action, texts.get("terminal"))
    end
    look.beacon(key, t.box, state)
  end
  for key in pairs(terms) do if not seen[key] then drop_terminal(key) end end
  for _, key in ipairs(look.beacon_keys()) do if not seen[key] then look.unbeacon(key) end end
end

-- Views and messages ---------------------------------------------------------------------------------------------

local playing = nil     -- { id, scan } of the attack or scan the open monitor is about
local menu

-- Somebody else was faster, or the attack ended: a round about it makes no sense any more.
local function close_stale()
  if not playing or not screen.is_playing() then return end
  local now = situation()
  local t = playing.scan and now.scan or not playing.scan and now.attack or nil
  if t and t.id == playing.id then return end
  playing = nil
  screen.close()
  texts.say("over")
end

local marked
local function refresh_all()
  refresh_terminals()
  close_stale()
end

marked = {}             -- rack key -> { rack, style }, on the host for the guests' snapshot
attack.view = {
  mark = function(rack, style)
    local key = place_key(rack)
    marked[key] = style and { rack = rack, style = style } or nil
    if style then look.mark(key, rack, style) else look.unmark(key) end
  end,
  changed = function()
    local ok, err = pcall(refresh_all)
    if not ok then DCT.warn("terminals: %s", tostring(err)) end
  end,
}

-- Message and sound for what happened, on this PC. kind: of the attack; x, y: numbers of the event.
local function announce(event, kind, x, y)
  DCT.log("event %s %s %s %s", tostring(event), tostring(kind), tostring(x), tostring(y))
  if (event == "attack" or event == "scan") then
    DCT.after(4000, function() if (host() or mirror) and #terminals() == 0 then texts.say("no_terminal") end end)
  end
  if event == "attack" then
    texts.say("attack_" .. kind, x or 0); sound.play("hack.wav")
  elseif event == "scan" then
    texts.say("scan", x or 90); sound.play("alarm.wav")
  elseif event == "patched" then
    texts.say("patched")
  elseif event == "spread" then
    texts.say(kind == "cryptojack" and "spread_mining" or "spread", x or 0); sound.play("alarm.wav")
  elseif event == "wave" then
    texts.say("wave", x or 0)
  elseif event == "upload" then
    texts.say("upload", x or 0); sound.play("alarm.wav")
  elseif event == "leaked" then
    texts.say("leaked", texts.money(x or 0)); sound.play("lose.wav")
  elseif event == "fire" then
    texts.say("fire")
  elseif event == "reminder" then
    texts.say("reminder", texts.get("kind_" .. kind))
  elseif event == "still_locked" then
    texts.say("still_locked")
  elseif event == "failed" then
    texts.say("failed_" .. kind, x or 0, y or 0); sound.play("alarm.wav")
  elseif event == "defended" then
    if x and (y or 0) > 0 then texts.say("defended_traced", texts.money(y)) else texts.say("defended", texts.get("kind_" .. kind)) end
  elseif event == "paid_off" then
    texts.say("paid_off_" .. kind, texts.money(x or 0))
  elseif event == "no_money" or event == "no_money_firewall" then
    texts.say("no_money", texts.money(x or 0))
  elseif event == "firewall" then
    texts.say("firewall", x or 0)
  elseif event == "left" then
    texts.say("left", texts.money(x or 0))
  elseif event == "nothing_left" then
    texts.say("nothing_left")
  elseif event == "calmed" then
    texts.say("calmed")
  end
end

attack.emit = function(event, a, x, y)
  local kind = a and a.kind or nil
  announce(event, kind, x, y)
  coop.event(event, kind, x, y)
end

-- The monitor -----------------------------------------------------------------------------------------------------

local function who_line(kind, strength)
  return texts.get("who_attack", texts.get("kind_" .. kind), texts.get("strength_" .. strength))
end

local function open_game(opts, about)
  playing = about
  if not screen.open(opts) then playing = nil; texts.say("menu_open") end
end

local function training(game)
  open_game({ game = game, training = true, strength = 1, difficulty = situation().difficulty or cfg.difficulty, bonus = attack.firewall })
end

-- The terminal's own menu while all is calm: state, training, firewall upgrade.
local GAMES = { "firewall", "ipfilter", "processes", "backdoor" }
menu = DCT.ui.menu({
  title = texts.get("terminal"), width = 640, height = 560,
  build = function(m)
    m:text(texts.get("menu_state", attack.firewall, attack.MAX_FIREWALL))
    m:section(texts.get("menu_training"))
    for _, game in ipairs(GAMES) do
      m:item(texts.get("game_" .. game), texts.get("train_" .. game), nil, function()
        menu:close()
        DCT.after(150, function() training(game) end)
      end)
    end
    m:section(texts.get("menu_upgrade"))
    local price = attack.firewall_price()
    if price then
      m:item(texts.get("upgrade", attack.firewall + 1), texts.get("upgrade_detail"), texts.money(price) .. " $", function()
        if act("firewall", attack.firewall + 1) then menu:refresh() end    -- a guest's menu follows with the next snapshot
      end)
    else
      m:text(texts.get("upgrade_max"))
    end
    m:button(texts.get("btn_close_menu"), "Secondary", function() menu:close() end)
  end,
})

use_terminal = function()
  if screen.is_open() or menu:is_open() then return end
  if not host() and not mirror then texts.say("no_state"); return end
  local now = situation()
  local a, s = now.attack, now.scan
  if a then
    local wait = a.lock_until and a.lock_until - os.clock() or a.wait or 0
    if wait > 0 then texts.say("locked", math.ceil(wait)); return end
    open_game({
      game = attack.GAME[a.kind], strength = a.strength, difficulty = now.difficulty, bonus = attack.firewall,
      who = who_line(a.kind, a.strength), done_key = "msg_won_" .. a.kind,
      pay = a.cost > 0 and a.cost or nil, pay_label = "btn_pay_" .. a.kind,
      on_result = function(result, traced)
        playing = nil
        if result == "won" then act("won", a.id, traced == true)
        elseif result == "lost" then act("lost", a.id) end
      end,
      -- True closes the monitor. A guest's closes when the host's answer comes.
      on_pay = function()
        local about = playing
        if host() then playing = nil end
        local paid = act("pay", a.id)
        if not paid then playing = about end
        return paid
      end,
    }, { id = a.id })
  elseif s then
    open_game({
      game = "backdoor", strength = s.strength, difficulty = now.difficulty, bonus = attack.firewall,
      who = texts.get("who_scan", texts.get("strength_" .. s.strength)), done_key = "msg_patched",
      on_result = function(result)
        playing = nil
        if result == "won" then act("patched", s.id)
        elseif result == "lost" then act("scan_lost", s.id) end
      end,
    }, { id = s.id, scan = true })
  else
    local ok, opened = pcall(menu.open, menu)
    if not ok or not opened then texts.say("menu_open") end
  end
end

-- Co-op ------------------------------------------------------------------------------------------------------------

local STYLES = { lock = true, hijack = true, source = true, wave = true }
local seen_marks = {}   -- guest: rack key -> { rack, style }

local function mirror_state(fields)
  local old = mirror
  local m = { difficulty = fields[2], terms = {} }
  local firewall = math.max(0, math.min(attack.MAX_FIREWALL, math.tointeger(fields[1]) or 0))
  local now_marked, racks = {}, nil
  for i = 3, #fields do
    local what, rest = tostring(fields[i]):match("^(%u),(.*)$")
    if what == "A" then
      local id, kind, strength, cost, fails, lockout = rest:match("^(%d+),(%a+),(%d),(%d+),(%d+),(%d+)$")
      if id and attack.GAME[kind] then
        local a = { id = tonumber(id), kind = kind, strength = tonumber(strength), cost = tonumber(cost), fails = tonumber(fails) }
        local before = old and old.attack
        if before and before.id == a.id then
          -- one more lost round since the last snapshot: the terminal is locked from now on
          a.lock_until = a.fails > before.fails and os.clock() + tonumber(lockout) or before.lock_until
        end
        m.attack = a
      end
    elseif what == "I" then
      local upload, stolen, scan_left = rest:match("^(%-?[%d%.]+),(%d+),(%d+)$")
      if upload then m.info = { upload = tonumber(upload), stolen = tonumber(stolen), scan_left = tonumber(scan_left) } end
    elseif what == "S" then
      local id, strength = rest:match("^(%d+),(%d)$")
      if id then m.scan = { id = tonumber(id), strength = tonumber(strength) } end
    elseif what == "T" then
      local key, yaw = rest:match("^(.-),(%-?%d+)$")
      if key then m.terms[#m.terms + 1] = { key = key, yaw = tonumber(yaw) } end
    elseif what == "M" then
      local key, style = rest:match("^(.-),(%a+)$")
      if key and STYLES[style] then
        now_marked[key] = true
        local k = seen_marks[key]
        if not k or not DCT.valid(k.rack) or k.style ~= style then
          racks = racks or DCT.find_all("DCTServerRack")
          local rack = coop.find_at(racks, key)       -- nil: not here yet, the next round finds it
          if rack then seen_marks[key] = { rack = rack, style = style }; look.mark(key, rack, style) end
        end
      end
    end
  end
  for key in pairs(seen_marks) do
    if not now_marked[key] then seen_marks[key] = nil; look.unmark(key) end
  end
  if m.attack and m.info then
    m.attack.stolen = m.info.stolen
    if m.attack.kind == "breach" and m.info.upload >= 0 then m.attack.upload = m.info.upload end
  end
  if m.scan and m.info then m.scan.left = m.info.scan_left; m.scan.got = os.clock() end
  mirror = m
  local upgraded = firewall ~= attack.firewall
  attack.firewall = firewall
  refresh_all()
  if upgraded and menu:is_open() then menu:refresh() end
end

coop.start({
  id = "HA", name = "Hacker Attack", version = DCT.mod.version,
  language = function() return cfg.language end,
  snapshot = function()
    if not active_game() then return nil end
    local now = situation()
    local out = { attack.firewall, cfg.difficulty }
    local a, s = now.attack, now.scan
    if a then
      out[#out + 1] = string.format("A,%d,%s,%d,%d,%d,%d", a.id, a.kind, a.strength, a.cost, attack.attack.fails, math.floor(cfg.lockout_seconds))
    end
    if s then out[#out + 1] = string.format("S,%d,%d", s.id, s.strength) end
    if a or s then   -- for the guests' panel (older versions skip it)
      out[#out + 1] = string.format("I,%.1f,%d,%d", a and a.upload or -1, a and math.floor(a.stolen or 0) or 0,
        s and math.ceil(s.left) or 0)
    end
    local list = {}
    for _, t in ipairs(terminals()) do list[#list + 1] = string.format("T,%s,%d", t.key, math.floor(t.yaw + 0.5)) end
    for key, k in pairs(marked) do
      if DCT.valid(k.rack) then list[#list + 1] = "M," .. key .. "," .. k.style
      else marked[key] = nil; look.unmark(key) end      -- demolished
    end
    table.sort(list)
    for _, e in ipairs(list) do out[#out + 1] = e end
    return out
  end,
  on_state = mirror_state,
  on_event = function(name, args)
    local kind = args[1]
    if kind ~= nil and not attack.GAME[kind] then return end
    announce(name, kind, args[2], args[3])
  end,
  on_request = function(name, args)
    if not active_game() then return end
    if carry_out(name, args[1], args[2]) and name == "firewall" and menu:is_open() then menu:refresh() end
  end,
  targets = function()
    local out = {}
    if screen.is_open() or menu:is_open() then return out end
    for key, t in pairs(terms) do out[#out + 1] = { id = key, box = t.box, hold = 0, fn = press_terminal } end
    return out
  end,
})

-- Kept with the save ----------------------------------------------------------------------------------------------

DCT.save_data()        -- starts the watch, so that the attack is written with every save
local saved = nil
local lost_input = false

attack.changed = function()
  if not active or not host() then return end
  local data = DCT.save_data()
  if data then data.hacker = attack.snapshot(); data.attack = nil end
end

DCT.on("map_loaded", function()
  active, saved = false, nil
  lost_input = lost_input or screen.is_open()
  playing, mirror, marked, seen_marks = nil, nil, {}, {}
  coop.reset()
  screen.forget()
  hud.forget()
  look.forget()
  attack.reset()
  terms = {}
  pcall(DCT.blocks_clear)
  sound.forget()
end)

DCT.on("save_loaded", function()
  local data = DCT.save_data()
  saved = data and data.hacker or nil
  -- a save of version 0.1: only ransomware
  if not saved and data and type(data.attack) == "table" and data.attack.locked then
    local o = data.attack
    saved = { firewall = 0, attack = { kind = "ransomware", strength = o.strength, stolen = o.stolen, temper = o.temper,
      fails = o.fails, elapsed = o.elapsed, left = o.left, racks = o.locked } }
  end
end)

DCT.on("game_ready", function()
  read_settings()
  if lost_input then
    lost_input = false
    local pc = DCT.player()
    if DCT.valid(pc) and not pc.bShowMouseCursor then
      pcall(function() DCT.object("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_GameOnly(pc, true) end)
    end
  end
  DCT.after(3000, function()
    DCT.log("%d rack(s), %d security terminal(s)", #DCT.find_all("DCTServerRack"), #terminals())
    if host() then
      local n = attack.restore(saved)
      if n > 0 and attack.attack then texts.say("restored", texts.get("kind_" .. attack.attack.kind)) end
    end
    saved = nil
    active = true
    refresh_terminals()
    attack.changed()
  end)
end)

DCT.on("data_reloaded", read_settings)    -- Ctrl+F7

-- The clock -------------------------------------------------------------------------------------------------------

local RULES_MS, SCREEN_MS, LOOK_MS = 500, 50, 100

DCT.every(RULES_MS, function()
  if not active or not host() then return end
  attack.tick(RULES_MS / 1000)
end)

DCT.every(SCREEN_MS, function()
  if not screen.is_open() then return end
  local ok, err = pcall(screen.tick, SCREEN_MS / 1000)
  if not ok then
    DCT.warn("terminal screen closed: %s", tostring(err))
    pcall(screen.close)
  end
end)

DCT.every(LOOK_MS, function()
  if not active then return end
  look.animate(LOOK_MS / 1000)
end)

DCT.every(2000, function()
  if not active then return end
  refresh_terminals()
end)

-- The panel at the right edge: what is going on and where to go.
local function player_view()
  local ok, p, yaw = pcall(function()
    local pc = DCT.player()
    local pawn = pc.Pawn
    if not DCT.valid(pawn) then return nil end
    local l = pawn:K2_GetActorLocation()
    local okr, r = pcall(function() return pc:GetControlRotation() end)
    if not okr or not r then r = pawn:K2_GetActorRotation() end
    return l, tonumber(r.Yaw) or 0
  end)
  if ok then return p, yaw end
  return nil
end

local function nearest(list, p)
  local best, bd = nil, math.huge
  for _, at in ipairs(list) do
    local d = (at.x - p.X) ^ 2 + (at.y - p.Y) ^ 2
    if d < bd then best, bd = at, d end
  end
  return best
end

-- The big alarm in the middle: when an attack or scan starts, and again every alarm_repeat seconds while it runs.
-- If the panels can't be drawn (hud.ok == false), messages in the corner take over, every 20 s.
local alarmed = nil     -- { key, at }

local function alarm(info, again)
  local scan = info.state == "scan"
  local title = scan and texts.get("alarm_scan") or texts.get("alarm_title", texts.get("kind_" .. info.kind):upper())
  if again then title = texts.get(scan and "alarm_again_scan" or "alarm_again") end
  local body = scan and texts.get("hud_scan_what", math.ceil(info.scan_left or 0)) or texts.get("hud_what_" .. info.kind)
  if not scan and (info.racks or 0) > 0 then body = body .. "\n" .. texts.get("hud_racks_" .. info.kind, info.racks) end
  local todo
  if not info.has_terminal then todo = texts.get("alarm_build")
  elseif info.terminal_way then todo = texts.get("alarm_go_way", info.terminal_way)
  else todo = texts.get("alarm_go") end
  local shown = hud.ok ~= false and hud.alert(title, body, todo, again and 5 or 8, scan)
  sound.play(scan and "alarm.wav" or "hack.wav")
  DCT.log("alarm %s%s: %s / %s", info.state, again and " (again)" or "", title, todo)
  if not shown then
    DCT.toast(title .. " " .. todo, "error")
  end
end

local function update_hud()
  local now = situation()
  local a, s = now.attack, now.scan
  if not (a or s) then alarmed = nil end
  if not (a or s) or screen.is_open() or menu:is_open() then hud.hide(); hud.alert_hide(); return end
  local p, yaw = player_view()
  local info = { state = a and "attack" or "scan" }
  if a then
    info.kind, info.strength, info.stolen, info.upload = a.kind, a.strength, a.stolen, a.upload
    info.lock = a.lock_until and (a.lock_until - os.clock()) or a.wait or 0
    local places = {}
    for _, k in pairs(host() and marked or seen_marks) do
      if DCT.valid(k.rack) then
        local x, y = pos_of(k.rack)
        places[#places + 1] = { x = x, y = y }
      end
    end
    info.racks = #places
    if p and #places > 0 then info.rack_way = hud.way(nearest(places, p), p, yaw) end
  else
    info.scan_left = s.left and (s.got and s.left - (os.clock() - s.got) or s.left) or 0
  end
  local list = terminals()
  info.has_terminal = #list > 0
  if p and #list > 0 then info.terminal_way = hud.way(nearest(list, p), p, yaw) end
  hud.show(info)
  local key = (a and ("A" .. a.id)) or ("S" .. s.id)
  if not alarmed or alarmed.key ~= key then
    alarmed = { key = key, at = os.clock() }
    alarm(info, false)
  elseif cfg.alarm_repeat > 0 and os.clock() - alarmed.at >= cfg.alarm_repeat then
    alarmed.at = os.clock()
    alarm(info, true)
  elseif hud.ok == false and os.clock() - (alarmed.toast or 0) >= 20 then
    alarmed.toast = os.clock()
    DCT.toast(texts.get(a and "alarm_again" or "alarm_again_scan") .. " " .. (info.has_terminal and
      texts.get("alarm_go_way", info.terminal_way or "?") or texts.get("alarm_build")), "error")
  end
end

DCT.every(100, function()
  local ok, err = pcall(hud.tick, 0.1)
  if not ok then DCT.warn("alarm: %s", tostring(err)) end
end)

-- Ctrl+Shift+I: shows the alarm and the panel for a few seconds, to check that they appear (no attack needed).
DCT.key("I", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key then return end
  DCT.log("display test: alarm box and info panel")
  local info = { state = "attack", kind = "ransomware", strength = 2, racks = 3, stolen = 0, has_terminal = #terminals() > 0 }
  local ok, err = pcall(function()
    local p, yaw = player_view()
    local list = terminals()
    if p and #list > 0 then info.terminal_way = hud.way(nearest(list, p), p, yaw) end
    hud.show(info)
    hud.alert(texts.get("alarm_test"), texts.get("hud_what_ransomware"),
      info.has_terminal and texts.get("alarm_go_way", info.terminal_way or "?") or texts.get("alarm_build"), 6)
    sound.play("hack.wav")
    DCT.after(6000, function() if not situation().attack and not situation().scan then hud.hide() end end)
  end)
  DCT.log("display test: %s, panel %s", ok and "done" or tostring(err), tostring(hud.ok))
  if not ok or hud.ok == false then DCT.toast(texts.get("alarm_test_failed"), "error") end
end)

DCT.every(250, function()
  if not active then hud.hide(); return end
  local ok, err = pcall(update_hud)
  if not ok then DCT.warn("hud: %s", tostring(err)) end
end)

-- Keys ------------------------------------------------------------------------------------------------------------

DCT.key("LEFT_MOUSE_BUTTON", function()
  if not screen.is_open() then return end
  local ok, err = pcall(screen.click)
  if not ok then DCT.warn("terminal click: %s", tostring(err)); pcall(screen.close) end
end)

DCT.key("ESCAPE", function() if screen.is_open() then screen.close() end end)

-- Ctrl+Shift+H: an attack now (level 2), each press the next kind: ransomware, DDoS, data theft, crypto mining.
local next_test = 1
DCT.key("H", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key or not active or not host() then return end
  if attack.attack then texts.say("busy"); return end
  local kind = attack.KINDS[next_test]
  next_test = next_test % #attack.KINDS + 1
  if not attack.start(kind, 2, "test") then texts.say("no_racks") end
end)

-- Ctrl+Shift+P: a port scan now (warning before an attack).
DCT.key("P", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key or not active or not host() then return end
  if attack.attack or attack.scan then texts.say("busy"); return end
  attack.start_scan(nil, 2)
end)

-- Ctrl+Shift+J: the attack (or scan) ends, every rack back on (in case something goes wrong).
DCT.key("J", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key or not active or not host() then return end
  if screen.is_open() then screen.close() end
  attack.calm()
end)

-- Ctrl+Shift+U: the terminal from anywhere (for testing without a terminal).
DCT.key("U", { "CONTROL", "SHIFT" }, function()
  if not cfg.test_key or not active then return end
  use_terminal()
end)

DCT.log("Hacker Attack %s loaded", DCT.mod.version)
