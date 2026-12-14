class_name TrackScenery
extends Node3D
## Streckenumgebung aus dem Blender Bausatz (assets/models/track, siehe
## assets/README.md): Leitplanken, Reifenstapel in engen Kurven, Mauer mit
## Fangzaun an der Start Ziel Geraden, Tribünen, Werbetafeln, Streckenposten,
## Bäume und die Startampel. Viele gleiche Teile laufen über MultiMesh, damit
## es auch im Browser flüssig bleibt.
## Konvention der Teile: Ursprung am Boden, +X entlang der Strecke, Seite zur
## Strecke zeigt nach -Z, Segmente gehen von x = 0 bis zur Segmentlänge.

const KIT := "res://assets/models/track/%s.glb"
const SEGMENT := 4.0

var track: Track
var rng := RandomNumberGenerator.new()
var counts := {}                 # Teil -> Anzahl, für Tests und Statistik
var start_lights: Array = []     # MeshInstance3D Light_1 .. Light_5
var _light_on: StandardMaterial3D
var _light_off: StandardMaterial3D
var _batches := {}               # Teil -> Array[Transform3D]
var pit: PitLane




func build(t: Track, team_colors: Array = [], p_pit: PitLane = null, team_ids: Array = []) -> void:
	track = t
	pit = p_pit
	rng.seed = hash(t.id)   # gleiche Strecke sieht immer gleich aus
	_barriers()
	if pit:
		_pit_area(team_colors, team_ids)
	_grandstands_and_boards(team_colors)
	_marshals()
	_distance_boards()
	_footbridge()
	_tv_towers()
	_floodlights()
	if pit:
		_paddock()
	_trees()
	for part in _batches:
		_flush(part, _batches[part])
	_gantry()


static func to3(p: Vector2, h: float = 0.0) -> Vector3:
	return TrackMesh.to3(p, h)


## Erstes Mesh aus einem Bausatz Teil (alle Teile haben genau eins,
## außer der Startampel, die einzeln geladen wird)
static func kit_mesh(part: String) -> Mesh:
	var path := KIT % part
	if not ResourceLoader.exists(path):
		return null
	var scene: PackedScene = load(path)
	var root := scene.instantiate()
	var mesh: Mesh = null
	var stack: Array = [root]
	while not stack.is_empty() and mesh == null:
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			mesh = n.mesh
		stack.append_array(n.get_children())
	root.free()
	return mesh


func _add(part: String, xf: Transform3D) -> void:
	if not _batches.has(part):
		_batches[part] = []
	_batches[part].append(xf)


