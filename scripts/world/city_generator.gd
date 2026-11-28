class_name CityGenerator
extends RefCounted
## Stateless, deterministic city layout generator (pure data, no nodes).
##
## Everything is derived from `world_seed` plus global integer indices — never
## from generation order — so any chunk can be built independently, in any
## order, and the seams between chunks always line up.
##
## Layout model:
## - Roads form a jittered global grid. Vertical road line `i` sits near
##   `i * ROAD_SPACING` (axis 0 = x), horizontal line `j` likewise (axis 1 = y).
## - Block (i, j) is the rectangle between road lines i/i+1 and j/j+1.
## - A block is owned by exactly one chunk: the one containing its centre.
##   Blocks may overhang their chunk's bounds; that is expected.

enum District { DOWNTOWN, COMMERCIAL, RESIDENTIAL, INDUSTRIAL, PARK, PLAZA }

## Bump whenever a seed's layout output changes (roads, districts, lots, RNG draw
## order). Saves record it; on mismatch saved jobs and position are discarded.
const VERSION := 1

const CHUNK_SIZE := 1024.0
const ROAD_SPACING := 384.0
const ROAD_JITTER := 64.0
const STREET_WIDTH := 40.0
const AVENUE_WIDTH := 72.0
const AVENUE_EVERY := 4
const SIDEWALK_WIDTH := 10.0
const PATH_WIDTH := 8.0


## Which edge of a lot faces the street (lot touches that edge of Block.inner).
enum Side { NONE = -1, LEFT, TOP, RIGHT, BOTTOM }

const EDGE_EPSILON := 0.01


class Building:
	## Index into Block.lots.
	var lot_index: int
	var rect: Rect2
	## 0..1, used for shadow length.
	var height: float
	var color: Color
	var roof_details: Array[Rect2] = []


class Block:
	var index: Vector2i
	## Full block bounded by road edges (includes sidewalk).
	var rect: Rect2
	## Area inside the sidewalk.
	var inner: Rect2
	var district: District
	var lots: Array[Rect2] = []
	## Parallel to `lots`: street-facing Side per lot (NONE for interior lots).
	var lot_sides: Array[int] = []
	var buildings: Array[Building] = []
	## x, y = position, z = canopy radius.
	var trees: PackedVector3Array = PackedVector3Array()
	## Plaza fountain at block centre; 0 = none.
	var fountain_radius := 0.0


var world_seed: int
var _core_noise := FastNoiseLite.new()
var _zone_noise := FastNoiseLite.new()


func _init(p_seed: int) -> void:
	world_seed = p_seed
	_core_noise.seed = p_seed
	_core_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_core_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_core_noise.frequency = 0.00007
	_zone_noise.seed = p_seed + 1013
	_zone_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_zone_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_zone_noise.frequency = 0.00018


# --- Coordinates -------------------------------------------------------------

static func chunk_rect(coord: Vector2i) -> Rect2:
	return Rect2(Vector2(coord) * CHUNK_SIZE, Vector2.ONE * CHUNK_SIZE)


static func world_to_chunk(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CHUNK_SIZE), floori(p.y / CHUNK_SIZE))


## Inclusive index range [x, y] of road lines / blocks that may touch [from, to).
## Valid because ROAD_JITTER < ROAD_SPACING.
static func road_range(from: float, to: float) -> Vector2i:
	return Vector2i(floori(from / ROAD_SPACING) - 1, floori(to / ROAD_SPACING) + 1)


static func road_width(axis: int, i: int) -> float:
	return AVENUE_WIDTH if posmod(i + axis, AVENUE_EVERY) == 0 else STREET_WIDTH


## Centre-line position of road line `i` on `axis` (0 = vertical roads / x, 1 = horizontal / y).
func road_pos(axis: int, i: int) -> float:
	var rng := _rng(axis, i, 0x50AD)
	return i * ROAD_SPACING + rng.randf_range(-ROAD_JITTER, ROAD_JITTER)


