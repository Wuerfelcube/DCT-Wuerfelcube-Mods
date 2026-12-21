-- Co-op: the host's mod and the guests' mods talk to each other. The same file is in Server Fire, Reactor Meltdown and
-- Hacker Attack.
--
-- The host runs the rules. It sends its guests a snapshot (what burns, what is hot, ...) whenever it changes, and
-- events (messages, sounds). Guests build the same look from the snapshot and send requests ("put out this fire").
-- Two engine calls carry the text, both do nothing else in a released game:
--   host -> guest   PlayerController:ClientMessage(text)
--   guest -> host   PlayerController:ServerExecRPC(text), short texts only
-- Every player needs the mod. Only guests that said hello get messages.
local M = {}

local HEAD = "DCTC1"          -- version of the wire format
local CHUNK = 900             -- characters of a snapshot per message
local MAX_REQUEST = 120       -- the engine may refuse longer commands from a guest
local SEND_EVERY = 0.4        -- s: at most so often a new snapshot
local AGAIN_EVERY = 2         -- s: a guest applies the last snapshot again (racks can arrive later than it)
local NO_ANSWER = 30          -- s: then a guest is told that the host has no such mod
local NO_HELLO = 60           -- s: then the host is told that a guest has no such mod
local REACH = 400             -- cm from the camera, for the hold key of guests

local T = {
  de = {
    no_host = "%s: Der Host hat diese Mod nicht oder eine andere Version. Du siehst ihre Effekte nicht.",
    no_guest = "%s: Ein Mitspieler hat diese Mod nicht oder eine alte Version und sieht ihre Effekte nicht.",
    version = "%s: Version %s bei dir, %s beim Mitspieler. Bitte alle dieselbe Version installieren.",
  },
  en = {
    no_host = "%s: the host doesn't have this mod or has another version. You won't see its effects.",
    no_guest = "%s: a player doesn't have this mod or has an old version and won't see its effects.",
    version = "%s: version %s here, %s on the other player's PC. Please all install the same version.",
  },
}

local opt = nil               -- from M.start
local inbox = {}              -- received texts: hooks only put them here, the timer works on them
local peers = {}              -- host: address of a guest's controller -> { pc, seq }
local strangers = {}          -- host: address -> { since, told }
local seq, payload = 0, nil   -- host: number and text of the last snapshot
local sent_at = -1e9
local got, parts = nil, nil   -- guest: last snapshot { seq, fields }, and one that is still arriving
local applied_at, hello_at, waiting_since = -1e9, -1e9, nil
local told_no_host, told_version = false, false

local function now() return os.clock() end

local function say(key, ...)
  local l = opt.language and opt.language() or "auto"
  if not T[l] then
    local ok, g = pcall(DCT.language)
    l = ok and T[g] and g or "en"
  end
  DCT.toast(string.format(T[l][key], opt.name, ...), "warning")
end

