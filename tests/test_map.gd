extends "res://tests/harness.gd"
## CityMap view-math tests (no scene needed). Run: see tests/harness.gd, or tests/run_all.sh.

const MapScript = preload("res://scripts/ui/city_map.gd")


func _tests() -> Array[String]:
	return [
		"test_screen_world_roundtrip",
		"test_zoom_keeps_cursor_point",
		"test_zoom_clamped",
	]


func _make_map() -> MapScript:
	var m: MapScript = MapScript.new()
	m.size = Vector2(1280, 720)
	m.view_center = Vector2(12345, -6789)
	m.view_scale = 0.1
	return m


func test_screen_world_roundtrip() -> void:
	var m := _make_map()
	for s in [Vector2.ZERO, Vector2(640, 360), Vector2(1280, 720), Vector2(17, 600)]:
		_check(m.world_to_screen(m.screen_to_world(s)).is_equal_approx(s), "roundtrip failed at %s" % s)
	_check(m.world_to_screen(m.view_center).is_equal_approx(m.size * 0.5), "view centre not at screen centre")
	m.free()


func test_zoom_keeps_cursor_point() -> void:
	var m := _make_map()
	var cursor := Vector2(200, 500)
	var before := m.screen_to_world(cursor)
	m.zoom_at(cursor, 1.15)
	m.zoom_at(cursor, 1.15)
	m.zoom_at(cursor, 1.0 / 1.15)
	_check(m.screen_to_world(cursor).distance_to(before) < 0.01, "world point under cursor moved while zooming")
	m.free()


func test_zoom_clamped() -> void:
	var m := _make_map()
	for n in 100:
		m.zoom_at(Vector2.ZERO, 2.0)
	_check(is_equal_approx(m.view_scale, MapScript.ZOOM_RANGE.y), "zoom in not clamped")
	for n in 100:
		m.zoom_at(Vector2.ZERO, 0.5)
	_check(is_equal_approx(m.view_scale, MapScript.ZOOM_RANGE.x), "zoom out not clamped")
	m.free()
