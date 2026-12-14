extends Node3D
## Rennwochenende (aktuell nur das Rennen) und Testfahrt.
## Physik läuft in _physics_process mit 240 Hz, Grafik und HUD in _process.

var main: Node
var mode := "test"           # "test" oder "career"
var track_id := "inntalring"
var laps := 5

var track: Track
var entries: Array = []      # ein Dictionary pro Auto
var player: Dictionary = {}
var input: PlayerInput
var state := "countdown"     # countdown, racing, done
var countdown := 4.0
var race_time := 0.0
var finish_order: Array = []
var leader_finish_time := -1.0
var paused := false
## Hinter dem Ladebild: Grafik läuft, Simulation noch nicht
var hold := false
var cam_mode := 0
var damage_scale := 1.0
var autopilot := false       # Spielerauto fährt mit KI (Smoke Test, später Demo)

var camera: Camera3D
var hud: CanvasLayer
var lbl_top: Label
var lbl_tower: Label
var lbl_dash: Label
var lbl_info: Label
var lbl_center: Label
var lights_box: HBoxContainer
var start_lights: Array = []   # fünf runde Panels, gezeichnet statt Schriftzeichen
var bar_ers: ProgressBar
var bar_rpm: ProgressBar
var bar_ffb: ProgressBar
var pause_panel: PanelContainer
var track_mesh: TrackMesh
var scenery: TrackScenery
var pit: PitLane
var rng := RandomNumberGenerator.new()
const MANDATORY_STOP_LAPS := 8   # ab so vielen Runden gilt: zwei Mischungen Pflicht
var _tower_t := 0.0
var perf_phys_ms := 0.0      # gleitender Mittelwert, für ?demo im Browser
var perf_proc_ms := 0.0


func setup(m: Node, args: Dictionary) -> void:
	main = m
	mode = args.get("mode", "test")
	track_id = args.get("track", "inntalring")
	laps = int(args.get("laps", 5))
	autopilot = args.get("autopilot", false)


var _t_ready := 0
var _first_frames := 0


func _ready() -> void:
	_t_ready = Time.get_ticks_msec()
	damage_scale = Settings.damage_scale()
	_environment()
	track = Track.load_from("res://data/tracks/%s.json" % track_id)
	rng.randomize()
	var team_ids := []
	for tm in Career.teams:
		team_ids.append(tm.id)
	pit = PitLane.new(track, team_ids)
	_spawn_cars()
	var line_profile := track.speed_profile(player.car, 1.0)
	track_mesh = TrackMesh.new()
	track_mesh.build(track, line_profile, Settings.data.assists.racing_line)
	add_child(track_mesh)
	scenery = TrackScenery.new()
	var team_cols := []
	for tm in Career.teams:
		team_cols.append(Color(tm.colors.primary))
	scenery.build(track, team_cols, pit, team_ids)
	add_child(scenery)
	for e in entries:
		add_child(e.visual)
	camera = Camera3D.new()
	camera.fov = 70
	camera.far = 3000
	add_child(camera)
	camera.make_current()
	_build_hud()
	if mode == "test" or mode == "quali":
		state = "racing"
		countdown = 0.0
	print("LOAD race built in %d ms" % (Time.get_ticks_msec() - _t_ready))


func _environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250
	add_child(sun)


# ------------------------------------------------------------ Autos

