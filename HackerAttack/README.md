# Hacker Attack – Hackerangriffe für DataCenter Tycoon

Hacker greifen dein Rechenzentrum an, auf vier verschiedene Arten. Abwehren kannst du sie nur am
**Sicherheitsterminal**, einem Schreibtisch mit Monitor, den du selbst baust. Jede Angriffsart hat ihr eigenes
Minigame auf dem Monitor. Vor manchen Angriffen warnt ein Port-Scan, und die Firewall lässt sich ausbauen.

## Das Sicherheitsterminal

- Neues Bauteil im Bau-Menü, bei der Deko neben der Pflanze, 15.000 $. Ein Schreibtisch mit großem Monitor,
  Zweitmonitor, beleuchteter Tastatur und PC. Braucht weder Strom noch Kabel.
- Oben leuchtet ein Licht: **grün** = alles ruhig, **gelb** = Port-Scan läuft, **rot blinkend** = Angriff.
- **E** am Terminal:
  - **Bei einem Angriff** öffnet sich das passende Minigame.
  - **Bei einem Port-Scan** öffnet sich „Hintertür finden“: Schaffst du es, fällt der Angriff aus.
  - **Wenn alles ruhig ist** öffnet sich das Terminal-Menü: Training für alle vier Minigames und der
    **Firewall-Ausbau** (Stufe 1: 50.000 $, Stufe 2: 150.000 $, Stufe 3: 400.000 $). Jede Stufe macht Angriffe
    seltener, öfter mit Vorwarnung und die Minigames am Anfang etwas leichter. Ab Stufe 2 kommen schwächere Hacker.

## Anzeige während eines Angriffs

Beginnt ein Angriff oder Port-Scan, erscheint **in der Bildmitte eine große, blinkende Alarm-Meldung** mit Sirene:
was los ist und „Geh zum Sicherheitsterminal (12 m, rechts) und drück E!“. Solange der Angriff läuft, kommt sie jede
Minute wieder (`alarm_repeat`). Kann die Mod die Anzeige nicht bauen, kommen stattdessen alle 20 Sekunden Meldungen
oben rechts. **Strg+Umschalt+I** (mit `test_key`) zeigt Alarm und Infofeld zum Test, ganz ohne Angriff.

Warum gehen Racks aus? Ransomware sperrt Racks (aus), und DDoS-Wellen legen Racks für ein paar Sekunden lahm. Wer das
nicht will, stellt `switch_off` auf `false`: Dann laufen die Racks weiter, und die Angriffe kosten nur Geld. Auch
Server Fire (Brand) und Reactor Meltdown (Kernschmelze, Notabschaltung) schalten Racks aus.

Außerdem:

Sobald ein Port-Scan oder Angriff läuft, steht **rechts oben am Bildschirmrand ein Infofeld** (rot bei Angriff, gelb
beim Scan), bei jedem Spieler, auch im Koop:

- **Was passiert:** Art des Angriffs, was er anrichtet, Upload-Stand (Datendiebstahl) und Schaden bisher.
- **Welche Racks:** wie viele betroffen sind, in welcher Farbe ihr „!“ leuchtet und wo das nächste ist
  („Nächstes: 8 m, rechts vorne“).
- **Was zu tun ist:** „Geh zum Sicherheitsterminal und drück E“, mit Entfernung und Richtung zum nächsten Terminal.
  Hast du keins, steht dort, wo du es im Bau-Menü findest. Nach einer verlorenen Runde zählt es die Sperre herunter.

Über dem Terminal steht dabei eine **Lichtsäule** (rot bzw. gelb), damit du es in der Halle schnell findest. Die
Meldungen oben rechts im Spiel kommen weiterhin dazu, und jedes Ereignis steht im Log (`event ...`).

## Die vier Angriffe

Im Schnitt kommt alle 40 Minuten einer. Je mehr Racks du hast, desto stärker die Hacker (Stufe 1 Skriptkiddies,
2 Cyberbande, 3 Profis). Nach 15 Minuten ziehen sie von selbst ab und nehmen mit, was sie erbeutet haben.

