class_name CityMap
extends Control
## Full-screen city map, opened on demand (docs/DESIGN.md: no minimap or compass).
##
## Drawn straight from CityGenerator (road lines + block_district), never from
## loaded chunks, so its range is unlimited. Deliberately shows no buildings.
## Redraws only when the view changes; the job clock keeps running meanwhile.

signal toggled(open: bool)

## Screen px per world px. Min is bounded by how many blocks we draw per frame.
const ZOOM_RANGE := Vector2(0.035, 0.5)
const ZOOM_STEP := 1.15
const DEFAULT_ZOOM := 0.12
const KEY_PAN_SPEED := 900.0  # screen px / s
const MAX_CACHE := 50000

const ROAD := Color(0.12, 0.12, 0.14)
const AVENUE := Color(0.25, 0.25, 0.28)
const PLAYER_COLOR := Color(0.95, 0.45, 0.2)
const PANEL := Color(0, 0, 0, 0.6)
const TEXT := Color(0.92, 0.92, 0.9)

const D := CityGenerator.District

@export var world_path: NodePath
@export var player_path: NodePath
@export var jobs_path: NodePath

var view_center := Vector2.ZERO
var view_scale := DEFAULT_ZOOM

var _world: CityWorld
var _player: Node2D
var _jobs: JobManager
var _dragging := false
var _cache_gen: CityGenerator
var _road_cache := {}  # Vector2i(axis, i) -> float
var _district_cache := {}  # Vector2i block index -> District


func _ready() -> void:
	if not world_path.is_empty():
		_world = get_node(world_path)
		_player = get_node(player_path)
		_jobs = get_node(jobs_path)
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()
	resized.connect(queue_redraw)


func open() -> void:
	view_center = _player.global_position
	show()
	queue_redraw()
	toggled.emit(true)


func close() -> void:
	hide()
	_dragging = false
	toggled.emit(false)


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func recenter() -> void:
	view_center = _player.global_position
	queue_redraw()


func world_to_screen(p: Vector2) -> Vector2:
	return (p - view_center) * view_scale + size * 0.5


func screen_to_world(s: Vector2) -> Vector2:
	return (s - size * 0.5) / view_scale + view_center


