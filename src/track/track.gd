class_name Track
extends RefCounted
## Strecke aus Kontrollpunkten (JSON). Baut eine geschlossene Catmull Rom
## Mittellinie, berechnet Ideallinie und Geschwindigkeitsprofil.

const STEP := 4.0  # Abstand der Stützpunkte in Metern

var id := ""
var name := ""
var country := ""
var width := 13.0
var runoff := 14.0
var default_laps := 5
# Boxengasse: Seite (-1 rechts, +1 links) und Länge vor und nach der Ziellinie
var pit_side := -1
var pit_entry_before := 120.0
var pit_exit_after := 360.0

var center := PackedVector2Array()
var tangent := PackedVector2Array()
var normal := PackedVector2Array()   # zeigt nach links
var s_at := PackedFloat32Array()
var length := 0.0

var line_off := PackedFloat32Array() # seitlicher Versatz der Ideallinie
var line := PackedVector2Array()
var line_kappa := PackedFloat32Array()
var line_speed := PackedFloat32Array()  # Zielgeschwindigkeit m/s
var line_phase := PackedByteArray()     # 0 Gas, 1 Rollen, 2 Bremsen


static func load_from(path: String) -> Track:
	var t := Track.new()
	var d := CarSim.load_json(path)
	t.id = d.get("id", "")
	t.name = d.get("name", "")
	t.country = d.get("country", "")
	t.width = float(d.get("width_m", 13.0))
	t.runoff = float(d.get("runoff_m", 14.0))
	t.default_laps = int(d.get("default_laps", 5))
	var pit: Dictionary = d.get("pit", {})
	t.pit_side = int(pit.get("side", -1))
	t.pit_entry_before = float(pit.get("entry_before_line_m", 120.0))
	t.pit_exit_after = float(pit.get("exit_after_line_m", 360.0))
	var pts := PackedVector2Array()
	for p in d.get("points", []):
		pts.append(Vector2(p[0], p[1]))
	t._build(pts)
	return t


func count() -> int:
	return center.size()


func _build(ctrl: PackedVector2Array) -> void:
	# Dicht abtasten, dann gleichmäßig nach Bogenlänge neu verteilen
	var dense := PackedVector2Array()
	var n := ctrl.size()
	for i in n:
		var p0 := ctrl[(i - 1 + n) % n]
		var p1 := ctrl[i]
		var p2 := ctrl[(i + 1) % n]
		var p3 := ctrl[(i + 2) % n]
		var k: int = max(int(p1.distance_to(p2) / 0.5), 2)
		for j in k:
			var t := float(j) / k
			dense.append(_catmull(p0, p1, p2, p3, t))
	center.clear()
	center.append(dense[0])
	var acc := 0.0
	for i in range(1, dense.size() + 1):
		var pa := dense[i - 1]
		var pb := dense[i % dense.size()]
		acc += pa.distance_to(pb)
		if acc >= STEP:
			center.append(pb)
			acc = 0.0
	# Letzter Punkt zu nah am Start? Weg damit, sonst Knick
	if center[center.size() - 1].distance_to(center[0]) < STEP * 0.5:
		center.remove_at(center.size() - 1)

	var m := center.size()
	tangent.resize(m)
	normal.resize(m)
	s_at.resize(m)
	length = 0.0
	for i in m:
		var tn := (center[(i + 1) % m] - center[(i - 1 + m) % m]).normalized()
		tangent[i] = tn
		normal[i] = Vector2(-tn.y, tn.x)
		s_at[i] = length
		length += center[i].distance_to(center[(i + 1) % m])
	compute_racing_line()


static func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


## Ideallinie über iteratives Glätten: jeder Punkt wandert Richtung einer
## Kurve mit möglichst kleiner Krümmung, bleibt aber innerhalb der Strecke.
## Ergebnis ist nah an "außen, innen, außen", ohne echten Optimierer.
func compute_racing_line() -> void:
	var m := count()
	line_off.resize(m)
	line_off.fill(0.0)
	line.resize(m)
	var lim := width * 0.5 - 1.6
	for i in m:
		line[i] = center[i]
	# Mehrgitter: erst grob (große Schritte), dann immer feiner. Sonst braucht
	# das Glätten zehntausende Durchläufe, bis lange Kurven ausgenutzt werden.
	var levels := [[32, 300], [16, 250], [8, 200], [4, 150], [2, 100], [1, 80]]
	for lv in levels:
		var st: int = lv[0]
		for it in int(lv[1]):
			var i := 0
			while i < m:
				var p2 := line[(i - 2 * st + m * 4) % m]
				var p1 := line[(i - st + m * 4) % m]
				var n1 := line[(i + st) % m]
				var n2 := line[(i + 2 * st) % m]
				# Vierter Ordnung Glätter, zieht Richtung minimaler Krümmung
				var target := (4.0 * (p1 + n1) - (p2 + n2)) / 6.0
				var want := (target - center[i]).dot(normal[i])
				var off := clampf(line_off[i] + 0.7 * (want - line_off[i]), -lim, lim)
				line_off[i] = off
				line[i] = center[i] + normal[i] * off
				i += st
		# Zwischenpunkte linear auffüllen
		if st > 1:
			var i0 := 0
			while i0 < m:
				var i1 := i0 + st
				var o0 := line_off[i0]
				var o1 := line_off[i1 % m] if i1 < m else line_off[0]
				var span: int = min(st, m - i0)
				for k in range(1, span):
					var off2 := lerpf(o0, o1, float(k) / span)
					line_off[i0 + k] = off2
					line[i0 + k] = center[i0 + k] + normal[i0 + k] * off2
				i0 += st
	line_kappa.resize(m)
	for i in m:
		line_kappa[i] = _curvature(line[(i - 1 + m) % m], line[i], line[(i + 1) % m])
	# Krümmung leicht glätten, sonst springt das Profil
	var sm := line_kappa.duplicate()
	for i in m:
		var acc := 0.0
		for j in range(-2, 3):
			acc += line_kappa[(i + j + m) % m]
		sm[i] = acc / 5.0
	line_kappa = sm


