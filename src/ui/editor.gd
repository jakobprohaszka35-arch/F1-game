extends Control
## Editor für Fahrer und Teams inkl. Lackierungsfarben.
## Arbeitet auf der laufenden Karriere. "Als Standard speichern" schreibt
## die Daten nach user://mods, dann starten neue Karrieren damit.

var main: Node
var _list: ItemList
var _form: VBoxContainer
var _mode := "drivers"
var _tabs: HBoxContainer

const RATINGS := ["pace", "racecraft", "consistency", "tyre_mgmt", "wet", "aggression", "potential"]
const RATING_NAMES := {"pace": "Speed", "racecraft": "Zweikampf", "consistency": "Konstanz", "tyre_mgmt": "Reifenmanagement", "wet": "Regen", "aggression": "Aggressivität", "potential": "Potenzial"}
const CAR := ["aero", "power", "chassis", "reliability"]


func setup(m: Node, _args: Dictionary) -> void:
	main = m


func _ready() -> void:
	if not Career.active:
		Career.new_career("", "")  # ohne Spieler, nur Vorlage
		Career.active = false  # nur zum Bearbeiten der Standarddaten geladen
	var v := UI.screen(self)
	v.add_child(UI.title("Editor"))
	_tabs = UI.hbox(v)
	_tabs.add_child(UI.button("Fahrer", func(): _mode = "drivers"; _fill(), 160))
	_tabs.add_child(UI.button("Teams und Lackierung", func(): _mode = "teams"; _fill(), 240))
	var cols := UI.hbox(v, 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list = ItemList.new()
	_list.custom_minimum_size.x = 340
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_select)
	cols.add_child(_list)
	var p := UI.panel(cols)
	_form = UI.scroll(p)
	var bottom := UI.hbox(v)
	bottom.add_child(UI.button("Zurück", _back, 160))
	bottom.add_child(UI.button("Als Standard für neue Karrieren speichern", _save_as_mod, 420))
	bottom.add_child(UI.button("Mod Ordner öffnen", _open_mods, 220))
	bottom.add_child(UI.button("Mods neu laden", func(): LiveryStore.clear_cache(), 200))
	_fill()


func _fill() -> void:
	_list.clear()
	for c in _form.get_children():
		c.queue_free()
	var arr: Array = Career.drivers if _mode == "drivers" else Career.teams
	for e in arr:
		if _mode == "drivers":
			_list.add_item("#%d %s  (%s)" % [int(e.number), e.name, Career.team_by_id(e.team).get("short", "")])
		else:
			_list.add_item(e.name)
			_list.set_item_icon_modulate(_list.item_count - 1, Color(e.colors.primary))
	if _list.item_count > 0:
		_list.select(0)
		_on_select(0)


func _on_select(i: int) -> void:
	for c in _form.get_children():
		c.queue_free()
	if _mode == "drivers":
		_driver_form(Career.drivers[i], i)
	else:
		_team_form(Career.teams[i], i)


func _driver_form(d: Dictionary, i: int) -> void:
	var name_e: LineEdit = UI.row(_form, "Name", LineEdit.new())
	name_e.text = d.name
	name_e.text_changed.connect(func(t): d.name = t; _list.set_item_text(i, "#%d %s" % [int(d.number), t]))
	var nat: LineEdit = UI.row(_form, "Nation (Kürzel)", LineEdit.new())
	nat.text = d.nation
	nat.text_changed.connect(func(t): d.nation = t)
	var num: SpinBox = UI.row(_form, "Startnummer", UI.spin(d.number, 1, 99))
	num.value_changed.connect(func(x): d.number = int(x))
	var age: SpinBox = UI.row(_form, "Alter", UI.spin(d.age, 16, 50))
	age.value_changed.connect(func(x): d.age = int(x))
	var team: OptionButton = UI.row(_form, "Team", OptionButton.new())
	for t in Career.teams:
		team.add_item(t.name)
		if t.id == d.team:
			team.select(team.item_count - 1)
	team.item_selected.connect(func(k): d.team = Career.teams[k].id)
	_form.add_child(UI.label("Ratings (0 bis 100)", 20))
	for key in RATINGS:
		var s: SpinBox = UI.row(_form, RATING_NAMES[key], UI.spin(float(d.get(key, 70)), 0, 100, 0.1))
		s.value_changed.connect(func(x): d[key] = x)


