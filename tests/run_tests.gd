extends SceneTree
## Headless Tests: godot --headless --path . --script res://tests/run_tests.gd
## Prüft, ob die Physik plausible F1 Werte liefert und die KI eine Runde schafft.

const DT := 1.0 / 240.0
var failed := 0
var passed := 0


func _initialize() -> void:
	print("== Apex Karriere Tests ==")
	test_top_speed()
	test_acceleration()
	test_braking()
	test_ers_harvest()
	test_lockup_without_abs()
	test_damage()
	for t in ["inntalring", "porto_celeste"]:
		test_ai_lap(t)
	test_career_roundtrip()
	test_development()
	test_livery_store()
	test_scenery()
	test_ai_brakes_for_stopped_car()
	test_setup()
	test_quali()
	test_pit_stop()
	print("== %d bestanden, %d fehlgeschlagen ==" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  OK   ", msg)
	else:
		failed += 1
		print("  FAIL ", msg)


func test_top_speed() -> void:
	var c := CarSim.new()
	c.ers_mode = 1
	var vmax := 0.0
	for i in int(60.0 / DT):
		c.in_throttle = 1.0
		c.step(DT)
		vmax = max(vmax, c.speed())
		if i % int(1.0 / DT) == 0:
			c.battery = c.battery_cap  # Batterie voll halten, reine Spitze messen
	check(vmax * 3.6 > 300.0 and vmax * 3.6 < 375.0, "Topspeed %.1f km/h (300 bis 375)" % (vmax * 3.6))


func test_acceleration() -> void:
	var c := CarSim.new()
	var t := 0.0
	var t200 := -1.0
	var t100 := -1.0
	while t < 15.0:
		c.in_throttle = 1.0
		c.step(DT)
		t += DT
		if t100 < 0.0 and c.speed() * 3.6 >= 100.0:
			t100 = t
		if t200 < 0.0 and c.speed() * 3.6 >= 200.0:
			t200 = t
			break
	check(t100 > 1.8 and t100 < 3.6, "0 auf 100 in %.2f s (1.8 bis 3.6)" % t100)
	check(t200 > 3.8 and t200 < 7.5, "0 auf 200 in %.2f s (3.8 bis 7.5)" % t200)


func test_braking() -> void:
	var c := CarSim.new()
	c.vx = 300.0 / 3.6
	c.gear = 8
	var start := c.pos
	var t := 0.0
	var at100 := -1.0
	while c.speed() > 100.0 / 3.6 and t < 10.0:
		c.in_brake = 1.0
		c.step(DT)
		t += DT
	var dist := c.pos.distance_to(start)
	check(dist > 60.0 and dist < 160.0, "Bremsweg 300 auf 100 km/h: %.1f m in %.2f s" % [dist, t])
	check(c.harvested_lap > 0.0, "Rekuperation beim Bremsen: %.2f MJ" % (c.harvested_lap / 1.0e6))


func test_ers_harvest() -> void:
	var c := CarSim.new()
	c.battery = 0.0
	c.vx = 250.0 / 3.6
	c.gear = 7
	c.ers_mode = 0
	for i in int(5.0 / DT):
		c.in_throttle = 1.0
		c.step(DT)
	check(c.battery > 0.5e6, "Laden Modus füllt Batterie: %.2f MJ in 5 s" % (c.battery / 1.0e6))
	var c2 := CarSim.new()
	c2.ers_mode = 2
	for i in int(8.0 / DT):
		c2.in_throttle = 1.0
		c2.step(DT)
	check(c2.battery < c2.battery_cap * 0.5, "Overtake leert Batterie: %.2f MJ übrig" % (c2.battery / 1.0e6))


func test_lockup_without_abs() -> void:
	var c := CarSim.new()
	c.assists = {"abs": false, "tc": false, "auto_gear": true}
	c.vx = 80.0 / 3.6
	c.gear = 3
	var locked := false
	for i in 60:
		c.in_brake = 1.0
		c.step(DT)
		locked = locked or c.lockup
	check(locked, "Ohne ABS blockieren die Räder bei 80 km/h und Vollbremsung")


func test_damage() -> void:
	var c := CarSim.new()
	c.apply_impact(20.0, "front")
	check(c.damage.front_wing > 0.3 and not c.retired, "Frontaufprall 72 km/h beschädigt Frontflügel: %.2f" % c.damage.front_wing)
	var c2 := CarSim.new()
	c2.apply_impact(60.0, "side")
	check(c2.retired, "Seitenaufprall 216 km/h führt zum Ausfall")


func test_ai_lap(track_id: String) -> void:
	var t0 := Time.get_ticks_msec()
	var tr := Track.load_from("res://data/tracks/%s.json" % track_id)
	var t_line := Time.get_ticks_msec() - t0
	var c := CarSim.new()
	var g := tr.grid_slot(0)
	c.pos = g.pos
	c.psi = g.psi
	var ai := AIDriver.new(c, tr, {"pace": 100, "consistency": 100})
	var t := 0.0
	var max_off := 0.0
	var max_lat := 0.0
	var vmax := 0.0
	var last_s := tr.progress(c.pos, tr.nearest(c.pos))
	var laps := 0
	var lap_start := 0.0
	var lap_times := []
	var idx := 0
	var cpu0 := Time.get_ticks_usec()
	var steps := 0
	while t < 500.0 and laps < 3:
		ai.update(DT, [c])
		c.step(DT)
		steps += 1
		t += DT
		idx = tr.nearest(c.pos, idx)
		var off := absf(tr.lateral(c.pos, idx))
		if t > 3.0:
			max_off = max(max_off, off)
		max_lat = max(max_lat, absf(c.lat_g))
		vmax = max(vmax, c.speed())
		var s := tr.progress(c.pos, idx)
		if last_s > tr.length - 60.0 and s < 60.0:
			lap_times.append(t - lap_start)
			lap_start = t
			laps += 1
			c.new_lap()
		last_s = s
	var us_per_step: float = float(Time.get_ticks_usec() - cpu0) / max(steps, 1)
	print("    %s: Länge %.0f m, Linie in %d ms, %.1f us pro Schritt (KI + Physik)" % [tr.name, tr.length, t_line, us_per_step])
	var flying: float = lap_times[2] if lap_times.size() > 2 else -1.0
	print("    Rundenzeiten: ", lap_times, " Vmax %.0f km/h, max %.1f g quer, Reifen %.0f/%.0f °C, Akku %.1f MJ" % [vmax * 3.6, max_lat, c.tire_temp[0], c.tire_temp[1], c.battery / 1.0e6])
	check(laps >= 3, "%s: KI schafft 2 volle Runden (%d Linienüberquerungen)" % [tr.name, laps])
	check(max_off < tr.width * 0.5 + 2.5, "%s: KI bleibt auf der Strecke, max Abstand %.1f m" % [tr.name, max_off])
	check(max_lat > 2.5 and max_lat < 6.5, "%s: Querbeschleunigung %.1f g plausibel" % [tr.name, max_lat])
	var v_avg := tr.length / flying if flying > 0 else 0.0
	check(v_avg * 3.6 > 170.0 and v_avg * 3.6 < 260.0, "%s: Schnitt %.0f km/h in fliegender Runde %.2f s" % [tr.name, v_avg * 3.6, flying])
	# Referenzrunde fürs Qualifying muss zur gefahrenen Runde passen (wenig Sprit, darum etwas schneller)
	var ref := Weekend.compute_reference_lap(tr)
	var bundled := Weekend.reference_lap(tr)
	check(absf(bundled.lap / maxf(ref.lap, 1.0) - 1.0) < 0.005, "%s: data/ref_laps.json aktuell (%.2f s gegen %.2f s, sonst --gen-ref laufen lassen)" % [tr.name, bundled.lap, ref.lap])
	check(flying > 0 and ref.lap > 0 and absf(ref.lap / flying - 1.0) < 0.03, "%s: Qualifying Referenz %.2f s passt zur Rennrunde %.2f s" % [tr.name, ref.lap, flying])


func test_career_roundtrip() -> void:
	var career = load("res://src/career/career.gd").new()
	career.new_career("player")
	var d: Dictionary = career.drivers[0]
	d.name = "Testname Änderung"
	d.pace = 91
	career.save_to("user://test_save.json")
	var c2 = load("res://src/career/career.gd").new()
	var ok: bool = c2.load_from("user://test_save.json")
	check(ok and c2.drivers[0].name == "Testname Änderung" and int(c2.drivers[0].pace) == 91, "Karriere speichern und laden inkl. Umlaute")
	check(c2.teams.size() == 10 and c2.drivers.size() >= 20, "Standarddaten: %d Teams, %d Fahrer" % [c2.teams.size(), c2.drivers.size()])
	career.free()
	c2.free()


func test_development() -> void:
	var career = load("res://src/career/career.gd").new()
	career.new_career("player")
	var team: Dictionary = career.teams[0]
	var before := float(team.car.aero)
	var started: bool = career.start_project(team.id, "front_wing")
	check(started, "Entwicklungsprojekt Frontflügel startet")
	for i in 8:
		career.advance_development()
	var after := float(career.team_by_id(team.id).car.aero)
	check(after > before, "Frontflügel Upgrade erhöht Aero Rating: %.1f auf %.1f" % [before, after])
	var results := []
	for d in career.drivers:
		results.append({"driver": d.id, "finished": true})
	career.apply_race_result(results)
	check(career.round == 1 and int(career.drivers[0].points) == 25, "Punkte nach Rennen vergeben, Runde weitergezählt")
	career.free()


## Mod Import: PNG als Lackierung und ein glb als eigenes Automodell
func test_livery_store() -> void:
	LiveryStore.clear_cache()
	var dir := LiveryStore.car_dir("testteam")
	DirAccess.make_dir_recursive_absolute(dir)
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color.ORANGE)
	img.save_png(dir + "/livery.png")
	var tex := LiveryStore.car_texture("testteam")
	check(tex != null and tex.get_width() == 64, "Mod Lackierung livery.png wird geladen")
	check(LiveryStore.car_texture("gibtsnicht") == null, "Ohne Mod Datei keine Textur (Teamfarben bleiben)")
	var src := FileAccess.get_file_as_bytes("res://assets/models/cars/formula_car.glb")
	if src.is_empty():
		check(false, "formula_car.glb als Quelle für den Modell Test lesbar")
		return
	var f := FileAccess.open(dir + "/model.glb", FileAccess.WRITE)
	f.store_buffer(src)
	f.close()
	var scene := LiveryStore.car_model("testteam")
	var ok := false
	if scene:
		var n := scene.instantiate()
		ok = n.find_child("Wheel_FL", true, false) != null
		n.free()
	check(ok, "Mod Modell model.glb wird zur Laufzeit geladen, Räder gefunden")
	var vis := CarVisual.new()
	vis.build({"primary": "#ff0000"}, 7, "Test Fahrer", tex, null, scene)
	check(vis.uses_model and vis.all_wheels.size() == 4, "CarVisual baut das Mod Modell mit 4 Rädern")
	vis.free()
	DirAccess.remove_absolute(dir + "/livery.png")
	DirAccess.remove_absolute(dir + "/model.glb")
	DirAccess.remove_absolute(dir)
	LiveryStore.clear_cache()