-- Text <-> values. Only plain characters travel; everything else (umlauts too) as %XX.
local function esc(s) return (s:gsub("[^%w%-%.,:;_ ]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

local function pack(v)
  local t = type(v)
  if t == "number" then return "n" .. (math.type(v) == "integer" and tostring(v) or string.format("%.3f", v)) end
  if t == "boolean" then return v and "t" or "f" end
  if t == "nil" then return "z" end
  return "s" .. esc(tostring(v))
end

local function unpack_value(s)
  local k, rest = s:sub(1, 1), s:sub(2)
  if k == "n" then return math.tointeger(tonumber(rest)) or tonumber(rest) end
  if k == "t" then return true elseif k == "f" then return false elseif k == "s" then return unesc(rest) end
  return nil
end

local function pack_all(sep, ...)
  local out = {}
  for i = 1, select("#", ...) do out[i] = pack((select(i, ...))) end
  return table.concat(out, sep)
end

local function unpack_all(s, sep)
  local out, n = {}, 0
  if s == "" then return out, 0 end
  for part in (s .. sep):gmatch("(.-)" .. sep) do n = n + 1; out[n] = unpack_value(part) end
  return out, n
end
M._pack, M._unpack = pack_all, unpack_all

-- "host", "guest" or nil without a game.
function M.role()
  if not DCT.world() then return nil end
  local gs = DCT.game_state()
  if not gs then return nil end
  local ok, own = pcall(function() return gs:HasAuthority() end)
  if not ok then return nil end
  return own and DCT.has_authority() and "host" or "guest"
end

local function address(o)
  local ok, a = pcall(function() return o:GetAddress() end)
  return ok and a or nil
end

local function to_guest(pc, kind, rest)
  local ok, err = pcall(function() pc:ClientMessage(HEAD .. "|" .. opt.id .. "|" .. kind .. "|" .. rest, FName("Event"), 0.0) end)
  if not ok then DCT.warn("co-op, to a guest: %s", tostring(err)) end
end

local function to_host(kind, rest)
  local text = HEAD .. "|" .. opt.id .. "|" .. kind .. "|" .. rest
  if #text > MAX_REQUEST then DCT.warn("co-op: request too long: %s", text); return end
  local pc = DCT.player()
  if not DCT.valid(pc) then return end
  local ok, err = pcall(function() pc:ServerExecRPC(text) end)
  if not ok then DCT.warn("co-op, to the host: %s", tostring(err)) end
end

-- Host: a message for every guest, e.g. M.event("started", "Rack 3").
function M.event(name, ...)
  if next(peers) == nil then return end
  local rest = esc(name) .. "|" .. pack_all("|", ...)
  for _, p in pairs(peers) do if DCT.valid(p.pc) then to_guest(p.pc, "E", rest) end end
end

-- Guest: asks the host for something, e.g. M.request("out", key).
function M.request(name, ...)
  to_host("R", esc(name) .. "|" .. pack_all("|", ...))
end

local function send_snapshot(p)
  local n = math.max(1, math.ceil(#payload / CHUNK))
  for i = 1, n do
    to_guest(p.pc, "S", string.format("%d|%d|%d|%s", seq, i, n, payload:sub((i - 1) * CHUNK + 1, i * CHUNK)))
  end
  p.seq = seq
end

-- Host -------------------------------------------------------------------------------------------------------------

local function remote_players()
  local out = {}
  for _, pc in ipairs(DCT.find_all("DCTPlayerController")) do
    local ok, mine = pcall(function() return pc:IsLocalPlayerController() end)
    if ok and mine == false and DCT.valid(pc) then out[#out + 1] = pc end
  end
  return out
end

local looked_at = -1e9
local function look_at_players()
  if now() - looked_at < 2 then return end
  looked_at = now()
  local here = {}
  for _, pc in ipairs(remote_players()) do
    local a = address(pc)
    if a then
      here[a] = true
      if not peers[a] then
        local s = strangers[a] or { since = now() }
        strangers[a] = s
        if not s.told and now() - s.since > NO_HELLO then s.told = true; say("no_guest") end
      else
        strangers[a] = nil
      end
    end
  end
  for a in pairs(peers) do if not here[a] then peers[a] = nil end end
  for a in pairs(strangers) do if not here[a] then strangers[a] = nil end end
end

local function hello(pc, version, has)
  local a = address(pc)
  if not a then return end
  local p = peers[a]
  if not p then
    p = { pc = pc }
    peers[a] = p
    DCT.log("co-op: a guest with version %s joined", tostring(version))
    if version ~= opt.version then say("version", opt.version, tostring(version)) end
    to_guest(pc, "V", esc(opt.version))
  end
  p.pc = pc
  p.seq = has
  if payload and has ~= seq then send_snapshot(p) end
end

local function host_tick()
  look_at_players()
  if next(peers) == nil then payload = nil; return end
  if now() - sent_at < SEND_EVERY then return end
  sent_at = now()
  local fields = opt.snapshot()
  if not fields then return end                       -- the save is still loading
  local text = pack_all("~", table.unpack(fields))
  if text ~= payload then seq, payload = seq + 1, text end
  for _, p in pairs(peers) do
    if p.seq ~= seq and DCT.valid(p.pc) then send_snapshot(p) end
  end
end

-- Guest ------------------------------------------------------------------------------------------------------------

local function apply()
  applied_at = now()
  local ok, err = pcall(opt.on_state, got.fields)
  if not ok then DCT.warn("co-op, state from the host: %s", tostring(err)) end
end

local function guest_tick()
  waiting_since = waiting_since or now()
  if now() - hello_at >= (got and 15 or (now() - waiting_since < NO_ANSWER and 2 or 10)) then
    hello_at = now()
    to_host("H", esc(opt.version) .. "|" .. (got and got.seq or 0))
  end
  if not got and not told_no_host and now() - waiting_since > NO_ANSWER then told_no_host = true; say("no_host") end
  if got and now() - applied_at >= AGAIN_EVERY then apply() end
end

local function receive_part(rest)
  local s, i, n, text = rest:match("^(%d+)|(%d+)|(%d+)|(.*)$")
  s, i, n = tonumber(s), tonumber(i), tonumber(n)
  if not s then return end
  if not parts or parts.seq ~= s or i == 1 then parts = { seq = s, n = n, list = {} } end
  parts.list[i] = text
  for k = 1, parts.n do if not parts.list[k] then return end end
  got = { seq = s, fields = (unpack_all(table.concat(parts.list), "~")) }
  parts = nil
  apply()
end

-- Both -------------------------------------------------------------------------------------------------------------

local function work(role, m)
  local kind, rest = m.text:match("^(%u)|(.*)$")
  if not kind then return end
  if m.up and role == "host" then
    if not DCT.valid(m.pc) then return end
    if kind == "H" then
      local version, has = rest:match("^(.-)|(%d+)$")
      if version then hello(m.pc, unesc(version), tonumber(has)) end
    elseif kind == "R" and peers[address(m.pc) or 0] then
      local name, args = rest:match("^(.-)|(.*)$")
      if name then opt.on_request(unesc(name), (unpack_all(args, "|"))) end
    end
  elseif not m.up and role == "guest" then
    if kind == "S" then receive_part(rest)
    elseif kind == "E" then
      local name, args = rest:match("^(.-)|(.*)$")
      if name then opt.on_event(unesc(name), (unpack_all(args, "|"))) end
    elseif kind == "V" and not told_version and unesc(rest) ~= opt.version then
      told_version = true
      say("version", opt.version, unesc(rest))
    end
  end
end

-- Every 100 ms, called by the timer that M.start sets.
function M.tick()
  local list = inbox
  inbox = {}
  local role = M.role()
  if not role then return end
  for _, m in ipairs(list) do
    local ok, err = pcall(work, role, m)
    if not ok then DCT.warn("co-op message: %s", tostring(err)) end
  end
  if role == "host" then host_tick() else guest_tick() end
  if role == "guest" and opt.targets then M.watch_key(0.1) end
end

-- A new world: call it from "map_loaded".
function M.reset()
  inbox, peers, strangers = {}, {}, {}
  seq, payload, got, parts, waiting_since = 0, nil, nil, nil, nil
  applied_at, hello_at, sent_at = -1e9, -1e9, -1e9
  told_no_host, told_version = false, false
end

-- o: id, name, version, language() -> "auto"/"de"/"en",
--    snapshot() -> list of values or nil (host), on_state(list) (guest; also called again with the same list),
--    on_event(name, args) (guest), on_request(name, args) (host),
--    targets() -> list of { id, box, hold, fn } (guest, see watch_key)
function M.start(o)
  opt = o
  local head = HEAD .. "|" .. o.id .. "|"
  local function listen(path, up)
    local ok, err = pcall(DCT.hook, path, function(self, param)
      local text = param:get():ToString()
      if type(text) ~= "string" or text:sub(1, #head) ~= head then return end
      if #inbox < 400 then inbox[#inbox + 1] = { up = up, text = text:sub(#head + 1), pc = up and self:get() or nil } end
    end)
    if not ok then DCT.warn("co-op is off, no hook on %s: %s", path, tostring(err)) end
  end
  listen("/Script/Engine.PlayerController:ServerExecRPC", true)
  listen("/Script/Engine.PlayerController:ClientMessage", false)
  DCT.every(100, M.tick)
end

-- Helpers for guests ------------------------------------------------------------------------------------------------

-- The actor of a list that stands at the host's place key "x:y:z" (in 10 cm), or nil. The place can differ by
-- a rounding step between the PCs, so the nearest one counts.
function M.find_at(list, key, within)
  local x, y, z = tostring(key):match("^(%-?%d+):(%-?%d+):(%-?%d+)$")
  if not x then return nil end
  x, y, z = x * 10, y * 10, z * 10
  local best, best_d = nil, (within or 20) ^ 2
  for _, a in ipairs(list) do
    if DCT.valid(a) then
      local l = a:K2_GetActorLocation()
      local d = (l.X - x) ^ 2 + (l.Y - y) ^ 2 + (l.Z - z) ^ 2
      if d < best_d then best, best_d = a, d end
    end
  end
  return best
end

-- True once per `seconds` and key: one press can arrive in two ways.
local last_time = {}
function M.once(key, seconds)
  if last_time[key] and now() - last_time[key] < seconds then return false end
  last_time[key] = now()
  return true
end

-- How far along the line of sight a box is hit, or nil.
local function ray_box(f, d, b)
  local near, far = 0, REACH
  for _, a in ipairs({ { f.X, d.X, b.x, b.ex }, { f.Y, d.Y, b.y, b.ey }, { f.Z, d.Z, b.z, b.ez } }) do
    local o, v, c, h = a[1], a[2], a[3], a[4] + 8
    if math.abs(v) < 1e-6 then
      if math.abs(o - c) > h then return nil end
    else
      local t1, t2 = (c - h - o) / v, (c + h - o) / v
      if t1 > t2 then t1, t2 = t2, t1 end
      near, far = math.max(near, t1), math.min(far, t2)
      if near > far then return nil end
    end
  end
  return near
end

-- The game's own E prompt on something that exists only on a guest's PC may never finish there, because the game asks
-- the host about it. So on a guest the mod watches the E key itself: looking at a target and holding E long enough
-- calls its fn. hold = 0: a press is enough.
local held = nil          -- { id, t, done }
function M.watch_key(dt)
  local pc = DCT.player()
  if not DCT.valid(pc) or pc.bShowMouseCursor == true then held = nil; return end
  local ok, down = pcall(function() return pc:IsInputKeyDown({ KeyName = FName("E") }) end)
  if not ok or down ~= true then held = nil; return end
  if held and held.done then return end
  local list = opt.targets()
  if #list == 0 then return end
  local cam = pc.PlayerCameraManager
  if not DCT.valid(cam) then return end
  local from, rot = cam:GetCameraLocation(), cam:GetCameraRotation()
  local p, y = math.rad(rot.Pitch), math.rad(rot.Yaw)
  local dir = { X = math.cos(p) * math.cos(y), Y = math.cos(p) * math.sin(y), Z = math.sin(p) }
  local best, best_d = nil, math.huge
  for _, t in ipairs(list) do
    local d = ray_box(from, dir, t.box)
    if d and d < best_d then best, best_d = t, d end
  end
  local fresh = held == nil
  if not best then held = { id = false, t = 0 }; return end
  if not held or held.id ~= best.id then held = { id = best.id, t = 0 } else held.t = held.t + dt end
  if held.t >= best.hold and (best.hold > 0 or fresh) then held.done = true; best.fn() end
end

return M
