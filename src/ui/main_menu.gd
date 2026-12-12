extends Control

var main: Node
var _update_box: VBoxContainer


func setup(m: Node, _args: Dictionary) -> void:
	main = m


func _ready() -> void:
	var v := UI.screen(self)
	v.add_child(UI.title("APEX KARRIERE"))
	v.add_child(UI.label("Version %s  ·  Arbeitstitel" % Updater.current_version(), 14, UI.MUTED))
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 30
	v.add_child(spacer)
	if Career.has_save():
		v.add_child(UI.button("Karriere fortsetzen", func(): Career.load_from(); main.go("hub")))
	v.add_child(UI.button("Neue Karriere", func(): main.go("new_career")))
	v.add_child(UI.button("Testfahrt (freies Fahren)", func(): main.go("race", {"mode": "test", "track": "inntalring"})))
	v.add_child(UI.button("Editor: Fahrer, Teams, Lackierungen", func(): main.go("editor")))
	v.add_child(UI.button("Einstellungen", func(): main.go("settings")))
	v.add_child(UI.button("Beenden", func(): get_tree().quit()))

	_update_box = VBoxContainer.new()
	v.add_child(_update_box)
	Updater.update_available.connect(_on_update)
	if Updater.latest_version != "":
		_on_update(Updater.latest_version, Updater.latest_notes)


func _on_update(version: String, _notes: String) -> void:
	for c in _update_box.get_children():
		c.queue_free()
	_update_box.add_child(UI.label("Update verfügbar: %s" % version, 20, UI.ACCENT))
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(260, 16)
	bar.visible = false
	var btn := UI.button("Jetzt installieren", func():
		bar.visible = true
		Updater.download_and_install())
	_update_box.add_child(btn)
	_update_box.add_child(bar)
	Updater.download_progress.connect(func(r): bar.value = r * 100.0)
	Updater.update_failed.connect(func(reason): _update_box.add_child(UI.label(reason, 16, UI.ACCENT)))