func _spawn_cars() -> void:
	var base := CarSim.load_json("res://data/car_base.json")
	var roster := []
	if mode == "career":
		roster = Career.drivers.duplicate()
		# Startaufstellung aus dem Qualifying. Ohne gefahrenes Qualifying wird es simuliert.
		var q := Career.quali_results()
		if q.is_empty():
			q = Career.run_quali()
		var order := {}
		for k in q.size():
			order[q[k].driver] = k
		roster.sort_custom(func(a, b): return order.get(a.id, 99) < order.get(b.id, 99))
	else:
		var pd := Career.player_driver() if Career.active else {}
		if pd.is_empty():
			pd = {"id": "test", "name": "Test driver", "number": 1, "team": "aurora", "is_player": true}
		roster = [pd]

	var diff := float(Settings.data.ai_difficulty) / 100.0
	for slot in roster.size():
		var d: Dictionary = roster[slot]
		var team: Dictionary = Career.team_by_id(d.team) if Career.teams.size() > 0 else {}
		if team.is_empty():
			team = {"name": "Test team", "colors": {"primary": "#e10600", "secondary": "#111111", "accent": "#ffffff"}, "car": {"aero": 80, "power": 80, "chassis": 80, "reliability": 80}}
		var car := CarSim.new(base, team.car)
		var g := track.grid_slot(slot)
		if mode == "quali":
			# Qualifying: allein auf der Strecke, Aufwärmrunde ab 300 m vor der Linie
			var qi := track.index_at(track.length - 300.0)
			g = {"pos": track.center[qi] + track.normal[qi] * track.line_off[qi], "psi": track.tangent[qi].angle(), "index": qi}
			car.vx = 30.0
			car.fuel = 5.0
		car.pos = g.pos
		car.psi = g.psi
		var is_player: bool = d.get("is_player", false) or mode == "test"
		if is_player:
			Career.setup_for(track_id).apply(car)   # eigenes Setup aus dem Setup Menü
		var vis := CarVisual.new()
		# Mod Lackierung, Helm und Modell, falls im Mod Ordner vorhanden (LiveryStore)
		var tid: String = team.get("id", "")
		vis.build(team.colors, int(d.get("number", 0)), "" if is_player else d.name,
			LiveryStore.car_texture(tid), LiveryStore.helmet_texture(d.get("id", "")),
			LiveryStore.car_model(tid))
		var e := {
			"driver": d, "team": team, "car": car, "visual": vis, "ai": null,
			"idx": g.index, "lap": 0, "lap_start": 0.0, "last": 0.0, "best": 0.0,
			"prev_s": track.progress(car.pos, g.index), "dist": track.progress(car.pos, g.index) - track.length, "finished": false,
			"finish_time": 0.0, "player": is_player, "pit": pit.new_state(), "pit_plan": 0,
			"penalty": 0.0,
		}
		# Startreifen: Spieler laut Setup, KI meist Medium, manche Soft
		car.compound = Career.setups.get(track_id, {}).get("start_compound", "medium") if is_player \
			else ("soft" if rng.randf() < 0.3 else "medium")
		e.pit.compounds_used = [car.compound]
		if vis.has_method("set_tyre_compound"):
			vis.set_tyre_compound(car.compound)
		# KI plant bei langen Rennen einen Stopp zwischen 35 und 60 % der Distanz
		if mode == "career" and laps >= MANDATORY_STOP_LAPS:
			e.pit_plan = int(round(laps * rng.randf_range(0.35, 0.6)))
		if is_player:
			car.assists = Settings.data.assists.duplicate()
			input = PlayerInput.new(car)
			player = e
			if autopilot:
				e.ai = AIDriver.new(car, track, d, 1.0)
		else:
			e.ai = AIDriver.new(car, track, d, diff)
		entries.append(e)


# ------------------------------------------------------------ Simulation

func _physics_process(dt: float) -> void:
	if paused or hold:
		return
	var t0 := Time.get_ticks_usec()
	_sim_step(dt)
	perf_phys_ms = lerpf(perf_phys_ms, (Time.get_ticks_usec() - t0) / 1000.0, 0.02)