func block_rect(index: Vector2i) -> Rect2:
	var x0 := road_pos(0, index.x) + road_width(0, index.x) * 0.5
	var x1 := road_pos(0, index.x + 1) - road_width(0, index.x + 1) * 0.5
	var y0 := road_pos(1, index.y) + road_width(1, index.y) * 0.5
	var y1 := road_pos(1, index.y + 1) - road_width(1, index.y + 1) * 0.5
	return Rect2(x0, y0, x1 - x0, y1 - y0)


## True if `p` is on road asphalt (i.e. not inside any block, sidewalk included).
func is_on_road(p: Vector2) -> bool:
	for axis in 2:
		var r := road_range(p[axis], p[axis])
		for i in range(r.x, r.y + 1):
			if absf(p[axis] - road_pos(axis, i)) <= road_width(axis, i) * 0.5:
				return true
	return false


## Index of the block containing `p`, or the nearest block (by centre) if `p` is on a road.
func block_index_at(p: Vector2) -> Vector2i:
	var xr := road_range(p.x, p.x)
	var yr := road_range(p.y, p.y)
	var best := Vector2i.ZERO
	var best_d := INF
	for i in range(xr.x, xr.y + 1):
		for j in range(yr.x, yr.y + 1):
			var idx := Vector2i(i, j)
			var r := block_rect(idx)
			if r.has_point(p):
				return idx
			var d := r.get_center().distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = idx
	return best


## Base zoning from noise. Blocks may still be overridden to PARK / PLAZA.
func district_at(p: Vector2) -> District:
	# Bias towards downtown around the origin so the spawn point is busy.
	var core := _core_noise.get_noise_2dv(p) + 0.45 * exp(-p.length() / 8000.0)
	var zone := _zone_noise.get_noise_2dv(p)
	if core > 0.35:
		return District.DOWNTOWN
	if core > 0.1:
		return District.COMMERCIAL
	if zone < -0.3:
		return District.INDUSTRIAL
	return District.RESIDENTIAL


# --- Generation --------------------------------------------------------------

func blocks_for_chunk(coord: Vector2i) -> Array[Block]:
	var area := chunk_rect(coord)
	var xr := road_range(area.position.x, area.end.x)
	var yr := road_range(area.position.y, area.end.y)
	var out: Array[Block] = []
	for i in range(xr.x, xr.y + 1):
		for j in range(yr.x, yr.y + 1):
			var idx := Vector2i(i, j)
			if area.has_point(block_rect(idx).get_center()):
				out.append(generate_block(idx))
	return out


func generate_block(index: Vector2i) -> Block:
	var b := Block.new()
	b.index = index
	b.rect = block_rect(index)
	b.inner = b.rect.grow(-SIDEWALK_WIDTH)
	var rng := _rng(index.x, index.y, 0xB10C)
	b.district = _roll_district(b.rect.get_center(), rng)

	match b.district:
		District.PARK:
			_fill_park(b, rng)
		District.PLAZA:
			_fill_plaza(b, rng)
		_:
			_fill_lots(b, rng)
	return b


## A block's final district (including PARK/PLAZA overrides) without generating
## its lots. Cheap; used by the map. Always equals generate_block(index).district.
func block_district(index: Vector2i) -> District:
	return _roll_district(block_rect(index).get_center(), _rng(index.x, index.y, 0xB10C))


## Consumes exactly one draw from the block RNG; generate_block continues from there.
func _roll_district(center: Vector2, rng: RandomNumberGenerator) -> District:
	var d := district_at(center)
	var roll := rng.randf()
	match d:
		District.DOWNTOWN, District.COMMERCIAL:
			if roll < 0.08:
				return District.PLAZA
		District.RESIDENTIAL:
			if roll < 0.12:
				return District.PARK
		_:
			if roll < 0.04:
				return District.PARK
	return d