## Streckenumgebung: Begrenzung rundum, Tribünen, Bäume nicht auf der Strecke
func test_scenery() -> void:
	var t := Track.load_from("res://data/tracks/inntalring.json")
	var sc := TrackScenery.new()
	sc.build(t, [Color.RED, Color.BLUE])
	var barriers: int = sc.counts.get("barrier_armco", 0) + sc.counts.get("tyre_wall", 0) + sc.counts.get("concrete_wall", 0)
	check(barriers == t.count() * 2, "Begrenzung auf beiden Seiten lückenlos (%d Segmente)" % barriers)
	check(sc.counts.get("grandstand_modules", 0) >= 2, "Tribünen an den Geraden (%d Module)" % sc.counts.get("grandstand_modules", 0))
	check(sc.start_lights.size() == 5, "Startampel mit 5 Lampen")
	check(sc.counts.get("distance_boards", 0) >= 1, "Bremspunkt Tafeln vor den Geraden Enden (%d)" % sc.counts.get("distance_boards", 0))
	check(sc.counts.get("tv_tower", 0) >= 1, "Kameratürme an Kurven (%d)" % sc.counts.get("tv_tower", 0))
	check(sc.counts.get("floodlight", 0) >= 1, "Flutlicht an Start und Ziel (%d)" % sc.counts.get("floodlight", 0))
	check(sc.counts.get("footbridge", 0) <= 1, "Höchstens eine Fußgängerbrücke")
	# Mit Boxengasse: Zelte im Fahrerlager, keine Tafeln oder Türme auf der Boxenseite
	var pl := PitLane.new(t)
	var sc2 := TrackScenery.new()
	sc2.build(t, [Color.RED, Color.BLUE], pl)
	check(sc2.counts.get("paddock_tent", 0) >= 2, "Zelte im Fahrerlager hinter den Garagen (%d)" % sc2.counts.get("paddock_tent", 0))
	var on_pit_side := 0
	for part in ["tv_tower", "distance_board_100", "distance_board_200", "distance_board_300"]:
		for xf: Transform3D in sc2._batches.get(part, []):
			var p := Vector2(xf.origin.x, -xf.origin.z)
			var i := t.nearest(p)
			var side := signf((p - t.center[i]).dot(t.normal[i]))
			if side == pl.side and pl.lane_s(t.s_at[i]) < pl.length:
				on_pit_side += 1
	check(on_pit_side == 0, "Keine Tafeln oder Türme in der Boxengasse (%d)" % on_pit_side)
	sc2.free()
	var trees := 0
	var too_close := 0
	var clear := t.width * 0.5 + t.runoff
	# Transforms aus der Bauliste, der Dummy Renderer im Headless Modus speichert keine MultiMesh Daten
	for part in sc._batches:
		if part.begins_with("tree") or part == "bush":
			for xf in sc._batches[part]:
				trees += 1
				var o: Vector3 = xf.origin
				var p := Vector2(o.x, -o.z)
				var i := t.nearest(p)
				if p.distance_to(t.center[i]) < clear:
					too_close += 1
	check(trees > 200 and too_close == 0, "%d Bäume, keiner innerhalb der Mauern (%d zu nah)" % [trees, too_close])
	sc.free()