| Angriff | Was passiert | Minigame |
|---|---|---|
| **Ransomware** | 2 bis 3 Racks werden gesperrt (aus, lassen sich nicht einschalten), jede Minute ein Nachbar-Rack mehr. Pro gesperrtem Rack fließt Geld an die Hacker. Rotes „!“ über den Racks. | **Firewall**: rote Angriffspakete wegklicken, blaue Kunden in Ruhe lassen. Danach **Rückverfolgung**: die blinkende Route nachklicken, dann gibt es das gestohlene Geld zurück. Notausgang: Lösegeld zahlen. |
| **DDoS** | Ein Botnetz flutet das Netz. Alle 30 Sekunden legt eine Welle einen Teil der Racks für 12 Sekunden lahm, dazu Umsatzverlust. Orange „!“ über den betroffenen Racks. | **IP-Filter**: Alle Pakete sehen gleich aus, nur die Adresse unterscheidet sich. Nur die aus dem Botnetz-Subnetz (steht oben) anklicken. Vorsicht vor ähnlichen Adressen. Notausgang: Anti-DDoS-Dienst buchen. |
| **Datendiebstahl** | Zwei Racks schicken Kundendaten raus (türkises „!“). Ein Upload läuft. Bei 100 % gibt es ein Datenleck und eine Strafe von 150.000 $ mal Stufe. | **Hintertür finden**: Jeder Port, den du prüfst, zeigt, wie viele Schritte die Hintertür entfernt ist. Wenige Versuche, die Zeit läuft. Profis verlegen die Hintertür nach dem dritten Versuch. |
| **Krypto-Mining** | Hacker schürfen auf deinen Racks (violettes „!“). Die laufen weiter, kosten aber viel Strom. Mit Server Fire können sie überhitzen und brennen. Breitet sich aus. | **Prozesse**: Auf dem Bildschirm starten Prozesse. Die Miner haben verdächtige Namen (`svch0st.exe`, `ngnix`, `xmrig`). Beenden. Echte Dienste (`svchost.exe`, `nginx`) laufen lassen. Miner bleiben, bis du sie beendest, und treiben die CPU-Last hoch. |

- **Gewonnen:** Der Angriff ist vorbei, alles läuft wieder, danach 10 Minuten Ruhe.
- **Verloren:** Der Angriff wird schlimmer (Ransomware und Mining: 2 Racks mehr, DDoS: doppelte Welle,
  Datendiebstahl: Upload +20 %), und das Terminal ist 20 Sekunden gesperrt. Dann nochmal versuchen.
- **Esc** trennt die Verbindung. Das zählt nicht als verloren, aber der Angriff läuft weiter.

## Port-Scan (Vorwarnung)

Vor etwa der Hälfte der Angriffe (mit besserer Firewall öfter) meldet sich ein Port-Scan. Du hast 90 Sekunden, um am
Terminal die Hintertür zu finden. Schaffst du es, fällt der Angriff aus. Verlierst du oder bist zu spät, beginnt er.

## Koop (bis 4 Spieler)

- **Alle Spieler brauchen UE4SS, das DCT ModKit und diese Mod in derselben Version.** Wer sie nicht hat, sieht nur, dass
  Racks ausgehen. Fehlt sie jemandem oder passt die Version nicht, kommt nach etwa einer Minute eine Meldung.
- Der Host rechnet, und nur sein Spielstand speichert. Es gelten **seine Einstellungen**. Sprache, Ton und Licht stellt jeder
  für sich ein.
- Alle sehen die befallenen Racks und das Terminal und können dort spielen, trainieren, zahlen und die Firewall ausbauen.
- Bei einem Angriff dürfen mehrere gleichzeitig spielen. Wer zuerst gewinnt, beendet ihn für alle, die anderen Monitore gehen
  zu. Aber jede verlorene Runde macht den Angriff schlimmer.
