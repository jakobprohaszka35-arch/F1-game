class_name PitLane
extends RefCounted
## Boxengasse entlang der Start Ziel Geraden. Autos in der Box fahren
## kinematisch (feste Bahn, 80 km/h Limiter), ohne Kollision, so wie die KI
## im echten Rennen auch nur dem Weg folgt. Nach dem Stopp: neue Reifen,
## Frontflügel repariert, Rückkehr am Streckenrand.

const SPEED := 80.0 / 3.6
const MERGE := 70.0          # Meter für Ein und Ausfahrt (seitlicher Übergang)
const BOX_GAP := 12.0        # Abstand der Boxenplätze

var track: Track
var side := -1.0             # -1 rechts, +1 links in Fahrtrichtung
var entry_s := 0.0
var exit_s := 0.0
var lane_off := 0.0
var length := 0.0            # Länge der Boxengasse in Metern
var box_pos := {}            # team_id -> Weg in der Boxengasse (m ab Einfahrt)


func _init(t: Track, team_ids: Array = []) -> void:
	track = t
	side = float(t.pit_side)
	entry_s = t.length - t.pit_entry_before
	exit_s = t.pit_exit_after
	length = t.pit_entry_before + t.pit_exit_after
	lane_off = (t.width * 0.5 + t.runoff + 5.0) * side
	# Boxen in der Mitte der Gasse, Reihenfolge wie die Teams
	var first := MERGE + 40.0
	for k in team_ids.size():
		box_pos[team_ids[k]] = first + k * BOX_GAP


## Weg in der Boxengasse zu einer Streckenposition (m ab Einfahrt)
func lane_s(track_s: float) -> float:
	return fposmod(track_s - entry_s, track.length)


func track_s_at(ls: float) -> float:
	return fposmod(entry_s + ls, track.length)


## Liegt die Streckenposition im Einfahrtsfenster?
func at_entry(track_s: float) -> bool:
	var d := lane_s(track_s)
	return d < 25.0 or d > track.length - 3.0


## Seitlicher Versatz in der Boxengasse: weich von der Strecke rüber und zurück
func offset_at(ls: float, start_off: float) -> float:
	var edge := (track.width * 0.5 - 1.5) * side
	if ls < MERGE:
		return lerpf(start_off, lane_off, smoothstep(0.0, MERGE, ls))
	if ls > length - MERGE:
		return lerpf(lane_off, edge, smoothstep(length - MERGE, length, ls))
	return lane_off


func new_state() -> Dictionary:
	return {"state": "none", "requested": false, "ls": 0.0, "timer": 0.0, "start_off": 0.0,
		"v": SPEED, "compound": "", "stops": 0, "compounds_used": [], "box": 0.0, "stop_time": 0.0}


## Ein Schritt. Gibt true zurück, solange die Boxengasse das Auto führt.
func update(p: Dictionary, car: CarSim, team_id: String, dt: float, rng: RandomNumberGenerator) -> bool:
	if p.state == "none":
		if p.requested and not car.retired and at_entry(car.track_s):
			p.state = "in"
			p.ls = lane_s(car.track_s)
			if p.ls > length:
				p.ls = 0.0   # knapp vor der Einfahrt erkannt
			p.start_off = car.track_lat
			p.v = maxf(car.speed(), SPEED)
			p.box = box_pos.get(team_id, MERGE + 40.0)
			car.ghost_t = 1.0e6
		else:
			return false
	match p.state:
		"in":
			# Bremsen bis zum Limiter, dann mit 80 km/h zur Box
			p.v = move_toward(p.v, SPEED, 30.0 * dt)
			var stop_v := sqrt(maxf(2.0 * 12.0 * (p.box - p.ls), 0.0))
			var v: float = minf(p.v, maxf(stop_v, 1.0))
			p.ls += v * dt
			_place(p, car, v)
			if p.ls >= p.box - 0.3:
				p.state = "stop"
				p.timer = stop_duration(car, rng)
				p.stop_time = p.timer
		"stop":
			p.timer -= dt
			_place(p, car, 0.0)
			if p.timer <= 0.0:
				_service(p, car)
				p.state = "out"
				p.v = 0.0
		"out":
			p.v = move_toward(p.v, SPEED, 8.0 * dt)
			p.ls += p.v * dt
			_place(p, car, p.v)
			if p.ls >= length:
				p.state = "none"
				p.requested = false
				p.stops += 1
				car.ghost_t = 2.0
	return true


## Standzeit: Reifenwechsel rund 2,4 s, ein neuer Frontflügel kostet extra
func stop_duration(car: CarSim, rng: RandomNumberGenerator) -> float:
	var t := 2.3 + absf(rng.randfn(0.0, 0.35))
	if rng.randf() < 0.04:
		t += rng.randf_range(2.0, 6.0)      # klemmende Radmutter
	if car.damage.front_wing > 0.1:
		t += 6.0
	return t


func _service(p: Dictionary, car: CarSim) -> void:
	var c: String = p.compound if p.compound != "" else next_compound(car.compound)
	car.compound = c
	car.tire_wear = [0.0, 0.0]
	car.tire_temp = [75.0, 75.0]     # aus den Heizdecken
	car.damage.front_wing = 0.0
	if not p.compounds_used.has(c):
		p.compounds_used.append(c)
	p.compound = ""


func _place(p: Dictionary, car: CarSim, v: float) -> void:
	var s := track_s_at(p.ls)
	var i := track.index_at(s)
	var frac := (s - track.s_at[i]) / Track.STEP
	var j := (i + 1) % track.count()
	var off := offset_at(p.ls, p.start_off)
	var c := track.center[i].lerp(track.center[j], clampf(frac, 0.0, 1.0))
	var n := track.normal[i].lerp(track.normal[j], clampf(frac, 0.0, 1.0)).normalized()
	car.pos = c + n * off
	car.psi = track.tangent[i].angle()
	car.vx = v
	car.vy = 0.0
	car.r = 0.0
	car.in_throttle = 0.0
	car.in_brake = 0.0 if v > 0.0 else 1.0


static func next_compound(current: String) -> String:
	return {"soft": "medium", "medium": "hard", "hard": "medium"}.get(current, "medium")


## Wann geht die KI rein? Schaden, abgefahrene Reifen oder Pflichtstopp
static func ai_wants_stop(car: CarSim, p: Dictionary, lap: int, laps: int, plan_lap: int) -> bool:
	if p.requested or p.state != "none" or lap >= laps:
		return false
	if car.damage.front_wing > 0.35:
		return true
	if maxf(car.tire_wear[0], car.tire_wear[1]) > 0.55 and laps - lap > 1:
		return true
	return plan_lap > 0 and lap >= plan_lap and p.stops == 0
