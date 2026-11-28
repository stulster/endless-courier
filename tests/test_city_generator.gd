extends "res://tests/harness.gd"
## CityGenerator tests. Run: see tests/harness.gd, or tests/run_all.sh.

const Gen = preload("res://scripts/world/city_generator.gd")


func _tests() -> Array[String]:
	return [
		"test_determinism",
		"test_seed_changes_layout",
		"test_roads_ordered",
		"test_block_ownership_unique",
		"test_buildings_inside_blocks",
		"test_street_lots_and_drop_zones",
		"test_block_index_at",
		"test_block_district_matches_generate_block",
		"test_is_on_road",
	]


func _signature(blocks: Array) -> String:
	var s := ""
	for b in blocks:
		s += "%s:%d:%d|" % [b.index, b.district, b.trees.size()]
		for bld in b.buildings:
			s += "%s;" % bld.rect
	return s


func test_determinism() -> void:
	var a := Gen.new(1234)
	var b := Gen.new(1234)
	# Generate in different orders to prove order-independence.
	var coords := [Vector2i(0, 0), Vector2i(5, -3), Vector2i(-40, 17)]
	var sig_a := {}
	for c in coords:
		sig_a[c] = _signature(a.blocks_for_chunk(c))
	coords.reverse()
	for c in coords:
		_check(sig_a[c] == _signature(b.blocks_for_chunk(c)), "chunk %s differs between runs" % c)


func test_seed_changes_layout() -> void:
	_check(_signature(Gen.new(1).blocks_for_chunk(Vector2i.ZERO))
		!= _signature(Gen.new(2).blocks_for_chunk(Vector2i.ZERO)), "seeds 1 and 2 produce identical chunk")


func test_roads_ordered() -> void:
	var g := Gen.new(99)
	for axis in 2:
		for i in range(-50, 50):
			var gap := (g.road_pos(axis, i + 1) - Gen.road_width(axis, i + 1) * 0.5) \
				- (g.road_pos(axis, i) + Gen.road_width(axis, i) * 0.5)
			_check(gap > 100.0, "axis %d road %d: block only %.1f wide" % [axis, i, gap])


func test_block_ownership_unique() -> void:
	var g := Gen.new(7)
	var seen := {}
	for cx in range(-3, 4):
		for cy in range(-3, 4):
			for b in g.blocks_for_chunk(Vector2i(cx, cy)):
				_check(not seen.has(b.index), "block %s owned by two chunks" % b.index)
				seen[b.index] = true
	var region := Rect2(Vector2.ONE * -3.0 * Gen.CHUNK_SIZE, Vector2.ONE * 7.0 * Gen.CHUNK_SIZE)
	var xr := Gen.road_range(region.position.x, region.end.x)
	var yr := Gen.road_range(region.position.y, region.end.y)
	for i in range(xr.x, xr.y + 1):
		for j in range(yr.x, yr.y + 1):
			var idx := Vector2i(i, j)
			if region.has_point(g.block_rect(idx).get_center()):
				_check(seen.has(idx), "block %s owned by no chunk" % idx)


func test_buildings_inside_blocks() -> void:
	var g := Gen.new(42)
	for cx in range(-2, 3):
		for cy in range(-2, 3):
			for b in g.blocks_for_chunk(Vector2i(cx, cy)):
				for k in b.buildings.size():
					var r: Rect2 = b.buildings[k].rect
					_check(b.inner.encloses(r), "block %s: building %s leaves block" % [b.index, r])
					for m in range(k + 1, b.buildings.size()):
						_check(not r.intersection(b.buildings[m].rect).has_area(),
							"block %s: buildings %d and %d overlap" % [b.index, k, m])


func test_street_lots_and_drop_zones() -> void:
	var g := Gen.new(42)
	var interior := 0
	var lot_blocks := 0
	var blocks_without_target := 0
	for cx in range(-3, 4):
		for cy in range(-3, 4):
			for b in g.blocks_for_chunk(Vector2i(cx, cy)):
				_check(b.lot_sides.size() == b.lots.size(), "block %s: lot_sides not parallel to lots" % b.index)
				if b.lots.is_empty():
					continue
				lot_blocks += 1
				interior += b.lot_sides.count(Gen.Side.NONE)
				var targets := Gen.street_lots(b)
				if targets.is_empty():
					blocks_without_target += 1
				for li in targets:
					var zone := Gen.drop_zone(b, li)
					var lot: Rect2 = b.lots[li]
					_check(zone.has_area(), "block %s lot %d: empty drop zone" % [b.index, li])
					_check(b.rect.grow(0.01).encloses(zone), "block %s lot %d: zone leaves block" % [b.index, li])
					_check(not zone.intersection(b.inner).has_area(), "block %s lot %d: zone not on sidewalk" % [b.index, li])
					_check(zone.grow(0.02).intersects(lot), "block %s lot %d: zone not in front of lot" % [b.index, li])
	_check(lot_blocks > 0, "no lot blocks generated")
	_check(interior > 0, "no interior lots detected; edge detection is probably too loose")
	_check(blocks_without_target * 20 <= lot_blocks,
		"%d of %d lot blocks have no delivery target" % [blocks_without_target, lot_blocks])


func test_block_index_at() -> void:
	var g := Gen.new(11)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for n in 200:
		var idx := Vector2i(rng.randi_range(-30, 30), rng.randi_range(-30, 30))
		var r := g.block_rect(idx)
		var p := r.position + Vector2(rng.randf(), rng.randf()) * r.size
		_check(g.block_index_at(p) == idx, "point %s in block %s resolved to %s" % [p, idx, g.block_index_at(p)])


func test_block_district_matches_generate_block() -> void:
	# The map uses block_district(); the street view uses generate_block(). They must agree.
	var g := Gen.new(21)
	var overrides := 0
	for i in range(-25, 25):
		for j in range(-25, 25):
			var idx := Vector2i(i, j)
			var d := g.block_district(idx)
			_check(d == g.generate_block(idx).district, "block %s: map district differs from street view" % idx)
			if d == Gen.District.PARK or d == Gen.District.PLAZA:
				overrides += 1
	_check(overrides > 0, "no park/plaza overrides seen; test isn't exercising the roll")


func test_is_on_road() -> void:
	# On road  <=>  not inside the block that block_index_at() picks.
	var g := Gen.new(31)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var roads := 0
	for n in 2000:
		var p := Vector2(rng.randf_range(-30000, 30000), rng.randf_range(-30000, 30000))
		var in_block := g.block_rect(g.block_index_at(p)).has_point(p)
		_check(g.is_on_road(p) != in_block, "is_on_road(%s) disagrees with block rects" % p)
		roads += int(not in_block)
	_check(roads > 100 and roads < 1900, "suspicious road share %d/2000" % roads)
