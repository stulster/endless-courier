extends Node2D
## Root scene glue: game start (load or new), autosave, which UI is open, HUD and toasts.

const TOAST_SECONDS := 3.0

## Tests/probes can point this elsewhere before the scene enters the tree.
@export var save_path := SaveGame.PATH

var _toast := ""
var _toast_until := 0.0

@onready var world: CityWorld = $World
@onready var player: Node2D = $Player
@onready var jobs: JobManager = $Jobs
@onready var hud: Label = $HUD/Label
@onready var map: CityMap = $MapLayer/Map
@onready var phone: Phone = $PhoneLayer/Phone


func _ready() -> void:
	map.toggled.connect(_on_ui_toggled.unbind(1))
	phone.toggled.connect(_on_ui_toggled.unbind(1))
	phone.new_game_requested.connect(func() -> void:
		phone.close()
		new_game()
		_show_toast("Welcome to a new city!"))
	jobs.changed.connect(save)
	jobs.purchased.connect(func(item: Progress.Item) -> void:
		_apply_progress()
		if item == Progress.Item.BIKE:
			player.riding = true
		_show_toast("Bought! $%d left" % jobs.progress.money))
	jobs.accepted.connect(func(j: Job) -> void:
		_show_toast("Accepted: pick up in %s (M for map)" % _district_name(j.pickup_district)))
	jobs.picked_up.connect(func(j: Job) -> void:
		_show_toast("Picked up! Deliver to %s" % _district_name(j.dropoff_district)))
	jobs.delivered.connect(func(j: Job, pay: int) -> void:
		_show_toast("Delivered! +$%d%s" % [pay, " (late)" if j.is_late() else ""]))

	var data := SaveGame.read(save_path)
	if data.is_empty():
		new_game()
	else:
		load_game(data)


func new_game() -> void:
	world.regenerate(0)
	jobs.restore(Progress.new(), [] as Array[Job])
	_apply_progress()
	save()


func load_game(data: Dictionary) -> void:
	var same_layout := SaveGame.layout_matches(data)
	world.regenerate(int(data["seed"]), SaveGame.player_pos_from(data) if same_layout else null)
	var restored: Array[Job] = SaveGame.jobs_from(data, world.generator) if same_layout else [] as Array[Job]
	jobs.restore(SaveGame.progress_from(data), restored)
	_apply_progress()
	if not same_layout:
		_show_toast("The city was rebuilt by a game update; active jobs were cancelled.")


func save() -> void:
	SaveGame.write(SaveGame.capture(world.world_seed, jobs.progress, jobs.jobs, player.global_position), save_path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
		save()


func _apply_progress() -> void:
	player.walk_multiplier = jobs.progress.walk_speed_multiplier()
	player.has_bike = jobs.progress.bike


func _on_ui_toggled() -> void:
	var ui_open := map.visible or phone.visible
	player.controls_enabled = not ui_open
	jobs.interact_enabled = not ui_open


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("map"):
		_toggle(map)
	elif event.is_action_pressed("phone"):
		_toggle(phone)
	elif event.is_action_pressed("ui_cancel"):
		if map.visible:
			map.close()
		elif phone.visible:
			phone.close()
	elif map.visible and event.is_action_pressed("map_recenter"):
		map.recenter()
	elif not (map.visible or phone.visible) and event.is_action_pressed("bike"):
		if player.has_bike:
			player.toggle_bike()
		else:
			_show_toast("No bike yet; the phone shop sells one.")


## Opens `ui` exclusively, or closes it if it's already open.
func _toggle(ui: Control) -> void:
	if ui.visible:
		ui.close()
		return
	for other: Control in [map, phone]:
		if other != ui and other.visible:
			other.close()
	ui.open()


func _process(_delta: float) -> void:
	var p := player.global_position
	var lines: PackedStringArray = ["$%d   Bag %d/%d%s" % [
		jobs.progress.money, jobs.jobs.size(), jobs.progress.bag_capacity(),
		"   On bike" if player.riding else ""]]
	if jobs.jobs.is_empty():
		lines.append("No job: press P for offers")
	var reach := jobs.job_in_reach()
	for j in jobs.jobs:
		lines.append(_job_line(j, j == reach))
	lines.append(_toast if Time.get_ticks_msec() / 1000.0 < _toast_until else "")
	lines.append("")
	lines.append("%s   Chunk %s   FPS %d" % [
		_district_name(world.generator.district_at(p)), CityGenerator.world_to_chunk(p), Engine.get_frames_per_second()])
	if not (map.visible or phone.visible):
		lines.append("WASD move · E pick up/deliver · P phone · M map · B bike · Wheel zoom")
	hud.text = "\n".join(lines)


func _job_line(j: Job, in_reach: bool) -> String:
	var verb := "Pick up at" if j.stage == Job.Stage.TO_PICKUP else "Deliver to"
	var clock: String
	if j.is_late():
		clock = "LATE %s · pays $%d" % [_fmt_time(-j.time_left()), j.current_pay()]
	else:
		clock = "%s left · pays $%d" % [_fmt_time(j.time_left()), j.current_pay()]
	return "%s %s   %s%s" % [verb, _district_name(j.current_district()), clock, "   [E]" if in_reach else ""]


func _show_toast(text: String) -> void:
	_toast = text
	_toast_until = Time.get_ticks_msec() / 1000.0 + TOAST_SECONDS


static func _fmt_time(seconds: float) -> String:
	var s := ceili(seconds)
	return "%d:%02d" % [s / 60, s % 60]


static func _district_name(d: CityGenerator.District) -> String:
	return String(CityGenerator.District.keys()[d]).capitalize()
