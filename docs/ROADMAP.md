# Roadmap

Ehrliche Einschätzung vorweg: Ein Spiel auf dem Niveau der großen F1 Titel bauen Teams mit über hundert Leuten über Jahre. Als Hobbyprojekt geht das nur, wenn man sich auf das konzentriert, was die anderen schlecht machen: Fahrgefühl, Strategie, Editierbarkeit. Grafik und Lizenzen gewinnt man dort nicht.

## Warum Godot

Godot 4 ist kostenlos, Open Source, ohne Umsatzbeteiligung, exportiert eine einzelne Windows exe und lässt sich komplett headless in GitHub Actions bauen und testen. Für ein Ein Personen Projekt ist das der beste Kompromiss.

Unreal hätte die bessere Grafik und Unity mehr fertige Sim Racing Plugins (zum Beispiel für Lenkrad FFB). Dafür sind beide schwerer, Unreal sehr groß, und bei Unity hat das Lizenzchaos 2023 viel Vertrauen gekostet. Eine reine Web Lösung mit React und Three.js fällt raus, weil Browser keine Konstantkraft an Lenkräder schicken können.

Die Physik ist bewusst von der Grafik getrennt (`CarSim` kennt keine Nodes). Wenn die Performance in GDScript irgendwann nicht reicht, wandert genau diese Datei nach C++ (GDExtension), ohne dass sich am Rest etwas ändert.

## Stand 0.1.0

Erledigt:
- Fahrphysik: Pacejka Reifen mit Lastempfindlichkeit, Lastverschiebung, Abtrieb und Luftwiderstand, Aero Balance, 8 Gang Getriebe, Bremsbalance
- ERS mit Batterie, Rekuperation beim Bremsen, Lade Limit pro Runde, drei Modi (Laden mit Super Clipping, Balanced, Overtake)
- Reifentemperatur und Verschleiß, drei Mischungen (noch ohne Boxenstopp)
- Schaden an Flügeln, Unterboden, Aufhängung, Motor und Getriebe mit Auswirkung auf Abtrieb, Balance, Grip und Leistung
- Fahrhilfen: ABS, Traktionskontrolle (lassen Seitenführung übrig, damit das Auto stabil bleibt), Automatik, Lenkhilfe, Ideallinie mit Brems Farbcode
- KI fährt mit derselben Physik, Ratings steuern Tempo, Konstanz, Überholen
- Karriere mit Punkten, Fahrer und Teamwertung, Fahrerentwicklung, Entwicklung mit Budgetgrenze, Windkanal Stunden nach WM Platz und KI Teams, die selbst entwickeln
- Editor für Fahrer, Teams, Lackierungsfarben, Mod Ordner
- FFB Moment wird berechnet (Rückstellmoment mit Reifennachlauf), Pads bekommen Rumble
- Windows exe, Installer und Auto Update über GitHub Releases

## Nächste Schritte (0.2 bis 0.4)

1. **Lenkrad Force Feedback**: GDExtension in C++ mit SDL3 Haptic (Konstantkraft, Dämpfer). Das Moment kommt schon fertig aus `car.ffb`. Ohne das fühlt sich ein Lenkrad tot an, darum Priorität 1.
2. **Fahrphysik 2.0**: echte Radschlupf Berechnung mit Raddrehzahl statt Haftgrenzen Abfrage, Federung mit Bodenfreiheit (Unterboden Abtrieb hängt an der Fahrhöhe), Differential, Motorbremse.
3. **Setup Menü**: erledigt für Flügel, Bremsbalance, Reifendruck, Übersetzung und Startreifen. Differenzial und Federn kommen mit Fahrphysik 2.0.
4. **Rennwochenende**: Qualifying (fahren oder simulieren) und Boxenstopps mit Reifenwahl sind drin, ab 8 Runden gilt die Pflicht für zwei Mischungen. Offen: Training, Track Limits, Safety Car.
5. **Bessere KI**: Zweikampf mit Seiten zumachen, Fehler unter Druck, Reifenschonen, Boxenstrategie.
6. **Grafik**: Blender Automodell und Streckenbausatz (Leitplanken, Reifenstapel, Tribünen, Garagen, Startampel, Bäume) sind drin. Offen: Wetter, Strecken Editor im Spiel.

7. **Ideen von Browser GP und LibreCorsa**: Sektorzeiten im HUD, Ladebalken mit Prozent, Quick Match (KI füllt freie Plätze auf), private Räume mit Code, Regen. LibreCorsa rechnet die Physik mit 500 Hz, wir mit 240 Hz am PC und 120 Hz im Browser.

## Später (0.5 und weiter)

- **Lackierungs Editor**: Decals, Sponsoren Logos aus eigenen PNGs, Nummern, Muster. Technisch über eine Textur pro Team, die im Editor gemalt wird.
- **Online Lobbys**: ein Spieler hostet, die anderen verbinden sich direkt (Godot ENet, UDP). Physik läuft beim jeweiligen Fahrer, der Host verteilt Positionen und entscheidet bei Kollisionen. Für Spieler hinter einem Router braucht der Host eine Portfreigabe oder später einen kleinen Relay Server.
- **Ligen**: Kalender, Punkte, Ergebnisse als JSON, später optional mit Supabase als gemeinsame Datenbank für Tabellen und Anmeldung.
- **Regenrennen, Tag Nacht, dynamische Strecke** (Gummi auf der Ideallinie).

## Was weit weg ist

Lizenzierte Teams und Fahrer (gibt es nicht, und genau deswegen ist alles editierbar), Laser gescannte Strecken, Konsolen Versionen.
