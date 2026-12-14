# Assets

## Modelle

| Datei | Quelle | Lizenz |
|---|---|---|
| `models/cars/formula_car.glb` | selbst gebaut mit `tools/blender/build_formula_car.py` | Teil dieses Projekts |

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
* Lackierung über die Materialien `Livery_Primary`, `Livery_Secondary` und `Livery_Accent`. Das Spiel färbt sie pro Team mit den `colors` aus `data/teams.json` um.
* Räder sind eigene Objekte `Wheel_FL`, `Wheel_FR`, `Wheel_RL`, `Wheel_RR` mit Ursprung in der Nabe, Achse entlang Blender Y.
* Bremslicht ist ein eigenes Objekt `BrakeLight`.

Fehlt das Modell, baut `CarVisual` wie früher das Platzhalterauto aus Grundkörpern.
