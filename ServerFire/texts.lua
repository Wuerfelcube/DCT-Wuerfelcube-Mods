-- Messages in German and English. Other game languages get English.
local M = { lang = "auto" }

local T = {
  de = {
    prompt = "Feuer löschen",
    name = "Brand",
    started = "FEUER! %s brennt!",
    spread = "Das Feuer greift auf %s über!",
    grew = "Das Feuer an %s wird größer!",
    out = "%s gelöscht.",
    rekindle = "%s brennt wieder! Die Glut war noch nicht ganz aus.",
    still_burning = "%s brennt noch: erst löschen, dann einschalten.",
    restored = "%d Brand/Brände aus dem Spielstand brennen weiter.",
    no_rack = "Kein Rack im Blick.",
  },
  en = {
    prompt = "Put out fire",
    name = "Fire",
    started = "FIRE! %s is burning!",
    spread = "The fire spreads to %s!",
    grew = "The fire at %s is getting bigger!",
    out = "%s put out.",
    rekindle = "%s is burning again! The embers were not quite out.",
    still_burning = "%s is still burning: put it out first.",
    restored = "%d fire(s) from the save are still burning.",
    no_rack = "No rack in sight.",
  },
}

local KINDS = { started = "error", spread = "error", rekindle = "error", grew = "warning", out = "success", still_burning = "warning" }

local function lang()
  local l = M.lang
  if l == "auto" or not T[l] then
    local ok, g = pcall(DCT.language)
    l = ok and g or "en"
  end
  return T[l] and l or "en"
end

function M.get(key, ...)
  local s = T[lang()][key] or T.en[key] or key
  if select("#", ...) > 0 then s = string.format(s, ...) end
  return s
end

function M.say(key, ...)
  DCT.toast(M.get(key, ...), KINDS[key] or "info")
end

return M
