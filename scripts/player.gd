extends CharacterBody2D
## Top-down courier. WASD/arrows to move, mouse wheel to zoom, B to get on/off the bike.
## No sprint (docs/DESIGN.md). Speed comes only from upgrades: shoes scale walking;
## the bike is fast on road asphalt and slow everywhere else.

const BIKE_ROAD_SPEED := 420.0
const BIKE_OFFROAD_SPEED := 90.0

@export var speed := Job.BASE_WALK_SPEED
@export var zoom_range := Vector2(0.5, 3.0)
@export var world_path: NodePath

## False while a full-screen UI (map, phone) owns the movement keys.
var controls_enabled := true
## Set from Progress (shoes).
var walk_multiplier := 1.0
var has_bike := false:
	set(v):
		has_bike = v
		if not v:
			riding = false
var riding := false:
	set(v):
		riding = v and has_bike
		queue_redraw()

var _facing := 0.0
var _world: CityWorld

@onready var camera: Camera2D = $Camera2D


func _ready() -> void:
	if not world_path.is_empty():
		_world = get_node(world_path)


func current_speed() -> float:
	if riding:
		var on_road := _world != null and _world.generator != null and _world.generator.is_on_road(global_position)
		return BIKE_ROAD_SPEED if on_road else BIKE_OFFROAD_SPEED
	return speed * walk_multiplier


func toggle_bike() -> void:
	riding = not riding


func _physics_process(_delta: float) -> void:
	var dir := Vector2.ZERO
	if controls_enabled:
		dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity = dir * current_speed()
	move_and_slide()
	if dir != Vector2.ZERO and not is_equal_approx(dir.angle(), _facing):
		_facing = dir.angle()
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.0 / 1.1)


func _zoom(factor: float) -> void:
	var z := clampf(camera.zoom.x * factor, zoom_range.x, zoom_range.y)
	camera.zoom = Vector2(z, z)


func _draw() -> void:
	if riding:
		var fwd := Vector2.from_angle(_facing)
		var side := fwd.orthogonal()
		var frame := PackedVector2Array([fwd * 11 + side * 2, fwd * 11 - side * 2, -fwd * 11 - side * 2, -fwd * 11 + side * 2])
		draw_colored_polygon(frame, Color(0.15, 0.15, 0.18))
		draw_circle(fwd * 9, 2.5, Color(0.3, 0.3, 0.32))
		draw_circle(-fwd * 9, 2.5, Color(0.3, 0.3, 0.32))
	draw_circle(Vector2(2, 2), 6.0, Color(0, 0, 0, 0.3))
	draw_circle(Vector2.ZERO, 6.0, Color(0.95, 0.45, 0.2))
	draw_circle(Vector2.from_angle(_facing) * 4.0, 2.5, Color(1, 0.9, 0.75))