func _sim_step(dt: float) -> void:
	if state == "countdown":
		countdown -= dt
		if countdown <= 0.0:
			state = "racing"
	var cars := []
	for e in entries:
		cars.append(e.car)
	if not autopilot:
		input.update(dt)
	for e in entries:
		if e.ai and not e.player and mode == "career" and state == "racing":
			if PitLane.ai_wants_stop(e.car, e.pit, e.lap, laps, e.pit_plan):
				e.pit.requested = true
				e.pit.compound = "hard" if laps - e.lap > laps * 0.45 else "medium"
		if state == "countdown":
			pass   # KI erst nach dem Start rechnen, sonst hält sie stehende Autos für hängengeblieben
		elif e.ai and not e.finished:
			e.ai.update(dt, cars)
		elif e.ai and e.finished:
			e.ai.update(dt, cars)
			e.car.in_throttle = min(e.car.in_throttle, 0.6)  # Auslaufrunde
		if state == "countdown":
			e.car.in_throttle = 0.0
			e.car.in_brake = 1.0
			e.car.in_steer = 0.0
	for e in entries:
		var team_id: String = e.team.get("id", "")
		if state != "countdown" and pit.update(e.pit, e.car, team_id, dt, rng):
			# Boxengasse führt das Auto, nur Position auf der Strecke nachführen
			e.idx = track.nearest(e.car.pos, e.idx)
			e.car.track_s = track.progress(e.car.pos, e.idx)
			e.car.track_lat = track.lateral(e.car.pos, e.idx)
			if e.pit.state == "out" and e.pit.timer <= 0.0 and e.visual.has_method("set_tyre_compound"):
				e.visual.set_tyre_compound(e.car.compound)
			continue
		e.car.step(dt)
		_surface_and_walls(e)
	_car_collisions()
	if state != "countdown":
		race_time += dt
		for e in entries:
			_lap_logic(e)
		_check_race_end()


func _surface_and_walls(e: Dictionary) -> void:
	var car: CarSim = e.car
	e.idx = track.nearest(car.pos, e.idx)
	var i: int = e.idx
	var lat := track.lateral(car.pos, i)
	car.track_s = track.progress(car.pos, i)
	car.track_lat = lat
	var a := absf(lat)
	var half := track.width * 0.5
	car.on_kerb = a > half and a < half + 1.2
	if a <= half:
		car.surface_grip = 1.0
	elif a <= half + 1.2:
		car.surface_grip = 0.96
	else:
		car.surface_grip = 0.62   # Auslaufzone
	var limit := half + track.runoff - 1.0
	if a > limit:
		var n_out := track.normal[i] * signf(lat)
		car.pos -= n_out * (a - limit)
		var v := car.velocity_world()
		var vn := v.dot(n_out)
		if vn > 0.0:
			v -= n_out * vn * 1.3          # Abprall mit wenig Restenergie
			v *= 0.85                      # Reibung an der Mauer
			car.set_velocity_world(v)
			var where := "front" if car.forward().dot(n_out) > 0.6 else "side"
			car.apply_impact(vn, where, damage_scale)
			_log_hit(car, "Wall " + where, vn)


## Zwei Kreise pro Auto (vorne, hinten). Grob, aber reicht für
## Rad an Rad und Auffahrer. Später echte Kollisionsformen.
func _car_collisions() -> void:
	var n := entries.size()
	for i in n:
		var a: CarSim = entries[i].car
		for j in range(i + 1, n):
			var b: CarSim = entries[j].car
			if a.ghost_t > 0.0 or b.ghost_t > 0.0 or a.pos.distance_squared_to(b.pos) > 49.0:
				continue
			var hit := false
			for ca in [1.5, -1.5]:
				if hit:
					break
				for cb in [1.5, -1.5]:
					if hit:
						break
					var pa: Vector2 = a.pos + a.forward() * ca
					var pb: Vector2 = b.pos + b.forward() * cb
					var d := pa.distance_to(pb)
					if d < 1.9 and d > 0.001:
						hit = true
						var nrm := (pb - pa) / d
						var push := (1.9 - d) * 0.5
						a.pos -= nrm * push
						b.pos += nrm * push
						var va := a.velocity_world()
						var vb := b.velocity_world()
						var rel := (va - vb).dot(nrm)
						if rel > 0.0:
							var imp := nrm * rel * 0.6
							a.set_velocity_world(va - imp)
							b.set_velocity_world(vb + imp)
							a.apply_impact(rel, "front" if ca > 0 else "rear", damage_scale)
							b.apply_impact(rel, "front" if cb > 0 else "rear", damage_scale)
							_log_hit(a, "Car", rel)
							_log_hit(b, "Car", rel)


