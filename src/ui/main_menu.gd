extends Control

var main: Node
var _update_box: VBoxContainer


func setup(m: Node, _args: Dictionary) -> void:
	main = m


func _ready() -> void:
	var v := UI.screen(self)
	v.add_child(UI.title("APEX CAREER"))
	v.add_child(UI.label("Version %s  ·  working title" % Updater.current_version(), 14, UI.MUTED))
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 30
	v.add_child(spacer)
	if Career.has_save():
		v.add_child(UI.button("Continue career", func(): Career.load_from(); main.go("hub")))
	v.add_child(UI.button("New career", func(): main.go("new_career")))
	v.add_child(UI.button("Test drive (free practice)", func(): main.go("race", {"mode": "test", "track": "inntalring"})))
	v.add_child(UI.button("Editor: drivers, teams, liveries", func(): main.go("editor")))
	v.add_child(UI.button("Settings", func(): main.go("settings")))
	v.add_child(UI.button("Quit", func(): get_tree().quit()))

	_update_box = VBoxContainer.new()
	v.add_child(_update_box)
	Updater.update_available.connect(_on_update)
	if Updater.latest_version != "":
		_on_update(Updater.latest_version, Updater.latest_notes)


func _on_update(version: String, _notes: String) -> void:
	for c in _update_box.get_children():
		c.queue_free()
	_update_box.add_child(UI.label("Update available: %s" % version, 20, UI.ACCENT))
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(260, 16)
	bar.visible = false
	var btn := UI.button("Install now", func():
		bar.visible = true
		Updater.download_and_install())
	_update_box.add_child(btn)
	_update_box.add_child(bar)
	Updater.download_progress.connect(func(r): bar.value = r * 100.0)
	Updater.update_failed.connect(func(reason): _update_box.add_child(UI.label(reason, 16, UI.ACCENT)))
