extends Base_Unit

const DEATH_SPLASH_SCENE := preload("res://Units/unit_scenes/splash_template/splash_projectile.tscn")
const REVIVE_DELAY := 5.0

var _proj_pool: ProjectilePool
var _has_revived: bool = false
var _revive_pending: bool = false
var _revive_timer: float = 0.0
var _big_explosion: bool = false


func post_ready() -> void:
	_proj_pool = get_parent().get_parent().proj_pool
	super.post_ready()


func _apply_upgrade_abilities() -> void:
	match upgrade_path:
		UNIT_UPGRADES.PATH_A:
			_big_explosion = true
		UNIT_UPGRADES.PATH_B:
			pass


func spawn_death_explosion() -> void:
	if _proj_pool == null:
		return
	var proj = _proj_pool.spawn_projectile(DEATH_SPLASH_SCENE)
	if proj == null:
		return
	proj.setup(self, global_position, not faction)
	var boom_damage = 10
	var boom_scale = Vector2(2, 2)
	if _big_explosion:
		boom_damage = 30
		boom_scale = Vector2(4, 4)
	proj.set_properties_via_spawner({
		"damage": boom_damage,
		"flight_time": 0.01,
		"arc_height": 0.0,
		"lifetime_val": 0.01,
	})
	proj.set_target_position(global_position)
	proj.scale = boom_scale


## Called by the "dead" AnimationPlayer track instead of queue_free.
func finish_death() -> void:
	if upgrade_path == UNIT_UPGRADES.PATH_B and not _has_revived:
		_begin_revive()
		return
	queue_free()


func _begin_revive() -> void:
	_has_revived = true
	_revive_pending = true
	_revive_timer = REVIVE_DELAY
	_death_notified = false
	if coll_circle != null:
		coll_circle.set_deferred("disabled", true)
	visible = false
	velocity = Vector2.ZERO
	move_vec = Vector2.ZERO
	if animation != null and animation.is_playing():
		animation.stop()


func _physics_process(delta: float) -> void:
	if _revive_pending:
		_revive_timer -= delta
		if _revive_timer <= 0.0:
			_complete_revive()
		return
	super._physics_process(delta)


func _complete_revive() -> void:
	_revive_pending = false
	curr_hp = max_hp
	visible = true
	if coll_circle != null:
		coll_circle.set_deferred("disabled", false)
	if state_machine != null:
		if state_machine.states.has("march"):
			state_machine.set_state(state_machine.states.march)
		set_start_stop(true)
