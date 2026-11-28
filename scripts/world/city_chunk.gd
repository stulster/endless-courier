class_name CityChunk
extends Node2D
## One CHUNK_SIZE square of the city, drawn in world coordinates (node stays at origin).
##
## Two draw layers:
## - ground (z -10): asphalt + road markings, strictly clipped to this chunk's rect,
##   so neighbouring chunks never overdraw each other.
## - top (z 0): the blocks this chunk owns, drawn whole (may overhang the chunk).

const ASPHALT := Color(0.22, 0.22, 0.24)
const LINE_WHITE := Color(0.85, 0.85, 0.82)
const LINE_YELLOW := Color(0.9, 0.75, 0.2)
const SIDEWALK := Color(0.62, 0.61, 0.58)
const CONCRETE := Color(0.5, 0.5, 0.49)
const GRASS := Color(0.33, 0.5, 0.27)
const YARD := Color(0.4, 0.55, 0.3)
const PATH := Color(0.7, 0.64, 0.5)
const PAVING := Color(0.68, 0.64, 0.58)
const WATER := Color(0.3, 0.55, 0.75)
const SHADOW := Color(0, 0, 0, 0.3)
const TREE := Color(0.18, 0.38, 0.17)
const TREE_LIGHT := Color(0.28, 0.5, 0.24)

const SHADOW_LENGTH := 12.0
const CROSSWALK_DEPTH := 10.0
const DASH := 14.0
const DASH_GAP := 12.0

const D := CityGenerator.District

var coord: Vector2i
var _gen: CityGenerator
var _blocks: Array[CityGenerator.Block] = []
var _ground := Node2D.new()
var _top := Node2D.new()


func setup(gen: CityGenerator, c: Vector2i) -> void:
	_gen = gen
	coord = c
	name = "Chunk_%d_%d" % [c.x, c.y]
	_blocks = gen.blocks_for_chunk(c)


func _ready() -> void:
	_ground.z_index = -10
	add_child(_ground)
	add_child(_top)
	_ground.draw.connect(_draw_ground)
	_top.draw.connect(_draw_blocks)
	_build_collision()
	var peds := Pedestrians.new()
	peds.z_index = 1  # above every chunk's block layer, below job markers and the player
	peds.setup(_blocks, hash([_gen.world_seed, coord, "peds"]))
	add_child(peds)


func _build_collision() -> void:
	var body := StaticBody2D.new()
	add_child(body)
	for b in _blocks:
		for bld in b.buildings:
			var rect_shape := RectangleShape2D.new()
			rect_shape.size = bld.rect.size
			_add_shape(body, rect_shape, bld.rect.get_center())
		for t in b.trees:
			var trunk := CircleShape2D.new()
			trunk.radius = t.z * 0.4
			_add_shape(body, trunk, Vector2(t.x, t.y))
		if b.fountain_radius > 0.0:
			var f := CircleShape2D.new()
			f.radius = b.fountain_radius
			_add_shape(body, f, b.inner.get_center())


func _add_shape(body: StaticBody2D, shape: Shape2D, pos: Vector2) -> void:
	var cs := CollisionShape2D.new()
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)


# --- Ground layer ------------------------------------------------------------

func _draw_ground() -> void:
	var area := CityGenerator.chunk_rect(coord)
	_ground.draw_rect(area, ASPHALT)
	var xr := CityGenerator.road_range(area.position.x, area.end.x)
	var yr := CityGenerator.road_range(area.position.y, area.end.y)
	# Vertical roads: segments between consecutive horizontal roads.
	for i in range(xr.x, xr.y + 1):
		for j in range(yr.x, yr.y + 1):
			_draw_road_segment(true, _gen.road_pos(0, i), CityGenerator.road_width(0, i),
				_gen.road_pos(1, j) + CityGenerator.road_width(1, j) * 0.5,
				_gen.road_pos(1, j + 1) - CityGenerator.road_width(1, j + 1) * 0.5, area)
	# Horizontal roads.
	for j in range(yr.x, yr.y + 1):
		for i in range(xr.x, xr.y + 1):
			_draw_road_segment(false, _gen.road_pos(1, j), CityGenerator.road_width(1, j),
				_gen.road_pos(0, i) + CityGenerator.road_width(0, i) * 0.5,
				_gen.road_pos(0, i + 1) - CityGenerator.road_width(0, i + 1) * 0.5, area)


## `a*` = coordinate along the road, `c*` = across it.
func _seg_rect(vertical: bool, a0: float, a1: float, c0: float, c1: float) -> Rect2:
	if vertical:
		return Rect2(c0, a0, c1 - c0, a1 - a0)
	return Rect2(a0, c0, a1 - a0, c1 - c0)


