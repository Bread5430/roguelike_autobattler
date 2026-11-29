extends Control
class_name BandwidthBar

const REMAINING_FILL := Color(0.32, 0.62, 0.95, 0.95)
const COMBAT_FILL := Color(0.92, 0.28, 0.22, 0.9)
const TRACK_BG := Color(0.12, 0.12, 0.14, 0.9)
const TICK_COLOR := Color(1.0, 1.0, 1.0, 0.9)
const TICK_WIDTH := 2.0

const BREAKPOINT_TICKS: Array = [
	{"frac": 0.10, "hp": 7},
	{"frac": 0.25, "hp": 5},
	{"frac": 0.50, "hp": 3},
]

@onready var _remaining_bar: ProgressBar = $MarginContainer/VBox/BarStack/RemainingBar
@onready var _loss_rect: ColorRect = $MarginContainer/VBox/BarStack/LossRect
@onready var _label: Label = $MarginContainer/VBox/Label
@onready var _bar_stack: Control = $MarginContainer/VBox/BarStack

var _protected: int = 0
var _combat_fill: int = 0
var _max_val: int = 0
var _ticks: Array[ColorRect] = []
var _tick_labels: Array[Label] = []


func _ready() -> void:
	_remaining_bar.add_theme_stylebox_override("background", _make_style(TRACK_BG))
	_remaining_bar.add_theme_stylebox_override("fill", _make_style(REMAINING_FILL))
	_loss_rect.color = COMBAT_FILL
	_loss_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_remaining_bar.resized.connect(_layout_overlays)
	_build_breakpoint_ticks()
	update_display(0, 0, 0)


func update_display(protected_or_remaining: int, combat_fill: int, max_val: int) -> void:
	_protected = protected_or_remaining
	_combat_fill = combat_fill
	_max_val = max_val
	var cap = maxi(1, max_val)
	_remaining_bar.max_value = float(cap)
	if max_val <= 0:
		_remaining_bar.value = 0.0
	else:
		_remaining_bar.value = float(clampi(_protected, 0, max_val))
	var current = maxi(0, _protected) + maxi(0, _combat_fill)
	if max_val > 0:
		current = mini(current, max_val)
	_label.text = "%d / %d" % [current, max_val]
	call_deferred("_layout_overlays")


func _build_breakpoint_ticks() -> void:
	if _bar_stack == null:
		return
	for entry in BREAKPOINT_TICKS:
		var tick = ColorRect.new()
		tick.color = TICK_COLOR
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar_stack.add_child(tick)
		_ticks.append(tick)
		var hp_label = Label.new()
		hp_label.text = str(int(entry.get("hp", 0)))
		hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hp_label.add_theme_font_size_override("font_size", 10)
		_bar_stack.add_child(hp_label)
		_tick_labels.append(hp_label)


func _layout_overlays() -> void:
	if _loss_rect == null or _remaining_bar == null:
		return
	var bar_size = _remaining_bar.size
	if bar_size.x <= 0.0:
		_loss_rect.visible = false
		_set_ticks_visible(false)
		return
	var cap = float(maxi(1, _max_val))
	var protected_clamped = float(clampi(_protected, 0, _max_val))
	var fill_clamped = float(maxi(0, _combat_fill))
	if _max_val > 0:
		fill_clamped = minf(fill_clamped, float(_max_val) - protected_clamped)
	var unit_w = bar_size.x / cap
	if fill_clamped <= 0.0:
		_loss_rect.visible = false
	else:
		_loss_rect.visible = true
		_loss_rect.position = Vector2(protected_clamped * unit_w, 0.0)
		_loss_rect.size = Vector2(fill_clamped * unit_w, bar_size.y)
	_layout_ticks(bar_size, unit_w)


func _layout_ticks(bar_size: Vector2, unit_w: float) -> void:
	_set_ticks_visible(true)
	for i in BREAKPOINT_TICKS.size():
		if i >= _ticks.size():
			break
		var frac = float(BREAKPOINT_TICKS[i].get("frac", 0.0))
		var x = frac * bar_size.x - TICK_WIDTH * 0.5
		x = clampf(x, 0.0, maxf(0.0, bar_size.x - TICK_WIDTH))
		var tick = _ticks[i]
		tick.position = Vector2(x, 0.0)
		tick.size = Vector2(TICK_WIDTH, bar_size.y)
		if i < _tick_labels.size():
			var hp_label = _tick_labels[i]
			hp_label.reset_size()
			var label_w = maxf(hp_label.size.x, 12.0)
			hp_label.position = Vector2(frac * bar_size.x - label_w * 0.5, -2.0)
			hp_label.size = Vector2(label_w, 12.0)


func _set_ticks_visible(visible_ticks: bool) -> void:
	for tick in _ticks:
		tick.visible = visible_ticks
	for hp_label in _tick_labels:
		hp_label.visible = visible_ticks


func _make_style(color: Color) -> StyleBoxFlat:
	var box = StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(2)
	return box
