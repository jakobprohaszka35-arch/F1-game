class_name TrackScenery
extends Node3D
## Streckenumgebung: Tribünen an den Geraden, Start Ziel Brücke,
## Fangzaun auf der Mauer, Reifenstapel in Kurven und Bäume rundherum.
## Alles prozedural und mit MultiMesh, damit es auch im Browser flüssig läuft.
## Wenn es später Blender Modelle gibt, ersetzt man hier nur die Meshes.

var track: Track
var rng := RandomNumberGenerator.new()
var stand_count := 0
var tree_count := 0


func build(t: Track) -> void:
	track = t
	rng.seed = hash(t.id)   # gleiche Strecke sieht immer gleich aus
	_gantry()
	_grandstands()
	_fence_posts()
	_tyre_stacks()
	_trees()


static func to3(p: Vector2, h: float = 0.0) -> Vector3:
	return TrackMesh.to3(p, h)


func _mat(c: Color, vertex_color := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.vertex_color_use_as_albedo = vertex_color
	m.roughness = 0.85
	return m


func _box_at(size: Vector3, pos: Vector3, rot_y: float, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c)
	mi.position = pos
	mi.rotation.y = rot_y
	add_child(mi)
	return mi


## Brücke über Start Ziel mit Startampel Gehäuse
func _gantry() -> void:
	var half := track.width * 0.5 + 1.5
	var c := track.center[0]
	var n := track.normal[0]
	var rot := track.tangent[0].angle()
	for side in [-1.0, 1.0]:
		_box_at(Vector3(0.8, 7.0, 0.8), to3(c + n * half * side, 3.5), rot, Color("#3a3f47"))
	var beam := _box_at(Vector3(1.6, 1.2, track.width + 4.0), to3(c, 7.2), rot, Color("#1d2026"))
	beam.name = "StartZielBruecke"
	# Ampelkasten mittig, die Lichter selbst zeigt das HUD
	_box_at(Vector3(0.6, 0.9, 3.2), to3(c, 6.1), rot, Color("#0b0b0b"))


## Tribünen an langen, geraden Stücken außen
func _grandstands() -> void:
	var m := track.count()
	var i := 0
	var last_s := -1000.0
	while i < m:
		var straight := true
		for k in range(0, 20):
			if absf(track.line_kappa[(i + k) % m]) > 0.0025:
				straight = false
				break
		var s := track.s_at[i]
		if straight and s - last_s > 350.0:
			# Außenseite: die Seite, auf der die nächste Kurve nicht liegt
			var side := 1.0
			for k in range(20, 80):
				var kp := track.line_kappa[(i + k) % m]
				if absf(kp) > 0.004:
					side = -signf(kp)
					break
			_stand(i + 10, side)
			last_s = s
			i += 40
		else:
			i += 5


func _stand(i: int, side: float) -> void:
	var m := track.count()
	i = i % m
	var off := (track.width * 0.5 + track.runoff + 6.0) * side
	var base := track.center[i] + track.normal[i] * off
	var rot := track.tangent[i].angle()
	var root := Node3D.new()
	root.position = to3(base)
	root.rotation.y = rot
	add_child(root)
	# Stufen: lokale Achse X entlang der Strecke, Z quer (von der Strecke weg)
	var length := 60.0
	var away := -side  # 2D Normale zeigt nach links, in 3D wird y zu -z
	var seat_cols := [Color("#c81e1e"), Color("#1e3fc8"), Color("#e8e8e8"), Color("#f0b400")]
	var col: Color = seat_cols[stand_count % seat_cols.size()]
	for row in 8:
		var step := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(length, 0.9 + row * 0.9, 1.2)
		step.mesh = bm
		step.position = Vector3(0, (0.9 + row * 0.9) * 0.5, away * (row * 1.2 + 0.6))
		step.material_override = _mat(col.darkened(0.15 * (row % 2)))
		root.add_child(step)
	# Dach auf Stützen
	for x in [-length * 0.45, 0.0, length * 0.45]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.4, 11.0, 0.4)
		post.mesh = pm
		post.position = Vector3(x, 5.5, away * 9.4)
		post.material_override = _mat(Color("#555a63"))
		root.add_child(post)
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(length + 2.0, 0.3, 11.0)
	roof.mesh = rm
	roof.position = Vector3(0, 11.0, away * 5.0)
	roof.material_override = _mat(Color("#dfe3e8"))
	root.add_child(roof)
	stand_count += 1