func _flush(part: String, xfs: Array) -> void:
	var mesh := kit_mesh(part)
	if mesh == null or xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for k in xfs.size():
		mm.set_instance_transform(k, xfs[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = part
	mmi.multimesh = mm
	# Bäume und Tribünen werfen weit weg keinen Schatten, spart viel Zeit
	if part.begins_with("tree") or part == "bush":
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	counts[part] = xfs.size()


## Transform für ein Teil von a nach b (2D), dessen -Z Seite zu toward zeigt.
## Ist die Länge anders als die Segmentlänge, wird entlang X gestreckt.
static func segment_xf(a: Vector2, b: Vector2, toward: Vector2, seg_len: float) -> Transform3D:
	var a3 := to3(a)
	var b3 := to3(b)
	var x := b3 - a3
	var length := x.length()
	if length < 0.01:
		return Transform3D(Basis(), a3)
	x /= length
	var z := x.cross(Vector3.UP)
	var origin := a3
	var t3 := Vector3(toward.x, 0.0, -toward.y)
	if z.dot(t3) > 0.0:
		# falsch herum: Segment von b nach a legen, dann zeigt -Z zur Strecke
		x = -x
		z = -z
		origin = b3
	var basis := Basis(x * (length / seg_len), Vector3.UP, z)
	return Transform3D(basis, origin)


## Begrenzung genau dort, wo die Physik die Mauer hat
func _barriers() -> void:
	var m := track.count()
	var off := track.width * 0.5 + track.runoff
	for side: float in [-1.0, 1.0]:
		for i in m:
			var j := (i + 1) % m
			var a := track.center[i] + track.normal[i] * off * side
			var b := track.center[j] + track.normal[j] * off * side
			var toward := -track.normal[i] * side
			var part := "barrier_armco"
			var kp := track.line_kappa[i]
			var s := track.s_at[i]
			if pit and side == pit.side and pit.lane_s(s) < pit.length:
				var ls := pit.lane_s(s)
				# Lücke für Ein und Ausfahrt, dazwischen die Boxenmauer
				if ls < PitLane.MERGE or ls > pit.length - PitLane.MERGE:
					continue
				_add("pit_wall", segment_xf(a, b, toward, SEGMENT))
				continue
			if s < 260.0 or s > track.length - 200.0:
				part = "concrete_wall"           # Start Ziel Gerade
			elif absf(kp) > 0.01 and signf(kp) == -side:
				part = "tyre_wall"               # außen in engen Kurven
			_add(part, segment_xf(a, b, toward, SEGMENT))


## Asphalt der Boxengasse und Garagen dahinter
func _pit_area(team_colors: Array, team_ids: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := track.width * 0.5 * pit.side
	var ls := 0.0
	var step := 2.0
	while ls < pit.length:
		var q0 := _lane_point(ls, edge, -4.0)
		var q1 := _lane_point(ls, edge, 4.0)
		var r0 := _lane_point(ls + step, edge, -4.0)
		var r1 := _lane_point(ls + step, edge, 4.0)
		for v in [q0, q1, r0, q1, r1, r0]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
		ls += step
	var mi := MeshInstance3D.new()
	mi.name = "PitLane"
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#34363b")
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	add_child(mi)
	# Garagen: 8 m Module von kurz vor der ersten bis nach der letzten Box
	var mesh := kit_mesh("pit_garage")
	if mesh == null:
		return
	var first := PitLane.MERGE + 20.0
	var last := pit.length - PitLane.MERGE - 8.0
	var g := first
	while g < last:
		var a := _lane_point2(g, pit.lane_off + 5.5 * pit.side)
		var b := _lane_point2(g + 8.0, pit.lane_off + 5.5 * pit.side)
		var toward := _lane_point2(g, 0.0) - a
		var gi := MeshInstance3D.new()
		gi.mesh = mesh
		gi.transform = segment_xf(a, b, toward, 8.0)
		# Teamfarbe für die Garage, deren Box hier liegt
		var col := Color("#8a8f98")
		for k in team_ids.size():
			var bp: float = pit.box_pos.get(team_ids[k], -100.0)
			if bp >= g - 2.0 and bp < g + 10.0 and k < team_colors.size():
				col = team_colors[k]
		for sidx in mesh.get_surface_count():
			var sm := mesh.surface_get_material(sidx)
			if sm and sm.resource_name == "team_color":
				var nm := StandardMaterial3D.new()
				nm.albedo_color = col
				gi.set_surface_override_material(sidx, nm)
		add_child(gi)
		counts["pit_garage"] = counts.get("pit_garage", 0) + 1
		g += 8.0


func _lane_point(ls: float, start_off: float, extra: float) -> Vector3:
	var off := pit.offset_at(ls, start_off) + extra
	return to3(_lane_point2(ls, off), 0.012)


func _lane_point2(ls: float, off: float) -> Vector2:
	var s := pit.track_s_at(ls)
	var i := track.index_at(s)
	var j := (i + 1) % track.count()
	var f := clampf((s - track.s_at[i]) / Track.STEP, 0.0, 1.0)
	return track.center[i].lerp(track.center[j], f) + track.normal[i].lerp(track.normal[j], f).normalized() * off


## Gerade Stücke finden: Liste von Startindizes langer Geraden mit der Außenseite
func _straights(min_len: float) -> Array:
	var m := track.count()
	var out := []
	var i := 0
	while i < m:
		var n := 0
		while n < m and absf(track.line_kappa[(i + n) % m]) < 0.003:
			n += 1
		if n * Track.STEP >= min_len:
			# Außenseite = gegenüber der Kurve, die danach kommt
			var side := 1.0
			for k in range(n, n + 60):
				var kp := track.line_kappa[(i + k) % m]
				if absf(kp) > 0.004:
					side = -signf(kp)
					break
			out.append({"i": i, "n": n, "side": side})
		i += maxi(n, 1)
	return out


func _grandstands_and_boards(team_colors: Array) -> void:
	var m := track.count()
	var off := track.width * 0.5 + track.runoff
	var stands := 0
	for st in _straights(120.0):
		var side: float = st.side
		var n: int = st.n
		# Tribünen: bis zu 3 Module à 24 m, in der Mitte der Geraden
		var modules := mini(3, int(n * Track.STEP / 30.0))
		if pit and side == pit.side and pit.lane_s(track.s_at[(st.i + n / 2) % m]) < pit.length + 60.0:
			modules = 0   # dort stehen die Garagen
		var mid: int = st.i + n / 2
		var start := mid - int(modules * 24.0 / Track.STEP / 2.0)
		for k in modules:
			var i0 := (start + int(k * 24.0 / Track.STEP)) % m
			var i1 := (i0 + int(24.0 / Track.STEP)) % m
			var a := track.center[i0] + track.normal[i0] * (off + 3.0) * side
			var b := track.center[i1] + track.normal[i1] * (off + 3.0) * side
			_add("grandstand", segment_xf(a, b, -track.normal[i0] * side, 24.0))
			stands += 1
		# Werbetafeln auf der anderen Seite, alle 40 m
		for k in range(4, n - 4, 10):
			var i0: int = (st.i + k) % m
			var i1: int = (i0 + int(6.0 / Track.STEP)) % m
			var a := track.center[i0] + track.normal[i0] * (off + 1.5) * -side
			var b := track.center[i1] + track.normal[i1] * (off + 1.5) * -side
			_board(segment_xf(a, b, track.normal[i0] * side, 6.0), team_colors)
	counts["grandstand_modules"] = stands


## Werbetafeln einzeln, damit jede eine Teamfarbe bekommt
func _board(xf: Transform3D, team_colors: Array) -> void:
	var mesh := kit_mesh("billboard")
	if mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	if not team_colors.is_empty():
		for k in mesh.get_surface_count():
			var mat := mesh.surface_get_material(k)
			if mat and mat.resource_name == "billboard":
				var nm := StandardMaterial3D.new()
				nm.albedo_color = team_colors[rng.randi_range(0, team_colors.size() - 1)]
				nm.roughness = 0.6
				mi.set_surface_override_material(k, nm)
	add_child(mi)
	counts["billboard"] = counts.get("billboard", 0) + 1


func _marshals() -> void:
	var m := track.count()
	var off := track.width * 0.5 + track.runoff + 2.5
	var every := int(350.0 / Track.STEP)
	for i in range(every / 2, m, every):
		var side := 1.0 if (i / every) % 2 == 0 else -1.0
		var p := track.center[i] + track.normal[i] * off * side
		var b := p + track.tangent[i]
		_add("marshal_post", segment_xf(p, b, -track.normal[i] * side, 1.0))


## true, wenn auf dieser Seite an Punkt i die Boxengasse mit den Garagen liegt
func _pit_zone(i: int, side: float) -> bool:
	return pit != null and side == pit.side and pit.lane_s(track.s_at[i]) < pit.length + 60.0


## Bremspunkt Tafeln 300, 200 und 100 m vor dem Ende langer Geraden
func _distance_boards() -> void:
	var m := track.count()
	var off := track.width * 0.5 + track.runoff + 1.0
	var n_boards := 0
	for st in _straights(150.0):
		var side: float = st.side
		var end_i: int = st.i + st.n
		for d: int in [300, 200, 100]:
			if d > st.n * Track.STEP:
				continue
			var i0 := posmod(end_i - int(d / Track.STEP), m)
			if _pit_zone(i0, side):
				continue
			var p := track.center[i0] + track.normal[i0] * off * side
			_add("distance_board_%d" % d, segment_xf(p, p + track.tangent[i0] * 1.4, -track.normal[i0] * side, 1.4))
			n_boards += 1
	counts["distance_boards"] = n_boards


## Eine Fußgängerbrücke über die längste Gerade abseits von Start und Ziel
func _footbridge() -> void:
	var m := track.count()
	var best := {}
	for st in _straights(150.0):
		var i0: int = posmod(st.i + int(st.n / 5), m)
		var s := track.s_at[i0]
		if s < 400.0 or s > track.length - 400.0:
			continue
		if _pit_zone(i0, 1.0) or _pit_zone(i0, -1.0):
			continue
		if best.is_empty() or st.n > best.n:
			best = {"i": i0, "n": st.n}
	if best.is_empty():
		return
	var i: int = best.i
	var span := track.width * 0.5 + track.runoff + 4.0
	var a := track.center[i] - track.normal[i] * span
	var b := track.center[i] + track.normal[i] * span
	# wie die Startampel: X quer über die Strecke, -Z zu den anrollenden Autos
	_add("footbridge", segment_xf(a, b, -track.tangent[i], 30.0))


## Kameratürme außen an Kurvenausgängen, mindestens 450 m auseinander
func _tv_towers() -> void:
	var m := track.count()
	var off := track.width * 0.5 + track.runoff + 5.0
	var last_s := -1000.0
	for i in m:
		var kp := track.line_kappa[i]
		var s := track.s_at[i]
		if absf(kp) < 0.01 or s - last_s < 450.0:
			continue
		var side := -signf(kp)   # außen
		if _pit_zone(i, side):
			continue
		var p := track.center[i] + track.normal[i] * off * side
		_add("tv_tower", segment_xf(p, p + track.tangent[i] * 2.0, -track.normal[i] * side, 2.0))
		last_s = s


## Flutlichtmasten hinter der Start Ziel Geraden, gegenüber den Boxen
func _floodlights() -> void:
	var m := track.count()
	var side := -pit.side if pit else -1.0
	var off := track.width * 0.5 + track.runoff + 16.0
	var every := int(60.0 / Track.STEP)
	for i in range(0, m, every):
		var s := track.s_at[i]
		if s > 260.0 and s < track.length - 200.0:
			continue
		var p := track.center[i] + track.normal[i] * off * side
		_add("floodlight", segment_xf(p, p + track.tangent[i], -track.normal[i] * side, 1.0))


## Hospitality Zelte im Fahrerlager hinter den Garagen
func _paddock() -> void:
	var off := pit.lane_off + (5.5 + 14.0 + 4.0) * pit.side
	var g := PitLane.MERGE + 20.0
	while g < pit.length - PitLane.MERGE - 10.0:
		var a := _lane_point2(g, off)
		var b := _lane_point2(g + 10.0, off)
		_add("paddock_tent", segment_xf(a, b, _lane_point2(g, 0.0) - a, 10.0))
		g += 14.0


## Bäume außerhalb der Mauern. Ein Punkt gilt als frei, wenn er weit genug von
## jedem Streckenpunkt weg ist (grob, jeder 4. Punkt reicht bei 4 m Abstand).
func _trees() -> void:
	var m := track.count()
	var clear := track.width * 0.5 + track.runoff + 10.0
	var placed := 0
	var tries := 0
	while placed < 500 and tries < 6000:
		tries += 1
		var i := rng.randi_range(0, m - 1)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var dist := clear + rng.randf_range(0.0, 110.0)
		var p := track.center[i] + track.normal[i] * dist * side
		# Nicht in die Boxengasse und Garagen pflanzen
		if pit and side == pit.side and pit.lane_s(track.s_at[i]) < pit.length + 60.0 and dist < absf(pit.lane_off) + 35.0:
			continue
		var ok := true
		for j in range(0, m, 4):
			if p.distance_squared_to(track.center[j]) < clear * clear:
				ok = false
				break
		if not ok:
			continue
		var sc := rng.randf_range(0.75, 1.35)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc))
		var r := rng.randf()
		var part := "tree_round" if r < 0.45 else ("tree_pine" if r < 0.8 else "bush")
		_add(part, Transform3D(basis, to3(p)))
		placed += 1


## Startampel über der Ziellinie, Lampen schaltet race.gd über set_start_lights()
func _gantry() -> void:
	var path := KIT % "start_gantry"
	if not ResourceLoader.exists(path):
		return
	var g: Node3D = (load(path) as PackedScene).instantiate()
	g.name = "StartGantry"
	# X quer über die Strecke, -Z zeigt zu den anrollenden Autos
	var c := track.center[0]
	var a := c - track.normal[0] * 10.0
	var b := c + track.normal[0] * 10.0
	g.transform = segment_xf(a, b, -track.tangent[0], 20.0)
	add_child(g)
	_light_on = StandardMaterial3D.new()
	_light_on.albedo_color = Color("#ff1a1a")
	_light_on.emission_enabled = true
	_light_on.emission = Color("#ff2020")
	_light_on.emission_energy_multiplier = 4.0
	_light_off = StandardMaterial3D.new()
	_light_off.albedo_color = Color("#1a0606")
	for k in range(1, 6):
		var l := g.find_child("Light_%d" % k, true, false)
		if l is MeshInstance3D:
			l.material_override = _light_off
			start_lights.append(l)


func set_start_lights(n: int) -> void:
	for k in start_lights.size():
		start_lights[k].material_override = _light_on if k < n else _light_off
