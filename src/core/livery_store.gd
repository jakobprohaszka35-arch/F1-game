class_name LiveryStore
extends RefCounted
## Eigene Lackierungen, Helme und Automodelle aus dem Mod Ordner, wie bei
## Monoposto: Dateien ablegen, Spiel neu starten, fertig.
##
##   user://mods/cars/<team_id>/livery.png    Lackierung, UVs laut car_livery_template.png
##   user://mods/cars/<team_id>/model.glb     eigenes Automodell (Konventionen in assets/README.md)
##   user://mods/drivers/<driver_id>/helmet.png  Helm, UVs laut helmet_template.png
##
## Unter Windows liegt user:// in %APPDATA%\Godot\app_userdata\Apex Karriere.
## Geladenes bleibt im Cache, damit 20 Autos nicht 20 Mal dieselbe Datei lesen.

const ROOT := "user://mods"
const TEMPLATES := {
	"car_livery_template.png": "res://assets/templates/car_livery_template.png",
	"helmet_template.png": "res://assets/templates/helmet_template.png",
}

static var _cache := {}


static func car_dir(team_id: String) -> String:
	return "%s/cars/%s" % [ROOT, team_id]


static func driver_dir(driver_id: String) -> String:
	return "%s/drivers/%s" % [ROOT, driver_id]


static func car_texture(team_id: String) -> Texture2D:
	return _texture(car_dir(team_id) + "/livery.png")


static func helmet_texture(driver_id: String) -> Texture2D:
	return _texture(driver_dir(driver_id) + "/helmet.png")


static func car_model(team_id: String) -> PackedScene:
	var path := car_dir(team_id) + "/model.glb"
	if _cache.has(path):
		return _cache[path]
	var scene: PackedScene = null
	if FileAccess.file_exists(path):
		scene = load_glb(path)
	_cache[path] = scene
	return scene


## glb zur Laufzeit laden (nicht importiert, darum GLTFDocument) und als
## PackedScene zurückgeben, so wie es CarVisual.build erwartet.
static func load_glb(path: String) -> PackedScene:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		push_warning("Mod model unreadable: " + path)
		return null
	var root := doc.generate_scene(state)
	if root == null:
		return null
	_own(root, root)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	root.free()
	return packed if err == OK else null


static func _own(n: Node, owner: Node) -> void:
	for c in n.get_children():
		c.owner = owner
		_own(c, owner)


static func _texture(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
		else:
			push_warning("Mod texture unreadable: " + path)
	_cache[path] = tex
	return tex


static func clear_cache() -> void:
	_cache.clear()


## Ordnerstruktur und Malvorlagen anlegen, damit man gleich loslegen kann.
## Für jedes Team und jeden Fahrer gibt es einen leeren Ordner.
static func prepare_mod_folder(team_ids: Array, driver_ids: Array) -> String:
	DirAccess.make_dir_recursive_absolute(ROOT + "/templates")
	for t in team_ids:
		DirAccess.make_dir_recursive_absolute(car_dir(t))
	for d in driver_ids:
		DirAccess.make_dir_recursive_absolute(driver_dir(d))
	for name in TEMPLATES:
		var dst: String = ROOT + "/templates/" + name
		if FileAccess.file_exists(dst):
			continue
		var tex := load(TEMPLATES[name]) as Texture2D
		if tex:
			tex.get_image().save_png(dst)
	var readme := FileAccess.open(ROOT + "/README.txt", FileAccess.WRITE)
	if readme:
		readme.store_string(README)
	return ProjectSettings.globalize_path(ROOT)


const README := """Apex Career mods

Livery: cars/<team>/livery.png (2048 x 2048). Paint over templates/car_livery_template.png,
  blue = primary colour, orange = secondary, green = accent. Save as PNG.
Helmet: drivers/<driver>/helmet.png, template templates/helmet_template.png.
Custom car model: cars/<team>/model.glb. Front is +X, up is +Y, origin between the axles
  on the ground, body material "livery", wheels Wheel_FL, Wheel_FR, Wheel_RL, Wheel_RR.
Teams and drivers: the in-game editor saves teams.json and drivers.json in here.

After adding files restart the game or click "Reload mods" in the editor.
"""
