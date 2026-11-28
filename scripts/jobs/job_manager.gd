class_name JobManager
extends Node
## Job offers, active jobs, progress (money + upgrades), the job clock and E-to-interact.
## Owns no UI; the phone and HUD read from it. `changed` fires on every state change
## worth autosaving (accept, pickup, delivery, purchase).

signal accepted(job: Job)
signal picked_up(job: Job)
signal delivered(job: Job, pay: int)
signal purchased(item: Progress.Item)
signal changed

## Slack (px) around the sidewalk-deep drop zone that still counts as "in it".
const INTERACT_MARGIN := 8.0
const OFFER_COUNT := 3
## Pickups are near ("a shop or office ~1–2 chunks away")...
const PICKUP_RANGE := Vector2(200, 1500)
const PICKUP_DISTRICTS := [CityGenerator.District.COMMERCIAL, CityGenerator.District.DOWNTOWN]
## ...drop-offs are short / medium / long, one offer each, for a risk-vs-reward choice.
const DROPOFF_RANGES: Array[Vector2] = [Vector2(2000, 3500), Vector2(3500, 5500), Vector2(5500, 8000)]
## Offers are regenerated when the phone is opened this far from where they were made.
const OFFER_REFRESH_DISTANCE := CityGenerator.CHUNK_SIZE

@export var world_path: NodePath
@export var player_path: NodePath

var progress := Progress.new()
var jobs: Array[Job] = []
var offers: Array[Job] = []
## False while a full-screen UI is open. The clock keeps running regardless.
var interact_enabled := true

var _world: CityWorld
var _player: Node2D
var _rng := RandomNumberGenerator.new()
var _offers_origin := Vector2.INF


func _ready() -> void:
	_world = get_node(world_path)
	_player = get_node(player_path)
	_rng.randomize()
	_world.regenerated.connect(func(_s: int) -> void:
		# Targets are only valid for the seed they were made with.
		jobs.clear()
		offers.clear())


## Replaces all state (new game or loaded save). Jobs must already be resolved.
func restore(p: Progress, restored_jobs: Array[Job]) -> void:
	progress = p
	jobs = restored_jobs
	offers.clear()


func _process(delta: float) -> void:
	# The clock never pauses, including while the map or phone is open (docs/DESIGN.md).
	for j in jobs:
		j.elapsed += delta


func _unhandled_input(event: InputEvent) -> void:
	if interact_enabled and event.is_action_pressed("interact"):
		try_interact()


func bag_full() -> bool:
	return jobs.size() >= progress.bag_capacity()


func refresh_offers(force := false) -> void:
	var here := _player.global_position
	if not force and not offers.is_empty() and here.distance_to(_offers_origin) < OFFER_REFRESH_DISTANCE:
		return
	offers.clear()
	_offers_origin = here
	for r in DROPOFF_RANGES:
		var j := JobFactory.make_job(_world.generator, here, PICKUP_RANGE, r, _rng, PICKUP_DISTRICTS)
		if j:
			offers.append(j)


func accept(index: int) -> bool:
	if bag_full() or index < 0 or index >= offers.size():
		return false
	var j := offers[index]
	offers.remove_at(index)
	JobFactory.price(j, _player.global_position)
	j.elapsed = 0.0
	jobs.append(j)
	accepted.emit(j)
	changed.emit()
	return true


func buy(item: Progress.Item) -> bool:
	if not progress.buy(item):
		return false
	purchased.emit(item)
	changed.emit()
	return true


## The job whose current target zone the player is standing in, or null.
func job_in_reach() -> Job:
	var p := _player.global_position
	for j in jobs:
		if j.current_zone().grow(INTERACT_MARGIN).has_point(p):
			return j
	return null


func try_interact() -> bool:
	var j := job_in_reach()
	if j == null:
		return false
	if j.stage == Job.Stage.TO_PICKUP:
		j.stage = Job.Stage.TO_DROPOFF
		picked_up.emit(j)
	else:
		var pay := j.current_pay()
		progress.money += pay
		j.stage = Job.Stage.DONE
		jobs.erase(j)
		delivered.emit(j, pay)
	changed.emit()
	return true