## Mit --impacts werden harte Treffer ausgegeben, zum Tunen der KI.
var _log_impacts := "--impacts" in OS.get_cmdline_user_args()
func _log_hit(car: CarSim, what: String, v: float) -> void:
	if not _log_impacts or v < 4.0:
		return
	for e in entries:
		if e.car == car:
			var fv: float = e.ai._follow_v if e.ai else -1.0
			print("HIT t=%.1f #%d %s v=%.1f s=%.0f lat=%.1f spd=%.1f follow=%.1f ghost=%.1f susp=%.2f%s" % [race_time, entries.find(e), what, v,
				car.track_s, car.track_lat, car.speed(), fv, car.ghost_t, car.damage.suspension, " AUS" if car.retired else ""])


func _lap_logic(e: Dictionary) -> void:
	var car: CarSim = e.car
	var s := track.progress(car.pos, e.idx)
	if e.prev_s > track.length - 60.0 and s < 60.0:
		if e.lap > 0:
			var lt: float = race_time - e.lap_start
			e.last = lt
			if e.best <= 0.0 or lt < e.best:
				e.best = lt
		e.lap += 1
		e.lap_start = race_time
		car.new_lap()
		if mode == "quali" and e.player and e.lap > laps and state != "done":
			_finish_quali()
		if mode == "career" and e.lap > laps and not e.finished:
			e.finished = true
			e.finish_time = race_time
			# Zwei Mischungen sind Pflicht, sonst 30 s Zeitstrafe
			if laps >= MANDATORY_STOP_LAPS and e.pit.compounds_used.size() < 2:
				e.penalty = 30.0
				e.finish_time += e.penalty
			finish_order.append(e)
			if leader_finish_time < 0.0:
				leader_finish_time = race_time
	elif e.prev_s < 60.0 and s > track.length - 60.0 and e.lap > 0:
		e.lap -= 1   # rückwärts über die Linie, zählt nicht
	e.prev_s = s
	e.dist = (e.lap - 1) * track.length + s


func _check_race_end() -> void:
	if mode != "career" or state == "done":
		return
	var all_done := true
	for e in entries:
		if not e.finished and not e.car.retired:
			all_done = false
	var timeout := leader_finish_time > 0.0 and race_time - leader_finish_time > 60.0
	if all_done or timeout or (player.finished and race_time - player.finish_time > 3.0):
		_finish_race()


## Qualifying fertig (Runden gefahren oder im Pausenmenü beendet):
## beste Runde des Spielers geht ins Qualifying, die KI wird simuliert.
func _finish_quali() -> void:
	state = "done"
	var res := Career.run_quali(player.best if player.best > 0.0 else 9999.0)
	main.go("results", {"results": res, "quali": true})


func _sorted() -> Array:
	var arr := entries.duplicate()
	arr.sort_custom(func(a, b):
		if a.finished != b.finished:
			return a.finished
		if a.finished:
			return a.finish_time < b.finish_time
		if a.car.retired != b.car.retired:
			return not a.car.retired
		return a.dist > b.dist)
	return arr


func _finish_race() -> void:
	state = "done"
	var results := []
	for e in _sorted():
		results.append({
			"driver": e.driver.id,
			"finished": not e.car.retired,
			"time": e.finish_time if e.finished else 0.0,
			"best_lap": e.best,
			"stops": e.pit.stops,
			"penalty": e.penalty,
		})
	Career.apply_race_result(results)
	main.go("results", {"results": results})


# ------------------------------------------------------------ Grafik, Kamera, HUD