func _paint(r: Rect2, color: Color, area: Rect2) -> void:
	var clipped := r.intersection(area)
	if clipped.has_area():
		_ground.draw_rect(clipped, color)


func _draw_road_segment(vertical: bool, center: float, width: float, a0: float, a1: float, area: Rect2) -> void:
	var half := width * 0.5
	if not _seg_rect(vertical, a0, a1, center - half, center + half).intersects(area):
		return
	# Zebra crossings at both ends.
	var c := center - half + 3.0
	while c + 4.0 <= center + half - 3.0:
		_paint(_seg_rect(vertical, a0 + 3.0, a0 + 3.0 + CROSSWALK_DEPTH, c, c + 4.0), LINE_WHITE, area)
		_paint(_seg_rect(vertical, a1 - 3.0 - CROSSWALK_DEPTH, a1 - 3.0, c, c + 4.0), LINE_WHITE, area)
		c += 8.0
	var m0 := a0 + CROSSWALK_DEPTH + 9.0
	var m1 := a1 - CROSSWALK_DEPTH - 9.0
	if m1 <= m0:
		return
	if width >= CityGenerator.AVENUE_WIDTH:
		_paint(_seg_rect(vertical, m0, m1, center - 2.5, center - 0.5), LINE_YELLOW, area)
		_paint(_seg_rect(vertical, m0, m1, center + 0.5, center + 2.5), LINE_YELLOW, area)
		_dashes(vertical, m0, m1, center - half * 0.5, area)
		_dashes(vertical, m0, m1, center + half * 0.5, area)
	else:
		_dashes(vertical, m0, m1, center, area)


func _dashes(vertical: bool, a0: float, a1: float, c: float, area: Rect2) -> void:
	var a := a0
	while a < a1:
		_paint(_seg_rect(vertical, a, minf(a + DASH, a1), c - 1.0, c + 1.0), LINE_WHITE, area)
		a += DASH + DASH_GAP


# --- Block layer -------------------------------------------------------------

func _draw_blocks() -> void:
	for b in _blocks:
		_top.draw_rect(b.rect, SIDEWALK)
		match b.district:
			D.PARK:
				_top.draw_rect(b.inner, GRASS)
				var c := b.inner.get_center()
				var pw := CityGenerator.PATH_WIDTH
				_top.draw_rect(Rect2(b.inner.position.x, c.y - pw * 0.5, b.inner.size.x, pw), PATH)
				_top.draw_rect(Rect2(c.x - pw * 0.5, b.inner.position.y, pw, b.inner.size.y), PATH)
				_top.draw_circle(c, pw * 1.5, PATH)
			D.PLAZA:
				_top.draw_rect(b.inner, PAVING)
				var c := b.inner.get_center()
				_top.draw_circle(c + Vector2.ONE * 3.0, b.fountain_radius + 3.0, SHADOW)
				_top.draw_circle(c, b.fountain_radius + 3.0, SIDEWALK.darkened(0.2))
				_top.draw_circle(c, b.fountain_radius, WATER)
				_top.draw_circle(c, b.fountain_radius * 0.25, WATER.lightened(0.4))
			_:
				_draw_lots(b)
		_draw_trees(b)


func _draw_lots(b: CityGenerator.Block) -> void:
	var lot_color := YARD if b.district == D.RESIDENTIAL else CONCRETE
	_top.draw_rect(b.inner, lot_color)
	for lot in b.lots:
		_top.draw_rect(lot, lot_color.darkened(0.12), false, 1.0)
	for bld in b.buildings:
		_top.draw_rect(Rect2(bld.rect.position + Vector2.ONE * bld.height * SHADOW_LENGTH, bld.rect.size), SHADOW)
	for bld in b.buildings:
		_top.draw_rect(bld.rect, bld.color)
		_top.draw_rect(bld.rect, bld.color.darkened(0.3), false, 2.0)
		for d in bld.roof_details:
			_top.draw_rect(Rect2(d.position + Vector2.ONE, d.size), SHADOW)
			_top.draw_rect(d, bld.color.darkened(0.15))


func _draw_trees(b: CityGenerator.Block) -> void:
	for t in b.trees:
		var p := Vector2(t.x, t.y)
		_top.draw_circle(p + Vector2.ONE * t.z * 0.4, t.z, SHADOW)
	for t in b.trees:
		var p := Vector2(t.x, t.y)
		_top.draw_circle(p, t.z, TREE)
		_top.draw_circle(p - Vector2.ONE * t.z * 0.25, t.z * 0.55, TREE_LIGHT)
