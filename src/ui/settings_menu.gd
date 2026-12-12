extends Control
## Einstellungen: Fahrhilfen, KI, Schaden, Renndistanz, Lenkrad.

var main: Node


func setup(m: Node, _args: Dictionary) -> void:
	main = m


func _ready() -> void:
	var d: Dictionary = Settings.data
	var v := UI.screen(self)
	v.add_child(UI.title("Einstellungen"))
	var cols := UI.hbox(v, 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var a := UI.panel(cols)
	a.add_child(UI.label("Fahrhilfen", 22))
	for key in ["abs", "tc", "auto_gear", "steer_assist"]:
		var cb := CheckBox.new()
		cb.button_pressed = d.assists[key]
		cb.toggled.connect(func(on): d.assists[key] = on)
		UI.row(a, {"abs": "ABS", "tc": "Traktionskontrolle", "auto_gear": "Automatikgetriebe", "steer_assist": "Lenkhilfe (Tastatur, Pad)"}[key], cb)
	var line := OptionButton.new()
	var line_opts := ["off", "corners", "full"]
	for o in ["Aus", "Nur Kurven", "Ganze Runde"]:
		line.add_item(o)
	line.select(line_opts.find(d.assists.racing_line))
	line.item_selected.connect(func(i): d.assists.racing_line = line_opts[i])
	UI.row(a, "Ideallinie", line)

	a.add_child(UI.label("Rennen", 22))
	var diff: SpinBox = UI.row(a, "KI Stärke (70 bis 110)", UI.spin(d.ai_difficulty, 70, 110))
	diff.value_changed.connect(func(x): d.ai_difficulty = int(x))
	var dmg := OptionButton.new()
	var dmg_opts := ["off", "reduced", "full"]
	for o in ["Aus", "Reduziert", "Realistisch"]:
		dmg.add_item(o)
	dmg.select(dmg_opts.find(d.damage))
	dmg.item_selected.connect(func(i): d.damage = dmg_opts[i])
	UI.row(a, "Schaden", dmg)
	var laps: SpinBox = UI.row(a, "Renndistanz in %", UI.spin(d.race_laps_percent, 5, 100, 5))
	laps.value_changed.connect(func(x): d.race_laps_percent = int(x))
	var upd := CheckBox.new()
	upd.button_pressed = d.check_updates
	upd.toggled.connect(func(on): d.check_updates = on)
	UI.row(a, "Beim Start nach Updates suchen", upd)

	var c := UI.panel(cols)
	c.add_child(UI.label("Lenkrad und Pedale", 22))
	var joys := Input.get_connected_joypads()
	var names := []
	for j in joys:
		names.append("%d: %s" % [j, Input.get_joy_name(j)])
	c.add_child(UI.label("Gefunden: " + (", ".join(names) if names.size() > 0 else "kein Gerät"), 14, UI.MUTED))
	var ctl: Dictionary = d.controls
	for key in ["wheel_device", "steer_axis", "throttle_axis", "brake_axis"]:
		var s: SpinBox = UI.row(c, {"wheel_device": "Gerät (-1 = automatisch)", "steer_axis": "Achse Lenkung", "throttle_axis": "Achse Gas", "brake_axis": "Achse Bremse"}[key], UI.spin(ctl[key], -1, 10))
		s.value_changed.connect(func(x): ctl[key] = int(x))
	var inv := CheckBox.new()
	inv.button_pressed = ctl.pedals_inverted
	inv.toggled.connect(func(on): ctl.pedals_inverted = on)
	UI.row(c, "Pedale invertiert", inv)
	var rot: SpinBox = UI.row(c, "Lenkwinkel Lenkrad (Grad)", UI.spin(ctl.wheel_rotation_deg, 180, 1080, 10))
	rot.value_changed.connect(func(x): ctl.wheel_rotation_deg = int(x))
	var ffb: SpinBox = UI.row(c, "FFB Stärke", UI.spin(ctl.ffb_strength, 0, 1.5, 0.05))
	ffb.value_changed.connect(func(x): ctl.ffb_strength = x)
	var live := UI.label("", 14, UI.MUTED)
	c.add_child(live)
	# Live Anzeige der Achsen, damit man die richtige Nummer findet
	var timer := Timer.new()
	timer.wait_time = 0.1
	timer.autostart = true
	timer.timeout.connect(func():
		if joys.is_empty():
			return
		var dev: int = ctl.wheel_device if ctl.wheel_device >= 0 else joys[0]
		var txt := "Achsen live: "
		for ax in 6:
			txt += "%d: %+.2f  " % [ax, Input.get_joy_axis(dev, ax)]
		live.text = txt)
	add_child(timer)
	c.add_child(UI.label("Force Feedback: Das Spiel berechnet das Lenkmoment schon (Anzeige im HUD). Die Ausgabe an echte Lenkräder kommt mit dem nativen FFB Modul, siehe Roadmap.", 14, UI.MUTED))
	for l in c.get_children():
		if l is Label:
			l.autowrap_mode = TextServer.AUTOWRAP_WORD

	var h := UI.hbox(v)
	h.add_child(UI.button("Speichern und zurück", func():
		Settings.save_settings()
		main.go("hub" if Career.active else "menu"), 300))
