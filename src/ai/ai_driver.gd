class_name AIDriver
extends RefCounted
## KI Fahrer. Fährt mit exakt derselben Physik wie der Spieler, nur die
## Eingaben kommen von hier. Lenkt per Pure Pursuit auf die Ideallinie,
## Gas und Bremse über das Geschwindigkeitsprofil.
## Ratings (0..100) aus der Karriere steuern Tempo, Fehler und Zweikampf.

var car: CarSim
var track: Track
var profile: PackedFloat32Array
var pace := 80.0
var consistency := 80.0
var racecraft := 80.0
var aggression := 50.0

var idx := 0
var lateral_target := 0.0      # Versatz für Überholen und Verteidigen
var _overtake_timer := 0.0
var _noise := 0.0
var _noise_timer := 0.0
var _rng := RandomNumberGenerator.new()
var _int_err := 0.0
var _lift := false
var _stuck_t := 0.0
var _follow_v := INF


func _init(p_car: CarSim, p_track: Track, ratings: Dictionary, difficulty: float = 1.0) -> void:
	car = p_car
	track = p_track
	pace = float(ratings.get("pace", 80))
	consistency = float(ratings.get("consistency", 80))
	racecraft = float(ratings.get("racecraft", 80))
	aggression = float(ratings.get("aggression", 50))
	_rng.randomize()
	# Pace 100 und Schwierigkeit 1.0 nutzt 100 % des Grips, Pace 50 rund 95 %
	var grip_use := clampf((0.90 + 0.10 * pace / 100.0) * difficulty, 0.6, 1.02)
	profile = track.speed_profile(car, grip_use)
	car.assists = {"abs": true, "tc": true, "auto_gear": true}


func update(dt: float, others: Array) -> void:
	if car.retired:
		car.in_throttle = 0.0
		car.in_brake = 1.0
		return
	idx = track.nearest(car.pos, idx)
	var m := track.count()
	var v := car.speed()
	_check_recovery(dt, v)

	# Fehler und Streuung: schlechtere Konstanz = mehr Unruhe beim Bremspunkt
	_noise_timer -= dt
	if _noise_timer <= 0.0:
		_noise_timer = _rng.randf_range(1.0, 3.0)
		_noise = _rng.randfn(0.0, (100.0 - consistency) * 0.0006)

	_handle_traffic(dt, others, v)

	# --- Lenken: Zielpunkt vorne auf der Linie
	var look := clampf(9.0 + v * 0.32, 10.0, 42.0)
	var ahead := int(look / Track.STEP)
	var ti := (idx + ahead) % m
	var off := track.line_off[ti] + lateral_target
	var lim := track.width * 0.5 - 1.2
	off = clampf(off, -lim, lim)
	var target := track.center[ti] + track.normal[ti] * off
	var rel := target - car.pos
	var lx := rel.dot(car.forward())
	var ly := rel.dot(car.left())
	var dist2: float = max(lx * lx + ly * ly, 1.0)
	var curv := 2.0 * ly / dist2
	var delta := atan(car.wheelbase * curv)
	# Schräglauf der Vorderachse etwas ausgleichen, sonst untersteuert die KI im Schnellen
	delta += track.line_kappa[ti] * car.wheelbase * 0.15
	# Wie ein echter Fahrer: nicht weiter einlenken, als die Vorderreifen
	# Grip haben. Mehr Lenkwinkel würde nur schieben (Untersteuern).
	var kin := atan2(car.vy + car.a * car.r, max(car.vx, 8.0))
	var peak := 0.095
	delta = clampf(delta, kin - peak, kin + peak)
	car.in_steer = clampf(delta / car.max_lock, -1.0, 1.0)
	var line_err := absf(track.lateral(car.pos, idx) - (track.line_off[idx] + lateral_target))

	# --- Gas und Bremse
	var pidx := (idx + int(max(v * 0.22, 1.0) / Track.STEP) + 1) % m
	# Kalte oder abgefahrene Reifen: v² skaliert mit dem Grip, also Wurzel
	var tyre_f := sqrt(min(car.grip_now(0), car.grip_now(1)))
	var vt: float = profile[pidx] * (1.0 + _noise) * tyre_f
	# Neben der Linie gibt es weniger Platz, also etwas vorsichtiger
	if line_err > 1.5:
		vt *= clampf(1.0 - (line_err - 1.5) * 0.025, 0.8, 1.0)
	# Beim Überholen fährt die KI versetzt zur Ideallinie. Innen ist der Radius
	# kleiner, also weniger Kurventempo (v ~ Wurzel aus Radius). Ohne das fliegt
	# sie beim Ausscheren in der Kurve ab und löst Massencrashs aus.
	if absf(lateral_target) > 0.5:
		var k := 0.0
		for j in [0, 4, 8]:
			var kj: float = track.line_kappa[(pidx + j) % m]
			if absf(kj) > absf(k):
				k = kj
		vt *= sqrt(clampf(1.0 - lateral_target * k, 0.4, 1.0)) * 0.98
	vt = min(vt, max(_follow_v, 0.0))
	var err := vt - v
	_int_err = clampf(_int_err + err * dt, -5.0, 5.0)
	if err > 0.8:
		car.in_throttle = 1.0
		car.in_brake = 0.0
	elif err > -0.6:
		car.in_throttle = clampf(0.55 + err * 0.4 + _int_err * 0.05, 0.0, 1.0)
		car.in_brake = 0.0
	else:
		car.in_throttle = 0.0
		car.in_brake = clampf(-err * 0.3, 0.0, 1.0)
		# Trail Braking: je mehr die Vorderreifen schon quer arbeiten,
		# desto weniger Bremsdruck, sonst schiebt das Auto geradeaus
		var use := absf(car.front_slip) / 0.095
		car.in_brake *= clampf(1.4 - use, 0.25, 1.0)
	if _lift:
		car.in_throttle *= 0.4

	# --- ERS: im Windschatten oder beim Angriff Overtake, sonst Balanced
	car.ers_mode = 1
	if _overtake_timer > 0.0 and car.battery > car.battery_cap * 0.25:
		car.ers_mode = 2
	elif car.battery < car.battery_cap * 0.15:
		car.ers_mode = 0


