extends SceneTree
## Kreisfahrt Test: misst, wie viel vom theoretischen Grip das Auto bei
## verschiedenen Tempi schafft. Ergebnis fließt in Track.grip_factor().
## godot --headless --path . --script res://tests/skidpad.gd
func _initialize():
	for kmh in [80, 120, 160, 200, 250, 290]:
		var best := 0.0
		var best_s := 0.0
		for si in range(2, 80):
			var c := CarSim.new()
			c.vx = kmh/3.6; c.gear = 5
			var steer: float = si * 0.0125
			var lat := 0.0
			for k in int(4.0*240):
				c.in_steer = steer
				# Geschwindigkeit halten
				var e: float = kmh/3.6 - c.speed()
				c.in_throttle = clampf(0.3 + e*0.5, 0, 1); c.in_brake = clampf(-e*0.3, 0, 1)
				c.step(1.0/240)
				if k > 600:
					var vv: float = c.speed()
					var th: float = c.tmu*(9.81 + 0.5*1.225*c.cla*vv*vv/c.mass())/9.81
					lat = max(lat, absf(c.lat_g)/th)
			if lat > best: best = lat; best_s = steer
		var c2 := CarSim.new()
		var v: float = kmh/3.6
		var theo: float = c2.tmu*(9.81 + 0.5*1.225*c2.cla*v*v/c2.mass())/9.81
		print("%d km/h: bester Faktor %.2f bei steer %.2f" % [kmh, best, best_s])
	quit()