func _lot_params(d: District) -> Dictionary:
	# max must be >= 2 * min so splitting always terminates cleanly.
	match d:
		District.DOWNTOWN:
			return {"min": 50.0, "max": 130.0, "setback": Vector2(2, 6), "height": Vector2(0.7, 1.0), "empty": 0.0, "details": 4}
		District.COMMERCIAL:
			return {"min": 40.0, "max": 100.0, "setback": Vector2(3, 8), "height": Vector2(0.4, 0.7), "empty": 0.1, "details": 3}
		District.INDUSTRIAL:
			return {"min": 70.0, "max": 180.0, "setback": Vector2(6, 14), "height": Vector2(0.3, 0.5), "empty": 0.2, "details": 6}
		_:
			return {"min": 28.0, "max": 60.0, "setback": Vector2(5, 10), "height": Vector2(0.2, 0.35), "empty": 0.15, "details": 1}


func _fill_lots(b: Block, rng: RandomNumberGenerator) -> void:
	var p := _lot_params(b.district)
	_split(b.inner, p["min"], p["max"], rng, b.lots)
	var sb: Vector2 = p["setback"]
	var hr: Vector2 = p["height"]
	# Computed without touching rng, so it doesn't change existing layouts.
	for lot in b.lots:
		b.lot_sides.append(_street_side(b.inner, lot))
	for lot_index in b.lots.size():
		var lot := b.lots[lot_index]
		if rng.randf() < float(p["empty"]):
			if b.district == District.RESIDENTIAL:
				_scatter_trees(b, lot.grow(-6), rng, 2, 6.0, 9.0)
			continue
		var r := lot.grow(-rng.randf_range(sb.x, sb.y))
		if r.size.x < 8.0 or r.size.y < 8.0:
			continue
		var bld := Building.new()
		bld.lot_index = lot_index
		bld.rect = r
		bld.height = rng.randf_range(hr.x, hr.y)
		bld.color = _building_color(b.district, rng)
		for k in rng.randi_range(0, int(p["details"])):
			var s := Vector2(rng.randf_range(4, 12), rng.randf_range(4, 12))
			if s.x >= r.size.x - 4.0 or s.y >= r.size.y - 4.0:
				continue
			var pos := r.position + Vector2(
				rng.randf_range(2, r.size.x - s.x - 2), rng.randf_range(2, r.size.y - s.y - 2))
			bld.roof_details.append(Rect2(pos, s))
		b.buildings.append(bld)


## Street-facing side of `lot` within block interior `inner`: the touching edge
## with the longest frontage, or NONE if the lot is fully interior.
static func _street_side(inner: Rect2, lot: Rect2) -> int:
	var best := Side.NONE
	var best_len := 0.0
	var candidates := [
		[Side.LEFT, absf(lot.position.x - inner.position.x), lot.size.y],
		[Side.TOP, absf(lot.position.y - inner.position.y), lot.size.x],
		[Side.RIGHT, absf(lot.end.x - inner.end.x), lot.size.y],
		[Side.BOTTOM, absf(lot.end.y - inner.end.y), lot.size.x],
	]
	for c in candidates:
		if c[1] < EDGE_EPSILON and c[2] > best_len:
			best = c[0]
			best_len = c[2]
	return best


## Lot indices that can be delivery targets: street-facing and built on.
static func street_lots(b: Block) -> Array[int]:
	var out: Array[int] = []
	for bld in b.buildings:
		if b.lot_sides[bld.lot_index] != Side.NONE:
			out.append(bld.lot_index)
	return out


## Sidewalk strip in front of a street-facing lot, where the player interacts.
## Spans the lot's frontage and the full sidewalk depth (between inner and rect).
static func drop_zone(b: Block, lot_index: int) -> Rect2:
	var lot := b.lots[lot_index]
	match b.lot_sides[lot_index]:
		Side.LEFT:
			return Rect2(b.rect.position.x, lot.position.y, SIDEWALK_WIDTH, lot.size.y)
		Side.TOP:
			return Rect2(lot.position.x, b.rect.position.y, lot.size.x, SIDEWALK_WIDTH)
		Side.RIGHT:
			return Rect2(b.inner.end.x, lot.position.y, SIDEWALK_WIDTH, lot.size.y)
		Side.BOTTOM:
			return Rect2(lot.position.x, b.inner.end.y, lot.size.x, SIDEWALK_WIDTH)
	return Rect2()


