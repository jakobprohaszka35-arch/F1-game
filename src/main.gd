extends Node
## Einstiegspunkt. Wechselt zwischen Menüs und Rennen. Jeder Screen ist
## ein eigenes Script, das per go() geladen wird.

var current: Node
var theme: Theme
## Smoke Test und Screenshots brauchen den Screen sofort, ohne Ladebild
var _instant := false


func _ready() -> void:
	theme = UI.theme()
	# Im Browser läuft GDScript etwa halb so schnell, darum dort 120 Hz Physik.
	# Mit --hz120 lässt sich das am PC nachstellen.
	if OS.has_feature("web") or "--hz120" in OS.get_cmdline_user_args():
		Engine.physics_ticks_per_second = 120
		Engine.max_physics_steps_per_frame = 6
	if "--gen-ref" in OS.get_cmdline_user_args():
		var ids := []
		for f in DirAccess.get_files_at("res://data/tracks"):
			if f.ends_with(".json"):
				ids.append(f.get_basename())
		print("REF ", Weekend.write_ref_file(ids))
		get_tree().quit()
		return
	if "--smoke" in OS.get_cmdline_user_args():
		_instant = true
		_smoke_test()
		return
	if "--shots" in OS.get_cmdline_user_args():
		_instant = true
		_screenshots()
		return
	if "--demo" in OS.get_cmdline_user_args() or (OS.has_feature("web") and "demo" in str(JavaScriptBridge.eval("location.search", true))):
		_web_demo()
		return
	go("menu")


## Browser Testlauf mit ?demo in der Adresse: KI fährt, Konsole zeigt FPS
## und Physik Zeit, damit man die Performance im Browser messen kann.
func _web_demo() -> void:
	Career.new_career("Demo", "tidewater")
	await go("race", {"mode": "career", "track": "porto_celeste", "laps": 2, "autopilot": true})
	while current != null and current.get("state") != null:
		await get_tree().create_timer(3.0).timeout
		if current == null or current.get("perf_phys_ms") == null:
			break
		print("PERF fps %d, Physik %.2f ms pro Schritt (%d Hz), Grafik Update %.2f ms" % [
			Engine.get_frames_per_second(), current.perf_phys_ms,
			Engine.physics_ticks_per_second, current.perf_proc_ms])


## Automatischer Durchlauf aller Screens plus ein kurzes Rennen mit 20 KI
## Autos. Läuft in CI: godot --headless --fixed-fps 240 --path . -- --smoke
func _smoke_test() -> void:
	var t0 := Time.get_ticks_msec()
	for s in ["menu", "new_career", "editor", "settings"]:
		go(s)
		await get_tree().process_frame
		await get_tree().process_frame
	Career.new_career("Smoke Test", "tidewater")
	go("hub")
	await get_tree().process_frame
	go("setup")
	await get_tree().process_frame
	go("race", {"mode": "career", "track": "porto_celeste", "laps": 1, "autopilot": true})
	await get_tree().process_frame
	current.player.pit.requested = true   # Spieler fährt am Ende der Runde durch die Box
	var frames := 0
	while current != null and current.get("state") != null and frames < 240 * 200:
		await get_tree().process_frame
		frames += 1
	var ok: bool = Career.round == 1 and Career.history.size() == 1
	var res: Array = Career.history[0].results if ok else []
	for r in res:
		if r.driver == Career.player_driver_id:
			print("SMOKE Spieler Boxenstopps: %d" % int(r.get("stops", 0)))
			ok = ok and int(r.get("stops", 0)) == 1
	var winner: String = Career.driver_by_id(res[0].driver).get("name", "?") if ok else "-"
	var dnf := 0
	for r in res:
		if not r.finished:
			dnf += 1
	print("SMOKE Rennen nach %d Frames, Sieger %s, %d Ausfälle, Laufzeit %d ms" % [frames, winner, dnf, Time.get_ticks_msec() - t0])
	await get_tree().process_frame
	go("results", {"results": res})
	await get_tree().process_frame
	# Qualifying mit Autopilot: eine Runde, danach muss ein Ergebnis gespeichert sein
	go("race", {"mode": "quali", "track": Career.current_track_id(), "laps": 1, "autopilot": true})
	frames = 0
	while current != null and current.get("state") != null and frames < 240 * 200:
		await get_tree().process_frame
		frames += 1
	var q := Career.quali_results()
	var q_ok: bool = q.size() == Career.drivers.size() and float(q[0].time) > 20.0
	print("SMOKE Qualifying nach %d Frames, Pole %s %.3f s" % [frames, q[0].driver if q.size() > 0 else "-", q[0].time if q.size() > 0 else 0.0])
	ok = ok and q_ok
	print("SMOKE ", "OK" if ok else "FEHLER")
	get_tree().quit(0 if ok else 1)


