extends Node
## Auto Update über GitHub Releases (Autoload "Updater").
## Ablauf: beim Start die neueste Release abfragen, Version vergleichen,
## auf Wunsch den Installer laden, starten und das Spiel beenden.
## Der Installer (Inno Setup) ersetzt dann die alte Version.

signal update_available(version: String, notes: String)
signal download_progress(ratio: float)
signal update_failed(reason: String)

const REPO := "jakobprohaszka35-arch/F1-game"
const API := "https://api.github.com/repos/%s/releases/latest"
const INSTALLER_SUFFIX := "-setup.exe"

var latest_version := ""
var latest_notes := ""
var installer_url := ""
var _http: HTTPRequest
var _dl: HTTPRequest
var _dl_path := ""


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 10.0
	add_child(_http)
	_http.request_completed.connect(_on_release_info)
	# Im Editor und in Tests nicht nachfragen
	if OS.has_feature("editor") or OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	if Settings.data.get("check_updates", true):
		check()


func current_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


func check() -> void:
	var headers := ["User-Agent: ApexKarriere-Updater", "Accept: application/vnd.github+json"]
	_http.request(API % REPO, headers)


func _on_release_info(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return  # Offline oder noch keine Release, kein Drama
	var d = JSON.parse_string(body.get_string_from_utf8())
	if not d is Dictionary:
		return
	var tag: String = str(d.get("tag_name", "")).trim_prefix("v")
	for asset in d.get("assets", []):
		if str(asset.get("name", "")).ends_with(INSTALLER_SUFFIX):
			installer_url = asset.get("browser_download_url", "")
	if installer_url != "" and is_newer(tag, current_version()):
		latest_version = tag
		latest_notes = str(d.get("body", ""))
		update_available.emit(tag, latest_notes)


static func is_newer(a: String, b: String) -> bool:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in 3:
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x > y
	return false


func download_and_install() -> void:
	if installer_url == "":
		update_failed.emit("Kein Installer in der Release gefunden")
		return
	DirAccess.make_dir_recursive_absolute("user://update")
	_dl_path = "user://update/setup.exe"
	_dl = HTTPRequest.new()
	_dl.download_file = _dl_path
	add_child(_dl)
	_dl.request_completed.connect(_on_downloaded)
	_dl.request(installer_url, ["User-Agent: ApexKarriere-Updater"])
	set_process(true)


func _process(_d: float) -> void:
	if _dl and _dl.get_body_size() > 0:
		download_progress.emit(float(_dl.get_downloaded_bytes()) / _dl.get_body_size())


func _on_downloaded(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	set_process(false)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		update_failed.emit("Download fehlgeschlagen (Code %d)" % code)
		return
	var exe := ProjectSettings.globalize_path(_dl_path)
	# /SILENT zeigt nur den Fortschritt, der Installer schließt das alte Spiel selbst
	var pid := OS.create_process(exe, ["/SILENT", "/SUPPRESSMSGBOXES", "/NORESTART"])
	if pid <= 0:
		update_failed.emit("Installer konnte nicht gestartet werden")
		return
	get_tree().quit()