func _process(dt: float) -> void:
	if Input.is_action_just_pressed("pause"):
		_toggle_pause()
	if paused:
		return
	if _first_frames < 3:
		_first_frames += 1
		print("LOAD frame %d after %d ms" % [_first_frames, Time.get_ticks_msec() - _t_ready])
	var t0 := Time.get_ticks_usec()
	_frame_update(dt)
	perf_proc_ms = lerpf(perf_proc_ms, (Time.get_ticks_usec() - t0) / 1000.0, 0.05)


func _frame_update(dt: float) -> void:
	if Input.is_action_just_pressed("camera"):
		cam_mode = (cam_mode + 1) % 2
	if Input.is_action_just_pressed("pit") and mode == "career" and player.pit.state == "none":
		player.pit.requested = not player.pit.requested
	if Input.is_action_just_pressed("racing_line") and track_mesh.line_node:
		track_mesh.line_node.visible = not track_mesh.line_node.visible
	for e in entries:
		e.visual.sync(e.car, dt)
		# Ausgefallene Autos nach kurzer Zeit ausblenden (abgeschleppt),
		# Geister nach Rückführung halb durchsichtig wäre schöner, kommt später
		e.visual.visible = not (e.car.retired and e.car.speed() < 2.0 and e != player)
	_update_camera(dt)
	_update_hud(dt)
	_ffb_output()


func _update_camera(dt: float) -> void:
	var car: CarSim = player.car
	var fwd := TrackMesh.to3(car.forward())
	var pos := TrackMesh.to3(car.pos)
	if cam_mode == 0:
		var want := pos - fwd * 9.0 + Vector3.UP * 3.0
		camera.position = camera.position.lerp(want, clampf(dt * 8.0, 0.0, 1.0)) if camera.position != Vector3.ZERO else want
		camera.look_at(pos + fwd * 3.0 + Vector3.UP * 0.6)
		camera.fov = 68.0 + car.speed() * 0.06
	else:
		camera.position = pos + fwd * 0.2 + Vector3.UP * 0.95
		camera.look_at(pos + fwd * 30.0 + Vector3.UP * 0.6)
		camera.fov = 75.0


## Lenkrad Force Feedback: Rückstellmoment liegt in car.ffb bereit.
## Godot kann von Haus aus nur Rumble, keine Konstantkraft für Lenkräder.
## Bis das native Modul (SDL Haptic) da ist: Pads bekommen Rumble für
## Kerbs, Blockieren und Durchdrehen, damit man die Grenze spürt.
func _ffb_output() -> void:
	var car: CarSim = player.car
	if input.device() != "pad":
		return
	var dev := Input.get_connected_joypads()
	if dev.is_empty():
		return
	var weak := 0.0
	var strong := 0.0
	if car.on_kerb:
		weak = 0.4
	if car.lockup or car.wheelspin:
		strong = 0.6
	var k: float = Settings.data.controls.ffb_strength
	if weak > 0.0 or strong > 0.0:
		Input.start_joy_vibration(dev[0], weak * k, strong * k, 0.05)


