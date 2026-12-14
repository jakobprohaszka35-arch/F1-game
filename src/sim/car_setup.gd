class_name CarSetup
extends RefCounted
## Fahrzeug Setup: Flügel, Bremsbalance, Reifendruck, Übersetzung.
## Wirkt auf eine fertig konfigurierte CarSim (Teamwerte schon drin).
## Ein Differenzial fehlt noch, weil das Fahrmodell keine einzelnen
## Hinterräder rechnet (kommt mit Fahrphysik 2.0, siehe docs/ROADMAP.md).

const LIMITS := {
	"front_wing": [1, 11, 1], "rear_wing": [1, 11, 1],
	"brake_bias": [50.0, 65.0, 0.5],
	"pressure_f": [21.0, 26.0, 0.1], "pressure_r": [19.5, 24.5, 0.1],
	"final_drive": [4.6, 5.4, 0.05],
}
## Druck mit dem meisten Grip bei normaler Temperatur (psi)
const P_OPT_F := 23.0
const P_OPT_R := 21.5

var front_wing := 6
var rear_wing := 6
var brake_bias := 57.0
var pressure_f := 23.0
var pressure_r := 21.5
var final_drive := 5.0


static func from_dict(d: Dictionary) -> CarSetup:
	var s := CarSetup.new()
	for k in LIMITS:
		if d.has(k):
			var lim: Array = LIMITS[k]
			s.set(k, clampf(float(d[k]), lim[0], lim[1]))
	return s


func to_dict() -> Dictionary:
	var d := {}
	for k in LIMITS:
		d[k] = get(k)
	return d


func apply(car: CarSim) -> void:
	var fw := float(front_wing) - 6.0
	var rw := float(rear_wing) - 6.0
	# Abtrieb vorne und hinten getrennt, daraus Gesamtabtrieb und Balance
	var cf := car.cla * car.aero_bal * (1.0 + 0.045 * fw)
	var cr := car.cla * (1.0 - car.aero_bal) * (1.0 + 0.045 * rw)
	car.cla = cf + cr
	car.aero_bal = cf / (cf + cr)
	# Der Heckflügel kostet mehr Luftwiderstand, im Geradeausmodus ist er flach
	car.cda *= 1.0 + 0.012 * fw + 0.028 * rw
	car.cda_low *= 1.0 + 0.010 * fw + 0.008 * rw
	car.brake_bias = brake_bias / 100.0
	car.final_drive = final_drive
	car.pressure_delta = [pressure_f - P_OPT_F, pressure_r - P_OPT_R]


## Kurze Wirkung relativ zum Standard Setup, für das Setup Menü
func summary(base: CarSim) -> Dictionary:
	var c := CarSim.new()
	c.cla = base.cla
	c.cda = base.cda
	c.cda_low = base.cda_low
	c.aero_bal = base.aero_bal
	c.ice_power = base.ice_power
	c.mguk_power = base.mguk_power
	c.gears = base.gears
	c.rpm_max = base.rpm_max
	c.wheel_r = base.wheel_r
	apply(c)
	return {
		"downforce_pct": (c.cla / base.cla - 1.0) * 100.0,
		"drag_pct": (c.cda / base.cda - 1.0) * 100.0,
		"balance_front_pct": c.aero_bal * 100.0,
		"vmax_kmh": vmax_estimate(c) * 3.6,
	}


## Höchstgeschwindigkeit: Antrieb gleich Luftwiderstand. Die MGU-K zählt nur
## zu einem Viertel, weil Balanced ab 300 km/h abregelt und die Batterie
## auf einer langen Geraden nicht reicht. Dazu das Limit im letzten Gang.
## Abgeglichen mit dem Fahrtest in tests/run_tests.gd (rund 300 km/h).
static func vmax_estimate(c: CarSim) -> float:
	var p := (c.ice_power + 0.25 * c.mguk_power) * c.dt_eff
	var v_drag := pow(p / (0.5 * c.rho * c.cda), 1.0 / 3.0)
	var top_ratio: float = float(c.gears[-1]) * c.final_drive if c.gears.size() > 0 else 5.6
	var v_gear := c.rpm_max / 60.0 * TAU * c.wheel_r / top_ratio
	return minf(v_drag, v_gear)
