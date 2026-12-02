class_name StageSelect
extends Modal
## Level grid, one world (25 levels) per page, with stars and locks. Opens on
## the world of the current level; arrows or a sideways swipe change the page.
## A press only starts a level when the finger did not scroll or swipe in between.

signal level_chosen(level_id: int)
## A locked cell was tapped (premium gating hooks in here, US-29).
signal locked_tapped(level_id: int, reason: String)

const COLS := 5

var _grid: GridContainer
var _cells := {}  # id -> Button
var _press_scroll := 0
var _press_x := 0.0
var _press_y := 0.0
var _swiped := false
var _summary: Label
var _world := 0
var _world_name: Label
var _world_range: Label
var _prev: Button
var _next: Button


func _init() -> void:
	super("STAGES", 660.0)


func _ready() -> void:
	super._ready()
	Platform.entitlements_changed.connect(refresh)


func _build() -> void:
	_summary = UiStyle.label("", 28, UiStyle.GOLD, true)
	body.add_child(_summary)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	body.add_child(nav)
	_prev = _arrow("‹", -1)
	nav.add_child(_prev)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 0)
	nav.add_child(mid)
	_world_name = UiStyle.label("", 34, Color.WHITE, true)
	mid.add_child(_world_name)
	_world_range = UiStyle.label("", 22, UiStyle.DIM_TEXT)
	mid.add_child(_world_range)
	_next = _arrow("›", 1)
	nav.add_child(_next)
	_grid = GridContainer.new()
	_grid.columns = COLS
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(_grid)
	scroll.scroll_deadzone = 12


func _arrow(text: String, step: int) -> Button:
	var b := UiStyle.ghost_button(text, UiStyle.CYAN, 44)
	b.custom_minimum_size = Vector2(84, 84)
	b.pressed.connect(_flip.bind(step))
	return b


func _on_open() -> void:
	if not visible:  # opening (not a refresh): start at the player's own world
		_world = StageLevels.world_of(StageLevels.current_level())
	_show_world()


func _flip(step: int) -> void:
	var w := clampi(_world + step, 0, StageLevels.worlds().size() - 1)
	if w == _world:
		return
	_world = w
	_show_world()
	UiStyle.touch_scroll(scroll)
	Platform.haptic(Platform.Haptic.LIGHT)


func _show_world() -> void:
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	_cells.clear()
	var worlds := StageLevels.worlds()
	var w: Dictionary = worlds[_world]
	var current := StageLevels.current_level()
	_summary.text = "%d / %d ★" % [SaveData.total_stars(), StageLevels.count() * 3]
	_world_name.text = str(w.name).to_upper()
	_world_range.text = "World %d of %d  ·  Levels %d–%d" % [_world + 1, worlds.size(), int(w.from), int(w.to)]
	_prev.disabled = _world == 0
	_next.disabled = _world == worlds.size() - 1
	for b: Button in [_prev, _next]:
		b.modulate.a = 0.25 if b.disabled else 1.0
	for i in range(int(w.from), int(w.to) + 1):
		var cell := _make_cell(i, i == current)
		_grid.add_child(cell)
		_cells[i] = cell
	_scroll_to.call_deferred(current)


## Sideways swipe anywhere on the open panel flips the page.
func _input(e: InputEvent) -> void:
	if not is_open():
		return
	if e is InputEventScreenTouch and (e as InputEventScreenTouch).index == 0:
		var t := make_input_local(e) as InputEventScreenTouch
		if t.pressed:
			_press_x = t.position.x
			_press_y = t.position.y
		else:
			var dx := t.position.x - _press_x
			_swiped = absf(dx) > 90.0 and absf(dx) > 2.0 * absf(t.position.y - _press_y)
			if _swiped:
				_flip(-1 if dx > 0.0 else 1)
				_clear_swipe.call_deferred()


## The release that ended a swipe must not start a level as well.
func _clear_swipe() -> void:
	await get_tree().process_frame
	_swiped = false


func _make_cell(id: int, is_current: bool) -> Button:
	var lock := lock_reason(id)
	var stars := SaveData.get_stars(id)
	var col := UiStyle.GOLD if is_current else (UiStyle.CYAN if lock == "" else Color(1, 1, 1, 0.5))
	var b := UiStyle.card_button(col, is_current)
	b.custom_minimum_size = Vector2(104, 112)
	b.button_down.connect(func() -> void: _press_scroll = scroll.scroll_vertical)
	b.pressed.connect(_on_cell.bind(id))
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0)
	b.add_child(v)
	if lock == "":
		v.add_child(UiStyle.label(str(id), 40, Color.WHITE, is_current))
		v.add_child(StarsRow.new(stars, 22, false))
	else:
		var ic := NeonIcon.new("crown" if lock == "premium" else "lock", UiStyle.GOLD if lock == "premium" else Color(1, 1, 1, 0.45))
		ic.custom_minimum_size = Vector2(0, 40)
		v.add_child(ic)
		v.add_child(UiStyle.label(str(id), 24, Color(1, 1, 1, 0.45)))
	return b


## "" = playable, "progress" = clear the previous level first, "premium" = gated (US-29).
func lock_reason(id: int) -> String:
	if Premium.stage_level_locked(id):
		return "premium"
	if not StageLevels.is_unlocked(id):
		return "progress"
	return ""


func _scroll_to(id: int) -> void:
	var cell: Control = _cells.get(id)
	if cell == null:
		return
	await get_tree().process_frame
	scroll.ensure_control_visible(cell)


func _on_cell(id: int) -> void:
	if _swiped or absi(scroll.scroll_vertical - _press_scroll) > 8:
		return  # it was a scroll or a swipe, not a tap
	var lock := lock_reason(id)
	if lock != "":
		var cell: Control = _cells[id]
		cell.pivot_offset = cell.size * 0.5
		var t := cell.create_tween()
		t.tween_property(cell, "rotation", 0.08, 0.05)
		t.tween_property(cell, "rotation", -0.08, 0.08)
		t.tween_property(cell, "rotation", 0.0, 0.05)
		Sfx.play_miss()
		Platform.haptic(Platform.Haptic.ERROR)
		locked_tapped.emit(id, lock)
		return
	close()
	level_chosen.emit(id)