func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.theme()
	hud.add_child(root)
	lbl_top = _hud_label(root, Vector2(24, 16), 26)
	lbl_tower = _hud_label(root, Vector2(24, 70), 16)
	lbl_info = _hud_label(root, Vector2(24, 0), 16)
	lbl_info.anchor_top = 1.0
	lbl_info.anchor_bottom = 1.0
	lbl_info.offset_top = -170
	lbl_dash = _hud_label(root, Vector2(0, 0), 30)
	lbl_dash.anchor_left = 0.5
	lbl_dash.anchor_right = 0.5
	lbl_dash.anchor_top = 1.0
	lbl_dash.anchor_bottom = 1.0
	lbl_dash.offset_left = -160
	lbl_dash.offset_top = -150
	lbl_dash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_dash.custom_minimum_size.x = 320
	bar_rpm = _bar(root, Vector2(-160, -60), Color("#e10600"))
	bar_ers = _bar(root, Vector2(-160, -36), Color("#facc15"))
	bar_ffb = _bar(root, Vector2(180, -36), Color("#60a5fa"))
	bar_ffb.min_value = -100
	bar_ffb.custom_minimum_size.x = 160
	lbl_center = _hud_label(root, Vector2(0, 0), 64)
	lbl_center.set_anchors_preset(Control.PRESET_CENTER)
	lbl_center.offset_left = -300
	lbl_center.custom_minimum_size.x = 600
	lbl_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Startampel als echte Flächen. Zeichen wie ● fehlen in der Browser Schrift.
	var lights := HBoxContainer.new()
	lights_box = lights
	lights.add_theme_constant_override("separation", 18)
	lights.anchor_left = 0.5
	lights.anchor_right = 0.5
	lights.offset_left = -170
	lights.offset_top = 24
	root.add_child(lights)
	for k in 5:
		var lamp := Panel.new()
		lamp.custom_minimum_size = Vector2(50, 50)
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(25)
		sb.bg_color = Color("#2a2a2a")
		sb.border_color = Color("#111111")
		sb.set_border_width_all(4)
		lamp.add_theme_stylebox_override("panel", sb)
		lights.add_child(lamp)
		start_lights.append(sb)
	pause_panel = PanelContainer.new()
	pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var pv := VBoxContainer.new()
	pause_panel.add_child(pv)
	pv.add_child(UI.label("Pause", 30))
	pv.add_child(UI.button("Continue", _toggle_pause))
	if mode == "career":
		var tyre_opt := OptionButton.new()
		for c in ["Tyres at stop: automatic", "Soft", "Medium", "Hard"]:
			tyre_opt.add_item(c)
		tyre_opt.item_selected.connect(func(i): player.pit.compound = ["", "soft", "medium", "hard"][i])
		pv.add_child(tyre_opt)
		pv.add_child(UI.button("Retire (DNF)", func():
			player.car.retired = true
			_toggle_pause()))
		pv.add_child(UI.button("End race here (current order counts)", func():
			_toggle_pause()
			_finish_race()))
	elif mode == "quali":
		pv.add_child(UI.button("End qualifying (best lap counts)", func():
			_toggle_pause()
			_finish_quali()))
	else:
		pv.add_child(UI.button("Back to menu", func(): main.go("hub" if Career.active else "menu")))
	pv.add_child(UI.label("Controls: WASD or arrows, Q/E shift, 1/2/3 ERS mode,\nC camera, L racing line, P pit stop, Esc pause", 14, UI.MUTED))


