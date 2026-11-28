class_name JobFactory
extends RefCounted
## Picks job targets around a position.
##
## Which target gets picked depends on the caller's RNG (jobs needn't be
## reproducible), but each picked target is a deterministic (block, lot) for
## the world seed, so it can be saved and resolved later.

const MAX_TRIES := 32


## `pickup_districts` is a preference: if no such block is found nearby, any
## district is used. Returns null if no valid target was found (in practice: never).
static func make_job(gen: CityGenerator, from: Vector2, pickup_range: Vector2,
		dropoff_range: Vector2, rng: RandomNumberGenerator, pickup_districts: Array = []) -> Job:
	var pickup := find_target(gen, from, pickup_range, rng, null, pickup_districts)
	if pickup.is_empty() and not pickup_districts.is_empty():
		pickup = find_target(gen, from, pickup_range, rng)
	if pickup.is_empty():
		return null
	var dropoff := find_target(gen, pickup["center"], dropoff_range, rng, pickup["block"])
	if dropoff.is_empty():
		return null
	var job := Job.new()
	job.pickup_block = pickup["block"]
	job.pickup_lot = pickup["lot"]
	job.dropoff_block = dropoff["block"]
	job.dropoff_lot = dropoff["lot"]
	resolve(job, gen)
	price(job, from)
	return job


## (Re)computes route length, deadline and pay as if accepted at `from`.
static func price(job: Job, from: Vector2) -> void:
	var a := job.pickup_zone.get_center()
	job.route_length = from.distance_to(a) + a.distance_to(job.dropoff_zone.get_center())
	job.time_limit = Job.deadline_for(job.route_length)
	job.base_pay = Job.pay_for(job.route_length, job.pickup_district != job.dropoff_district)


## Recomputes a job's derived fields from its (block, lot) ints.
static func resolve(job: Job, gen: CityGenerator) -> void:
	var pb := gen.generate_block(job.pickup_block)
	job.pickup_zone = CityGenerator.drop_zone(pb, job.pickup_lot)
	job.pickup_building = _building_rect(pb, job.pickup_lot)
	job.pickup_district = pb.district
	var db := gen.generate_block(job.dropoff_block)
	job.dropoff_zone = CityGenerator.drop_zone(db, job.dropoff_lot)
	job.dropoff_building = _building_rect(db, job.dropoff_lot)
	job.dropoff_district = db.district


## True if (block, lot) is currently an eligible target (e.g. still valid after loading a save).
static func is_valid_target(gen: CityGenerator, block: Vector2i, lot: int) -> bool:
	return lot in CityGenerator.street_lots(gen.generate_block(block))


## A random street-facing lot roughly `dist_range` (min, max px) from `around`,
## optionally restricted to blocks in `districts`.
## Returns {block: Vector2i, lot: int, center: Vector2} or {} on failure.
static func find_target(gen: CityGenerator, around: Vector2, dist_range: Vector2,
		rng: RandomNumberGenerator, exclude_block: Variant = null, districts: Array = []) -> Dictionary:
	for t in MAX_TRIES:
		var p := around + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(dist_range.x, dist_range.y)
		var idx := gen.block_index_at(p)
		if exclude_block != null and idx == exclude_block:
			continue
		if not districts.is_empty() and gen.block_district(idx) not in districts:
			continue
		var b := gen.generate_block(idx)
		var lots := CityGenerator.street_lots(b)
		if lots.is_empty():
			continue
		var lot := lots[rng.randi() % lots.size()]
		return {"block": idx, "lot": lot, "center": CityGenerator.drop_zone(b, lot).get_center()}
	return {}


static func _building_rect(b: CityGenerator.Block, lot_index: int) -> Rect2:
	for bld in b.buildings:
		if bld.lot_index == lot_index:
			return bld.rect
	return b.lots[lot_index]
