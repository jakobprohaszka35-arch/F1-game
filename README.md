# Apex Karriere (Arbeitstitel)

Formel Rennspiel mit Fokus auf Fahrphysik, ERS Strategie und einer Karriere, in der man alles anpassen kann. Alle Teams, Fahrer und Strecken sind erfunden, es gibt keine echten Marken oder Lizenzen.

Stand: erster spielbarer Prototyp (0.1.0). Man kann eine Karriere starten, auf zwei Strecken gegen 19 KI Fahrer fahren, Teile entwickeln und alles im Editor ändern. Grafik ist bewusst noch Platzhalter.

![Rennen](docs/screenshots/race.jpg)

![Karriere](docs/screenshots/hub.jpg)

## Starten

1. [Godot 4.7](https://godotengine.org/download) herunterladen (Standard Version, nicht .NET).
2. Godot öffnen, "Importieren", die Datei `project.godot` aus diesem Ordner wählen.
3. Mit F5 startet das Spiel.

Steuerung Tastatur: WASD oder Pfeiltasten, Q und E schalten (wenn Automatik aus), 1 Laden, 2 Balanced, 3 Overtake (ERS), C Kamera, L Ideallinie, Esc Pause. Gamepad: linker Stick, RT Gas, LT Bremse. Lenkrad: Achsen in den Einstellungen zuordnen, dort gibt es eine Live Anzeige.

## Tests

```
godot --headless --path . --script res://tests/run_tests.gd
godot --headless --fixed-fps 240 --path . -- --smoke
```

Der erste Befehl prüft Physik, KI und Karriere (Topspeed, 0 auf 100, Bremsweg, ERS, Schaden, KI Runden auf beiden Strecken, Speichern und Laden). Der zweite klickt sich durch alle Menüs und fährt ein Rennen mit 20 Autos. `tests/skidpad.gd` misst die Querbeschleunigung, falls man am Reifenmodell schraubt.

Wer Physik, KI, `data/car_base.json` oder eine Strecke ändert, muss die Qualifying Referenzrunden neu rechnen, sonst schlägt ein Test fehl:

```
godot --headless --path . -- --gen-ref
```

Das schreibt `data/ref_laps.json`. Ohne diese Datei rechnet das Spiel die Runde beim Rennstart selbst, das kostet im Browser ein paar Sekunden.

## Release und Auto Update

Eine neue Version geht so raus:

```
git tag v0.2.0
git push origin v0.2.0
```

GitHub Actions baut dann die Windows exe, packt sie mit Inno Setup in einen Installer (`ApexKarriere-0.2.0-setup.exe`) und hängt ihn an eine GitHub Release. Das installierte Spiel fragt beim Start die neueste Release ab und bietet im Hauptmenü "Jetzt installieren" an. Der Installer läuft ohne Adminrechte, ersetzt die alte Version und startet das Spiel neu. Spielstände und Einstellungen liegen in `%APPDATA%\Godot\app_userdata\Apex Karriere` und bleiben erhalten.

Wichtig: Das Auto Update funktioniert nur, solange das Repository öffentlich ist. Bei einem privaten Repo bräuchte jeder Spieler einen Token.

## Alles anpassen

Die Standarddaten liegen als JSON in `data/`: `teams.json`, `drivers.json`, `season.json`, `development.json`, `car_base.json` und die Strecken in `data/tracks/`. Im Spiel gibt es den Editor für Fahrer, Teams und Lackierungsfarben. "Als Standard speichern" schreibt nach `user://mods/`, dann starten neue Karrieren mit deinen Namen und Werten. Eigene Streckendaten einfach als neue JSON mit Kontrollpunkten anlegen und im Kalender in `season.json` eintragen.

### Eigene Lackierungen, Helme und Automodelle (wie bei Monoposto)

Im Editor auf "Mod Ordner öffnen" klicken. Das Spiel legt dort pro Team und Fahrer einen Ordner und die Malvorlagen an (unter Windows `%APPDATA%\Godot\app_userdata\Apex Karriere\mods`):

```
mods/templates/car_livery_template.png   Vorlage für die Lackierung (2048 x 2048)
mods/templates/helmet_template.png       Vorlage für den Helm
mods/cars/<team>/livery.png              eigene Lackierung
mods/cars/<team>/model.glb               eigenes Automodell (Konventionen in assets/README.md)
mods/drivers/<fahrer>/helmet.png         eigener Helm
```

Danach "Mods neu laden" oder das Spiel neu starten. Fremde Modelle aus dem Netz gehören nur in diesen lokalen Ordner, nicht ins Repo, weil deren Lizenzen das Weitergeben meistens verbieten.

## Rennwochenende

Im Karriere Hub: Setup (Flügel, Bremsbalance, Reifendruck, Übersetzung, Startreifen), Qualifying fahren oder simulieren, dann das Rennen von dem Startplatz. Im Rennen fordert `P` einen Boxenstopp an, die Reifen dafür wählst du im Pausenmenü. Ab 8 Runden Renndistanz sind zwei Mischungen Pflicht, sonst gibt es 30 Sekunden Strafe.

## Aufbau

| Ordner | Inhalt |
|---|---|
| `src/sim/car_sim.gd` | Fahrzeugphysik ohne Grafik, 240 Hz: Pacejka Reifen, Lastverschiebung, Aero, Getriebe, ERS, Reifentemperatur und Verschleiß, Schaden, FFB Moment |
| `src/track/track.gd` | Strecke aus Kontrollpunkten, Ideallinie (Mehrgitter Glättung), Geschwindigkeitsprofil |
| `src/ai/ai_driver.gd` | KI mit derselben Physik wie der Spieler, Ratings steuern Tempo und Fehler |
| `src/career/career.gd` | Karriere, Punkte, Fahrerentwicklung, Entwicklung wie im Manager Modus |
| `src/race/` | Rennszene, 3D Strecke, Auto Modell, Eingabe, HUD |
| `src/ui/` | Menüs, Karriere Zentrale, Editor, Einstellungen |
| `src/core/updater.gd` | Auto Update über GitHub Releases |
| `installer/` | Inno Setup Skript |

Mehr zur Planung in [docs/ROADMAP.md](docs/ROADMAP.md).
