extends Control
## Ergebnisliste nach einem Rennen.

var main: Node
var results: Array = []
var simulated := false
var quali := false


func setup(m: Node, args: Dictionary) -> void:
	main = m
	results = args.get("results", [])
	simulated = args.get("simulated", false)
	quali = args.get("quali", false)


func _ready() -> void:
	var v := UI.screen(self)
	v.add_child(UI.title(("Qualifying" if quali else "Ergebnis") + (" (simuliert)" if simulated else "")))
	var p := UI.panel(v)
	var s := UI.scroll(p)
	var pts: Array = Career.points_table
	for i in results.size():
		var r: Dictionary = results[i]
		var d := Career.driver_by_id(r.driver)
		var t := Career.team_by_id(d.get("team", ""))
		var extra := ""
		if not r.get("finished", true):
			extra = "Ausfall"
		elif r.has("time"):
			extra = UI.fmt_time(r.time) + "   Beste " + UI.fmt_time(r.get("best_lap", 0.0))
			if int(r.get("stops", 0)) > 0:
				extra += "   %d Stopp" % int(r.stops)
			if float(r.get("penalty", 0.0)) > 0.0:
				extra += "   +%d s Strafe" % int(r.penalty)
		var pt := "+%d" % pts[i] if i < pts.size() and r.get("finished", true) and not quali else ""
		if quali:
			var gap: float = r.time - results[0].time
			extra = (UI.fmt_time(r.time) if r.time < 9000.0 else "keine Zeit") + ("" if i == 0 else "   +%.3f" % gap)
		var c := UI.ACCENT if d.get("is_player", false) else UI.TEXT
		s.add_child(UI.label("%2d.  %-22s %-22s %-28s %s" % [i + 1, d.get("name", "?"), t.get("name", ""), extra, pt], 17, c))
	v.add_child(UI.button("Weiter", func(): main.go("hub" if Career.active else "menu")))
