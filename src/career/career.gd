extends Node
## Karriere Zustand (Autoload "Career"). Hält Teams, Fahrer, Kalender,
## Wertung und Entwicklung. Alles ist reines JSON, damit der Editor und
## spätere Mods einfach dieselben Daten anfassen.

const SAVE_PATH := "user://career/save.json"

var active := false
var season := 1
var round := 0
var calendar: Array = []
var points_table: Array = []
var rules: Dictionary = {}
var parts: Dictionary = {}
var teams: Array = []
var drivers: Array = []
var player_driver_id := ""
var history: Array = []       # Rennergebnisse der Saison
var projects: Array = []      # laufende Entwicklungsprojekte
var news: Array = []          # kurze Meldungen für den Karriere Hub
var quali: Dictionary = {}    # {"round": n, "results": [{driver, time}]} des aktuellen Rennens
var setups: Dictionary = {}   # Strecke -> Setup des Spielers (CarSetup.to_dict)
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	load_from(SAVE_PATH)


# ------------------------------------------------------------ Laden, Speichern

func _load_defaults() -> void:
	var t := _read_json("teams.json")
	var d := _read_json("drivers.json")
	var s := _read_json("season.json")
	var dev := _read_json("development.json")
	teams = t.get("teams", []).duplicate(true)
	drivers = d.get("drivers", []).duplicate(true)
	rules = s
	calendar = s.get("calendar", []).duplicate()
	points_table = s.get("points", [25, 18, 15, 12, 10, 8, 6, 4, 2, 1])
	parts = dev.get("parts", {})


## Mods: liegt eine Datei gleichen Namens in user://mods, gewinnt die.
## So kann man Namen, Teams und Ratings tauschen, ohne das Spiel anzufassen.
func _read_json(file: String) -> Dictionary:
	var mod := "user://mods/" + file
	if FileAccess.file_exists(mod):
		return CarSim.load_json(mod)
	return CarSim.load_json("res://data/" + file)


func new_career(player_name: String = "Spieler", team_id: String = "tidewater") -> void:
	_load_defaults()
	season = 1
	round = 0
	history.clear()
	projects.clear()
	news.clear()
	setups.clear()
	quali.clear()
	for tm in teams:
		tm["points"] = 0
		tm["budget_left_m"] = float(tm.get("budget_m", 140))
		tm["wt_hours_left"] = float(rules.get("wind_tunnel_base_hours", 320)) * 1.0
		tm["upgrades"] = []
	for d in drivers:
		d["points"] = 0
		d["is_player"] = false
	# Spieler übernimmt das zweite Cockpit des gewählten Teams
	var seat := []
	for d in drivers:
		if d.team == team_id:
			seat.append(d)
	if seat.size() > 0:
		var pd: Dictionary = seat[seat.size() - 1]
		pd.name = player_name
		pd.nation = "AUT"
		pd.is_player = true
		player_driver_id = pd.id
	active = true
	news.append("Willkommen bei %s. Saison %d startet." % [team_by_id(team_id).get("name", "?"), season])


