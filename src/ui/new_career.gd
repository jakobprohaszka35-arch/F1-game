extends Control
## Neue Karriere: Name eingeben, Team wählen. Der Spieler übernimmt das
## zweite Cockpit des Teams.

var main: Node
var _name: LineEdit
var _team: OptionButton
var _ids: Array = []


func setup(m: Node, _args: Dictionary) -> void:
	main = m


func _ready() -> void:
	var v := UI.screen(self)
	v.add_child(UI.title("Neue Karriere"))
	var p := UI.panel(v, false)
	_name = UI.row(p, "Dein Fahrername", LineEdit.new())
	_name.text = "Neuer Fahrer"
	_team = UI.row(p, "Team", OptionButton.new())
	# Teams aus Mods oder Standarddaten
	var tmp = load("res://src/career/career.gd").new()
	tmp._load_defaults()
	for t in tmp.teams:
		_team.add_item("%s  (Aero %d, Power %d)" % [t.name, int(t.car.aero), int(t.car.power)])
		_ids.append(t.id)
	tmp.free()
	_team.select(_ids.size() - 1)
	p.add_child(UI.label("Tipp: Hintere Teams bekommen mehr Windkanal Zeit. Aufholen über die Entwicklung ist der Kern der Karriere.", 15, UI.MUTED))
	var h := UI.hbox(v)
	h.add_child(UI.button("Zurück", func(): main.go("menu"), 160))
	h.add_child(UI.button("Karriere starten", _start))


func _start() -> void:
	var n := _name.text.strip_edges()
	Career.new_career(n if n != "" else "Spieler", _ids[_team.selected])
	Career.save_to()
	main.go("hub")
