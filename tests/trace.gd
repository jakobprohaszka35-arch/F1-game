extends SceneTree
## Zeichnet eine KI Runde auf (Position, Tempo, Profil) nach user://trace.json, zum Debuggen von KI und Ideallinie.
## godot --headless --path . --script res://tests/trace.gd -- porto_celeste
func _initialize():
	var tid := "inntalring"
	for a in OS.get_cmdline_user_args(): tid = a
	var tr := Track.load_from("res://data/tracks/%s.json" % tid)
	var c := CarSim.new()
	var g := tr.grid_slot(0)
	c.pos = g.pos; c.psi = g.psi
	var ai := AIDriver.new(c, tr, {"pace": 100, "consistency": 100})
	var idx := 0
	var out := {"center": [], "line": [], "prof": [], "car": [], "w": tr.width}
	for i in tr.count():
		out.center.append([tr.center[i].x, tr.center[i].y]); out.line.append([tr.line[i].x, tr.line[i].y]); out.prof.append(ai.profile[i]*3.6)
	for k in int(130.0*240):
		ai.update(1.0/240, [c]); c.step(1.0/240)
		idx = tr.nearest(c.pos, idx)
		if k % 24 == 0:
			out.car.append([c.pos.x, c.pos.y, c.speed()*3.6, ai.profile[idx]*3.6, c.in_steer, c.front_slip, c.rear_slip, idx, tr.lateral(c.pos, idx)])
		if absf(tr.lateral(c.pos, idx)) > 8:
			print("OFF k=%d idx=%d" % [k, idx]); break
	var f := FileAccess.open("user://trace.json", FileAccess.WRITE); f.store_string(JSON.stringify(out)); f.close()
	print(ProjectSettings.globalize_path("user://trace.json"))
	quit()