func save_to(path: String = SAVE_PATH) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var data := {
		"version": ProjectSettings.get_setting("application/config/version", "0.0.0"),
		"season": season, "round": round, "calendar": calendar, "points_table": points_table,
		"rules": rules, "parts": parts, "teams": teams, "drivers": drivers,
		"player_driver_id": player_driver_id, "history": history, "projects": projects, "news": news,
		"setups": setups, "quali": quali,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func load_from(path: String = SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var d := CarSim.load_json(path)
	if d.is_empty():
		return false
	season = int(d.season)
	round = int(d.round)
	calendar = d.calendar
	points_table = d.points_table
	rules = d.rules
	parts = d.parts
	teams = d.teams
	drivers = d.drivers
	player_driver_id = d.player_driver_id
	history = d.history
	projects = d.projects
	news = d.get("news", [])
	setups = d.get("setups", {})
	quali = d.get("quali", {})
	active = true
	return true


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


# ------------------------------------------------------------ Abfragen

func team_by_id(id: String) -> Dictionary:
	for t in teams:
		if t.id == id:
			return t
	return {}


func driver_by_id(id: String) -> Dictionary:
	for d in drivers:
		if d.id == id:
			return d
	return {}


func player_driver() -> Dictionary:
	return driver_by_id(player_driver_id)


func player_team() -> Dictionary:
	return team_by_id(player_driver().get("team", ""))


func current_track_id() -> String:
	return calendar[round % calendar.size()] if calendar.size() > 0 else "inntalring"


func season_over() -> bool:
	return round >= calendar.size()


func driver_standings() -> Array:
	var arr := drivers.duplicate()
	arr.sort_custom(func(x, y): return int(x.points) > int(y.points))
	return arr


func team_standings() -> Array:
	var arr := teams.duplicate()
	arr.sort_custom(func(x, y): return int(x.points) > int(y.points))
	return arr


func team_position(id: String) -> int:
	var st := team_standings()
	for i in st.size():
		if st[i].id == id:
			return i
	return st.size() - 1


# ------------------------------------------------------------ Rennen

## results: Liste in Zielreihenfolge, je {"driver": id, "finished": bool, "best_lap": s}
func apply_race_result(results: Array) -> void:
	var entry := {"round": round, "track": current_track_id(), "results": results}
	for i in results.size():
		var r: Dictionary = results[i]
		if not r.get("finished", true):
			continue
		if i < points_table.size():
			var d := driver_by_id(r.driver)
			d.points = int(d.points) + int(points_table[i])
			var t := team_by_id(d.team)
			t.points = int(t.points) + int(points_table[i])
	history.append(entry)
	_develop_drivers(results)
	round += 1
	# Zwischen den Rennen läuft die Fabrik weiter
	for w in int(rules.get("weeks_between_races", 2)):
		advance_development()
	_refresh_allowances()
	if season_over():
		news.append("Saison %d beendet. Weltmeister: %s" % [season, driver_standings()[0].name])
	if self.is_inside_tree():
		save_to()


func _develop_drivers(results: Array) -> void:
	# Junge Fahrer wachsen Richtung Potenzial, ältere bauen langsam ab.
	# Gute Ergebnisse geben einen kleinen Extraschub.
	for i in results.size():
		var d := driver_by_id(results[i].driver)
		if d.is_empty():
			continue
		var age := int(d.age)
		var pot := float(d.potential)
		var form := 0.15 if i < 5 else 0.0
		for key in ["pace", "racecraft", "consistency", "tyre_mgmt", "wet"]:
			var v := float(d[key])
			if age <= 28 and v < pot:
				v += _rng.randf_range(0.05, 0.35) + form
			elif age >= 33:
				v -= _rng.randf_range(0.0, 0.2)
			d[key] = snappedf(clampf(v, 30.0, 99.0), 0.1)


# ------------------------------------------------------------ Entwicklung

func _refresh_allowances() -> void:
	var atr: Array = rules.get("atr_by_position", [])
	var base := float(rules.get("wind_tunnel_base_hours", 320))
	for t in teams:
		var p := team_position(t.id)
		var f: float = atr[p] if p < atr.size() else 1.0
		t.wt_hours_left = base * f


func project_for(team_id: String) -> Dictionary:
	for p in projects:
		if p.team == team_id:
			return p
	return {}


## Ein Projekt pro Team gleichzeitig, wie eine Designabteilung mit
## begrenzter Kapazität. Kosten gehen gegen die Budgetgrenze, Windkanal
## Stunden hängen vom WM Platz ab (schlechtere Teams bekommen mehr).
func start_project(team_id: String, part_id: String) -> bool:
	var t := team_by_id(team_id)
	if t.is_empty() or not parts.has(part_id) or not project_for(team_id).is_empty():
		return false
	var p: Dictionary = parts[part_id]
	if float(t.budget_left_m) < float(p.cost_m) or float(t.wt_hours_left) < float(p.wt_hours):
		return false
	t.budget_left_m = float(t.budget_left_m) - float(p.cost_m)
	t.wt_hours_left = float(t.wt_hours_left) - float(p.wt_hours)
	var speed := 0.8 + 0.1 * float(t.facilities.get("factory", 3))
	projects.append({"team": team_id, "part": part_id, "weeks_left": float(p.weeks) / speed})
	return true


func advance_development() -> void:
	var done := []
	for pr in projects:
		pr.weeks_left = float(pr.weeks_left) - 1.0
		if pr.weeks_left <= 0.0:
			done.append(pr)
	for pr in done:
		projects.erase(pr)
		var t := team_by_id(pr.team)
		var p: Dictionary = parts[pr.part]
		var cfd := float(t.facilities.get("cfd", 3))
		var gain := _rng.randf_range(float(p.gain_min), float(p.gain_max)) * (0.85 + 0.05 * cfd)
		var key: String = p.rating
		t.car[key] = snappedf(min(float(t.car[key]) + gain, 99.0), 0.1)
		t.upgrades.append({"part": pr.part, "gain": snappedf(gain, 0.01), "round": round})
		if t.id == player_team().get("id", ""):
			news.append("%s fertig: %s +%.1f" % [p.name, key, gain])
	# KI Teams starten selbst Projekte, bevorzugt Aero
	for t in teams:
		if t.id == player_team().get("id", "") or not project_for(t.id).is_empty():
			continue
		var choices := ["floor", "front_wing", "rear_wing", "sidepods", "suspension", "gearbox"]
		var pick: String = choices[_rng.randi() % choices.size()]
		start_project(t.id, pick)


func setup_for(track_id: String) -> CarSetup:
	return CarSetup.from_dict(setups.get(track_id, {}))


func store_setup(track_id: String, s: CarSetup) -> void:
	setups[track_id] = s.to_dict()


## Qualifying Ergebnis für das aktuelle Rennen, leer wenn noch keins gefahren
func quali_results() -> Array:
	if int(quali.get("round", -1)) == round and quali.get("season", season) == season:
		return quali.get("results", [])
	return []


## Qualifying (simuliert, optional mit gefahrener Zeit des Spielers) speichern
func run_quali(player_time := 0.0) -> Array:
	var tr := Track.load_from("res://data/tracks/%s.json" % current_track_id())
	var diff := float(Settings.data.ai_difficulty) / 100.0
	var res := Weekend.simulate_quali(tr, drivers, team_by_id, diff, _rng, player_driver_id, player_time)
	# Der Spieler ohne gefahrene Zeit bekommt die simulierte (wie "Qualifying simulieren")
	quali = {"round": round, "season": season, "results": res}
	var pos := 1
	for r in res:
		if r.driver == player_driver_id:
			news.append("Qualifying %s: Startplatz %d für %s" % [tr.name, pos, player_driver().get("name", "?")])
		pos += 1
	if is_inside_tree():
		save_to()
	return res
