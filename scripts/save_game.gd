class_name SaveGame
extends RefCounted
## Single-slot autosave (docs/DESIGN.md → Persistence). Thanks to determinism the
## save is tiny: seed, progress, jobs as (block, lot) ints, player position.

const PATH := "user://save.json"
const VERSION := 1


static func capture(world_seed: int, progress: Progress, jobs: Array[Job], player_pos: Vector2) -> Dictionary:
	var job_dicts: Array = []
	for j in jobs:
		job_dicts.append(j.to_dict())
	return {
		"version": VERSION,
		"generator_version": CityGenerator.VERSION,
		"seed": world_seed,
		"progress": progress.to_dict(),
		"jobs": job_dicts,
		"player": [player_pos.x, player_pos.y],
	}


static func write(data: Dictionary, path := PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("Could not write save %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(JSON.stringify(data, "\t"))
	return true


## Parsed save, or {} if missing, unreadable, or from an incompatible save VERSION.
static func read(path := PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()  # instance parse: no engine error spam on corrupt files
	var parsed: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if not parsed is Dictionary or int(parsed.get("version", -1)) != VERSION or not parsed.has("seed"):
		push_warning("Ignoring unreadable or incompatible save at %s" % path)
		return {}
	return parsed


static func erase(path := PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## True if the city layout this save was made with matches the current generator.
## If not, the seed still makes a valid city, but saved targets and position may not be.
static func layout_matches(data: Dictionary) -> bool:
	return int(data.get("generator_version", -1)) == CityGenerator.VERSION


static func progress_from(data: Dictionary) -> Progress:
	var d: Variant = data.get("progress", {})
	return Progress.from_dict(d if d is Dictionary else {})


static func player_pos_from(data: Dictionary) -> Variant:
	var p: Variant = data.get("player")
	if p is Array and p.size() == 2:
		return Vector2(float(p[0]), float(p[1]))
	return null


## Jobs whose targets are still valid for `gen`; invalid ones are dropped.
static func jobs_from(data: Dictionary, gen: CityGenerator) -> Array[Job]:
	var out: Array[Job] = []
	var list: Variant = data.get("jobs", [])
	if not list is Array:
		return out
	for d in list:
		if not d is Dictionary:
			continue
		var j := Job.from_dict(d)
		if j == null or not JobFactory.is_valid_target(gen, j.pickup_block, j.pickup_lot) \
				or not JobFactory.is_valid_target(gen, j.dropoff_block, j.dropoff_lot):
			continue
		JobFactory.resolve(j, gen)
		out.append(j)
	return out
