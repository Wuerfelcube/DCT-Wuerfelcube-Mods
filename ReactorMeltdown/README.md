# Reactor Meltdown – Kernschmelze für DataCenter Tycoon

Reaktoren können einen Störfall bekommen und sich aufheizen. Schaltest du sie nicht rechtzeitig ab, schmilzt der Kern:
Alle Racks, die der Reaktor versorgt, und alle Racks in der Nähe fallen aus, bis du den Reaktor dekontaminierst.

Gilt für den Mini-Reaktor des Spiels und für Reaktoren aus anderen Mods (z. B. Mega Reactor), weil die Mod alles
erkennt, was gebaut wurde und „Reactor“ im Namen hat.

## Was die Mod macht

- **Störfall:** Im Schnitt gibt es alle 2 Stunden einen Störfall, über alle Reaktoren zusammen. Die Abstände sind
  unregelmäßig: mal nach 25 Minuten, mal erst nach 5 Stunden, aber nie zwei innerhalb von 20 Minuten. Nach dem Laden
  ist mindestens 20 Minuten Ruhe. Stark ausgelastete und abgenutzte Reaktoren (niedriger Zustand) trifft es öfter.
- **Aufheizen:** Bei einem Störfall steigt die Kerntemperatur. Bei halber Last dauert es etwa 3 Minuten bis 100 %,
  bei voller Last und abgenutztem Reaktor deutlich kürzer. Über dem Reaktor leuchtet eine Warnlampe, daneben zeigt
  eine Säule die Temperatur (grün, gelb, rot). Ab 60 % Warnung, ab 85 % kritisch mit Alarm.
- **Überlastung (ab Werk aus):** Mit `overload_from` z. B. 90 heizt sich ein Reaktor auch ohne Störfall auf, wenn er
  über 90 % ausgelastet ist (bei Volllast etwa 8 Minuten bis zur Kernschmelze). Sinkt die Last, kühlt er wieder ab.
- **Notabschaltung (SCRAM):** Zum Reaktor gehen, ihn ansehen und **E 3 Sekunden halten**. Der Störfall ist vorbei,
  der Kern kühlt in 30 Sekunden ab. Dafür haben die angeschlossenen Racks 30 Sekunden lang keinen Strom.
  Danach hat der Reaktor 5 Minuten Ruhe vor dem nächsten Störfall.
- **Kernschmelze bei 100 %:** Explosion mit Lichtblitz und Sirene. Der Kern glüht grün, Rauch steigt auf, ein grüner
  Ring am Boden zeigt die verseuchte Zone (20 m). Alle Racks, die der Reaktor versorgt, und alle Racks in der Zone
  gehen aus und lassen sich nicht wieder einschalten.
- **Mit Server Fire (0.2.1 oder neuer):** Die Explosion setzt etwa die Hälfte der Racks in der Zone in Brand.
- **Dekontaminieren:** Am geschmolzenen Reaktor **E 8 Sekunden halten**. Kostet 250.000 $. Danach laufen alle Racks
  wieder, die vorher an waren.
- **Speichern:** Temperatur, Störfall und Kernschmelze werden mit dem Spielstand gespeichert.

## Koop (bis 4 Spieler)

- **Alle Spieler brauchen UE4SS, das DCT ModKit und diese Mod in derselben Version.** Wer sie nicht hat, sieht nur, dass
  Racks ausgehen. Fehlt sie jemandem oder passt die Version nicht, kommt nach etwa einer Minute eine Meldung.
- Der Host rechnet, und nur sein Spielstand speichert. Es gelten **seine Einstellungen**. Sprache, Ton und Licht stellt jeder
  für sich ein.
- Alle sehen Störfälle und Kernschmelzen. Jeder kann notabschalten und dekontaminieren, bezahlt wird aus der Firmenkasse.
- Wer später beitritt, bekommt den aktuellen Stand automatisch.
- Die Testtasten gehen nur beim Host.
- **Mit echten Mitspielern getestet und funktioniert.** Zeigt das Spiel einem
  Gast beim Halten von E keinen Fortschritt, trotzdem weiter halten: Die Mod zählt selbst mit. Das klappt nur mit der
  Taste E, nicht mit einer umgelegten Taste oder dem Gamepad.
- Klappt etwas nicht, bitte `ue4ss\UE4SS.log` vom Host **und** von einem Gast schicken.

## Voraussetzungen

