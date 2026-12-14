class_name CarSim
extends RefCounted
## Fahrzeugphysik ohne Grafik. Läuft im festen Takt (240 Hz) und ist damit
## für Spieler, KI und Tests identisch. 2D Draufsicht mit Gierbewegung,
## Lastverschiebung längs und quer, Pacejka Reifen, Aero, Getriebe, ERS.
## Koordinaten: Welt 2D (x, y), Fahrtrichtung = (cos psi, sin psi), links = (-sin, cos).

const G := 9.81

# --- Parameter (aus JSON, skaliert über Team Ratings) ---
var mass_dry := 850.0
var wheelbase := 3.6
var a := 1.98          # Schwerpunkt zur Vorderachse
var b := 1.62          # Schwerpunkt zur Hinterachse
var track_w := 1.6
var cg_h := 0.29
var iz := 1050.0
var roll_f := 0.52
var wheel_r := 0.36

var rho := 1.225
var cla := 4.2
var cda := 1.25
var cda_low := 0.95
var aero_bal := 0.44

var tB := 12.0
var tC := 1.9
var tE := 0.2
var tmu := 1.8
var load_sens := 0.12
var fz_nom := 4000.0
var trail0 := 0.045
var t_opt := 100.0
var t_window := 25.0

var ice_power := 400000.0
var rpm_idle := 4000.0
var rpm_peak := 10500.0
var rpm_max := 15000.0
var gears: Array = []
var final_drive := 5.0
var dt_eff := 0.92
var shift_up := 14300.0
var shift_down := 9500.0

var mguk_power := 350000.0
var battery_cap := 4.0e6
var harvest_limit := 8.5e6
var harvest_brake_power := 350000.0
var superclip_power := 150000.0
var balanced_cutoff := 300.0 / 3.6

var brake_max := 48000.0
var brake_bias := 0.57
var max_lock := 0.32
var ffb_max := 9.0

var fuel_burn := 0.028
var compounds: Dictionary = {}

# --- Zustand ---
var pos := Vector2.ZERO
var psi := 0.0
var vx := 0.0
var vy := 0.0
var r := 0.0
var ax_f := 0.0          # gefilterte Beschleunigungen für Lastverschiebung
var ay_f := 0.0
var gear := 1
var rpm := 4000.0
var fuel := 70.0
var battery := 4.0e6
var harvested_lap := 0.0
var deployed_lap := 0.0
var compound := "medium"
var tire_temp := [85.0, 85.0]   # vorne, hinten
var tire_wear := [0.0, 0.0]     # 0 neu, 1 komplett runter
var pressure_delta := [0.0, 0.0] # psi über (+) oder unter (-) dem optimalen Druck, aus CarSetup
var surface_grip := 1.0         # Asphalt 1.0, Kerb, Gras
var on_kerb := false
var low_drag := false           # aktiver Aero Geradeausmodus
var damage := {
	"front_wing": 0.0, "rear_wing": 0.0, "floor": 0.0,
	"suspension": 0.0, "engine": 0.0, "gearbox": 0.0,
}
var retired := false
var ghost_t := 0.0              # Sekunden ohne Kollision (nach Rückführung oder Ausfall)

# --- Eingaben ---
var in_steer := 0.0      # -1 rechts .. +1 links
var in_throttle := 0.0
var in_brake := 0.0
var ers_mode := 1        # 0 Laden, 1 Balanced, 2 Overtake
var assists := {"abs": true, "tc": true, "auto_gear": true}
var grip_scale := 1.0    # globale Skalierung, z. B. für KI Schwierigkeit im Test

# --- Ausgaben für HUD, FFB, Telemetrie ---
var ffb := 0.0           # -1 .. 1, Lenkmoment am Rad
var wheelspin := false
var lockup := false
var front_slip := 0.0
var rear_slip := 0.0
var deploying := 0.0     # aktuelle MGU-K Leistung in W
var lat_g := 0.0
var track_s := 0.0       # Fortschritt auf der Runde in m, setzt das Rennen
var track_lat := 0.0     # seitlicher Abstand zur Mittellinie in m
var long_g := 0.0

var _shift_timer := 0.0


func _init(base: Dictionary = {}, team_ratings: Dictionary = {}) -> void:
	if base.is_empty():
		base = load_json("res://data/car_base.json")
	configure(base, team_ratings)


static func load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("JSON nicht gefunden: " + path)
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


