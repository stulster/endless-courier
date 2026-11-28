class_name Job
extends RefCounted
## One delivery: pick up at one lot, drop off at another.
##
## The saved identity of a job is just ints: (block index, lot index) for each
## end, plus time_limit / base_pay / elapsed / stage. Everything under
## "Derived" is recomputed from the generator by JobFactory.resolve().

enum Stage { TO_PICKUP, TO_DROPOFF, DONE }

## Deadlines always use this, never the player's (upgradable) speed.
const BASE_WALK_SPEED := 160.0
const DEADLINE_MULTIPLIER := 1.6
const LATE_PAY_FLOOR := 0.25
## Pay decays linearly from 100% at the deadline to the floor at deadline × (1 + this).
const LATE_DECAY_LIMITS := 1.0
const PAY_BASE := 10.0
const PAY_PER_PX := 0.01
const CROSS_DISTRICT_BONUS := 0.25

var pickup_block: Vector2i
var pickup_lot: int
var dropoff_block: Vector2i
var dropoff_lot: int
var time_limit: float
var base_pay: int
var elapsed := 0.0
var stage := Stage.TO_PICKUP
## Straight-line route length (px) the deadline/pay were computed from.
var route_length := 0.0

# Derived
var pickup_zone: Rect2
var pickup_building: Rect2
var pickup_district: CityGenerator.District
var dropoff_zone: Rect2
var dropoff_building: Rect2
var dropoff_district: CityGenerator.District


## Straight-line route length (start → pickup → drop-off) to a time limit in seconds.
static func deadline_for(distance: float) -> float:
	return distance / BASE_WALK_SPEED * DEADLINE_MULTIPLIER


static func pay_for(distance: float, cross_district: bool) -> int:
	var p := PAY_BASE + distance * PAY_PER_PX
	if cross_district:
		p *= 1.0 + CROSS_DISTRICT_BONUS
	return roundi(p)


func pay_multiplier(at_elapsed: float) -> float:
	var late := at_elapsed - time_limit
	if late <= 0.0:
		return 1.0
	var t := late / (time_limit * LATE_DECAY_LIMITS)
	return maxf(LATE_PAY_FLOOR, 1.0 - (1.0 - LATE_PAY_FLOOR) * t)


func current_pay() -> int:
	return roundi(base_pay * pay_multiplier(elapsed))


func time_left() -> float:
	return time_limit - elapsed


func is_late() -> bool:
	return elapsed > time_limit


## Only the saved identity; derived fields are rebuilt by JobFactory.resolve().
func to_dict() -> Dictionary:
	return {
		"pickup": [pickup_block.x, pickup_block.y, pickup_lot],
		"dropoff": [dropoff_block.x, dropoff_block.y, dropoff_lot],
		"time_limit": time_limit,
		"base_pay": base_pay,
		"elapsed": elapsed,
		"stage": stage,
		"route": route_length,
	}


## Returns null if `d` is malformed. Call JobFactory.resolve() afterwards.
static func from_dict(d: Dictionary) -> Job:
	var p: Variant = d.get("pickup")
	var q: Variant = d.get("dropoff")
	if not (p is Array and q is Array and p.size() == 3 and q.size() == 3):
		return null
	var stage_i := int(d.get("stage", 0))
	if stage_i != Stage.TO_PICKUP and stage_i != Stage.TO_DROPOFF:
		return null
	var j := Job.new()
	j.pickup_block = Vector2i(int(p[0]), int(p[1]))
	j.pickup_lot = int(p[2])
	j.dropoff_block = Vector2i(int(q[0]), int(q[1]))
	j.dropoff_lot = int(q[2])
	j.time_limit = maxf(1.0, float(d.get("time_limit", 60.0)))
	j.base_pay = maxi(0, int(d.get("base_pay", 0)))
	j.elapsed = maxf(0.0, float(d.get("elapsed", 0.0)))
	j.stage = stage_i as Stage
	j.route_length = float(d.get("route", 0.0))
	return j


func current_zone() -> Rect2:
	return pickup_zone if stage == Stage.TO_PICKUP else dropoff_zone


func current_building() -> Rect2:
	return pickup_building if stage == Stage.TO_PICKUP else dropoff_building


func current_district() -> CityGenerator.District:
	return pickup_district if stage == Stage.TO_PICKUP else dropoff_district