## Ein stehendes Auto auf der Ideallinie: die KI dahinter muss bremsen oder ausweichen
func test_ai_brakes_for_stopped_car() -> void:
	var t := Track.load_from("res://data/tracks/inntalring.json")
	var blocker := CarSim.new()
	var car := CarSim.new()
	var i0 := 10
	var i1 := 60   # 200 m weiter
	car.pos = t.center[i0] + t.normal[i0] * t.line_off[i0]
	car.psi = t.tangent[i0].angle()
	car.vx = 60.0
	blocker.pos = t.center[i1] + t.normal[i1] * t.line_off[i1]
	blocker.psi = t.tangent[i1].angle()
	var ai := AIDriver.new(car, t, {"pace": 90})
	var hit := false
	for k in int(8.0 / DT):
		for c in [car, blocker]:
			var j := t.nearest(c.pos)
			c.track_s = t.progress(c.pos, j)
			c.track_lat = t.lateral(c.pos, j)
		ai.update(DT, [car, blocker])
		blocker.in_brake = 1.0
		car.step(DT)
		blocker.step(DT)
		if car.pos.distance_to(blocker.pos) < 3.0 and absf(car.track_lat - blocker.track_lat) < 1.9:
			hit = true
			break
	check(not hit, "KI fährt nicht in ein stehendes Auto (Abstand am Ende %.0f m)" % car.pos.distance_to(blocker.pos))