- DataCenter Tycoon (Steam, Windows)
- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases) **4.0.0 oder neuer**
- [DCT ModKit](https://github.com/ModworksDCT/DCTModKit) **0.8.7 oder neuer**
- Optional: Server Fire **0.2.1** (für Brände durch die Explosion)

## Installation

1. **Spielstände sichern:** `%LOCALAPPDATA%\AITycoon\Saved\SaveGames` kopieren.
2. UE4SS und DCT ModKit installieren, falls noch nicht geschehen (am einfachsten mit dem
   [ModRack Launcher](https://github.com/ModworksDCT/DCT-Launcher)).
3. Den Ordner `ReactorMeltdown` aus der ZIP nach `...\steamapps\common\DataCenter Tycoon\DCTMods\` kopieren,
   sodass es `DCTMods\ReactorMeltdown\mod.json` gibt.
4. Spiel starten und einen Spielstand laden. In `ue4ss\UE4SS.log` steht dann `Reactor Meltdown 0.4.0 loaded` und
   eine Zeile `N reactor(s) found` mit jedem gefundenen Reaktor.

## Testen

Die Testtasten sind ab Werk aus. Einschalten: Einstellung `test_key` auf `true` (Launcher oder `config.json`).

- **Strg+Umschalt+K:** Störfall am Reaktor, den du ansiehst (startet gleich bei 80 %).
- **Strg+Umschalt+L:** alle Reaktoren sofort kalt und sauber, alle Racks wieder an (Notausschalter).

## Einstellungen

Im ModRack Launcher oder in `config.json`. **Strg+F7** im Spiel liest die Datei neu ein.

| Einstellung | Standard | Bedeutung |
|---|---|---|
| `enabled` | true | Neue Störfälle an/aus |
| `language` | auto | `auto` (wie im Spiel), `de` oder `en` |
| `malfunction_minutes` | 120 | Durchschnittliche Zeit zwischen zwei Störfällen, über alle Reaktoren (Minuten). Die Abstände sind unregelmäßig |
| `min_gap_minutes` | 20 | Kürzester Abstand zwischen zwei Störfällen, auch nach dem Laden (Minuten) |
| `heat_minutes` | 3 | Minuten vom Störfall bis zur Kernschmelze bei halber Last |
| `overload_from` | 101 | Ab dieser Auslastung (%) heizt sich ein Reaktor auch ohne Störfall auf. 101 = nie (Standard) |
| `overload_minutes` | 8 | Minuten bis zur Kernschmelze bei Volllast ohne Störfall |
| `cool_minutes` | 3 | Minuten zum Abkühlen von 100 % auf kalt |
| `warn_level` | 60 | Warnung ab (%) |
| `critical_level` | 85 | Kritisch ab (%) |
| `scram_hold_seconds` | 3 | So lange E halten für die Notabschaltung |
| `scram_offline_seconds` | 30 | So lange sind die angeschlossenen Racks nach der Notabschaltung ohne Strom |
| `blast_radius` | 2000 | Radius der verseuchten Zone in cm |
| `cleanup_cost` | 250000 | Kosten der Dekontamination in $ (0 = kostenlos) |
| `cleanup_hold_seconds` | 8 | So lange E halten fürs Dekontaminieren |
| `fires` | true | Explosion löst Brände aus (nur mit Server Fire 0.2.1) |
| `randomness` | 50 | Wie unterschiedlich Störfälle sind (%) |
| `sound` | true | Alarm, Explosion und Abschaltgeräusch |
| `light` | true | Warnlichter |
| `banner` | true | Warn-Banner oben in der Bildmitte |
| `test_key` | false | Testtasten Strg+Umschalt+K / L |

## Gut zu wissen

- **0.4.0:** Störfälle viel seltener und unregelmäßiger: im Schnitt alle 2 Stunden statt alle 45 Minuten, mindestens
  20 Minuten Abstand, Überlastung ohne Störfall ab Werk aus. Die Einstellungen heißen neu (`malfunction_minutes`,
  `min_gap_minutes`, `overload_from`), damit alte Werte aus einer `config.json` nicht weiter gelten.
- **0.3.3:** Koop mit echten Mitspielern bestätigt. Am Spielablauf ändert sich nichts.
- **0.3.2:** Der Countdown bis zur Kernschmelze zählt jetzt gleichmäßig herunter statt hoch und runter zu springen. Erste stabile Version, im Spiel getestet.
- **0.3.1:** Testtasten ab Werk aus, MIT-Lizenz.
- **0.3.0: Warn-Banner.** Sobald ein Reaktor Ärger macht, steht oben in der Bildmitte ein großes Feld: was los ist
  (Störfall, heiß, kritisch, Kernschmelze, Notabschaltung), welcher Reaktor, wie heiß, wie weit weg und in welcher
  Richtung, ein Countdown bis zur Kernschmelze und was du tun musst. Kurze Meldungen (abgeschaltet, dekontaminiert,
  nicht genug Geld) stehen ein paar Sekunden darunter. Jeder Mitspieler sieht es. Abschaltbar mit `banner`.

- **0.2.1:** Die Effekte (Warnlampe, Rauch, Lichtblitz) sitzen jetzt am Reaktor statt an der Decke. Die Mod misst
  dafür die Form des Reaktors selbst und schreibt ins Log, wie (`reactor at ...: effect box from ...`).

- **Im Spiel getestet, auch im Koop.** Die Regeln (Aufheizen, Warnungen, Notabschaltung, Kernschmelze, Dekontamination,
  Speichern) prüft zusätzlich `lua5.4 tests/sim.lua` außerhalb des Spiels.
- Wie das Spiel die Auslastung eines Reaktors verrät, ist nicht dokumentiert. Die Mod probiert mehrere Wege und schreibt
  den, der klappt, ins Log (`reactor load read with ...`). Klappt keiner, rechnet sie mit 50 % Last: Störfälle gibt es
  dann trotzdem, nur die Überlastung ohne Störfall nicht.
- Welche Racks ein Reaktor versorgt, findet die Mod, indem sie jedem Stromkabel über Verteiler und Transformatoren
  zurück folgt. Die Zeile `N rack(s) fed` im Log zeigt, ob das klappt.
- Solange ein Reaktor gewarnt, kritisch oder geschmolzen ist, liegt die E-Taste am Reaktor auf Notabschaltung bzw.
  Dekontamination. Die Wartung des Spiels (z. B. Harz wechseln) geht wieder, sobald er abgekühlt ist.
- Der Reaktor selbst wird nicht abgerissen: Die Mod schaltet die Racks ab, die an ihm hängen.
- Wenn etwas nicht klappt, schick bitte den Teil von `ue4ss\UE4SS.log` mit `[ReactorMeltdown]`.

Lizenz: MIT, siehe LICENSE. Inoffizielle Fan-Mod, nicht vom Entwickler des Spiels. Teile des Codes stammen aus Office Cat von EvilGnome93 (MIT, siehe THIRD_PARTY.txt).
