# Server Fire – Brände für DataCenter Tycoon

Server-Racks können in Brand geraten. Ein Brand schaltet das Rack ab, wird mit der Zeit größer und springt auf
benachbarte Racks über. Löschen musst du ihn selbst: hingehen, auf das brennende Rack schauen und **E gedrückt halten**.

## Was die Mod macht

- **Ausbruch:** Im Schnitt bricht alle 20 Minuten irgendwo ein Brand aus. Racks, die überlastet sind oder schlecht
  gekühlt werden (Netzteil überlastet, keine/zu wenig Kühlung, verstopfter Luftfilter, verschmutzter Kühlkreislauf),
  fangen 5-mal so leicht Feuer.
- **Brennendes Rack:** wird abgeschaltet und lässt sich nicht wieder einschalten, solange es brennt. Flammen, Rauch,
  flackerndes Licht und ein Feueralarm zeigen dir, wo es brennt. Oben rechts kommt eine Meldung.
- **Animation:** Die Flammen züngeln, schwanken und pulsieren flüssig (20 Bilder pro Sekunde), Flammenzungen lösen
  sich und steigen auf, Glutfunken fliegen hoch, und eine Rauchsäule steigt auf, quillt auf und treibt mit der Luft ab.
  Wird ein Feuer größer, wachsen die neuen Flammen weich heran. Beim Löschen sinken die Flammen in sich zusammen und
  weißer Löschdampf steigt auf. Feuer, die weiter als 25 m weg sind, werden seltener bewegt, ab 50 m gar nicht.
- **Wachsen:** Etwa alle 45 Sekunden wird das Feuer eine Stufe größer (3 Stufen). Je größer, desto länger musst du löschen:
  2 s, 3,5 s, 5 s E halten.
- **Ausbreitung:** Ab Stufe 2 versucht das Feuer etwa alle 20 Sekunden, auf jedes Rack in bis zu 1,5 m Abstand
  überzuspringen (25 % Chance, bei Stufe 3 das 1,5-fache).
- **Löschen:** E halten auf das brennende Rack. Danach läuft das Rack wieder (wenn es vorher an war) und kann
  2 Minuten lang nicht erneut Feuer fangen.
- **Zufall:** Jeder Brand ist anders. Manche sind heftig und wachsen und springen schneller, andere sind träge.
  Die Zeiten schwanken, und ab und zu startet ein Brand gleich größer. Funkenflug setzt manchmal auch ein weiter
  entferntes Rack in Brand (bis 4,5 m), und ein gelöschtes Feuer kann 10 bis 60 Sekunden später wieder aufflammen,
  wenn die Glut nicht ganz aus war.
- **Speichern:** Brände werden mit dem Spielstand gespeichert und brennen nach dem Laden weiter.

## Koop (bis 4 Spieler)

- **Alle Spieler brauchen UE4SS, das DCT ModKit und diese Mod in derselben Version.** Wer sie nicht hat, sieht nur, dass
  Racks ausgehen. Fehlt sie jemandem oder passt die Version nicht, kommt nach etwa einer Minute eine Meldung.
- Der Host rechnet, und nur sein Spielstand speichert. Es gelten **seine Einstellungen**. Sprache, Ton und Licht stellt jeder
  für sich ein.
- Alle sehen dieselben Brände, hören den Alarm und können löschen.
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

Am einfachsten installiert der [ModRack Launcher](https://github.com/ModworksDCT/DCT-Launcher) UE4SS und das ModKit.

## Installation

1. **Spielstände sichern:** `%LOCALAPPDATA%\AITycoon\Saved\SaveGames` kopieren.
2. UE4SS und DCT ModKit installieren (siehe oben), falls noch nicht geschehen.
3. Den Ordner `ServerFire` aus der ZIP nach `...\steamapps\common\DataCenter Tycoon\DCTMods\` kopieren,
   sodass es `DCTMods\ServerFire\mod.json` gibt.
4. Spiel starten und einen Spielstand laden. In `ue4ss\UE4SS.log` steht dann `Server Fire 0.4.3 loaded`.

## Testen

Die Testtasten sind ab Werk aus. Einschalten: Einstellung `test_key` auf `true` (Launcher oder `config.json`).

- **Strg+Umschalt+F:** setzt das Rack in Brand, das du gerade ansiehst.
- **Strg+Umschalt+G:** löscht alle Brände auf einmal (Notausschalter).

## Einstellungen

Im ModRack Launcher oder in `config.json`. **Strg+F7** im Spiel liest die Datei neu ein.

| Einstellung | Standard | Bedeutung |
|---|---|---|
| `enabled` | true | Neue Brände an/aus. Bestehende Brände brennen weiter |
| `language` | auto | `auto` (wie im Spiel), `de` oder `en` |
| `fire_minutes` | 20 | Durchschnittliche Zeit zwischen zwei neuen Bränden (Minuten) |
| `hot_weight` | 5 | Wie viel wahrscheinlicher heiße/überlastete Racks Feuer fangen |
| `grow_seconds` | 45 | Sekunden, bis ein Feuer eine Stufe größer wird |
| `spread_seconds` | 20 | Sekunden zwischen zwei Ausbreitungsversuchen |
| `spread_chance` | 25 | Chance in % pro Nachbar-Rack und Versuch |
| `spread_radius` | 150 | Wie weit das Feuer springt (cm, von Rack-Mitte zu Rack-Mitte) |
| `max_fires` | 12 | Höchstens so viele Brände gleichzeitig |
| `extinguish_seconds` | [2, 3.5, 5] | Wie lange E gehalten werden muss, je Stufe |
| `safe_seconds` | 120 | So lange kann ein gelöschtes Rack nicht wieder brennen |
| `randomness` | 60 | Zufall in % (0 = alles genau wie eingestellt, 100 = stark schwankend) |
| `spark_chance` | 10 | Funkenflug: Chance in % pro Ausbreitungsversuch, dass ein weiter entferntes Rack Feuer fängt |
| `rekindle_chance` | 15 | Chance in %, dass ein gelöschtes Feuer wieder aufflammt |
| `sound` | true | Feueralarm und Löschgeräusch |
| `light` | true | Flackerndes Feuerlicht |
| `test_key` | false | Testtasten Strg+Umschalt+F / G |

## Gut zu wissen

- **0.4.3:** Erste stabile Version: im Spiel und im Koop getestet. Am Spielablauf ändert sich nichts.
- **0.4.2:** Testtasten ab Werk aus, MIT-Lizenz.
- Die Mod ist im Spiel getestet, auch im Koop. Die Spielregeln (Ausbruch, Wachsen, Ausbreitung, Löschen, Speichern)
  prüft zusätzlich `lua5.4 tests/sim.lua` außerhalb des Spiels. Wenn etwas nicht klappt, schick bitte den Teil von
  `ue4ss\UE4SS.log` mit `[ServerFire]`.
- Ein Brand richtet keinen bleibenden Schaden an: das Rack steht nur still und verdient nichts, solange es brennt.

Lizenz: MIT, siehe LICENSE. Inoffizielle Fan-Mod, nicht vom Entwickler des Spiels. Teile des Codes stammen aus Office Cat von EvilGnome93 (MIT, siehe THIRD_PARTY.txt).