func _hud_label(parent: Control, pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


func _bar(parent: Control, offset: Vector2, col: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.anchor_left = 0.5
	b.anchor_top = 1.0
	b.anchor_right = 0.5
	b.anchor_bottom = 1.0
	b.offset_left = offset.x
	b.offset_top = offset.y
	b.custom_minimum_size = Vector2(320, 16)
	b.show_percentage = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	b.add_theme_stylebox_override("fill", sb)
	parent.add_child(b)
	return b


func _update_hud(dt: float) -> void:
	var car: CarSim = player.car
	var sorted := _sorted()
	var pos := sorted.find(player) + 1
	if mode == "career":
		lbl_top.text = "P%d / %d     Lap %d / %d     %s" % [pos, entries.size(), clampi(player.lap, 1, laps), laps, UI.fmt_time(race_time)]
	else:
		lbl_top.text = "Test drive  %s     Lap %d     %s" % [track.name, max(player.lap, 1), UI.fmt_time(race_time - player.lap_start)]
	var ers_names := ["HARVEST", "BALANCED", "OVERTAKE"]
	lbl_dash.text = "%d km/h   %s" % [int(car.speed() * 3.6), str(car.gear) if car.vx > 0.5 else "N"]
	bar_rpm.value = (car.rpm - car.rpm_idle) / (car.rpm_max - car.rpm_idle) * 100.0
	bar_ers.value = car.battery / car.battery_cap * 100.0
	bar_ffb.value = car.ffb * 100.0
	var dmg := []
	for k in car.damage:
		if car.damage[k] > 0.05:
			dmg.append("%s %d%%" % [k, int(car.damage[k] * 100)])
	var assists := []
	for k in ["abs", "tc", "auto_gear"]:
		if car.assists.get(k, false):
			assists.append(k.to_upper())
	lbl_info.text = "ERS %s  %.1f MJ  (harvested %.1f / %.1f MJ)\nTyres %s  front %d°C  rear %d°C  wear %d%% / %d%%\nLast %s   Best %s\nDamage: %s\nAssists: %s   %s%s" % [
		ers_names[car.ers_mode], car.battery / 1e6, car.harvested_lap / 1e6, car.harvest_limit / 1e6,
		car.compound, int(car.tire_temp[0]), int(car.tire_temp[1]), int(car.tire_wear[0] * 100), int(car.tire_wear[1] * 100),
		UI.fmt_time(player.last), UI.fmt_time(player.best),
		", ".join(dmg) if dmg.size() > 0 else "none",
		" ".join(assists), "LOCKUP " if car.lockup else "", "WHEELSPIN" if car.wheelspin else ""]
	if mode == "career":
		var names := {"soft": "Soft", "medium": "Medium", "hard": "Hard"}
		var pp: Dictionary = player.pit
		var next_c: String = pp.compound if pp.compound != "" else PitLane.next_compound(car.compound)
		match pp.state:
			"none":
				lbl_info.text += "\nPit: %s" % ("REQUESTED, next entry (%s)" % names.get(next_c, next_c) if pp.requested else "Press P to pit")
			"in":
				lbl_info.text += "\nPIT LANE  limiter 80 km/h"
			"stop":
				lbl_info.text += "\nSTOP  %.1f s" % maxf(pp.timer, 0.0)
			"out":
				lbl_info.text += "\nPit exit  new tyres %s" % names.get(car.compound, car.compound)
		if laps >= MANDATORY_STOP_LAPS and pp.compounds_used.size() < 2:
			lbl_info.text += "   (mandatory stop pending)"
	if car.retired:
		lbl_info.text += "\nRETIRED"
	if state == "countdown":
		var n := clampi(5 - int(countdown / 0.8), 0, 5)
		for k in 5:
			start_lights[k].bg_color = Color("#e10600") if k < n else Color("#2a2a2a")
		scenery.set_start_lights(n)
		lbl_center.text = ""
	elif race_time < 1.5 and mode == "career":
		lbl_center.text = "GO!"
	else:
		lbl_center.text = ""
	# Lichter gehen aus (Start), danach Ampel ausblenden
	if state != "countdown" and lights_box.visible:
		for sb in start_lights:
			sb.bg_color = Color("#2a2a2a")
		scenery.set_start_lights(0)
		lights_box.visible = race_time < 1.5
	_tower_t -= dt
	if _tower_t <= 0.0 and mode == "career":
		_tower_t = 0.25
		var lines := []
		for i in sorted.size():
			var e: Dictionary = sorted[i]
			if i >= 10 and e != player:
				continue
			var gap := ""
			if i > 0:
				var dd: float = sorted[0].dist - e.dist
				gap = "+%.1f s" % (dd / max(e.car.speed(), 30.0)) if not e.finished else "Finished"
			var mark := ">" if e == player else " "
			var nm: String = e.driver.name
			lines.append("%s%2d %-3s %-18s %s%s" % [mark, i + 1, e.team.get("short", ""), nm.substr(0, 18), gap, " OUT" if e.car.retired else ""])
		lbl_tower.text = "\n".join(lines)


func _toggle_pause() -> void:
	paused = not paused
	pause_panel.visible = paused