## Pfosten für den Fangzaun auf beiden Mauern, ein MultiMesh pro Seite
func _fence_posts() -> void:
	var m := track.count()
	var off := track.width * 0.5 + track.runoff
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var pm := BoxMesh.new()
	pm.size = Vector3(0.12, 3.6, 0.12)
	mm.mesh = pm
	var spots := []
	for i in range(0, m, 3):
		for side in [-1.0, 1.0]:
			spots.append(to3(track.center[i] + track.normal[i] * (off + 0.2) * side, 1.8))
	mm.instance_count = spots.size()
	for k in spots.size():
		mm.set_instance_transform(k, Transform3D(Basis(), spots[k]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mat(Color("#8a9099"))
	add_child(mmi)
	# Zaun selbst als halbdurchsichtiges Band
	for side in [-1.0, 1.0]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in m:
			var j := (i + 1) % m
			var b0 := to3(track.center[i] + track.normal[i] * (off + 0.2) * side, 1.1)
			var b1 := to3(track.center[j] + track.normal[j] * (off + 0.2) * side, 1.1)
			var t0 := b0 + Vector3.UP * 2.5
			var t1 := b1 + Vector3.UP * 2.5
			for v in [b0, b1, t0, t0, b1, t1]:
				st.add_vertex(v)
		st.generate_normals()
		var fence := MeshInstance3D.new()
		fence.mesh = st.commit()
		var fm := _mat(Color(0.75, 0.78, 0.8, 0.22))
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.cull_mode = BaseMaterial3D.CULL_DISABLED
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fence.material_override = fm
		fence.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fence)


## Reifenstapel vor der Mauer an der Außenseite enger Kurven
func _tyre_stacks() -> void:
	var m := track.count()
	var off := track.width * 0.5 + track.runoff - 0.6
	var spots := []
	for i in range(0, m, 2):
		var kp := track.line_kappa[i]
		if absf(kp) < 0.012:
			continue
		var side := -signf(kp)   # außen
		for row in 2:
			spots.append(to3(track.center[i] + track.normal[i] * (off - row * 0.7) * side, 0.0))
	if spots.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var cm := CylinderMesh.new()
	cm.top_radius = 0.35
	cm.bottom_radius = 0.35
	cm.height = 1.0
	cm.radial_segments = 10
	mm.mesh = cm
	mm.instance_count = spots.size()
	for k in spots.size():
		mm.set_instance_transform(k, Transform3D(Basis(), spots[k] + Vector3.UP * 0.5))
		mm.set_instance_color(k, Color("#151515") if k % 6 else Color("#d01818"))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mat(Color.WHITE, true)
	add_child(mmi)


## Bäume außerhalb der Mauern. Ein Punkt gilt als frei, wenn er weit genug
## von jedem Streckenpunkt entfernt ist (grobe Prüfung jeden 5. Punkt).
func _trees() -> void:
	var m := track.count()
	var clear := track.width * 0.5 + track.runoff + 5.0
	var spots := []
	var tries := 0
	while spots.size() < 420 and tries < 4000:
		tries += 1
		var i := rng.randi_range(0, m - 1)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var dist := clear + rng.randf_range(2.0, 90.0)
		var p := track.center[i] + track.normal[i] * dist * side
		var ok := true
		for j in range(0, m, 5):
			if p.distance_squared_to(track.center[j]) < clear * clear:
				ok = false
				break
		if ok:
			spots.append(p)
	tree_count = spots.size()
	if spots.is_empty():
		return
	var trunk := MultiMesh.new()
	trunk.transform_format = MultiMesh.TRANSFORM_3D
	var tm := CylinderMesh.new()
	tm.top_radius = 0.25
	tm.bottom_radius = 0.35
	tm.height = 3.0
	tm.radial_segments = 6
	trunk.mesh = tm
	var crown := MultiMesh.new()
	crown.transform_format = MultiMesh.TRANSFORM_3D
	crown.use_colors = true
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 2.6
	cm.height = 7.0
	cm.radial_segments = 8
	crown.mesh = cm
	trunk.instance_count = spots.size()
	crown.instance_count = spots.size()
	for k in spots.size():
		var sc := rng.randf_range(0.7, 1.4)
		var b := Basis().scaled(Vector3(sc, sc, sc))
		var pos := to3(spots[k])
		trunk.set_instance_transform(k, Transform3D(b, pos + Vector3.UP * 1.5 * sc))
		crown.set_instance_transform(k, Transform3D(b, pos + Vector3.UP * 6.0 * sc))
		crown.set_instance_color(k, Color("#2d6a2f").lerp(Color("#1c4a22"), rng.randf()))
	var t_mmi := MultiMeshInstance3D.new()
	t_mmi.multimesh = trunk
	t_mmi.material_override = _mat(Color("#5a3d24"))
	add_child(t_mmi)
	var c_mmi := MultiMeshInstance3D.new()
	c_mmi.multimesh = crown
	c_mmi.material_override = _mat(Color.WHITE, true)
	add_child(c_mmi)
