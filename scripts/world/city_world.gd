class_name CityWorld
extends Node2D
## Streams CityChunks in and out around a target node.

signal regenerated(seed: int)

## 0 = pick a random seed on start.
@export var world_seed := 0
## Chunks within this Chebyshev distance of the target's chunk are kept loaded.
@export var load_radius := 2
## Max chunks built per frame while streaming (spawn/regenerate builds all at once).
@export var chunks_per_frame := 2
@export var target_path: NodePath
## If false, nothing is generated until someone calls regenerate() (main does, after reading the save).
@export var auto_start := true

var generator: CityGenerator
var _target: Node2D
var _chunks: Dictionary = {}  # Vector2i -> CityChunk
var _queue: Array[Vector2i] = []
var _center := Vector2i.ZERO


func _ready() -> void:
	_target = get_node(target_path)
	if auto_start:
		regenerate(world_seed)


## Builds the city for `new_seed` (0 = random) and puts the target at `place_at`,
## or at spawn_point() if null.
func regenerate(new_seed: int, place_at: Variant = null) -> void:
	if new_seed == 0:
		new_seed = randi() | 1
	world_seed = new_seed
	for c in _chunks.values():
		c.queue_free()
	_chunks.clear()
	_queue.clear()
	generator = CityGenerator.new(world_seed)
	_target.global_position = place_at if place_at is Vector2 else spawn_point()
	_center = CityGenerator.world_to_chunk(_target.global_position)
	_refresh_wanted()
	_flush(_queue.size())
	regenerated.emit(world_seed)


## Always on a road intersection, so never inside a building.
func spawn_point() -> Vector2:
	return Vector2(generator.road_pos(0, 0), generator.road_pos(1, 0))


func loaded_chunk_count() -> int:
	return _chunks.size()


func _process(_delta: float) -> void:
	var c := CityGenerator.world_to_chunk(_target.global_position)
	if c != _center:
		_center = c
		_refresh_wanted()
	_flush(chunks_per_frame)


func _refresh_wanted() -> void:
	# Unload with one chunk of hysteresis so walking along a border doesn't thrash.
	for coord: Vector2i in _chunks.keys():
		var d := coord - _center
		if maxi(absi(d.x), absi(d.y)) > load_radius + 1:
			_chunks[coord].queue_free()
			_chunks.erase(coord)
	_queue.clear()
	for dx in range(-load_radius, load_radius + 1):
		for dy in range(-load_radius, load_radius + 1):
			var coord := _center + Vector2i(dx, dy)
			if not _chunks.has(coord):
				_queue.append(coord)
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - _center).length_squared() < (b - _center).length_squared())


func _flush(budget: int) -> void:
	while budget > 0 and not _queue.is_empty():
		var coord: Vector2i = _queue.pop_front()
		var chunk := CityChunk.new()
		chunk.setup(generator, coord)
		add_child(chunk)
		_chunks[coord] = chunk
		budget -= 1