func go(screen: String, args: Dictionary = {}) -> void:
	if current:
		current.queue_free()
		current = null
	# Das Rennen aufzubauen dauert im Browser ein paar Sekunden (Strecke,
	# Szenerie, Shader). Ohne Ladebild wirkt das wie eingefroren, darum erst
	# das Ladebild zeichnen und danach bauen. Es bleibt, bis die ersten
	# Rennframes durch sind, weil der Browser dort die Shader kompiliert.
	var loading: CanvasLayer = null
	if screen == "race" and not _instant:
		loading = _loading_screen()
		add_child(loading)
		await get_tree().process_frame
		await get_tree().process_frame
	var path: String = {
		"menu": "res://src/ui/main_menu.gd",
		"hub": "res://src/ui/career_hub.gd",
		"editor": "res://src/ui/editor.gd",
		"settings": "res://src/ui/settings_menu.gd",
		"new_career": "res://src/ui/new_career.gd",
		"results": "res://src/ui/results.gd",
		"setup": "res://src/ui/setup_menu.gd",
		"race": "res://src/race/race.gd",
	}[screen]
	current = load(path).new()
	if current is Control:
		current.theme = theme
	if current.has_method("setup"):
		current.setup(self, args)
	add_child(current)
	if loading:
		# Rennen anhalten, bis die Frames wieder flüssig sind (Shader fertig),
		# sonst laufen Startampel und KI hinter dem Ladebild schon los.
		var race := current
		race.hold = true
		# Flüssig heißt: nicht mehr als doppelt so lang wie der schnellste
		# Frame bisher. So klappt es auch auf langsamen Rechnern.
		var t_start := Time.get_ticks_msec()
		var t_last := t_start
		var fastest := 100000
		var smooth := 0
		while smooth < 5 and Time.get_ticks_msec() - t_start < 20000 and is_instance_valid(race):
			await get_tree().process_frame
			var now := Time.get_ticks_msec()
			var ft := now - t_last
			t_last = now
			fastest = mini(fastest, ft)
			smooth = smooth + 1 if ft <= maxi(100, fastest * 2) else 0
		if is_instance_valid(race):
			race.hold = false
		loading.queue_free()


func _loading_screen() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 100
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.08)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var lbl := Label.new()
	lbl.text = "Loading race..."
	lbl.theme = theme
	lbl.add_theme_font_size_override("font_size", 32)
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	layer.add_child(lbl)
	return layer


## Screenshots für Doku und zum Prüfen der Optik (braucht echtes Rendering).
func _screenshots() -> void:
	DirAccess.make_dir_recursive_absolute("user://shots")
	Career.new_career("New driver", "tidewater")
	for s in ["menu", "hub", "editor"]:
		go(s)
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://shots/%s.png" % s)
	go("race", {"mode": "career", "track": "inntalring", "laps": 3, "autopilot": true})
	var marks := {60: "grid", 60 * 9: "start", 60 * 20: "race", 60 * 32: "race2"}
	if "--quick" in OS.get_cmdline_user_args():
		marks = {60 * 3: "grid", 60 * 8: "start"}
	var last: int = marks.keys().max() + 1
	for f in range(1, last):
		await get_tree().process_frame
		if marks.has(f):
			get_viewport().get_texture().get_image().save_png("user://shots/%s.png" % marks[f])
		if f == 60 * 28:
			current.cam_mode = 1
	# Blick auf Boxengasse und Garagen (Kamera fest, Rennen pausiert)
	current.paused = true
	var sc: TrackScenery = current.scenery
	var pl: PitLane = current.pit
	var target := TrackMesh.to3(sc._lane_point2(160.0, pl.lane_off + 4.0 * pl.side))
	var from := TrackMesh.to3(sc._lane_point2(110.0, -pl.lane_off * 0.6), 14.0)
	current.set_process(false)
	current.camera.position = from
	current.camera.look_at(target)
	for i in 4:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://shots/pit.png")
	print("Screenshots in ", ProjectSettings.globalize_path("user://shots"))
	get_tree().quit()
