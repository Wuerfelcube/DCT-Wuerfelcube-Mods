-- Messages in German and English. Other game languages get English.
local M = { lang = "auto" }

local T = {
  de = {
    reactor = "Reaktor",
    prompt_scram = "Notabschaltung (SCRAM)",
    prompt_clean = "Dekontaminieren",
    incident = "STÖRFALL! %s heizt sich auf. Hingehen und E halten für die Notabschaltung!",
    warm = "%s wird heiß: %d %%",
    critical = "KRITISCH! %s bei %d %%. Sofort abschalten!",
    meltdown = "KERNSCHMELZE in %s! %d Rack(s) ohne Strom. Zum Aufräumen E am Reaktor halten.",
    blast_fire = "Die Explosion hat %d Rack(s) in Brand gesetzt!",
    scram = "%s notabgeschaltet. Die angeschlossenen Racks sind %d s ohne Strom.",
    back_online = "%s liefert wieder Strom.",
    cooled = "%s ist wieder abgekühlt.",
    still_dark = "%s ist geschmolzen: erst dekontaminieren, dann laufen die Racks wieder.",
    no_money = "Nicht genug Geld für die Dekontamination (%s $).",
    cleaned = "%s dekontaminiert (%s $). Die Racks laufen wieder.",
    restored = "%d Reaktor(en) aus dem Spielstand sind heiß oder geschmolzen.",
    no_reactor = "Kein Reaktor im Blick.",
    busy = "Dieser Reaktor hat schon eine Störung oder ist geschmolzen.",
    calm = "%d Reaktor(en) beruhigt, alle Racks wieder an.",
    thousands = ".",
    b_incident = "STÖRFALL AM REAKTOR",
    b_warm = "REAKTOR WIRD HEISS",
    b_critical = "KRITISCH: KERNSCHMELZE DROHT",
    b_molten = "KERNSCHMELZE",
    b_scram = "NOTABSCHALTUNG: REAKTOR KÜHLT AB",
    b_more = "  (+%d weitere)",
    b_place = "%s, %s",
    b_place_heat = "%s, %d %% Kerntemperatur, %s",
    b_eta = "Kernschmelze in etwa %d Sekunden!",
    b_rising = "Die Temperatur steigt.",
    b_falling = "Die Temperatur sinkt.",
    b_do_scram = "Was tun: Hingehen, den Reaktor ansehen und E %s Sekunden halten (Notabschaltung).",
    b_dark = "Alle Racks an diesem Reaktor und in %d m Umkreis sind ohne Strom.",
    b_do_clean = "Was tun: Den Reaktor ansehen und E %s Sekunden halten, um ihn zu dekontaminieren (%s $).",
    b_scram_info = "Die angeschlossenen Racks sind kurz ohne Strom und laufen danach von selbst wieder.",
    b_here = "direkt bei dir",
    b_ahead = "%d m vor dir",
    b_behind = "%d m hinter dir",
    b_left = "%d m links von dir",
    b_right = "%d m rechts von dir",
  },
  en = {
    reactor = "Reactor",
    prompt_scram = "Emergency shutdown (SCRAM)",
    prompt_clean = "Decontaminate",
    incident = "MALFUNCTION! %s is heating up. Go there and hold E for an emergency shutdown!",
    warm = "%s is getting hot: %d %%",
    critical = "CRITICAL! %s at %d %%. Shut it down now!",
    meltdown = "MELTDOWN in %s! %d rack(s) without power. Hold E at the reactor to clean up.",
    blast_fire = "The blast set %d rack(s) on fire!",
    scram = "%s shut down. The racks it feeds have no power for %d s.",
    back_online = "%s delivers power again.",
    cooled = "%s has cooled down.",
    still_dark = "%s has melted: decontaminate it first, then the racks run again.",
    no_money = "Not enough money for the decontamination (%s $).",
    cleaned = "%s decontaminated (%s $). The racks run again.",
    restored = "%d reactor(s) from the save are hot or molten.",
    no_reactor = "No reactor in sight.",
    busy = "This reactor already has a malfunction or has melted.",
    calm = "%d reactor(s) calmed down, every rack back on.",
    thousands = ",",
    b_incident = "REACTOR MALFUNCTION",
    b_warm = "REACTOR GETTING HOT",
    b_critical = "CRITICAL: MELTDOWN IMMINENT",
    b_molten = "MELTDOWN",
    b_scram = "EMERGENCY SHUTDOWN: REACTOR COOLING DOWN",
    b_more = "  (+%d more)",
    b_place = "%s, %s",
    b_place_heat = "%s, core at %d %%, %s",
    b_eta = "Meltdown in about %d seconds!",
    b_rising = "The temperature is rising.",
    b_falling = "The temperature is falling.",
    b_do_scram = "What to do: go there, look at the reactor and hold E for %s seconds (emergency shutdown).",
    b_dark = "Every rack on this reactor and within %d m has no power.",
    b_do_clean = "What to do: look at the reactor and hold E for %s seconds to decontaminate it (%s $).",
    b_scram_info = "The racks it feeds have no power for a moment and come back on their own.",
    b_here = "right next to you",
    b_ahead = "%d m ahead of you",
    b_behind = "%d m behind you",
    b_left = "%d m to your left",
    b_right = "%d m to your right",
  },
}

local KINDS = {
  incident = "warning", warm = "warning", critical = "error", meltdown = "error", blast_fire = "error",
  scram = "info", back_online = "success", cooled = "success", still_dark = "warning", no_money = "error",
  cleaned = "success",
}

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

-- 250000 -> "250.000" (de) or "250,000" (en)
function M.money(n)
  local s = tostring(math.floor(tonumber(n) or 0)):reverse():gsub("(%d%d%d)", "%1" .. M.get("thousands")):reverse()
  return (s:gsub("^[%.,]", ""))
end

return M
