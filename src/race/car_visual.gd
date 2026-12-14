class_name CarVisual
extends Node3D
## Platzhalter Modell aus Grundkörpern, eingefärbt mit der Team Lackierung.
## Später durch ein echtes Modell mit Lackierungs Editor (Decals) ersetzt.
## Lokale Achsen: +X nach vorne, +Y nach oben.

var front_wheels: Array = []
var all_wheels: Array = []
var brake_glow: MeshInstance3D


const MODEL_PATH := "res://assets/models/cars/formula_car.glb"
## Materialnamen aus tools/blender/build_formula_car.py, die pro Team umgefärbt werden
const LIVERY_SLOTS := {"Livery_Primary": "primary", "Livery_Secondary": "secondary", "Livery_Accent": "accent"}

## true, sobald das Blender Modell geladen wurde (sonst Platzhalter aus Grundkörpern)
var uses_model := false
var _wheel_spin_axis := Vector3.UP


func build(colors: Dictionary, number: int, driver_name: String) -> void:
	var prim := Color(colors.get("primary", "#cccccc"))
	var sec := Color(colors.get("secondary", "#222222"))
	var acc := Color(colors.get("accent", "#ffffff"))
	if _build_model({"primary": prim, "secondary": sec, "accent": acc}):
		_add_label(number, driver_name, acc)
		return
	_box(Vector3(3.2, 0.42, 0.9), Vector3(0.2, 0.38, 0), prim)        # Monocoque
	_box(Vector3(1.6, 0.18, 0.32), Vector3(2.3, 0.28, 0), prim)       # Nase
	_box(Vector3(1.8, 0.5, 1.7), Vector3(-0.4, 0.38, 0), prim)        # Seitenkästen
	_box(Vector3(0.6, 0.05, 1.9), Vector3(2.95, 0.12, 0), sec)        # Frontflügel
	_box(Vector3(0.55, 0.06, 1.0), Vector3(-2.35, 0.95, 0), sec)      # Heckflügel
	_box(Vector3(0.4, 0.7, 0.05), Vector3(-2.35, 0.6, 0.48), sec)     # Endplatte
	_box(Vector3(0.4, 0.7, 0.05), Vector3(-2.35, 0.6, -0.48), sec)
	_box(Vector3(0.8, 0.45, 0.5), Vector3(-0.9, 0.85, 0), acc)        # Airbox
	_box(Vector3(0.7, 0.06, 0.06), Vector3(0.45, 0.95, 0), Color("#111111"))  # Halo
	_box(Vector3(5.0, 0.03, 1.5), Vector3(0, 0.05, 0), Color("#111111"))    # Unterboden
	for p in [Vector3(1.8, 0.33, 0.8), Vector3(1.8, 0.33, -0.8), Vector3(-1.8, 0.36, 0.78), Vector3(-1.8, 0.36, -0.78)]:
		var w := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.36 if p.x < 0 else 0.33
		cyl.bottom_radius = cyl.top_radius
		cyl.height = 0.4 if p.x < 0 else 0.34
		w.mesh = cyl
		w.rotation.x = PI / 2
		w.material_override = _mat(Color("#141414"))
		var pivot := Node3D.new()
		pivot.position = p
		pivot.add_child(w)
		add_child(pivot)
		all_wheels.append(w)
		if p.x > 0:
			front_wheels.append(pivot)
	brake_glow = _box(Vector3(0.05, 0.12, 0.25), Vector3(-2.65, 0.45, 0), Color("#ff2020"))
	brake_glow.visible = false
	_add_label(number, driver_name, acc)


## Lädt das Blender Modell, färbt die Lackierung ein und sucht Räder und Bremslicht.
## Gibt false zurück, wenn das Modell fehlt, dann baut build() den Platzhalter.
func _build_model(livery: Dictionary) -> bool:
	if not ResourceLoader.exists(MODEL_PATH):
		return false
	var scene := load(MODEL_PATH) as PackedScene
	if scene == null:
		return false
	var model := scene.instantiate() as Node3D
	add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		_apply_livery(mi, livery)
	for wname in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
		var w := model.find_child(wname, true, false) as Node3D
		if w == null:
			continue
		# Eigener Drehpunkt, damit Lenken (Pivot um Y) und Rollen (Rad um Achse) sich nicht stören
		var pivot := Node3D.new()
		pivot.position = w.position
		w.get_parent().add_child(pivot)
		w.reparent(pivot, false)
		w.position = Vector3.ZERO
		all_wheels.append(w)
		if wname.begins_with("Wheel_F"):
			front_wheels.append(pivot)
	brake_glow = model.find_child("BrakeLight", true, false) as MeshInstance3D
	if brake_glow == null:
		brake_glow = _box(Vector3(0.05, 0.12, 0.25), Vector3(-2.5, 0.3, 0), Color("#ff2020"))
	brake_glow.visible = false
	_wheel_spin_axis = Vector3.BACK  # Radachse im Modell ist lokal Z
	uses_model = true
	return true


func _apply_livery(mi: MeshInstance3D, livery: Dictionary) -> void:
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i)
		if src == null or not LIVERY_SLOTS.has(src.resource_name):
			continue
		var m := src.duplicate() as BaseMaterial3D
		if m == null:
			continue
		m.albedo_color = livery[LIVERY_SLOTS[src.resource_name]]
		mi.set_surface_override_material(i, m)


func _add_label(number: int, driver_name: String, acc: Color) -> void:
	if driver_name == "":
		return
	var lbl := Label3D.new()
	lbl.text = "%d  %s" % [number, driver_name.get_slice(" ", driver_name.get_slice_count(" ") - 1).to_upper()]
	lbl.position = Vector3(0, 2.0, 0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 48
	lbl.pixel_size = 0.01
	lbl.modulate = acc
	lbl.outline_size = 8
	lbl.visibility_range_begin = 14.0  # direkt hinter der Kamera sonst riesig
	add_child(lbl)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.3
	m.roughness = 0.4
	return m


func _box(size: Vector3, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(c)
	add_child(mi)
	return mi


func sync(car: CarSim, dt: float) -> void:
	position = TrackMesh.to3(car.pos)
	rotation.y = car.psi
	for fw in front_wheels:
		fw.rotation.y = car.in_steer * car.max_lock
	for w in all_wheels:
		w.rotate_object_local(_wheel_spin_axis, -car.vx / 0.35 * dt)
	brake_glow.visible = car.in_brake > 0.2