## Recursive binary split along the longest axis until lots are <= max_size.
func _split(rect: Rect2, min_size: float, max_size: float, rng: RandomNumberGenerator, out: Array[Rect2]) -> void:
	var along_x := rect.size.x >= rect.size.y
	var length := rect.size.x if along_x else rect.size.y
	if length <= max_size or length < min_size * 2.0:
		out.append(rect)
		return
	var cut := clampf(length * rng.randf_range(0.3, 0.7), min_size, length - min_size)
	if along_x:
		_split(Rect2(rect.position, Vector2(cut, rect.size.y)), min_size, max_size, rng, out)
		_split(Rect2(rect.position + Vector2(cut, 0), Vector2(length - cut, rect.size.y)), min_size, max_size, rng, out)
	else:
		_split(Rect2(rect.position, Vector2(rect.size.x, cut)), min_size, max_size, rng, out)
		_split(Rect2(rect.position + Vector2(0, cut), Vector2(rect.size.x, length - cut)), min_size, max_size, rng, out)


func _fill_park(b: Block, rng: RandomNumberGenerator) -> void:
	var area := b.inner.size.x * b.inner.size.y
	_scatter_trees(b, b.inner.grow(-8), rng, int(area / 1800.0), 7.0, 14.0, true)


func _fill_plaza(b: Block, rng: RandomNumberGenerator) -> void:
	b.fountain_radius = minf(b.inner.size.x, b.inner.size.y) * rng.randf_range(0.12, 0.2)
	# Trees along the plaza border.
	var r := b.inner.grow(-14)
	var step := rng.randf_range(36, 52)
	var x := r.position.x
	while x <= r.end.x:
		b.trees.append(Vector3(x, r.position.y, 8))
		b.trees.append(Vector3(x, r.end.y, 8))
		x += step
	var y := r.position.y + step
	while y < r.end.y:
		b.trees.append(Vector3(r.position.x, y, 8))
		b.trees.append(Vector3(r.end.x, y, 8))
		y += step


## Rejection-sampled trees inside `rect`. With avoid_paths, keeps clear of the
## cross-shaped park paths through the block centre.
func _scatter_trees(b: Block, rect: Rect2, rng: RandomNumberGenerator, attempts: int,
		r_min: float, r_max: float, avoid_paths := false) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var c := b.inner.get_center()
	for n in attempts:
		var radius := rng.randf_range(r_min, r_max)
		var p := Vector2(rng.randf_range(rect.position.x, rect.end.x), rng.randf_range(rect.position.y, rect.end.y))
		if avoid_paths and (absf(p.x - c.x) < PATH_WIDTH + radius or absf(p.y - c.y) < PATH_WIDTH + radius):
			continue
		var ok := true
		for t in b.trees:
			if p.distance_to(Vector2(t.x, t.y)) < (radius + t.z) * 0.8:
				ok = false
				break
		if ok:
			b.trees.append(Vector3(p.x, p.y, radius))


func _building_color(d: District, rng: RandomNumberGenerator) -> Color:
	match d:
		District.DOWNTOWN:
			return Color.from_hsv(rng.randf_range(0.55, 0.65), rng.randf_range(0.1, 0.25), rng.randf_range(0.55, 0.75))
		District.COMMERCIAL:
			return Color.from_hsv(rng.randf_range(0.05, 0.12), rng.randf_range(0.2, 0.4), rng.randf_range(0.6, 0.8))
		District.INDUSTRIAL:
			return Color.from_hsv(0.1, 0.05, rng.randf_range(0.4, 0.55))
		_:
			return Color.from_hsv(rng.randf_range(0.0, 0.08), rng.randf_range(0.4, 0.6), rng.randf_range(0.45, 0.7))


func _rng(a: int, b: int, salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([world_seed, a, b, salt])
	return r
