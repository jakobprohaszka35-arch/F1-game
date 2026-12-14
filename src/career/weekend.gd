class_name Weekend
extends RefCounted
## Rennwochenende: Qualifying Zeiten für KI Fahrer berechnen und die
## Startaufstellung bilden. Die KI Zeit kommt aus derselben Physik wie
## im Rennen: Geschwindigkeitsprofil der Strecke mit dem Auto des Teams,
## skaliert mit dem Grip, den der Fahrer laut Pace nutzt.

## Rundenzeit aus einem Geschwindigkeitsprofil (Summe Weg durch Tempo)
static func profile_lap_time(profile: PackedFloat32Array) -> float:
	var t := 0.0
	for v in profile:
		t += Track.STEP / maxf(v, 5.0)
	return t


static var _ref_cache := {}


## Echte Referenzrunde: die KI fährt mit dem Basisauto (Pace 100) zwei Runden
## mit voller Physik, die zweite zählt. Das Profil allein ist zu optimistisch
## (kein Schalten, keine Reifenlast, Linie nicht perfekt), darum werden die
## Profilzeiten der Fahrer im Verhältnis auf diese Runde umgerechnet.
## Dauert etwa eine Sekunde, wird pro Strecke gemerkt.
static func reference_lap(track: Track) -> Dictionary:
	if _ref_cache.has(track.id):
		return _ref_cache[track.id]
	# Vorberechnete Werte aus data/ref_laps.json sparen im Browser mehrere
	# Sekunden beim Rennstart. Der Schlüssel ändert sich, sobald Auto oder
	# Strecke bearbeitet werden, dann wird neu gerechnet.
	var key := ref_key(track.id)
	var bundled := CarSim.load_json(REF_FILE) if FileAccess.file_exists(REF_FILE) else {}
	if bundled.has(track.id) and str(bundled[track.id].get("key", "")) == key:
		_ref_cache[track.id] = {"lap": float(bundled[track.id].lap), "profile": float(bundled[track.id].profile)}
		return _ref_cache[track.id]
	var r := compute_reference_lap(track)
	_ref_cache[track.id] = r
	return r


const REF_FILE := "res://data/ref_laps.json"


## Hash über Basisauto und Streckendatei, damit alte Werte nicht greifen
static func ref_key(track_id: String) -> String:
	var txt := FileAccess.get_file_as_string("res://data/car_base.json")
	txt += FileAccess.get_file_as_string("res://data/tracks/%s.json" % track_id)
	return txt.sha256_text().substr(0, 16)


## Schreibt data/ref_laps.json neu (godot --headless --path . -- --gen-ref)
static func write_ref_file(track_ids: Array) -> Dictionary:
	var out := {}
	for id in track_ids:
		var t := Track.load_from("res://data/tracks/%s.json" % id)
		var r := compute_reference_lap(t)
		out[id] = {"key": ref_key(id), "lap": snappedf(r.lap, 0.0001), "profile": snappedf(r.profile, 0.0001)}
	var f := FileAccess.open(ProjectSettings.globalize_path(REF_FILE), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t") + "\n")
	f.close()
	return out


static func compute_reference_lap(track: Track) -> Dictionary:
	var base := CarSim.load_json("res://data/car_base.json")
	var car := CarSim.new(base, {})
	car.fuel = 5.0
	var g := track.grid_slot(0)
	car.pos = g.pos
	car.psi = g.psi
	var ai := AIDriver.new(car, track, {"pace": 100, "consistency": 100})
	var dt := 1.0 / 240.0
	var t := 0.0
	var idx: int = g.index
	var last_s := track.progress(car.pos, idx)
	var crossings := 0
	var lap_start := 0.0
	var lap := 0.0
	while t < 400.0 and crossings < 3:
		ai.update(dt, [car])
		car.step(dt)
		t += dt
		idx = track.nearest(car.pos, idx)
		car.track_s = track.progress(car.pos, idx)
		car.track_lat = track.lateral(car.pos, idx)
		if last_s > track.length - 60.0 and car.track_s < 60.0:
			crossings += 1
			if crossings == 3:
				lap = t - lap_start
			lap_start = t
			car.new_lap()
		last_s = car.track_s
	var prof := CarSim.new(base, {})
	prof.fuel = 5.0
	return {"lap": lap, "profile": profile_lap_time(track.speed_profile(prof, 1.0))}


## Qualifying Zeiten. player_time > 0 ersetzt die simulierte Zeit des Spielers.
## Ergebnis sortiert: [{driver, time}], schnellste Zeit zuerst.
static func simulate_quali(track: Track, drivers: Array, teams_by_id: Callable,
		difficulty: float, rng: RandomNumberGenerator, player_id := "", player_time := 0.0) -> Array:
	var base := CarSim.load_json("res://data/car_base.json")
	var ref := reference_lap(track)
	var scale: float = ref.lap / ref.profile if ref.profile > 0.0 and ref.lap > 0.0 else 1.2
	var cache := {}
	var out := []
	for d in drivers:
		var t: Dictionary = teams_by_id.call(d.team)
		var key := "%s_%d" % [t.get("id", "?"), int(d.pace)]
		if not cache.has(key):
			var car := CarSim.new(base, t.get("car", {}))
			car.fuel = 5.0   # Qualifying mit wenig Sprit
			var grip_use := clampf((0.90 + 0.10 * float(d.pace) / 100.0) * difficulty, 0.6, 1.02)
			cache[key] = profile_lap_time(track.speed_profile(car, grip_use)) * scale
		var time: float = cache[key]
		# Konstanz: schlechte Fahrer streuen mehr, alle haben etwas Pech oder Glück
		var spread := 0.0015 + (100.0 - float(d.get("consistency", 80))) * 0.00012
		time *= 1.0 + absf(rng.randfn(0.0, spread))
		if d.id == player_id:
			time = player_time if player_time > 0.0 else time
		out.append({"driver": d.id, "time": time})
	out.sort_custom(func(a, b): return a.time < b.time)
	return out
