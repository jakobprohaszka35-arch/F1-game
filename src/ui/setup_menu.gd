extends Control
## Setup Menü für die nächste Strecke. Zeigt neben den Reglern, was die
## Änderung bewirkt (Abtrieb, Luftwiderstand, Balance, Höchstgeschwindigkeit).

var main: Node
var track_id := ""
var cfg: CarSetup
var _info: Label
var _base: CarSim
var _fields := {}
var start_compound := "medium"
const COMPOUNDS := ["soft", "medium", "hard"]

const CAPTIONS := {
	"front_wing": ["Frontflügel", "Mehr Flügel: Auto lenkt besser ein, Heck wird nervöser."],
	"rear_wing": ["Heckflügel", "Mehr Flügel: stabiler und mehr Grip in schnellen Kurven, aber langsamer auf der Geraden."],
	"brake_bias": ["Bremsbalance vorne %", "Weiter vorne: stabiler beim Bremsen, aber Vorderräder blockieren früher."],
	"pressure_f": ["Reifendruck vorne psi", "Weniger Druck: etwas mehr Grip, Reifen werden heißer und bauen schneller ab."],
	"pressure_r": ["Reifendruck hinten psi", "Wie vorne. Heiße Hinterreifen bedeuten Übersteuern am Kurvenausgang."],
	"final_drive": ["Achsübersetzung", "Kürzer (höher): besser aus langsamen Kurven, früher im Begrenzer."],
}


func setup(m: Node, args: Dictionary) -> void:
	main = m
	track_id = args.get("track", Career.current_track_id())


func _ready() -> void:
	cfg = Career.setup_for(track_id)
	_base = CarSim.new(CarSim.load_json("res://data/car_base.json"), Career.player_team().get("car", {}))
	var v := UI.screen(self)
	var t := CarSim.load_json("res://data/tracks/%s.json" % track_id)
	v.add_child(UI.title("Setup  ·  %s" % t.get("name", track_id)))
	var cols := UI.hbox(v, 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := UI.panel(cols)
	var form := UI.scroll(left)
	for k in CarSetup.LIMITS:
		var lim: Array = CarSetup.LIMITS[k]
		var sp: SpinBox = UI.row(form, CAPTIONS[k][0], UI.spin(float(cfg.get(k)), lim[0], lim[1], lim[2]))
		sp.value_changed.connect(func(x): _changed(k, x))
		_fields[k] = sp
		var hint := UI.label(CAPTIONS[k][1], 13, UI.MUTED)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD
		form.add_child(hint)
	start_compound = Career.setups.get(track_id, {}).get("start_compound", "medium")
	var tyre := OptionButton.new()
	for c in ["Soft (schnell, baut schnell ab)", "Medium", "Hart (langsam, hält lange)"]:
		tyre.add_item(c)
	tyre.select(COMPOUNDS.find(start_compound))
	tyre.item_selected.connect(func(i): start_compound = COMPOUNDS[i])
	UI.row(form, "Startreifen", tyre)
	var right := UI.panel(cols, false)
	right.custom_minimum_size.x = 420
	right.add_child(UI.label("Wirkung", 22))
	_info = UI.label("", 18)
	right.add_child(_info)
	var bottom := UI.hbox(v)
	bottom.add_child(UI.button("Zurück ohne Speichern", func(): main.go("hub"), 260))
	bottom.add_child(UI.button("Standard", _reset, 160))
	bottom.add_child(UI.button("Speichern", _save, 200))
	_refresh()


func _changed(k: String, x: float) -> void:
	cfg.set(k, int(x) if k.ends_with("wing") else x)
	_refresh()


func _refresh() -> void:
	var s := cfg.summary(_base)
	_info.text = "Abtrieb %+.1f %%\nLuftwiderstand %+.1f %%\nAero Balance vorne %.1f %%\nHöchstgeschwindigkeit ca. %d km/h\n\nBremsbalance %.1f %% vorne" % [
		s.downforce_pct, s.drag_pct, s.balance_front_pct, int(s.vmax_kmh), cfg.brake_bias]


func _reset() -> void:
	cfg = CarSetup.new()
	for k in _fields:
		_fields[k].set_value_no_signal(float(cfg.get(k)))
	_refresh()


func _save() -> void:
	Career.store_setup(track_id, cfg)
	Career.setups[track_id]["start_compound"] = start_compound
	Career.save_to()
	main.go("hub")
