-- Sounds from the mod folder, on this PC only. The game's media player plays the file straight from disk.
-- Way of doing it from Office Cat by EvilGnome93 (MIT).
local M = { on = true }

local comp, player = nil, nil

local function ready()
  if comp and DCT.valid(comp) and player and DCT.valid(player) then return true end
  local pc = DCT.player()
  if not DCT.valid(pc) then return false end
  local here = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } }
  comp = pc:AddComponentByClass(DCT.object("/Script/MediaAssets.MediaSoundComponent"), false, here, false)
  comp.bAllowSpatialization = false
  player = StaticConstructObject(DCT.object("/Script/MediaAssets.MediaPlayer"), comp)
  comp:SetMediaPlayer(player)
  comp:Start()
  return true
end

-- name: a file in the sounds folder, e.g. "alarm.wav".
function M.play(name)
  if not M.on then return end
  local ok, err = pcall(function()
    if not ready() then return end
    local path = (DCT.mod.dir .. "/sounds/" .. name):gsub("\\", "/")
    player:OpenFile(path)
  end)
  if not ok then DCT.warn("sound %s: %s", name, tostring(err)) end
end

-- A new world destroyed the player controller and its component.
function M.forget() comp, player = nil, nil end

return M
