# Assets

## Modelle

| Datei | Quelle | Lizenz |
|---|---|---|
| `models/cars/formula_car.glb` | selbst gebaut mit `tools/blender/build_formula_car.py` | Teil dieses Projekts |
| `models/track/*.glb` | selbst gebaut mit `tools/blender/build_track_kit.py` | Teil dieses Projekts |
| `templates/*.png` | erzeugt von `tools/blender/build_formula_car.py` | Teil dieses Projekts |

Fremde Assets nur unter CC0 (zum Beispiel Kenney, Poly Haven). Jede fremde Datei bekommt hier eine Zeile mit Quelle (Link) und Lizenz. Keine echten Teams, Marken oder Logos.

## Auto neu bauen

Blender 5.x, headless:

```
blender --background --factory-startup --python tools/blender/build_formula_car.py -- --preview docs/screenshots/car_model.png
```

Ohne `--out` landet die Datei in `assets/models/cars/formula_car.glb`. `--preview` rendert drei Autos in den ersten drei Lackierungen aus `data/teams.json`.

## Konventionen für Automodelle

* Blender +X ist vorne, +Z oben. In Godot ist dann +X vorne und +Y oben, wie in `src/race/car_visual.gd`.
* Ursprung in der Mitte zwischen den Achsen, auf Bodenhöhe. Radstand 3,6 m.
* Karosserie hat das Material `livery` mit eigener UV Abwicklung für eine 2048x2048 Textur. Ohne Textur sind die Vertexfarben eine Maske (Rot = Primär, Grün = Sekundär, Blau = Akzent), die `src/race/livery.gdshader` mit den `colors` aus `data/teams.json` einfärbt.
* Helm hat das Material `helmet` mit eigenen UVs, vorne ein Visierband mit Material `visor` (nicht Teil der Helm UVs).
* Fahrer im Cockpit: Schultern und Arme mit Material `suit`, das `CarVisual` in der Primärfarbe des Teams einfärbt. Dazu Handschuhe (`gloves`), Lenkrad mit Display (`display`) und HANS Kragen.
* Kleinteile (Radträger, Bremsbelüftung, Schubstangen, Auspuff, DRS, Leitbleche) haben nur feste Materialien wie `Carbon` oder `Metal`. So bleibt die Lackierungsvorlage gleich, alte `livery.png` Mods passen weiter.
* Reifen haben auf der Flanke das Material `Tyre_Compound`, `CarVisual.set_tyre_compound("soft")` färbt es um.
* Räder sind eigene Objekte `Wheel_FL`, `Wheel_FR`, `Wheel_RL`, `Wheel_RR` mit Ursprung in der Nabe, Achse entlang Blender Y.
* Bremslicht ist ein eigenes Objekt `BrakeLight`.

Fehlt das Modell, baut `CarVisual` wie früher das Platzhalterauto aus Grundkörpern.

## Lackierung selber malen (Mods)

* `templates/car_livery_template.png` (2048x2048): UV Layout der Karosserie. Blau = Primärfarbe, Orange = Sekundär, Grün = Akzent. Darüber malen, als `livery.png` speichern.
* `templates/helmet_template.png`: dasselbe für den Helm (`helmet.png`).
* `CarVisual.build(colors, nummer, name, livery_tex, helmet_tex, model_scene)` nimmt die Texturen und optional ein eigenes Modell. Ein Mod Modell muss die Konventionen oben einhalten.

## Streckenbausatz (`models/track/`)

Neu bauen: `blender --background --factory-startup --python tools/blender/build_track_kit.py -- --preview docs/screenshots/track_kit.png`

Ursprung auf Bodenhöhe, Blender +X entlang der Strecke. Die Seite zur Strecke zeigt in Blender nach +Y, in Godot nach -Z. Segmente beginnen bei x = 0 und lassen sich lückenlos aneinanderreihen.

| Datei | Größe | Hinweis |
|---|---|---|
| `barrier_armco.glb` | 4 m Segment | Leitplanke auf Pfosten |
| `tyre_wall.glb` | 4 m Segment, 1,3 m tief | Reifenstapel mit Förderband (Material `belt`) |
| `concrete_wall.glb` | 4 m Segment, 4 m hoch | Betonmauer mit Fangzaun |
| `grandstand.glb` | 24 m lang, rund 9 m tief | Tribüne mit Dach, Sitze Material `seats` |
| `billboard.glb` | 6 m breit | Werbefläche Material `billboard`, UV 0..1 für eigene Textur |
| `tree_round.glb`, `tree_pine.glb`, `bush.glb` | 7 m, 10 m, 1,2 m | Ursprung am Stamm |
| `marshal_post.glb` | 2 m | Streckenposten mit Flagge (Material `flag`) |
| `pit_garage.glb` | 8 m Modul, 14 m tief | Boxengarage, aneinanderreihen, Teamfarbe Material `team_color` |
| `pit_wall.glb` | 4 m Segment | Boxenmauer mit Kommandostand, Dach Material `team_color` |
| `start_gantry.glb` | 20 m Spannweite (x 0 bis 20) | Startampel, Lampen `Light_1` bis `Light_5` einzeln, Material `start_light` |
| `distance_board_100.glb`, `_200`, `_300` | 1,4 m breit | Bremspunkt Tafeln mit Zahl, 100 bis 300 m vor dem Ende langer Geraden |
| `footbridge.glb` | 30 m Spannweite (x 0 bis 30) | Fußgängerbrücke quer über die Strecke, Treppentürme außerhalb, Werbeband Material `billboard` |
| `tv_tower.glb` | 2 x 2 m, 5 m hoch | Kameraturm mit Kameramann und Schirm, außen an Kurven |
| `floodlight.glb` | 18 m hoch | Flutlichtmast, Scheinwerfer Material `lamp` (leuchtet) |
| `paddock_tent.glb` | 10 x 6 m | Hospitality Zelt im Fahrerlager, Dachrand Material `team_color` |

Neue Teile platziert `src/race/track_scenery.gd` als MultiMesh. Auf der Boxenseite zwischen Ein und Ausfahrt stehen keine Tafeln und Türme.
