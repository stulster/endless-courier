extends "res://tests/harness.gd"
## Job / JobFactory tests. Run: see tests/harness.gd, or tests/run_all.sh.

const Gen = preload("res://scripts/world/city_generator.gd")
const JobScript = preload("res://scripts/jobs/job.gd")
const Factory = preload("res://scripts/jobs/job_factory.gd")


func _tests() -> Array[String]:
	return [
		"test_pay_curve",
		"test_deadline_uses_base_speed",
		"test_factory_targets_valid",
		"test_resolve_from_ints",
		"test_pickup_district_preference",
		"test_price_recomputed_from_position",
		"test_job_dict_roundtrip",
	]


func test_pay_curve() -> void:
	var j := JobScript.new()
	j.time_limit = 100.0
	_check(is_equal_approx(j.pay_multiplier(0.0), 1.0), "early pay not full")
	_check(is_equal_approx(j.pay_multiplier(100.0), 1.0), "pay at deadline not full")
	var half := j.pay_multiplier(150.0)
	_check(half < 1.0 and half > JobScript.LATE_PAY_FLOOR, "half-decayed pay %.2f out of range" % half)
	_check(is_equal_approx(j.pay_multiplier(200.0), JobScript.LATE_PAY_FLOOR), "pay at full decay not at floor")
	_check(is_equal_approx(j.pay_multiplier(10000.0), JobScript.LATE_PAY_FLOOR), "pay fell below floor")


func test_deadline_uses_base_speed() -> void:
	var d := 1600.0
	_check(is_equal_approx(JobScript.deadline_for(d), d / JobScript.BASE_WALK_SPEED * JobScript.DEADLINE_MULTIPLIER),
		"deadline not derived from base walk speed")
	_check(JobScript.pay_for(d, true) > JobScript.pay_for(d, false), "cross-district bonus missing")


func test_factory_targets_valid() -> void:
	var g := Gen.new(5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var pickup_range := Vector2(200, 500)
	var dropoff_range := Vector2(800, 1200)
	# Distances are to a random point; the snapped block can be up to ~a block away.
	var slack := Gen.ROAD_SPACING
	for n in 60:
		var from := Vector2(rng.randf_range(-20000, 20000), rng.randf_range(-20000, 20000))
		var j: JobScript = Factory.make_job(g, from, pickup_range, dropoff_range, rng)
		_check(j != null, "no job generated from %s" % from)
		if j == null:
			continue
		_check(j.pickup_block != j.dropoff_block, "pickup and drop-off in same block")
		for end in [[j.pickup_block, j.pickup_lot], [j.dropoff_block, j.dropoff_lot]]:
			var b := g.generate_block(end[0])
			_check(end[1] in Gen.street_lots(b), "block %s lot %d is not a street lot" % end)
		var d1 := from.distance_to(j.pickup_zone.get_center())
		var d2 := j.pickup_zone.get_center().distance_to(j.dropoff_zone.get_center())
		_check(d1 <= pickup_range.y + slack, "pickup %.0f px away" % d1)
		_check(d2 >= dropoff_range.x - slack and d2 <= dropoff_range.y + slack, "drop-off %.0f px from pickup" % d2)
		_check(j.time_limit > 0.0 and j.base_pay > 0, "bad deadline/pay")
		_check(j.pickup_building.has_area() and j.dropoff_building.has_area(), "missing target building")


func test_resolve_from_ints() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var original: JobScript = Factory.make_job(Gen.new(9), Vector2(3000, -2000), Vector2(200, 500), Vector2(800, 1200), rng)
	var copy := JobScript.new()
	copy.pickup_block = original.pickup_block
	copy.pickup_lot = original.pickup_lot
	copy.dropoff_block = original.dropoff_block
	copy.dropoff_lot = original.dropoff_lot
	Factory.resolve(copy, Gen.new(9))
	_check(copy.pickup_zone == original.pickup_zone and copy.dropoff_zone == original.dropoff_zone
		and copy.dropoff_building == original.dropoff_building, "job does not resolve identically from its ints")


func test_pickup_district_preference() -> void:
	var g := Gen.new(5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var wanted := [Gen.District.COMMERCIAL, Gen.District.DOWNTOWN]
	var hits := 0
	var total := 0
	for n in 60:
		var from := Vector2(rng.randf_range(-20000, 20000), rng.randf_range(-20000, 20000))
		var j: JobScript = Factory.make_job(g, from, Vector2(200, 1500), Vector2(2000, 3500), rng, wanted)
		_check(j != null, "no job with district preference from %s" % from)
		if j:
			total += 1
			hits += int(j.pickup_district in wanted)
	# Preference, not a hard rule (falls back in e.g. deep residential areas).
	_check(hits * 10 >= total * 7, "only %d/%d pickups in preferred districts" % [hits, total])


func test_price_recomputed_from_position() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var g := Gen.new(9)
	var j: JobScript = Factory.make_job(g, Vector2.ZERO, Vector2(200, 500), Vector2(2000, 3500), rng)
	var near_limit := j.time_limit
	Factory.price(j, j.pickup_zone.get_center() + Vector2(5000, 0))
	_check(j.time_limit > near_limit and j.route_length > 5000.0, "accepting from further away didn't extend the deadline")
	_check(is_equal_approx(j.time_limit, JobScript.deadline_for(j.route_length)), "deadline not from route length")


func test_job_dict_roundtrip() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var g := Gen.new(9)
	var j: JobScript = Factory.make_job(g, Vector2(100, 100), Vector2(200, 500), Vector2(2000, 3500), rng)
	j.stage = JobScript.Stage.TO_DROPOFF
	j.elapsed = 12.5
	# Through JSON, as the save does (ints come back as floats).
	var back: JobScript = JobScript.from_dict(JSON.parse_string(JSON.stringify(j.to_dict())))
	_check(back != null, "roundtrip returned null")
	if back == null:
		return
	_check(back.pickup_block == j.pickup_block and back.pickup_lot == j.pickup_lot
		and back.dropoff_block == j.dropoff_block and back.dropoff_lot == j.dropoff_lot, "targets changed")
	_check(back.stage == j.stage and is_equal_approx(back.elapsed, 12.5) and back.base_pay == j.base_pay, "state changed")
	_check(JobScript.from_dict({"pickup": [1, 2]}) == null, "malformed dict accepted")
	_check(JobScript.from_dict({"pickup": [0, 0, 0], "dropoff": [1, 1, 0], "stage": JobScript.Stage.DONE}) == null,
		"finished job accepted")