func _handle_traffic(dt: float, others: Array, v: float) -> void:
	_overtake_timer = max(_overtake_timer - dt, 0.0)
	_lift = false
	_follow_v = INF
	# Alles in Streckenkoordinaten (Fortschritt s, seitlicher Abstand), damit
	# die KI auch ein Auto hinter einer Kurve sieht. Vorausschau = Bremsweg.
	var my_s := car.track_s
	var my_lat := car.track_lat
	var reach := clampf(25.0 + v * v / 30.0, 30.0, 240.0)
	var closest := INF
	var blocker: CarSim = null
	var b_lat := 0.0
	var b_idx := 0
	for o in others:
		var oc: CarSim = o
		# Zurückgesetzte Autos (Geist für 4 s) trotzdem beachten, sonst tauchen
		# sie beim Ende der Geistzeit plötzlich vor einem auf. Nur Ausfälle ignorieren.
		if oc == car or oc.retired:
			continue
		var ds := fposmod(oc.track_s - my_s, track.length)
		if ds <= 0.5 or ds > reach or ds >= closest:
			continue
		# Wo bin ich seitlich, wenn ich dort ankomme? Mischung aus jetzt und Plan.
		var oi := track.index_at(oc.track_s)
		var plan := clampf(track.line_off[oi] + lateral_target, -track.width * 0.5, track.width * 0.5)
		var my_there := lerpf(my_lat, plan, clampf(ds / 50.0, 0.0, 1.0))
		# Quer stehende Autos sind breiter
		var width := 2.9 + absf(oc.forward().cross(track.tangent[oi])) * 2.2
		var dl := absf(oc.track_lat - my_there)
		# Schon neben mir (überlappt der Länge nach): kein Vordermann, das
		# regeln Lenken und Kollision. Sonst bremst man beim Rad an Rad.
		if ds < 5.6 and absf(oc.track_lat - my_lat) > 2.1:
			continue
		if dl < width:
			closest = ds
			blocker = oc
			b_lat = oc.track_lat
			b_idx = oi
	if blocker == null:
		if _overtake_timer <= 0.0:
			lateral_target = move_toward(lateral_target, 0.0, dt * 1.5)
		return
	var vb := maxf(blocker.velocity_world().dot(track.tangent[b_idx]), 0.0)
	var gap := closest - 5.6 - (2.0 + v * 0.1)
	# Mit welchem Tempo darf ich jetzt fahren, um bei vb hinter ihm anzukommen?
	# 20 m/s² ist vorsichtig, ein Formelauto schafft bei Tempo mehr.
	if gap > 0.0:
		_follow_v = sqrt(vb * vb + 2.0 * 20.0 * gap)
	else:
		_follow_v = vb + gap * 0.8
	var closing := v - vb
	if vb < 15.0 or closing > 1.0 or closest < 18.0:
		# Seite mit mehr Platz wählen und ein paar Sekunden halten
		if _overtake_timer <= 0.0 or vb < 15.0:
			var lim := track.width * 0.5 - 1.2
			var want := b_lat - 3.6 if b_lat > 0.0 else b_lat + 3.6
			if absf(want) > lim:
				want = b_lat + 3.6 if b_lat > 0.0 else b_lat - 3.6
			want = clampf(want, -lim, lim)
			lateral_target = want - track.line_off[b_idx]
			_overtake_timer = 2.5 + racecraft * 0.02
	# Zu knapp und nicht vorbei: vom Gas, Auffahrunfall vermeiden
	_lift = closest < 9.0 and closing > 0.0


## Dreher oder steckt fest: nach ein paar Sekunden zurück auf die Strecke
## setzen, mit Blick in Fahrtrichtung. Später ersetzt durch echtes Wenden.
func _check_recovery(dt: float, v: float) -> void:
	var wrong_way := car.forward().dot(track.tangent[idx]) < 0.2
	var off := absf(track.lateral(car.pos, idx)) > track.width * 0.5 + 3.0
	# Steht die KI nur, weil vorne jemand steht (Start, Stau), ist sie nicht hängengeblieben
	var waiting := _follow_v < 3.0 and not wrong_way and not off
	if (v < 4.0 or wrong_way) and (wrong_way or off or v < 1.0) and not waiting:
		_stuck_t += dt
	else:
		_stuck_t = 0.0
	if _stuck_t > 2.5:
		_stuck_t = 0.0
		# Am Streckenrand gegenüber der Ideallinie einsetzen, nicht mitten im Verkehr
		var i := (idx + 3) % track.count()
		var edge := track.width * 0.5 - 1.4
		var side := -signf(track.line_off[i]) if absf(track.line_off[i]) > 0.5 else 1.0
		car.pos = track.center[i] + track.normal[i] * side * edge
		lateral_target = side * edge - track.line_off[i]
		_overtake_timer = 3.5
		car.psi = track.tangent[i].angle()
		car.vx = 8.0
		car.vy = 0.0
		car.r = 0.0
		car.gear = 1
		car.ghost_t = 4.0
		idx = i