static func _curvature(pa: Vector2, pb: Vector2, pc: Vector2) -> float:
	var cr := (pb - pa).cross(pc - pb)
	var den := pa.distance_to(pb) * pb.distance_to(pc) * pa.distance_to(pc)
	return 2.0 * cr / den if den > 0.0001 else 0.0


## Geschwindigkeitsprofil aus Kurvengrip, Bremsleistung und Motorleistung.
## grip_scale < 1 macht es vorsichtiger (KI Skill, Reifenzustand).
func speed_profile(car: CarSim, grip_scale: float = 1.0) -> PackedFloat32Array:
	var m := count()
	var mass := car.mass()
	var k_aero := 0.5 * car.rho * car.cla / mass
	var k_drag := 0.5 * car.rho * car.cda / mass
	var mu0 := car.tmu * grip_scale
	var vmax := 100.0
	var v := PackedFloat32Array()
	v.resize(m)
	for i in m:
		var kap := absf(line_kappa[i])
		var vi := 40.0
		for fp in 4:  # Fixpunkt, weil der nutzbare Grip von v abhängt
			var mu := mu0 * grip_factor(vi)
			var den := kap - mu * k_aero
			vi = vmax if den <= 0.00001 else min(sqrt(mu * CarSim.G / den), vmax)
		v[i] = vi
	var limit_v := v.duplicate()
	# Zwei Runden lang rückwärts (Bremsen) und vorwärts (Beschleunigen)
	for pass_i in 2:
		for jj in m:
			var i := (m - 1 - jj)
			var nxt := (i + 1) % m
			var ds := line[i].distance_to(line[nxt])
			var vn := v[nxt]
			var a_lat := vn * vn * absf(line_kappa[nxt])
			var a_max := mu0 * grip_factor(vn) * (CarSim.G + k_aero * vn * vn)
			var a_long := sqrt(max(0.0, 1.0 - pow(a_lat / max(a_max, 0.01), 2))) * a_max + k_drag * vn * vn
			v[i] = min(v[i], sqrt(vn * vn + 2.0 * a_long * ds))
	var braking := v.duplicate()
	var power := (car.ice_power + car.mguk_power * 0.6) * car.dt_eff
	for pass_i in 2:
		for i in m:
			var prv := (i - 1 + m) % m
			var ds := line[prv].distance_to(line[i])
			var vp := v[prv]
			var a_lat := vp * vp * absf(line_kappa[prv])
			var a_max := mu0 * grip_factor(vp) * (CarSim.G + k_aero * vp * vp) * 0.62  # nur Hinterachse treibt
			var a_grip := sqrt(max(0.0, 1.0 - pow(a_lat / max(a_max / 0.62, 0.01), 2))) * a_max
			var a_pow: float = power / (mass * max(vp, 8.0)) - k_drag * vp * vp
			v[i] = min(v[i], sqrt(max(vp * vp + 2.0 * min(a_grip, a_pow) * ds, 1.0)))
	line_phase.resize(m)
	for i in m:
		if braking[i] < limit_v[i] - 0.5 and v[(i + 1) % m] < v[i] - 0.05:
			line_phase[i] = 2
		elif v[(i + 1) % m] > v[i] + 0.02 or v[i] >= vmax - 0.5:
			line_phase[i] = 0
		else:
			line_phase[i] = 1
	return v


## Anteil des theoretischen Grips (mu * Normalkraft), den das Auto im
## stationären Kreisfahrt Test wirklich schafft. Gemessen mit tests/skidpad.gd,
## sinkt mit dem Tempo wegen Lastempfindlichkeit und Antriebskraft gegen den Luftwiderstand.
static func grip_factor(v: float) -> float:
	return clampf(0.92 - max(0.0, v - 40.0) * 0.0028, 0.76, 0.92)


## Nächster Stützpunkt. hint begrenzt die Suche auf ein Fenster,
## das spart Zeit bei 20 Autos mit 240 Hz.
func nearest(p: Vector2, hint: int = -1) -> int:
	var m := count()
	var best := -1
	var best_d := INF
	if hint >= 0:
		for j in range(-12, 40):
			var i := (hint + j + m) % m
			var d := p.distance_squared_to(center[i])
			if d < best_d:
				best_d = d
				best = i
		if best_d < 900.0:
			return best
	for i in m:
		var d := p.distance_squared_to(center[i])
		if d < best_d:
			best_d = d
			best = i
	return best


## Seitlicher Abstand zur Mittellinie (links positiv), projiziert auf das Segment.
func lateral(p: Vector2, i: int) -> float:
	return (p - center[i]).dot(normal[i])


## Fortschritt in Metern entlang der Runde.
func progress(p: Vector2, i: int) -> float:
	return fposmod(s_at[i] + (p - center[i]).dot(tangent[i]), length)


func point_at(s: float, off: float = 0.0) -> Vector2:
	var i := index_at(s)
	return center[i] + normal[i] * off


func index_at(s: float) -> int:
	var m := count()
	return clampi(int(fposmod(s, length) / length * m), 0, m - 1)


## Startplatz: Reihe hinter der Startlinie, versetzt links/rechts.
func grid_slot(slot: int) -> Dictionary:
	var s := length - 12.0 - slot * 8.0
	var i := index_at(s)
	var off := (2.6 if slot % 2 == 0 else -2.6)
	return {"pos": center[i] + normal[i] * off, "psi": tangent[i].angle(), "index": i}