func _team_form(t: Dictionary, i: int) -> void:
	var name_e: LineEdit = UI.row(_form, "Name", LineEdit.new())
	name_e.text = t.name
	name_e.text_changed.connect(func(x): t.name = x; _list.set_item_text(i, x))
	var short: LineEdit = UI.row(_form, "Kürzel", LineEdit.new())
	short.text = t.short
	short.max_length = 3
	short.text_changed.connect(func(x): t.short = x.to_upper())
	var eng: LineEdit = UI.row(_form, "Motorenhersteller", LineEdit.new())
	eng.text = t.get("engine", "")
	eng.text_changed.connect(func(x): t.engine = x)
	_form.add_child(UI.label("Lackierung", 20))
	for key in ["primary", "secondary", "accent"]:
		var cp := ColorPickerButton.new()
		cp.color = Color(t.colors[key])
		cp.custom_minimum_size = Vector2(120, 36)
		cp.color_changed.connect(func(c): t.colors[key] = "#" + c.to_html(false))
		UI.row(_form, {"primary": "Grundfarbe", "secondary": "Zweitfarbe", "accent": "Akzente"}[key], cp)
	_form.add_child(UI.label("Auto (0 bis 100)", 20))
	for key in CAR:
		var s: SpinBox = UI.row(_form, key.capitalize(), UI.spin(float(t.car[key]), 0, 100, 0.1))
		s.value_changed.connect(func(x): t.car[key] = x)
	var bud: SpinBox = UI.row(_form, "Budget (Mio €)", UI.spin(float(t.budget_m), 50, 300, 1))
	bud.value_changed.connect(func(x): t.budget_m = x)
	for key in ["wind_tunnel", "cfd", "factory"]:
		var s: SpinBox = UI.row(_form, {"wind_tunnel": "Windkanal Stufe", "cfd": "CFD Stufe", "factory": "Fabrik Stufe"}[key], UI.spin(float(t.facilities[key]), 1, 5))
		s.value_changed.connect(func(x): t.facilities[key] = int(x))


## Legt Ordner pro Team und Fahrer plus Malvorlagen an und öffnet ihn
func _open_mods() -> void:
	var tids := []
	for t in Career.teams:
		tids.append(t.id)
	var dids := []
	for d in Career.drivers:
		dids.append(d.id)
	var path := LiveryStore.prepare_mod_folder(tids, dids)
	OS.shell_open(path)


func _ensure_mod_dir() -> void:
	DirAccess.make_dir_recursive_absolute("user://mods")


func _save_as_mod() -> void:
	_ensure_mod_dir()
	# Laufende Karrierewerte (Punkte etc.) nicht mit in die Vorlage nehmen
	var clean_t := []
	for t in Career.teams:
		var c: Dictionary = t.duplicate(true)
		for k in ["points", "budget_left_m", "wt_hours_left", "upgrades"]:
			c.erase(k)
		clean_t.append(c)
	var clean_d := []
	for d in Career.drivers:
		var c: Dictionary = d.duplicate(true)
		for k in ["points", "is_player"]:
			c.erase(k)
		clean_d.append(c)
	var f := FileAccess.open("user://mods/teams.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"teams": clean_t}, "\t"))
	f.close()
	f = FileAccess.open("user://mods/drivers.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"drivers": clean_d}, "\t"))
	f.close()


func _back() -> void:
	if Career.active:
		Career.save_to()
		main.go("hub")
	else:
		main.go("menu")
