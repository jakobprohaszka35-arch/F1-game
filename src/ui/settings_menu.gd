extends Control
## Einstellungen: Fahrhilfen, KI, Schaden, Renndistanz, Lenkrad.

var main: Node


func setup(m: Node, _args: Dictionary) -> void:
	main = m


func _ready() -> void:
	var d: Dictionary = Settings.data
	var v := UI.screen(self)
	v.add_child(UI.title("Settings"))
	var cols := UI.hbox(v, 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var a := UI.panel(cols)
	a.add_child(UI.label("Driving assists", 22))
	for key in ["abs", "tc", "auto_gear", "steer_assist"]:
		var cb := CheckBox.new()
		cb.button_pressed = d.assists[key]
		cb.toggled.connect(func(on): d.assists[key] = on)
		UI.row(a, {"abs": "ABS", "tc": "Traction control", "auto_gear": "Automatic gearbox", "steer_assist": "Steering assist (keyboard, pad)"}[key], cb)
	var line := OptionButton.new()
	var line_opts := ["off", "corners", "full"]
	for o in ["Off", "Corners only", "Full lap"]:
		line.add_item(o)
	line.select(line_opts.find(d.assists.racing_line))
	line.item_selected.connect(func(i): d.assists.racing_line = line_opts[i])
	UI.row(a, "Racing line", line)

	a.add_child(UI.label("Race", 22))
	var diff: SpinBox = UI.row(a, "AI difficulty (70 to 110)", UI.spin(d.ai_difficulty, 70, 110))
	diff.value_changed.connect(func(x): d.ai_difficulty = int(x))
	var dmg := OptionButton.new()
	var dmg_opts := ["off", "reduced", "full"]
	for o in ["Off", "Reduced", "Realistic"]:
		dmg.add_item(o)
	dmg.select(dmg_opts.find(d.damage))
	dmg.item_selected.connect(func(i): d.damage = dmg_opts[i])
	UI.row(a, "Damage", dmg)
	var laps: SpinBox = UI.row(a, "Race distance in %", UI.spin(d.race_laps_percent, 5, 100, 5))
	laps.value_changed.connect(func(x): d.race_laps_percent = int(x))
	var upd := CheckBox.new()
	upd.button_pressed = d.check_updates
	upd.toggled.connect(func(on): d.check_updates = on)
	UI.row(a, "Check for updates on start", upd)

	var c := UI.panel(cols)
	c.add_child(UI.label("Wheel and pedals", 22))
	var joys := Input.get_connected_joypads()
	var names := []
	for j in joys:
		names.append("%d: %s" % [j, Input.get_joy_name(j)])
	c.add_child(UI.label("Found: " + (", ".join(names) if names.size() > 0 else "no device"), 14, UI.MUTED))
	var ctl: Dictionary = d.controls
	for key in ["wheel_device", "steer_axis", "throttle_axis", "brake_axis"]:
		var s: SpinBox = UI.row(c, {"wheel_device": "Device (-1 = automatic)", "steer_axis": "Steering axis", "throttle_axis": "Throttle axis", "brake_axis": "Brake axis"}[key], UI.spin(ctl[key], -1, 10))
		s.value_changed.connect(func(x): ctl[key] = int(x))
	var inv := CheckBox.new()
	inv.button_pressed = ctl.pedals_inverted
	inv.toggled.connect(func(on): ctl.pedals_inverted = on)
	UI.row(c, "Pedals inverted", inv)
	var rot: SpinBox = UI.row(c, "Wheel rotation (degrees)", UI.spin(ctl.wheel_rotation_deg, 180, 1080, 10))
	rot.value_changed.connect(func(x): ctl.wheel_rotation_deg = int(x))
	var ffb: SpinBox = UI.row(c, "FFB strength", UI.spin(ctl.ffb_strength, 0, 1.5, 0.05))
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
		var txt := "Axes live: "
		for ax in 6:
			txt += "%d: %+.2f  " % [ax, Input.get_joy_axis(dev, ax)]
		live.text = txt)
	add_child(timer)
	c.add_child(UI.label("Force feedback: the game already calculates the steering torque (shown in the HUD). Output to real wheels comes with the native FFB module, see roadmap.", 14, UI.MUTED))
	for l in c.get_children():
		if l is Label:
			l.autowrap_mode = TextServer.AUTOWRAP_WORD

	var h := UI.hbox(v)
	h.add_child(UI.button("Save and back", func():
		Settings.save_settings()
		main.go("hub" if Career.active else "menu"), 300))
