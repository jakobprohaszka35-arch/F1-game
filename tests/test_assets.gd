extends SceneTree
## Headless Tests für die 3D Modelle: godot --headless --path . --script res://tests/test_assets.gd
## Prüft, ob die .glb Dateien importiert werden und die Konventionen aus assets/README.md passen.

var failed := 0
var passed := 0


func _initialize() -> void:
	print("== Asset Tests ==")
	test_car_model()
	test_track_kit()
	print("== %d bestanden, %d fehlgeschlagen ==" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  OK   ", msg)
	else:
		failed += 1
		print("  FAIL ", msg)


func test_car_model() -> void:
	var cv := CarVisual.new()
	root.add_child(cv)
	cv.build({"primary": "#1b2a6b", "secondary": "#f2c230", "accent": "#ffffff"}, 7, "Test Fahrer")
	check(cv.uses_model, "Automodell geladen (kein Platzhalter)")
	check(cv.all_wheels.size() == 4, "4 Räder gefunden (%d)" % cv.all_wheels.size())
	check(cv.front_wheels.size() == 2, "2 lenkbare Vorderräder")
	check(cv.brake_glow != null and not cv.brake_glow.visible, "Bremslicht gefunden und aus")
	var livery_found := false
	var helmet_found := false
	var suit_ok := false
	for mi in cv.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var o: Material = mi.get_surface_override_material(i)
			if o is ShaderMaterial:
				livery_found = true
			var src: Material = mi.mesh.surface_get_material(i)
			if src != null and src.resource_name.to_lower() == "helmet":
				helmet_found = true
			if src != null and src.resource_name.to_lower() == "suit" and o is BaseMaterial3D:
				suit_ok = (o as BaseMaterial3D).albedo_color.is_equal_approx(Color("#1b2a6b"))
	check(livery_found, "Material livery mit Lackierungs Shader")
	check(helmet_found, "Material helmet vorhanden")
	check(suit_ok, "Fahreranzug (Material suit) in der Primärfarbe")
	cv.set_tyre_compound("soft")
	check(cv._compound_mats.size() == 4, "Reifenmischung auf 4 Rädern umfärbbar")
	# Mod Textur statt Teamfarben
	var img := Image.create(8, 8, false, Image.FORMAT_RGB8)
	img.fill(Color.MAGENTA)
	var cv2 := CarVisual.new()
	root.add_child(cv2)
	cv2.build({}, 1, "", ImageTexture.create_from_image(img))
	var uses_tex := false
	for mi in cv2.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var o: Material = mi.get_surface_override_material(i)
			if o is ShaderMaterial and o.get_shader_parameter("use_texture"):
				uses_tex = true
	check(uses_tex, "Mod Lackierungstextur wird verwendet")
	cv.queue_free()
	cv2.queue_free()


func test_track_kit() -> void:
	var dir := DirAccess.open("res://assets/models/track")
	if dir == null:
		print("  --   kein Streckenbausatz vorhanden")
		return
	var count := 0
	for f in dir.get_files():
		if not f.ends_with(".glb"):
			continue
		var scene := load("res://assets/models/track/" + f) as PackedScene
		check(scene != null, "Streckenteil lädt: " + f)
		if scene != null:
			var n := scene.instantiate()
			check(n.find_children("*", "MeshInstance3D", true, false).size() > 0, "Streckenteil hat Meshes: " + f)
			n.free()
		count += 1
	check(count > 0, "Streckenbausatz enthält Modelle (%d)" % count)
