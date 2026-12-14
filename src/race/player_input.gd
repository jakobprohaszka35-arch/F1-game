class_name PlayerInput
extends RefCounted
## Liest Tastatur, Gamepad und Lenkrad und schreibt in CarSim.
## Es gewinnt immer das Gerät, das gerade benutzt wird.

var car: CarSim
var _kb_steer := 0.0
var _last_device := "keyboard"


func _init(p_car: CarSim) -> void:
	car = p_car
	_ensure_actions()


static func _ensure_actions() -> void:
	var map := {
		"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
		"throttle": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN],
		"gear_up": [KEY_E], "gear_down": [KEY_Q],
		"ers_charge": [KEY_1], "ers_balanced": [KEY_2], "ers_overtake": [KEY_3],
		"camera": [KEY_C], "racing_line": [KEY_L], "pause": [KEY_ESCAPE], "pit": [KEY_P],
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
	# Pad Tasten für Schalten
	for pair in [["gear_up", JOY_BUTTON_A], ["gear_down", JOY_BUTTON_X], ["camera", JOY_BUTTON_Y], ["pit", JOY_BUTTON_BACK]]:
		var jb := InputEventJoypadButton.new()
		jb.button_index = pair[1]
		InputMap.action_add_event(pair[0], jb)


func update(dt: float) -> void:
	var ctl: Dictionary = Settings.data.controls
	var assist: bool = Settings.data.assists.steer_assist
	var joys := Input.get_connected_joypads()
	var steer := 0.0
	var thr := 0.0
	var brk := 0.0

	# Tastatur: Lenkung rampenartig, sonst zuckt das Auto
	var kb_target := Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
	var rate := 2.2 if kb_target != 0.0 else 4.0
	_kb_steer = move_toward(_kb_steer, kb_target, rate * dt)
	var kb_thr := Input.get_action_strength("throttle")
	var kb_brk := Input.get_action_strength("brake")
	if absf(kb_target) > 0.0 or kb_thr > 0.0 or kb_brk > 0.0:
		_last_device = "keyboard"

	if joys.size() > 0:
		var dev: int = ctl.wheel_device if ctl.wheel_device >= 0 else joys[0]
		var name := Input.get_joy_name(dev).to_lower()
		var is_pad := Input.is_joy_known(dev) and not ("wheel" in name or "racing" in name)
		if is_pad:
			var sx := Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
			var rt := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT)
			var lt := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT)
			if absf(sx) > 0.08 or rt > 0.05 or lt > 0.05:
				_last_device = "pad"
			if _last_device == "pad":
				steer = -sign(sx) * pow(absf(sx), 1.6)  # feiner um die Mitte
				thr = rt
				brk = lt
		else:
			var raw_s := Input.get_joy_axis(dev, ctl.steer_axis)
			var raw_t := Input.get_joy_axis(dev, ctl.throttle_axis)
			var raw_b := Input.get_joy_axis(dev, ctl.brake_axis)
			# Viele Pedale liefern -1 (gedrückt) bis +1 (los) oder umgekehrt
			var t := (1.0 - raw_t) * 0.5 if ctl.pedals_inverted else (raw_t + 1.0) * 0.5
			var b := (1.0 - raw_b) * 0.5 if ctl.pedals_inverted else (raw_b + 1.0) * 0.5
			if absf(raw_s) > ctl.steer_deadzone or t > 0.05 or b > 0.05:
				_last_device = "wheel"
			if _last_device == "wheel":
				# Lenkradwinkel auf Radeinschlag: F1 hat etwa 180 Grad bis Anschlag
				var wheel_deg := raw_s * float(ctl.wheel_rotation_deg) * 0.5
				steer = -clampf(wheel_deg / 180.0, -1.0, 1.0)
				thr = clampf(t, 0.0, 1.0)
				brk = clampf(b, 0.0, 1.0)

	if _last_device == "keyboard":
		steer = _kb_steer
		thr = kb_thr
		brk = kb_brk

	# Lenkhilfe: bei hohem Tempo weniger Einschlag, nur für Tastatur und Pad
	if assist and _last_device != "wheel":
		var v := car.speed()
		steer *= clampf(1.0 - (v - 20.0) / 120.0, 0.28, 1.0)

	car.in_steer = steer
	car.in_throttle = thr
	car.in_brake = brk

	if Input.is_action_just_pressed("gear_up"):
		car.shift(1)
	if Input.is_action_just_pressed("gear_down"):
		car.shift(-1)
	if Input.is_action_just_pressed("ers_charge"):
		car.ers_mode = 0
	if Input.is_action_just_pressed("ers_balanced"):
		car.ers_mode = 1
	if Input.is_action_just_pressed("ers_overtake"):
		car.ers_mode = 2


func device() -> String:
	return _last_device
