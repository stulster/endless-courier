extends "res://tests/harness.gd"
## Progress (shop) and SaveGame tests. Run: see tests/harness.gd, or tests/run_all.sh.

const Gen = preload("res://scripts/world/city_generator.gd")
const ProgressScript = preload("res://scripts/progress.gd")
const Save = preload("res://scripts/save_game.gd")
const Factory = preload("res://scripts/jobs/job_factory.gd")
const JobScript = preload("res://scripts/jobs/job.gd")
const TEST_PATH := "user://test_save.json"


func _tests() -> Array[String]:
	return [
		"test_shop_prices_and_caps",
		"test_upgrade_effects",
		"test_progress_from_dict_sanitizes",
		"test_save_roundtrip",
		"test_save_drops_invalid_jobs",
		"test_incompatible_or_missing_save",
	]


func test_shop_prices_and_caps() -> void:
	var p := ProgressScript.new()
	_check(not p.buy(ProgressScript.Item.SHOES), "bought with no money")
	p.money = 10000
	var spent := 0
	for k in ProgressScript.SHOE_PRICES.size():
		spent += p.price(ProgressScript.Item.SHOES)
		_check(p.buy(ProgressScript.Item.SHOES), "shoe tier %d not buyable" % (k + 1))
	_check(p.price(ProgressScript.Item.SHOES) == -1 and not p.buy(ProgressScript.Item.SHOES), "shoes not capped")
	for k in ProgressScript.BAG_PRICES.size():
		spent += p.price(ProgressScript.Item.BAG)
		p.buy(ProgressScript.Item.BAG)
	_check(not p.buy(ProgressScript.Item.BAG), "bag not capped")
	spent += ProgressScript.BIKE_PRICE
	_check(p.buy(ProgressScript.Item.BIKE) and not p.buy(ProgressScript.Item.BIKE), "bike buyable twice")
	_check(p.money == 10000 - spent, "money %d, expected %d" % [p.money, 10000 - spent])


func test_upgrade_effects() -> void:
	var p := ProgressScript.new()
	_check(p.bag_capacity() == 1 and is_equal_approx(p.walk_speed_multiplier(), 1.0), "bad defaults")
	p.shoes = 3
	p.bag = 2
	_check(is_equal_approx(p.walk_speed_multiplier(), 1.3), "3 shoe tiers != +30%")
	_check(p.bag_capacity() == 3, "max bag != 3 jobs")


func test_progress_from_dict_sanitizes() -> void:
	var p := ProgressScript.from_dict({"money": -5, "shoes": 99, "bag": -1, "bike": true})
	_check(p.money == 0 and p.shoes == ProgressScript.SHOE_PRICES.size() and p.bag == 0 and p.bike,
		"out-of-range progress not clamped")


func _sample_jobs(g: Gen) -> Array[JobScript]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var out: Array[JobScript] = []
	for n in 3:
		out.append(Factory.make_job(g, Vector2(n * 3000, 0), Vector2(200, 1500), Vector2(2000, 3500), rng))
	out[1].stage = JobScript.Stage.TO_DROPOFF
	out[2].elapsed = 40.0
	return out


func test_save_roundtrip() -> void:
	var g := Gen.new(424242)
	var p := ProgressScript.new()
	p.money = 321
	p.shoes = 2
	p.bike = true
	var jobs := _sample_jobs(g)
	_check(Save.write(Save.capture(424242, p, jobs, Vector2(12.5, -7)), TEST_PATH), "write failed")
	var data := Save.read(TEST_PATH)
	_check(not data.is_empty() and int(data["seed"]) == 424242, "seed lost")
	_check(Save.layout_matches(data), "fresh save reports layout mismatch")
	var p2 := Save.progress_from(data)
	_check(p2.money == 321 and p2.shoes == 2 and p2.bike and p2.bag == 0, "progress lost")
	_check(Save.player_pos_from(data) == Vector2(12.5, -7), "position lost")
	var jobs2 := Save.jobs_from(data, Gen.new(424242))
	_check(jobs2.size() == 3, "expected 3 jobs back, got %d" % jobs2.size())
	for k in mini(jobs.size(), jobs2.size()):
		_check(jobs2[k].dropoff_zone == jobs[k].dropoff_zone and jobs2[k].stage == jobs[k].stage
			and is_equal_approx(jobs2[k].elapsed, jobs[k].elapsed), "job %d differs after load" % k)
	Save.erase(TEST_PATH)


func test_save_drops_invalid_jobs() -> void:
	var g := Gen.new(7)
	var jobs := _sample_jobs(g)
	jobs[0].pickup_lot = 9999
	var data := Save.capture(7, ProgressScript.new(), jobs, Vector2.ZERO)
	_check(Save.jobs_from(data, g).size() == 2, "invalid job not dropped")


func test_incompatible_or_missing_save() -> void:
	Save.erase(TEST_PATH)
	_check(Save.read(TEST_PATH).is_empty(), "missing save not empty")
	var f := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	_check(Save.read(TEST_PATH).is_empty(), "corrupt save not rejected")
	Save.write({"version": Save.VERSION + 1, "seed": 1}, TEST_PATH)
	_check(Save.read(TEST_PATH).is_empty(), "future save version not rejected")
	_check(not Save.layout_matches({"generator_version": Gen.VERSION + 1}), "generator mismatch not detected")
	Save.erase(TEST_PATH)