- Das Terminal ist ein neues Bauteil: Auch deshalb brauchen alle die Mod.
- Wer später beitritt, bekommt den aktuellen Stand automatisch.
- Die Testtasten gehen nur beim Host (außer Strg+Umschalt+U).
- **Noch nicht mit echten Mitspielern getestet**, nur mit einem nachgebauten Spiel (Host und drei Gäste). Zeigt das Spiel einem
  Gast beim Halten von E keinen Fortschritt, trotzdem weiter halten: Die Mod zählt selbst mit. Das klappt nur mit der
  Taste E, nicht mit einer umgelegten Taste oder dem Gamepad.
- Klappt etwas nicht, bitte `ue4ss\UE4SS.log` vom Host **und** von einem Gast schicken.

## Voraussetzungen

- DataCenter Tycoon (Steam, Windows)
- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases) **4.0.0 oder neuer**
- [DCT ModKit](https://github.com/ModworksDCT/DCTModKit) **0.8.7 oder neuer**
- Optional: Server Fire **0.2.1** (brennende Mining-Racks)

## Installation

1. **Spielstände sichern:** `%LOCALAPPDATA%\AITycoon\Saved\SaveGames` kopieren. Wichtig, weil die Mod ein neues
   Bauteil bringt: Lädst du später ohne die Mod, ist das Terminal weg.
2. UE4SS und DCT ModKit installieren, falls noch nicht geschehen (am einfachsten mit dem
   [ModRack Launcher](https://github.com/ModworksDCT/DCT-Launcher)).
3. Den Ordner `HackerAttack` aus der ZIP nach `...\steamapps\common\DataCenter Tycoon\DCTMods\` kopieren,
   sodass es `DCTMods\HackerAttack\mod.json` gibt. Eine ältere Version vorher löschen.
4. Spiel **neu starten** (neue Bauteile kommen nur beim Spielstart dazu) und einen Spielstand laden. In
   `ue4ss\UE4SS.log` steht dann `Hacker Attack 0.5.1 loaded` und `N rack(s), N security terminal(s)`.

## Testen

Die Testtasten sind ab Werk aus. Einschalten: Einstellung `test_key` auf `true` (Launcher oder `config.json`).

- **Strg+Umschalt+H:** sofort ein Angriff (Stufe 2). Jeder Druck nimmt die nächste Art: Ransomware, DDoS,
  Datendiebstahl, Krypto-Mining.
- **Strg+Umschalt+P:** sofort ein Port-Scan.
- **Strg+Umschalt+J:** Angriff oder Scan beenden, alle Racks wieder an (Notausschalter).
- **Strg+Umschalt+U:** das Terminal von überall öffnen, falls das Terminal oder sein E-Prompt nicht klappt.

## Einstellungen

Im ModRack Launcher oder in `config.json`. **Strg+F7** im Spiel liest die Datei neu ein.

| Einstellung | Standard | Bedeutung |
|---|---|---|
| `enabled` | true | Neue Angriffe an/aus |
| `language` | auto | `auto` (wie im Spiel), `de` oder `en` |
| `difficulty` | normal | Minigames: `easy`, `normal` oder `hard` |
| `attack_minutes` | 40 | Durchschnittliche Zeit zwischen zwei Angriffen (Minuten) |
| `warnings` | true | Port-Scans als Vorwarnung |
| `warn_seconds` | 90 | Zeit vom Scan bis zum Angriff |
| `kind_ransomware`, `kind_ddos`, `kind_breach`, `kind_cryptojack` | true | Die einzelnen Angriffsarten an/aus |
| `start_racks` | 2 | Befallene Racks zu Beginn (Ransomware, Mining; bei Stufe 2) |
| `spread_seconds` | 60 | Zeit bis zum nächsten befallenen Rack (stärkere Hacker schneller) |
| `max_racks` | 20 | Höchstens so viele Racks gleichzeitig befallen |
| `steal_per_minute` | 2000 | Schaden pro Rack und Minute, mal Stufe. Mining: 75 % davon als Strom. DDoS: dreifach als Umsatzverlust |
| `ransom` | 60000 | Lösegeld, mal Stufe. Anti-DDoS-Dienst: die Hälfte. 0 = kein Knopf |
| `give_up_minutes` | 15 | Nach so vielen Minuten ziehen die Hacker ab |
| `wave_every` | 30 | DDoS: Sekunden zwischen zwei Wellen |
| `wave_seconds` | 12 | DDoS: so lange legt eine Welle Racks lahm |
| `upload_minutes` | 5 | Datendiebstahl: Dauer des Uploads bei Stufe 1 |
| `breach_fine` | 150000 | Datendiebstahl: Strafe beim Datenleck, mal Stufe |
| `fires` | true | Mining-Racks können brennen (nur mit Server Fire) |
| `fire_chance` | 4 | Brandrisiko pro Mining-Rack und Minute (%) |
| `lockout_seconds` | 20 | Terminal gesperrt nach einer verlorenen Runde |
| `fail_spread` | 2 | Zusätzliche Racks nach einer verlorenen Runde |
| `safe_minutes` | 10 | Ruhezeit nach einem Angriff |
| `randomness` | 50 | Wie unterschiedlich Angriffe sind (%) |
| `sound` | true | Töne |
| `light` | true | Warnlicht am Terminal |
| `switch_off` | true | Angriffe schalten Racks aus (Ransomware, DDoS). `false`: Racks laufen weiter, es kostet nur Geld |
| `alarm_repeat` | 60 | Alarm in der Bildmitte alle so viele Sekunden wiederholen, solange der Angriff läuft. 0 = nur einmal |
| `test_key` | false | Testtasten Strg+Umschalt+H / P / J / U / I |

## Gut zu wissen

- **0.5.1:** Testtasten ab Werk aus, MIT-Lizenz. Der Port-Scan zum Testen liegt jetzt auf Strg+Umschalt+P (vorher G, wie das Löschen in Server Fire).
- **0.5.0:** Große Alarm-Meldung in der Bildmitte mit Ton, Wiederholung, Ersatzmeldungen, Testtaste Strg+Umschalt+I, Einstellung `switch_off`.
- **0.4.0:** Infofeld am Bildschirmrand und Lichtsäule über dem Terminal, damit klar ist, was passiert und was zu tun ist.
- **0.3.1:** Die Warnzeichen über den Racks saßen an der Decke, weil das Spiel ein Rack mitsamt Kabeln bis zur Decke
  misst. Jetzt misst die Mod nur die Bauteile des Racks selbst (wie Server Fire 0.4.1). Im Log steht pro Rack einmal
  `mark box from ...` mit der gemessenen Höhe.
- **Im Spiel erst teilweise getestet.** Regeln und Minigames sind mit `lua5.4 tests/sim.lua` außerhalb des Spiels
  getestet, Monitor, Terminal-Menü und Hauptdatei zusätzlich mit einem nachgebauten Spiel.
- Schwierigkeit laut Simulation, auf „normal“, für jemanden, der in etwa einer Sekunde reagiert: Stufe 1 gewinnt man
  in jedem Minigame über 90 % der Runden, Stufe 3 etwa 70 bis 80 % (Firewall 69 %). Wer langsamer ist, verliert gegen
  Profis öfter. Blindes Klicken auf alles verliert fast immer.
- Ein Spielstand mit einem laufenden Angriff aus Version 0.1.0 wird übernommen (als Ransomware).
- Das Terminal ist eine Kopie der Deko-Pflanze des Spiels mit eigenem 3D-Modell. Die Kollision bleibt die der Pflanze,
  das Bauen hält aber den Platz des Schreibtischs frei.
- Der Monitor ist ein eigenes Fenster der Mod. Solange ein Menü des Spiels offen ist, geht er nicht auf.
- Während du spielst, läuft der Angriff weiter. Also nicht trödeln.
- Läuft neben Server Fire und Reactor Meltdown. Wie sich ein Rack verhält, das gleichzeitig brennt und gehackt ist,
  ist noch nicht getestet.
- Wenn etwas nicht klappt, schick bitte den Teil von `ue4ss\UE4SS.log` mit `[HackerAttack]`.

Lizenz: MIT, siehe LICENSE. Inoffizielle Fan-Mod, nicht vom Entwickler des Spiels. Teile des Codes stammen aus Office Cat von EvilGnome93 (MIT, siehe THIRD_PARTY.txt).
