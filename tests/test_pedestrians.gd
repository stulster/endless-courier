extends "res://tests/harness.gd"
## Pedestrian path tests. Run: see tests/harness.gd, or tests/run_all.sh.

const Gen = preload("res://scripts/world/city_generator.gd")
const Peds = preload("res://scripts/world/pedestrians.gd")


func _tests() -> Array[String]:
	return ["test_loop_points_on_sidewalk", "test_spawns_walkers"]


func test_loop_points_on_sidewalk() -> void:
	var g := Gen.new(3)
	var half := Gen.SIDEWALK_WIDTH * 0.5
	for b in g.blocks_for_chunk(Vector2i(1, -1)):
		# Widest lane offset used by setup(): ±40% of half the sidewalk.
		for off in [-half * 0.4, 0.0, half * 0.4]:
			var loop := b.rect.grow(-half + off)
			for k in 40:
				var p := Peds.point_on_loop(loop, Peds.perimeter(loop) * k / 40.0)
				_check(b.rect.has_point(p) and not b.inner.has_point(p),
					"block %s: walker point %s is off the sidewalk" % [b.index, p])


func test_spawns_walkers() -> void:
	var g := Gen.new(3)
	var peds := Peds.new()
	peds.setup(g.blocks_for_chunk(Vector2i(0, 0)), 1)
	_check(peds.count() > 0, "no pedestrians spawned in a whole chunk")
	peds.free()
