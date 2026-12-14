class_name TrackMesh
extends Node3D
## Baut die 3D Strecke aus der Mittellinie: Asphalt, Kerbs, Gras,
## Mauern, Start Ziel Linie und die einblendbare Ideallinie.
## 2D (x, y) wird zu 3D (x, 0, -y).

var track: Track
var line_node: MeshInstance3D


static func to3(p: Vector2, h: float = 0.0) -> Vector3:
	return Vector3(p.x, h, -p.y)


func build(t: Track, profile: PackedFloat32Array, line_mode: String) -> void:
	track = t
	var w := t.width * 0.5
	_ground()
	add_child(_strip(-w, w, 0.0, Color("#2b2d31"), 1.0))                       # Asphalt
	add_child(_kerb(w, w + 1.2))
	add_child(_kerb(-w - 1.2, -w))
	add_child(_strip(w + 1.2, w + t.runoff, 0.005, Color("#6f6a5e"), 1.0))     # Auslauf links
	add_child(_strip(-w - t.runoff, -w - 1.2, 0.005, Color("#6f6a5e"), 1.0))  # Auslauf rechts
	# Mauern, Leitplanken und Tribünen baut TrackScenery aus dem Blender Bausatz
	add_child(_start_line())
	if line_mode != "off":
		line_node = _racing_line(t.line_phase, line_mode)
		add_child(line_node)


func _ground() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6000, 6000)
	mi.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#2f5a2a")
	mi.material_override = mat
	mi.position = Vector3(700, -0.05, 0)
	add_child(mi)


func _mat(c: Color, vertex_color := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.vertex_color_use_as_albedo = vertex_color
	m.roughness = 0.9
	return m


## Band zwischen zwei seitlichen Abständen entlang der ganzen Runde
func _strip(a: float, b: float, h: float, col: Color, _rough: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m := track.count()
	for i in m:
		var j := (i + 1) % m
		var p0 := to3(track.center[i] + track.normal[i] * a, h)
		var p1 := to3(track.center[i] + track.normal[i] * b, h)
		var q0 := to3(track.center[j] + track.normal[j] * a, h)
		var q1 := to3(track.center[j] + track.normal[j] * b, h)
		for v in [p0, p1, q0, p1, q1, q0]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat(col)
	return mi


func _kerb(a: float, b: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m := track.count()
	for i in m:
		# Kerbs nur in Kurven, wie in echt
		if absf(track.line_kappa[i]) < 0.004:
			continue
		var j := (i + 1) % m
		var c := Color("#d01818") if i % 2 == 0 else Color("#f0f0f0")
		var p0 := to3(track.center[i] + track.normal[i] * a, 0.03)
		var p1 := to3(track.center[i] + track.normal[i] * b, 0.03)
		var q0 := to3(track.center[j] + track.normal[j] * a, 0.03)
		var q1 := to3(track.center[j] + track.normal[j] * b, 0.03)
		for v in [p0, p1, q0, p1, q1, q0]:
			st.set_color(c)
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat(Color.WHITE, true)
	return mi


func _wall(off: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m := track.count()
	for i in m:
		var j := (i + 1) % m
		var b0 := to3(track.center[i] + track.normal[i] * off, 0.0)
		var b1 := to3(track.center[j] + track.normal[j] * off, 0.0)
		var t0 := b0 + Vector3.UP * 1.1
		var t1 := b1 + Vector3.UP * 1.1
		var c := Color("#c8ccd2") if int(i / 3.0) % 2 == 0 else Color("#2b4fa8")
		for v in [b0, b1, t0, t0, b1, t1]:
			st.set_color(c)
			st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := _mat(Color.WHITE, true)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi


func _start_line() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.2, 0.02, track.width)
	mi.mesh = bm
	mi.material_override = _mat(Color.WHITE)
	mi.position = to3(track.center[0], 0.02)
	mi.rotation.y = track.tangent[0].angle()
	return mi


## Ideallinie mit Farbe: grün beschleunigen, gelb rollen, rot bremsen
func _racing_line(phase: PackedByteArray, mode: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m := track.count()
	var cols := [Color("#22c55e"), Color("#facc15"), Color("#ef4444")]
	for i in m:
		var ph := phase[i]
		if mode == "corners" and ph == 0 and absf(track.line_kappa[i]) < 0.004:
			continue
		var j := (i + 1) % m
		var o0 := track.line_off[i]
		var o1 := track.line_off[j]
		var p0 := to3(track.center[i] + track.normal[i] * (o0 - 0.35), 0.04)
		var p1 := to3(track.center[i] + track.normal[i] * (o0 + 0.35), 0.04)
		var q0 := to3(track.center[j] + track.normal[j] * (o1 - 0.35), 0.04)
		var q1 := to3(track.center[j] + track.normal[j] * (o1 + 0.35), 0.04)
		for v in [p0, p1, q0, p1, q1, q0]:
			st.set_color(cols[ph])
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := _mat(Color.WHITE, true)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	return mi
