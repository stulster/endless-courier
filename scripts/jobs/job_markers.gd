class_name JobMarkers
extends Node2D
## Highlights each active job's current target: the sidewalk drop zone, the
## building outline, and a pulsing ring visible when zoomed out.

const PICKUP_COLOR := Color(0.3, 0.65, 1.0)
const DROPOFF_COLOR := Color(0.35, 0.95, 0.45)

@export var jobs_path: NodePath

var _jobs: JobManager


func _ready() -> void:
	_jobs = get_node(jobs_path)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 4.0)
	for j in _jobs.jobs:
		var c := PICKUP_COLOR if j.stage == Job.Stage.TO_PICKUP else DROPOFF_COLOR
		var zone := j.current_zone()
		draw_rect(j.current_building().grow(2.0), Color(c, 0.9), false, 3.0)
		draw_rect(zone, Color(c, 0.35 + 0.35 * pulse))
		draw_rect(zone, c, false, 2.0)
		draw_arc(zone.get_center(), 30.0 + 30.0 * pulse, 0.0, TAU, 48, Color(c, 0.7 * (1.0 - pulse)), 3.0)