## Team Ratings 0..100, 70 ist Durchschnitt. Kleine Prozentwerte, weil
## in der echten F1 schon 1 % Abtrieb Zehntel pro Runde ausmacht.
func configure(base: Dictionary, team: Dictionary) -> void:
	var aero_r: float = (float(team.get("aero", 70)) - 70.0) / 30.0
	var power_r: float = (float(team.get("power", 70)) - 70.0) / 30.0
	var chassis_r: float = (float(team.get("chassis", 70)) - 70.0) / 30.0

	mass_dry = base.mass_kg + base.driver_kg
	wheelbase = base.wheelbase_m
	a = wheelbase * (1.0 - base.weight_front)
	b = wheelbase * base.weight_front
	track_w = base.track_width_m
	cg_h = base.cg_height_m
	iz = base.yaw_inertia
	roll_f = base.roll_stiffness_front
	wheel_r = base.wheel_radius_m
	fuel = base.fuel_start_kg
	fuel_burn = base.fuel_burn_kg_per_s_full

	var ae: Dictionary = base.aero
	rho = ae.rho
	cla = ae.cla * (1.0 + 0.04 * aero_r)
	cda = ae.cda * (1.0 - 0.015 * aero_r)
	cda_low = ae.cda_low_drag * (1.0 - 0.015 * aero_r)
	aero_bal = ae.aero_balance_front

	var t: Dictionary = base.tire
	tB = t.B
	tC = t.C
	tE = t.E
	tmu = t.mu * (1.0 + 0.015 * chassis_r)
	load_sens = t.load_sens
	fz_nom = t.fz_nom
	trail0 = t.trail_m
	t_opt = t.optimal_temp_c
	t_window = t.temp_window_c
	compounds = base.compounds

	var p: Dictionary = base.powertrain
	ice_power = p.ice_power_w * (1.0 + 0.025 * power_r)
	rpm_idle = p.rpm_idle
	rpm_peak = p.rpm_peak
	rpm_max = p.rpm_max
	gears = p.gear_ratios
	final_drive = p.final_drive
	dt_eff = p.drivetrain_eff
	shift_up = p.shift_up_rpm
	shift_down = p.shift_down_rpm

	var e: Dictionary = base.ers
	mguk_power = e.mguk_power_w
	battery_cap = e.battery_j
	battery = battery_cap
	harvest_limit = e.harvest_limit_per_lap_j
	harvest_brake_power = e.harvest_brake_power_w
	superclip_power = e.superclip_power_w
	balanced_cutoff = e.balanced_cutoff_kmh / 3.6

	brake_max = base.brakes.max_force_n
	brake_bias = base.brakes.bias_front
	max_lock = base.steering.max_lock_rad
	ffb_max = base.steering.ffb_max_nm


func mass() -> float:
	return mass_dry + fuel


func speed() -> float:
	return sqrt(vx * vx + vy * vy)


func forward() -> Vector2:
	return Vector2(cos(psi), sin(psi))


func left() -> Vector2:
	return Vector2(-sin(psi), cos(psi))


func velocity_world() -> Vector2:
	return forward() * vx + left() * vy


func set_velocity_world(v: Vector2) -> void:
	vx = v.dot(forward())
	vy = v.dot(left())


func new_lap() -> void:
	harvested_lap = 0.0
	deployed_lap = 0.0


# ---------------------------------------------------------------- Reifen

func _mu_at_load(fz: float) -> float:
	return tmu * clampf(1.0 - load_sens * (fz - fz_nom) / fz_nom, 0.6, 1.25)


## Magic Formula: Kraft steigt mit dem Schräglaufwinkel, hat bei etwa 5 Grad
## ihr Maximum und fällt danach leicht ab. Genau dieser Abfall macht das
## Rutschen spürbar und regelbar.
func _lat_force(alpha: float, fz: float, grip: float) -> float:
	var d := _mu_at_load(fz) * fz * grip
	var ba := tB * alpha
	return d * sin(tC * atan(ba - tE * (ba - atan(ba))))


## Aktueller Grip Faktor einer Achse relativ zum Neuzustand (für KI und HUD)
func grip_now(axle: int) -> float:
	var c: Dictionary = compounds.get(compound, {"grip": 1.0})
	return _tire_grip(axle) / max(float(c.grip) * surface_grip * grip_scale, 0.01)


