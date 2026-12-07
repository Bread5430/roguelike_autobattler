extends "res://Units/unit_scenes/ranged_unit_template/ranged_unit_fsm.gd"

## Ranged FSM for units with a min-range dead zone: leave attack for march when too close.
## Does not kite; resumes flow-field march.


func _should_enter_attack() -> bool:
	return ranged_attack.in_range() and not ranged_attack.is_too_close()


func _should_leave_attack() -> bool:
	return not ranged_attack.in_range() or ranged_attack.is_too_close()


func _state_logic(_delta: float) -> void:
	match state:
		states.march:
			ranged_attack.check_new_targets()
			parent.move_vec = target_movement.get_flow_field()

		states.attack:
			ranged_attack.check_new_targets()
			if ranged_attack.check_can_attack() and not ranged_attack.is_too_close():
				ranged_attack.do_attack()
			parent.move_vec = Vector2.ZERO

		states.beaconed:
			ranged_attack.check_new_targets()
			if ranged_attack.check_can_attack() and not ranged_attack.is_too_close():
				ranged_attack.do_attack()
			parent.move_vec = beacon_move_vec

	parent.movement()
