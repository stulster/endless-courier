class_name Phone
extends PanelContainer
## The courier's phone: job offers, the upgrade shop, and starting a new city.
## Built in code. Keys while open: 1–3 pick the numbered entry, A/D (or arrows) switch tabs.

signal toggled(open: bool)
signal new_game_requested

enum Tab { JOBS, SHOP, CITY }

const TAB_NAMES := ["Jobs", "Shop", "City"]
const DIM := Color(0.65, 0.66, 0.7)
const ACCENT := Color(0.35, 0.95, 0.45)
const SHOE_TIER_NAMES := ["I", "II", "III"]

@export var jobs_path: NodePath
@export var world_path: NodePath

var _jobs: JobManager
var _world: CityWorld
var _tab := Tab.JOBS
var _content: VBoxContainer
var _tab_buttons: Array[Button] = []
## Numbered entries on the current tab, in key order (1, 2, 3...).
var _choices: Array[Button] = []
var _confirm_new_game := false


func _ready() -> void:
	_jobs = get_node(jobs_path)
	_world = get_node(world_path)
	_build()
	hide()
	_jobs.changed.connect(func() -> void:
		if visible:
			refresh())


func open() -> void:
	_confirm_new_game = false
	refresh()
	show()
	toggled.emit(true)


func close() -> void:
	hide()
	toggled.emit(false)


func show_tab(t: Tab) -> void:
	_tab = t
	_confirm_new_game = false
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("move_left"):
		show_tab(posmod(_tab - 1, TAB_NAMES.size()) as Tab)
	elif event.is_action_pressed("move_right"):
		show_tab(posmod(_tab + 1, TAB_NAMES.size()) as Tab)
	elif event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.physical_keycode - KEY_1
		if n >= 0 and n < _choices.size():
			if not _choices[n].disabled:
				_choices[n].pressed.emit()
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()


# --- Layout --------------------------------------------------------------------

func _build() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.1, 0.96)
	style.border_color = Color(0.32, 0.33, 0.38)
	style.set_border_width_all(3)
	style.set_corner_radius_all(18)
	style.set_content_margin_all(16)
	add_theme_stylebox_override("panel", style)
	custom_minimum_size = Vector2(380, 520)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	var tabs := HBoxContainer.new()
	root.add_child(tabs)
	for i in TAB_NAMES.size():
		var b := Button.new()
		b.text = TAB_NAMES[i]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(show_tab.bind(i))
		tabs.add_child(b)
		_tab_buttons.append(b)

	_content = VBoxContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	root.add_child(_content)

	var hint := Label.new()
	hint.text = "1–3 select · A/D tabs · P / Esc close"
	hint.add_theme_color_override("font_color", DIM)
	hint.add_theme_font_size_override("font_size", 13)
	root.add_child(hint)


func refresh() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	_choices.clear()
	for i in _tab_buttons.size():
		_tab_buttons[i].set_pressed_no_signal(i == _tab)
	match _tab:
		Tab.JOBS:
			_build_jobs()
		Tab.SHOP:
			_build_shop()
		Tab.CITY:
			_build_city()


func _build_jobs() -> void:
	_jobs.refresh_offers()
	var p := _jobs.progress
	_label("Bag %d/%d   ·   $%d" % [_jobs.jobs.size(), p.bag_capacity(), p.money])
	if _jobs.bag_full():
		_label("Bag full: deliver what you're carrying first.", DIM)
	for i in _jobs.offers.size():
		var o := _jobs.offers[i]
		var text := "[%d]  %s  →  %s\n      ~%d blocks   ·   %s   ·   $%d" % [
			i + 1, _district(o.pickup_district), _district(o.dropoff_district),
			roundi(o.route_length / CityGenerator.ROAD_SPACING), _fmt_time(o.time_limit), o.base_pay]
		var b := _choice(text, func() -> void: _jobs.accept(i))
		b.disabled = _jobs.bag_full()
	if _jobs.offers.is_empty():
		_label("No offers right now.", DIM)
	_label("New offers appear once you've moved on.", DIM)


func _build_shop() -> void:
	var p := _jobs.progress
	_label("$%d" % p.money)
	var shoe_name := "Shoes %s" % SHOE_TIER_NAMES[mini(p.shoes, SHOE_TIER_NAMES.size() - 1)]
	_shop_entry(Progress.Item.SHOES, "%s  ·  +%d%% walk speed" % [shoe_name, roundi(Progress.SHOE_SPEED_STEP * 100)],
		"Shoes  ·  maxed (+%d%%)" % roundi((p.walk_speed_multiplier() - 1.0) * 100))
	_shop_entry(Progress.Item.BAG, "Bigger bag  ·  carry %d jobs" % (p.bag_capacity() + 1),
		"Bag  ·  maxed (%d jobs)" % p.bag_capacity())
	_shop_entry(Progress.Item.BIKE, "Bicycle  ·  fast on roads, slow elsewhere",
		"Bicycle  ·  owned (B to ride / walk)")


func _shop_entry(item: Progress.Item, text: String, maxed_text: String) -> void:
	var p := _jobs.progress
	var price := p.price(item)
	if price < 0:
		_label(maxed_text, ACCENT)
		return
	var b := _choice("[%d]  %s\n      $%d" % [_choices.size() + 1, text, price], func() -> void: _jobs.buy(item))
	b.disabled = not p.can_buy(item)


func _build_city() -> void:
	_label("City seed %d" % _world.world_seed)
	_label("Everything autosaves.", DIM)
	var text := "[1]  Press again to confirm: money, upgrades\n      and jobs are lost" if _confirm_new_game \
		else "[1]  New city (new game)"
	_choice(text, func() -> void:
		if _confirm_new_game:
			_confirm_new_game = false
			new_game_requested.emit()
		else:
			_confirm_new_game = true
			refresh())


func _label(text: String, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", color)
	_content.add_child(l)
	return l


func _choice(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	_content.add_child(b)
	_choices.append(b)
	return b


static func _fmt_time(seconds: float) -> String:
	var s := ceili(seconds)
	return "%d:%02d" % [s / 60, s % 60]


static func _district(d: CityGenerator.District) -> String:
	return String(CityGenerator.District.keys()[d]).capitalize()
