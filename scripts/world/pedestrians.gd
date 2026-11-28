class_name Pedestrians
extends Node2D
## Decorative walkers looping the sidewalks of a chunk's blocks (docs/DESIGN.md:
## no collision, no gameplay). One node per chunk, freed with it.

const SPEED_RANGE := Vector2(16.0, 34.0)
const RADIUS := 3.5
## Chance per second that a walker turns around.
const TURN_RATE := 0.04
const SHADOW := Color(0, 0, 0, 0.3)
## Max walkers per block by district (actual count is random 0..max).
const DENSITY := {
	CityGenerator.District.DOWNTOWN: 5,
	CityGenerator.District.COMMERCIAL: 4,
	CityGenerator.District.RESIDENTIAL: 2,
	CityGenerator.District.INDUSTRIAL: 1,
	CityGenerator.District.PARK: 3,
	CityGenerator.District.PLAZA: 4,
}


class Walker:
	## Loop the walker follows (block rect inset into the sidewalk).
	var loop: Rect2
	## Distance along the loop's perimeter.
	var t: float
	## Signed: negative walks the loop backwards.
	var speed: float
	var color: Color


var _walkers: Array[Walker] = []
var _rng := RandomNumberGenerator.new()


func setup(blocks: Array[CityGenerator.Block], seed_value: int) -> void:
	_rng.seed = seed_value
	var half := CityGenerator.SIDEWALK_WIDTH * 0.5
	for b in blocks:
		for n in _rng.randi_range(0, DENSITY.get(b.district, 1)):
			var w := Walker.new()
			# Random lane within the sidewalk so walkers don't share one track.
			w.loop = b.rect.grow(-half + _rng.randf_range(-half * 0.4, half * 0.4))
			w.t = _rng.randf() * perimeter(w.loop)
			w.speed = _rng.randf_range(SPEED_RANGE.x, SPEED_RANGE.y) * (1.0 if _rng.randf() < 0.5 else -1.0)
			w.color = Color.from_hsv(_rng.randf(), _rng.randf_range(0.3, 0.7), _rng.randf_range(0.6, 0.95))
			_walkers.append(w)


func count() -> int:
	return _walkers.size()


func _process(delta: float) -> void:
	if _walkers.is_empty():
		return
	for w in _walkers:
		if _rng.randf() < TURN_RATE * delta:
			w.speed = -w.speed
		w.t = fposmod(w.t + w.speed * delta, perimeter(w.loop))
	queue_redraw()


func _draw() -> void:
	for w in _walkers:
		var p := point_on_loop(w.loop, w.t)
		draw_circle(p + Vector2(1, 1), RADIUS, SHADOW)
		draw_circle(p, RADIUS, w.color)


static func perimeter(r: Rect2) -> float:
	return 2.0 * (r.size.x + r.size.y)


## Point at distance `d` clockwise around `r`'s outline, starting at its top-left corner.
static func point_on_loop(r: Rect2, d: float) -> Vector2:
	var w := r.size.x
	var h := r.size.y
	d = fposmod(d, 2.0 * (w + h))
	if d < w:
		return r.position + Vector2(d, 0)
	d -= w
	if d < h:
		return Vector2(r.end.x, r.position.y + d)
	d -= h
	if d < w:
		return Vector2(r.end.x - d, r.end.y)
	d -= w
	return Vector2(r.position.x, r.end.y - d)
