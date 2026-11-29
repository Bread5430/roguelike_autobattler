extends Node
class_name BandwidthManager

const DEFAULT_MAX_BANDWIDTH: int = 50
## Functionally infinite bandwidth limit for formation editor
const FORMATION_EDITOR_BANDWIDTH_CAP: int = 100000

const BREAKPOINT_FRAC_50: float = 0.5
const BREAKPOINT_FRAC_25: float = 0.25
const BREAKPOINT_FRAC_10: float = 0.10
const BREAKPOINT_HP_50: int = 3
const BREAKPOINT_HP_25: int = 5
const BREAKPOINT_HP_10: int = 7

## Used by [method bandwidth_from_enemy_total] (relic TODO); not applied in prep.
@export var enemy_bandwidth_multiplier: float = 0.8

var max_bandwidth: int = DEFAULT_MAX_BANDWIDTH
var current_bandwidth: int = 0

var _prep_bandwidth_spent: int = 0
var _protected: int = 0
var _combat_fill: int = 0
var _bonus_gold: int = 0
var _active: bool = false
var _combat_started: bool = false
var _bp_50_fired: bool = false
var _bp_25_fired: bool = false
var _bp_10_fired: bool = false
## When true, current_bandwidth tracks spent cost (counts up from 0) instead of remaining budget.
var _cost_tracking_mode: bool = false

signal bandwidth_changed(current: int, max_val: int)


func reset() -> void:
	max_bandwidth = DEFAULT_MAX_BANDWIDTH
	current_bandwidth = 0
	_prep_bandwidth_spent = 0
	_protected = 0
	_combat_fill = 0
	_bonus_gold = 0
	_active = false
	_combat_started = false
	_cost_tracking_mode = false
	_reset_breakpoint_flags()
	_emit_changed()


func begin_prep() -> void:
	_prep_bandwidth_spent = 0
	_protected = 0
	_combat_fill = 0
	_bonus_gold = 0
	_cost_tracking_mode = false
	_combat_started = false
	_reset_breakpoint_flags()
	current_bandwidth = max_bandwidth
	_active = true
	_emit_changed()


## Formation editor: bar starts at 0 / cap; placement increases the numerator by deploy cost.
func begin_formation_cost_tracking(cap: int = FORMATION_EDITOR_BANDWIDTH_CAP) -> void:
	_prep_bandwidth_spent = 0
	_protected = 0
	_combat_fill = 0
	_bonus_gold = 0
	_combat_started = false
	_reset_breakpoint_flags()
	_cost_tracking_mode = true
	max_bandwidth = maxi(0, cap)
	current_bandwidth = 0
	_active = true
	_emit_changed()


func get_spent() -> int:
	return _prep_bandwidth_spent


func get_remaining() -> int:
	if _cost_tracking_mode:
		return maxi(0, max_bandwidth - _prep_bandwidth_spent)
	return current_bandwidth


func get_protected() -> int:
	if _cost_tracking_mode:
		return maxi(0, max_bandwidth - _prep_bandwidth_spent)
	if _combat_started:
		return _protected
	return maxi(0, current_bandwidth)


func get_combat_fill() -> int:
	if not _combat_started or _cost_tracking_mode:
		return 0
	return _combat_fill


func get_potential_losses() -> int:
	return get_combat_fill()


func can_spend(amount: int) -> bool:
	if amount <= 0:
		return true
	if not _active:
		return false
	return _prep_bandwidth_spent + amount <= max_bandwidth


func spend_bandwidth(deploy_cost: int, _loss_cost: int = 0) -> bool:
	if not _active:
		return false
	if deploy_cost < 0:
		deploy_cost = 0
	if deploy_cost == 0:
		return true
	if not can_spend(deploy_cost):
		return false
	if _cost_tracking_mode:
		current_bandwidth += deploy_cost
	else:
		current_bandwidth -= deploy_cost
	_prep_bandwidth_spent += deploy_cost
	_emit_changed()
	return true


func refund_bandwidth(deploy_cost: int, _loss_cost: int = 0) -> void:
	if not _active:
		return
	if deploy_cost < 0:
		deploy_cost = 0
	if deploy_cost == 0:
		return
	if _cost_tracking_mode:
		current_bandwidth = maxi(0, current_bandwidth - deploy_cost)
	else:
		current_bandwidth += deploy_cost
	_prep_bandwidth_spent = maxi(0, _prep_bandwidth_spent - deploy_cost)
	_emit_changed()


func on_combat_start() -> void:
	if not _active or _cost_tracking_mode:
		return
	_protected = maxi(0, current_bandwidth)
	_combat_fill = maxi(0, _prep_bandwidth_spent)
	_combat_started = true
	_reset_breakpoint_flags()
	current_bandwidth = _protected + _combat_fill
	_emit_changed()


## Drains combat fill by deploy cost. Returns breakpoint HP to apply (0 if none).
func on_friendly_unit_died(deploy_cost: int) -> int:
	if not _active or not _combat_started or deploy_cost <= 0:
		return 0
	var before = current_bandwidth
	var drain = mini(deploy_cost, _combat_fill)
	_combat_fill = maxi(0, _combat_fill - drain)
	current_bandwidth = _protected + _combat_fill
	_emit_changed()
	return _collect_breakpoint_hp(before, current_bandwidth)


func increase_max(amount: int) -> void:
	if amount <= 0:
		return
	max_bandwidth += amount
	if _cost_tracking_mode:
		_emit_changed()
		return
	if _combat_started:
		_protected += amount
		current_bandwidth = _protected + _combat_fill
	elif _active:
		current_bandwidth += amount
	_emit_changed()


func set_max_bandwidth(value: int) -> void:
	max_bandwidth = maxi(DEFAULT_MAX_BANDWIDTH, value)
	_emit_changed()


func settle_battle() -> Dictionary:
	_bonus_gold = 0
	if _active and current_bandwidth > 0:
		_bonus_gold = current_bandwidth
	_active = false
	_combat_started = false
	return {"repair_damage": 0, "bonus_gold": _bonus_gold}


func get_bonus_gold() -> int:
	return _bonus_gold


# TODO: relic — scale player bandwidth from enemy bandwidth total.
func bandwidth_from_enemy_total(enemy_total: int) -> int:
	return maxi(0, int(floor(float(enemy_total) * enemy_bandwidth_multiplier)))


func _reset_breakpoint_flags() -> void:
	_bp_50_fired = false
	_bp_25_fired = false
	_bp_10_fired = false


func _collect_breakpoint_hp(before: int, after: int) -> int:
	if max_bandwidth <= 0:
		return 0
	var before_frac = float(before) / float(max_bandwidth)
	var after_frac = float(after) / float(max_bandwidth)
	var hp = 0
	if not _bp_50_fired and before_frac >= BREAKPOINT_FRAC_50 and after_frac < BREAKPOINT_FRAC_50:
		_bp_50_fired = true
		hp += BREAKPOINT_HP_50
	if not _bp_25_fired and before_frac >= BREAKPOINT_FRAC_25 and after_frac < BREAKPOINT_FRAC_25:
		_bp_25_fired = true
		hp += BREAKPOINT_HP_25
	if not _bp_10_fired and before_frac >= BREAKPOINT_FRAC_10 and after_frac < BREAKPOINT_FRAC_10:
		_bp_10_fired = true
		hp += BREAKPOINT_HP_10
	return hp


func _emit_changed() -> void:
	bandwidth_changed.emit(current_bandwidth, max_bandwidth)