func _tire_grip(axle: int) -> float:
	var c: Dictionary = compounds.get(compound, {"grip": 1.0})
	var dt_rel: float = (tire_temp[axle] - t_opt) / t_window
	var temp_f := clampf(1.0 - 0.08 * dt_rel * dt_rel, 0.78, 1.0)
	var wear_f: float = 1.0 - 0.28 * tire_wear[axle]
	# Weniger Druck = größere Aufstandsfläche, etwas mehr Grip, aber mehr Hitze
	var press_f := clampf(1.0 - 0.006 * float(pressure_delta[axle]), 0.97, 1.02)
	return float(c.grip) * temp_f * wear_f * press_f * surface_grip * grip_scale


# ---------------------------------------------------------------- Antrieb

func _power_curve(rpm_v: float) -> float:
	# Normierte Leistung: steigt bis rpm_peak, danach flach bis zum Begrenzer
	if rpm_v >= rpm_max:
		return 0.0
	if rpm_v >= rpm_peak:
		return 1.0
	var x := clampf((rpm_v - rpm_idle * 0.5) / (rpm_peak - rpm_idle * 0.5), 0.15, 1.0)
	return x * (2.0 - x)


func _gear_ratio(g: int) -> float:
	return float(gears[clampi(g, 1, gears.size()) - 1]) * final_drive


func _rpm_for(g: int, v: float) -> float:
	return v / wheel_r * _gear_ratio(g) * 60.0 / TAU


func shift(dir: int) -> void:
	if _shift_timer > 0.0:
		return
	var ng := clampi(gear + dir, 1, gears.size())
	if ng != gear:
		gear = ng
		_shift_timer = 0.03


func _auto_gearbox() -> void:
	var v: float = max(vx, 0.0)
	if gear < gears.size() and _rpm_for(gear, v) > shift_up:
		shift(1)
	elif gear > 1 and _rpm_for(gear, v) < shift_down and _rpm_for(gear - 1, v) < shift_up - 600.0:
		shift(-1)


# ---------------------------------------------------------------- Schritt

