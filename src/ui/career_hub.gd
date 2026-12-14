extends Control
## Karriere Zentrale: nächstes Rennen, Wertungen, Entwicklung, News.

var main: Node
var _dev_box: VBoxContainer


func setup(m: Node, _args: Dictionary) -> void:
	main = m


func _ready() -> void:
	var v := UI.screen(self)
	var pd := Career.player_driver()
	var pt := Career.player_team()
	v.add_child(UI.title("Saison %d  ·  %s  ·  %s" % [Career.season, pd.get("name", "?"), pt.get("name", "?")]))

	var cols := UI.hbox(v, 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# --- links: nächstes Rennen und Aktionen
	var left := UI.panel(cols)
	if Career.season_over():
		left.add_child(UI.label("Saison beendet", 26))
		left.add_child(UI.label("Weltmeister: %s" % Career.driver_standings()[0].name, 18))
		left.add_child(UI.button("Neue Saison starten", _new_season))
	else:
		var tid := Career.current_track_id()
		var t := CarSim.load_json("res://data/tracks/%s.json" % tid)
		left.add_child(UI.label("Rennen %d von %d" % [Career.round + 1, Career.calendar.size()], 16, UI.MUTED))
		left.add_child(UI.label(t.get("name", tid), 28))
		left.add_child(UI.label(t.get("country", ""), 16, UI.MUTED))
		var laps := _race_laps(t)
		left.add_child(UI.label("%d Runden (%d %% Distanz)" % [laps, Settings.data.race_laps_percent], 16))
		left.add_child(UI.button("Zum Rennen", func(): main.go("race", {"mode": "career", "track": tid, "laps": laps})))
		left.add_child(UI.button("Setup", func(): main.go("setup", {"track": tid})))
		var q := Career.quali_results()
		if q.is_empty():
			left.add_child(UI.button("Qualifying fahren (3 Runden)", func(): main.go("race", {"mode": "quali", "track": tid, "laps": 3})))
			left.add_child(UI.button("Qualifying simulieren", func(): main.go("results", {"results": Career.run_quali(), "quali": true, "simulated": true})))
		else:
			var p := 0
			for k in q.size():
				if q[k].driver == Career.player_driver_id:
					p = k + 1
			left.add_child(UI.label("Startplatz %d  ·  Pole %s" % [p, UI.fmt_time(q[0].time)], 16))
		left.add_child(UI.button("Rennen simulieren", func(): _simulate(tid)))
	left.add_child(UI.button("Editor", func(): main.go("editor")))
	left.add_child(UI.button("Einstellungen", func(): main.go("settings")))
	left.add_child(UI.button("Speichern und Hauptmenü", func(): Career.save_to(); main.go("menu")))
	left.add_child(UI.label("News", 20))
	var news := Career.news.slice(max(Career.news.size() - 6, 0))
	news.reverse()
	for n in news:
		var l := UI.label("· " + str(n), 14, UI.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size.x = 300
		left.add_child(l)

	# --- Mitte: Fahrerwertung
	var mid := UI.panel(cols)
	mid.add_child(UI.label("Fahrerwertung", 22))
	var ds := UI.scroll(mid)
	var pos := 1
	for d in Career.driver_standings():
		var team := Career.team_by_id(d.team)
		var col := Color(team.get("colors", {}).get("primary", "#ffffff"))
		var row := UI.hbox(ds, 8)
		var sw := ColorRect.new()
		sw.color = col
		sw.custom_minimum_size = Vector2(6, 22)
		row.add_child(sw)
		var c := UI.ACCENT if d.get("is_player", false) else UI.TEXT
		row.add_child(UI.label("%2d. %-22s %4d" % [pos, d.name, int(d.points)], 16, c))
		pos += 1

	# --- rechts: Teamwertung und Entwicklung
	var right := UI.panel(cols)
	right.add_child(UI.label("Konstrukteure", 22))
	pos = 1
	for t in Career.team_standings():
		var c := UI.ACCENT if t.id == pt.get("id", "") else UI.TEXT
		right.add_child(UI.label("%2d. %-22s %4d" % [pos, t.name, int(t.points)], 16, c))
		pos += 1
	right.add_child(UI.label("Entwicklung", 22))
	_dev_box = VBoxContainer.new()
	right.add_child(_dev_box)
	_build_dev()


func _race_laps(t: Dictionary) -> int:
	var real := int(t.get("real_laps", 60))
	return max(int(round(real * Settings.data.race_laps_percent / 100.0)), 2)


func _build_dev() -> void:
	for c in _dev_box.get_children():
		c.queue_free()
	var t := Career.player_team()
	var car: Dictionary = t.car
	_dev_box.add_child(UI.label("Aero %.1f  Power %.1f  Chassis %.1f  Zuverl. %.1f" % [car.aero, car.power, car.chassis, car.reliability], 15))
	_dev_box.add_child(UI.label("Budget übrig %.1f Mio €  ·  Windkanal %.0f h" % [t.budget_left_m, t.wt_hours_left], 15, UI.MUTED))
	var pr := Career.project_for(t.id)
	if not pr.is_empty():
		var part: Dictionary = Career.parts[pr.part]
		_dev_box.add_child(UI.label("In Arbeit: %s, noch %.1f Wochen" % [part.name, pr.weeks_left], 16, UI.ACCENT))
		return
	var s := UI.scroll(_dev_box)
	s.custom_minimum_size.y = 260
	for id in Career.parts:
		var p: Dictionary = Career.parts[id]
		var txt := "%s  ·  %.1f Mio · %d h · %d Wo · +%.1f bis %.1f %s" % [p.name, p.cost_m, p.wt_hours, p.weeks, p.gain_min, p.gain_max, p.rating]
		var b := UI.button(txt, func():
			if Career.start_project(t.id, id):
				Career.save_to()
			_build_dev(), 200)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 14)
		s.add_child(b)


## Schnellsimulation ohne Fahren: Leistung aus Auto + Fahrer + Zufall
func _simulate(_tid: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var rows := []
	for d in Career.drivers:
		var t := Career.team_by_id(d.team)
		var car_score: float = t.car.aero * 0.45 + t.car.power * 0.3 + t.car.chassis * 0.25
		var score: float = car_score * 0.7 + float(d.pace) * 0.3 + rng.randfn(0.0, (105.0 - float(d.consistency)) * 0.12)
		var dnf: bool = rng.randf() < (100.0 - float(t.car.reliability)) * 0.003
		rows.append({"driver": d.id, "score": score, "finished": not dnf})
	rows.sort_custom(func(a, b):
		if a.finished != b.finished:
			return a.finished
		return a.score > b.score)
	Career.apply_race_result(rows)
	main.go("results", {"results": rows, "simulated": true})


func _new_season() -> void:
	# Neue Saison mit den aktuellen (entwickelten) Autos und Fahrern
	Career.season += 1
	Career.round = 0
	Career.history.clear()
	for t in Career.teams:
		t.points = 0
		t.budget_left_m = float(t.get("budget_m", 140))
	for d in Career.drivers:
		d.points = 0
		d.age = int(d.age) + 1
	Career.news.append("Saison %d beginnt." % Career.season)
	Career.save_to()
	main.go("hub")