## Setup: Flügel, Druck und Übersetzung wirken in die richtige Richtung
func test_setup() -> void:
	var base := CarSim.load_json("res://data/car_base.json")
	var std := CarSim.new(base, {})
	CarSetup.new().apply(std)
	var hi := CarSim.new(base, {})
	var s := CarSetup.new()
	s.rear_wing = 11
	s.front_wing = 11
	s.apply(hi)
	check(hi.cla > std.cla * 1.15 and hi.cda > std.cda, "Mehr Flügel: mehr Abtrieb (%.2f statt %.2f) und mehr Luftwiderstand" % [hi.cla, std.cla])
	check(CarSetup.vmax_estimate(hi) < CarSetup.vmax_estimate(std) - 3.0, "Mehr Flügel: niedrigere Höchstgeschwindigkeit (%d statt %d km/h)" % [int(CarSetup.vmax_estimate(hi) * 3.6), int(CarSetup.vmax_estimate(std) * 3.6)])
	var fw := CarSim.new(base, {})
	var s2 := CarSetup.new()
	s2.front_wing = 10
	s2.apply(fw)
	check(fw.aero_bal > std.aero_bal, "Mehr Frontflügel verschiebt die Balance nach vorne")
	var lowp := CarSim.new(base, {})
	var s3 := CarSetup.new()
	s3.pressure_f = 21.0
	s3.pressure_r = 19.5
	s3.brake_bias = 60.0
	s3.apply(lowp)
	check(lowp._tire_grip(0) > std._tire_grip(0) and absf(lowp.brake_bias - 0.60) < 0.001, "Weniger Reifendruck mehr Grip, Bremsbalance übernommen")
	var d := CarSetup.from_dict({"rear_wing": 99, "brake_bias": 58.5}).to_dict()
	check(int(d.rear_wing) == 11 and absf(d.brake_bias - 58.5) < 0.01, "Setup aus JSON wird auf erlaubte Werte begrenzt")