## Zooms by `factor`, keeping the world point under `screen_pos` fixed.
func zoom_at(screen_pos: Vector2, factor: float) -> void:
	var anchor := screen_to_world(screen_pos)
	view_scale = clampf(view_scale * factor, ZOOM_RANGE.x, ZOOM_RANGE.y)
	view_center += anchor - screen_to_world(screen_pos)
	queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if dir != Vector2.ZERO:
		view_center += dir * KEY_PAN_SPEED * delta / view_scale
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					zoom_at(event.position, ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					zoom_at(event.position, 1.0 / ZOOM_STEP)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		view_center -= event.relative / view_scale
		queue_redraw()
		accept_event()


# --- Drawing -----------------------------------------------------------------

func _draw() -> void:
	_sync_cache()
	draw_rect(Rect2(Vector2.ZERO, size), ROAD)
	var tl := screen_to_world(Vector2.ZERO)
	var br := screen_to_world(size)
	var xr := CityGenerator.road_range(tl.x, br.x)
	var yr := CityGenerator.road_range(tl.y, br.y)

	# Avenues get a lighter strip so they read as main routes.
	for i in range(xr.x, xr.y + 1):
		var w := CityGenerator.road_width(0, i)
		if w >= CityGenerator.AVENUE_WIDTH:
			var x := world_to_screen(Vector2(_road(0, i) - w * 0.5, 0)).x
			draw_rect(Rect2(x, 0, w * view_scale, size.y), AVENUE)
	for j in range(yr.x, yr.y + 1):
		var w := CityGenerator.road_width(1, j)
		if w >= CityGenerator.AVENUE_WIDTH:
			var y := world_to_screen(Vector2(0, _road(1, j) - w * 0.5)).y
			draw_rect(Rect2(0, y, size.x, w * view_scale), AVENUE)

	# Block edges in screen space, computed once per axis (not per block).
	var xs := _block_edges(0, xr)
	var ys := _block_edges(1, yr)
	for a in range(0, xs.size(), 2):
		var i := xr.x + a / 2
		for b in range(0, ys.size(), 2):
			var r := Rect2(xs[a], ys[b], xs[a + 1] - xs[a], ys[b + 1] - ys[b])
			draw_rect(r, district_color(_district(Vector2i(i, yr.x + b / 2))))

	for job in _jobs.jobs:
		if job.stage == Job.Stage.TO_PICKUP:
			_draw_target(job.dropoff_zone.get_center(), JobMarkers.DROPOFF_COLOR.darkened(0.45), false)
			_draw_target(job.pickup_zone.get_center(), JobMarkers.PICKUP_COLOR, true)
		else:
			_draw_target(job.dropoff_zone.get_center(), JobMarkers.DROPOFF_COLOR, true)

	var pp := world_to_screen(_player.global_position)
	draw_circle(pp, 7.0, Color.WHITE)
	draw_circle(pp, 5.0, PLAYER_COLOR)

	_draw_legend()


## Screen-space [start, end] pairs of each block along `axis` for indices in `r`.
func _block_edges(axis: int, r: Vector2i) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var origin := view_center[axis] - size[axis] * 0.5 / view_scale
	for i in range(r.x, r.y + 1):
		var e0 := _road(axis, i) + CityGenerator.road_width(axis, i) * 0.5
		var e1 := _road(axis, i + 1) - CityGenerator.road_width(axis, i + 1) * 0.5
		out.append((e0 - origin) * view_scale)
		out.append((e1 - origin) * view_scale)
	return out


func _draw_target(world_pos: Vector2, color: Color, primary: bool) -> void:
	var p := world_to_screen(world_pos)
	var r := 8.0 if primary else 5.0
	draw_circle(p, r + 2.0, Color.BLACK)
	draw_circle(p, r, color)
	if primary:
		draw_arc(p, r + 6.0, 0.0, TAU, 32, color, 2.0)


func _draw_legend() -> void:
	var font := ThemeDB.fallback_font
	var fs := 14
	var entries: Array = [
		[D.DOWNTOWN, "Downtown"], [D.COMMERCIAL, "Commercial"], [D.RESIDENTIAL, "Residential"],
		[D.INDUSTRIAL, "Industrial"], [D.PARK, "Park"], [D.PLAZA, "Plaza"],
	]
	var line_h := 20.0
	var hint := "M / Esc close · drag or WASD pan · wheel zoom · Space recenter"
	var panel_h := line_h * (entries.size() + 1) + 16.0
	var panel := Rect2(12, size.y - panel_h - 12, 420, panel_h)
	draw_rect(panel, PANEL)
	var y := panel.position.y + 8.0
	for e in entries:
		draw_rect(Rect2(panel.position.x + 10, y + 3, 14, 14), district_color(e[0]))
		draw_string(font, Vector2(panel.position.x + 32, y + 15), e[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)
		y += line_h
	draw_string(font, Vector2(panel.position.x + 10, y + 15), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)


static func district_color(d: CityGenerator.District) -> Color:
	match d:
		D.DOWNTOWN:
			return Color(0.5, 0.56, 0.7)
		D.COMMERCIAL:
			return Color(0.8, 0.67, 0.5)
		D.INDUSTRIAL:
			return Color(0.45, 0.45, 0.45)
		D.PARK:
			return Color(0.3, 0.56, 0.3)
		D.PLAZA:
			return Color(0.8, 0.76, 0.68)
		_:
			return Color(0.74, 0.5, 0.44)


# --- Generator caches ----------------------------------------------------------

func _sync_cache() -> void:
	var gen := _world.generator
	if gen != _cache_gen or _district_cache.size() > MAX_CACHE:
		_cache_gen = gen
		_road_cache.clear()
		_district_cache.clear()


func _road(axis: int, i: int) -> float:
	var k := Vector2i(axis, i)
	if not _road_cache.has(k):
		_road_cache[k] = _cache_gen.road_pos(axis, i)
	return _road_cache[k]


func _district(idx: Vector2i) -> CityGenerator.District:
	if not _district_cache.has(idx):
		_district_cache[idx] = _cache_gen.block_district(idx)
	return _district_cache[idx]