func step(dt: float) -> void:
	ghost_t = max(ghost_t - dt, 0.0)
	if retired:
		in_throttle = 0.0
		in_brake = 0.6
	var m := mass()
	var v_fwd: float = max(vx, 0.0)
	_shift_timer = max(_shift_timer - dt, 0.0)
	if assists.get("auto_gear", true):
		_auto_gearbox()

	# Schaden wirkt auf Aero, Balance und Motor
	var dmg_aero: float = 1.0 - 0.22 * damage.front_wing - 0.30 * damage.rear_wing - 0.20 * damage.floor
	var bal := clampf(aero_bal - 0.08 * damage.front_wing + 0.08 * damage.rear_wing, 0.3, 0.6)
	var cur_cda: float = (cda_low if low_drag else cda) * (1.0 + 0.06 * damage.front_wing)
	var cur_cla: float = cla * dmg_aero * (0.82 if low_drag else 1.0)

	var q := 0.5 * rho * v_fwd * v_fwd
	var downforce: float = q * cur_cla
	var drag: float = q * cur_cda

	# Radlasten mit Lastverschiebung aus dem letzten Schritt
	var fz_f: float = m * G * b / wheelbase + downforce * bal - m * ax_f * cg_h / wheelbase
	var fz_r: float = m * G * a / wheelbase + downforce * (1.0 - bal) + m * ax_f * cg_h / wheelbase
	var dlat := m * ay_f * cg_h / track_w
	var fz := [
		max(fz_f * 0.5 - dlat * roll_f, 50.0),          # vorne links
		max(fz_f * 0.5 + dlat * roll_f, 50.0),          # vorne rechts
		max(fz_r * 0.5 - dlat * (1.0 - roll_f), 50.0),  # hinten links
		max(fz_r * 0.5 + dlat * (1.0 - roll_f), 50.0),  # hinten rechts
	]

	var grip_f: float = _tire_grip(0) * (1.0 - 0.12 * damage.suspension)
	var grip_r: float = _tire_grip(1) * (1.0 - 0.12 * damage.suspension)
	var cap_f: float = (_mu_at_load(fz[0]) * fz[0] + _mu_at_load(fz[1]) * fz[1]) * grip_f
	var cap_r: float = (_mu_at_load(fz[2]) * fz[2] + _mu_at_load(fz[3]) * fz[3]) * grip_r

	# Lenkung, kaputte Aufhängung zieht leicht zur Seite
	var delta: float = in_steer * max_lock + damage.suspension * 0.01

	# Schräglaufwinkel, unter 8 m/s gedämpft, sonst wird das System steif
	var vxe: float = max(absf(vx), 8.0)
	var alpha_f: float = delta - atan2(vy + a * r, vxe)
	var alpha_r := -atan2(vy - b * r, vxe)
	front_slip = alpha_f
	rear_slip = alpha_r

	# --- Längskräfte
	rpm = max(_rpm_for(gear, v_fwd), rpm_idle)
	var drive := 0.0
	if _shift_timer <= 0.0 and rpm < rpm_max:
		var p_ice: float = ice_power * _power_curve(rpm) * (1.0 - 0.6 * damage.engine)
		var omega_e: float = max(rpm, 6000.0) * TAU / 60.0
		var torque: float = p_ice / omega_e
		drive = torque * _gear_ratio(gear) * dt_eff / wheel_r * in_throttle

	# ERS Einsatz je nach Modus
	deploying = 0.0
	var harvesting := 0.0
	if in_throttle > 0.9 and battery > 0.0:
		var allow := 0.0
		match ers_mode:
			1:
				allow = 1.0 if v_fwd < balanced_cutoff else 0.0
			2:
				allow = 1.0
		deploying = mguk_power * allow * in_throttle
	if ers_mode == 0 and in_throttle > 0.9 and v_fwd > 50.0:
		harvesting += superclip_power
		drive -= superclip_power / max(v_fwd, 5.0)
	if deploying > 0.0:
		drive += deploying / max(v_fwd, 8.0) * dt_eff
		var used := deploying * dt
		battery = max(battery - used, 0.0)
		deployed_lap += used

	var brake_f := in_brake * brake_max * brake_bias
	var brake_r := in_brake * brake_max * (1.0 - brake_bias)
	if v_fwd < 0.3 and in_brake > 0.0:
		brake_f = 0.0
		brake_r = 0.0

	# Rekuperation über die Hinterachse, Brake by Wire gleicht das aus
	if brake_r > 0.0 and v_fwd > 5.0:
		harvesting += min(brake_r * v_fwd, harvest_brake_power)
	if harvesting > 0.0 and harvested_lap < harvest_limit:
		var gain := harvesting * dt
		battery = min(battery + gain, battery_cap)
		harvested_lap += gain

	# Fahrhilfen und Haftgrenze
	wheelspin = false
	lockup = false
	var fx_r := drive - brake_r
	var fx_f := -brake_f
	var lat_scale_f := 1.0
	var lat_scale_r := 1.0

	# Querkraft, die die Hinterachse gerade braucht. Die Traktionskontrolle
	# lässt nur so viel Antrieb durch, dass davon genug übrig bleibt.
	var fy_r_need: float = absf(_lat_force(alpha_r, fz[2], grip_r) + _lat_force(alpha_r, fz[3], grip_r))
	var fx_r_room: float = sqrt(max(cap_r * cap_r - fy_r_need * fy_r_need, 0.0))
	if assists.get("tc", true):
		fx_r = min(fx_r, max(fx_r_room * 0.95, cap_r * 0.25))
	elif fx_r > max(fx_r_room, cap_r * 0.3) * 1.02:
		# Ohne TC: Räder drehen durch, Heck verliert Seitenführung
		wheelspin = true
		fx_r = cap_r * 0.85
		lat_scale_r = 0.55
	if -fx_f > cap_f:
		if assists.get("abs", true):
			fx_f = -cap_f * 0.92
		else:
			lockup = true
			fx_f = -cap_f * 0.80
			lat_scale_f = 0.15
	if -fx_r > cap_r * 0.5:
		if assists.get("abs", true):
			# Hinten nur so viel Bremse, dass das Heck seitlich stabil bleibt
			fx_r = max(fx_r, -max(fx_r_room * 0.92, cap_r * 0.35))
		elif -fx_r > cap_r:
			lockup = true
			fx_r = -cap_r * 0.80
			lat_scale_r = 0.25

	# Reibungsellipse: was längs verbraucht wird, fehlt quer
	lat_scale_f *= sqrt(max(0.0, 1.0 - pow(fx_f / max(cap_f, 1.0), 2)))
	lat_scale_r *= sqrt(max(0.0, 1.0 - pow(fx_r / max(cap_r, 1.0), 2)))

	var fy_f: float = (_lat_force(alpha_f, fz[0], grip_f) + _lat_force(alpha_f, fz[1], grip_f)) * lat_scale_f
	var fy_r: float = (_lat_force(alpha_r, fz[2], grip_r) + _lat_force(alpha_r, fz[3], grip_r)) * lat_scale_r

	# --- Bewegungsgleichungen (Einspurmodell mit 4 Radlasten)
	var cd := cos(delta)
	var sd := sin(delta)
	var roll_res := 0.012 * m * G * signf(vx)
	var f_x: float = fx_r + fx_f * cd - fy_f * sd - drag - roll_res
	var f_y := fy_r + fx_f * sd + fy_f * cd
	var m_z := a * (fx_f * sd + fy_f * cd) - b * fy_r

	var ax: float = f_x / m
	var ay := f_y / m
	vx += (ax + vy * r) * dt
	vy += (ay - vx * r) * dt
	r += m_z / iz * dt
	if vx < 0.0 and in_throttle < 0.05:
		vx = 0.0
	if vx < 1.0:
		# Stillstand: Querbewegung und Drehen ausklingen lassen
		vy *= 0.9
		r *= 0.9

	psi = wrapf(psi + r * dt, -PI, PI)
	pos += velocity_world() * dt

	var k := clampf(dt * 25.0, 0.0, 1.0)
	ax_f = lerpf(ax_f, ax, k)
	ay_f = lerpf(ay_f, ay, k)
	long_g = ax_f / G
	lat_g = ay_f / G

	# --- Reifen Temperatur und Verschleiß aus Rutschleistung
	var c: Dictionary = compounds.get(compound, {"heat": 1.0, "wear_per_mj": 0.001})
	var p_slip_f: float = absf(fy_f) * absf(sin(alpha_f)) * v_fwd + absf(fx_f) * 0.03 * v_fwd
	var p_slip_r: float = absf(fy_r) * absf(sin(alpha_r)) * v_fwd + absf(fx_r) * 0.03 * v_fwd
	if wheelspin:
		p_slip_r += absf(fx_r) * 8.0
	if lockup:
		p_slip_f += absf(fx_f) * 8.0
	var slips := [p_slip_f, p_slip_r]
	var axle_heat := [1.45, 1.0]  # Vorderreifen sind schmaler, werden pro Watt schneller warm
	for i in 2:
		var press_heat := clampf(1.0 - 0.05 * float(pressure_delta[i]), 0.8, 1.25)
		var heat: float = slips[i] * 0.00011 * float(c.heat) * axle_heat[i] * press_heat
		var cool: float = (tire_temp[i] - 30.0) * (0.012 + v_fwd * 0.00035)
		tire_temp[i] += (heat - cool) * dt
		tire_wear[i] = min(tire_wear[i] + slips[i] * dt / 1.0e6 * float(c.wear_per_mj) * press_heat, 1.0)

	fuel = max(fuel - fuel_burn * in_throttle * dt, 0.0)

	# --- Force Feedback: Rückstellmoment der Vorderreifen.
	# Der Nachlauf schrumpft, wenn der Reifen rutscht. Darum wird das Lenkrad
	# leicht, kurz bevor die Front schiebt. Das ist das Gefühl, das man will.
	var trail: float = trail0 * max(0.0, 1.0 - absf(alpha_f) / 0.16)
	var mz: float = fy_f * trail + fz_f * 0.0009 * delta * 10.0
	var rumble := 0.0
	if on_kerb and v_fwd > 5.0:
		rumble = sin(Time.get_ticks_msec() * 0.25) * 0.12
	# Positiv = Lenkrad wird nach links gedrückt. Rückstellung wirkt gegen den Einschlag.
	ffb = clampf(-mz / (ffb_max * 100.0) + rumble, -1.0, 1.0)


## Aufprall mit Normalgeschwindigkeit in m/s. Ort: "front", "rear", "side".
func apply_impact(normal_speed: float, where: String, damage_scale: float = 1.0) -> void:
	if damage_scale <= 0.0:
		return
	var sev := clampf((normal_speed - 2.0) / 25.0, 0.0, 1.0) * damage_scale
	if sev <= 0.0:
		return
	match where:
		"front":
			damage.front_wing = min(damage.front_wing + sev * 1.2, 1.0)
			damage.suspension = min(damage.suspension + sev * 0.25, 1.0)
		"rear":
			damage.rear_wing = min(damage.rear_wing + sev * 1.0, 1.0)
			damage.gearbox = min(damage.gearbox + sev * 0.3, 1.0)
		_:
			damage.floor = min(damage.floor + sev * 0.6, 1.0)
			damage.suspension = min(damage.suspension + sev * 0.5, 1.0)
	if damage.suspension >= 1.0 or normal_speed > 45.0 * max(damage_scale, 0.01):
		retired = true
		ghost_t = 1.0e9   # Ausgefallene Autos werden abgeschleppt, keine Hindernisse
