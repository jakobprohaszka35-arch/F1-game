extends Node
## Einstellungen (Autoload "Settings"). Fahrhilfen, Steuerung, KI Stärke.
## Gespeichert in user://settings.json, damit Updates sie nicht löschen.

const PATH := "user://settings.json"

var data := {
	"assists": {
		"abs": true,
		"tc": true,
		"auto_gear": true,
		"racing_line": "full",     # off, corners, full
		"steer_assist": true,      # Lenkglättung für Tastatur und Pad
	},
	"ai_difficulty": 92,           # 70 bis 110, 100 = KI nutzt vollen Grip
	"damage": "full",              # off, reduced, full
	"race_laps_percent": 10,       # Prozent der echten Renndistanz
	"controls": {
		"wheel_device": -1,        # -1 = erstes gefundenes Gerät
		"steer_axis": 0,
		"throttle_axis": 1,
		"brake_axis": 2,
		"pedals_inverted": true,
		"steer_deadzone": 0.01,
		"wheel_rotation_deg": 360,
		"ffb_strength": 0.7,
	},
	"check_updates": true,
}


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var d := CarSim.load_json(PATH)
	_merge(data, d)


func save_settings() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))


## Rekursiv mischen, damit neue Einstellungen aus Updates nicht verloren gehen
static func _merge(base: Dictionary, over: Dictionary) -> void:
	for k in over:
		if base.has(k) and base[k] is Dictionary and over[k] is Dictionary:
			_merge(base[k], over[k])
		else:
			base[k] = over[k]


func damage_scale() -> float:
	match data.damage:
		"off":
			return 0.0
		"reduced":
			return 0.4
	return 1.0