func test_quali() -> void:
	var tr := Track.load_from("res://data/tracks/porto_celeste.json")
	var drivers := [
		{"id": "a", "team": "x", "pace": 95, "consistency": 95},
		{"id": "b", "team": "y", "pace": 70, "consistency": 70},
		{"id": "p", "team": "y", "pace": 80, "consistency": 80},
	]
	var teams := {"x": {"id": "x", "car": {"aero": 90, "power": 90, "chassis": 90}}, "y": {"id": "y", "car": {"aero": 70, "power": 70, "chassis": 70}}}
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var res := Weekend.simulate_quali(tr, drivers, func(id): return teams[id], 1.0, rng, "p", 50.0)
	print("    Qualifying: ", res)
	check(res[0].driver == "p" and res[1].driver == "a" and res[2].driver == "b", "Qualifying: gefahrene Zeit zählt, starkes Team vor schwachem")
	check(res[2].time - res[1].time > 0.5, "Qualifying: Abstand stark zu schwach %.2f s" % (res[2].time - res[1].time))


## Boxenstopp: Einfahrt, Stopp, neue Reifen, Ausfahrt am Streckenrand
func test_pit_stop() -> void:
	var t := Track.load_from("res://data/tracks/porto_celeste.json")
	var pit := PitLane.new(t, ["aurora"])
	var car := CarSim.new()
	car.compound = "medium"
	car.tire_wear = [0.5, 0.6]
	car.damage.front_wing = 0.5
	var p := pit.new_state()
	p.requested = true
	p.compound = "hard"
	var i := t.index_at(pit.entry_s + 5.0)
	car.pos = t.center[i]
	car.track_s = t.progress(car.pos, i)
	car.vx = 60.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var time := 0.0
	var stopped := false
	while time < 120.0:
		var busy := pit.update(p, car, "aurora", DT, rng)
		if p.state == "stop":
			stopped = true
		if not busy:
			break
		time += DT
	var j := t.nearest(car.pos)
	var lat := t.lateral(car.pos, j)
	print("    Boxengasse %.0f m in %.1f s, Standzeit %.1f s" % [pit.length, time, p.stop_time])
	check(stopped and p.stops == 1 and car.compound == "hard" and car.tire_wear[0] == 0.0, "Boxenstopp: hält an, neue harte Reifen")
	check(car.damage.front_wing == 0.0 and p.stop_time > 8.0, "Boxenstopp: Frontflügel getauscht, kostet Zeit (%.1f s)" % p.stop_time)
	check(absf(lat) <= t.width * 0.5 and absf(t.progress(car.pos, j) - pit.exit_s) < 15.0, "Boxenstopp: Rückkehr auf die Strecke bei der Ausfahrt")
	check(time > pit.length / PitLane.SPEED and time < pit.length / PitLane.SPEED + 25.0, "Boxenstopp: Zeit in der Gasse plausibel (%.1f s)" % time)
