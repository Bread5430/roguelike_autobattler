extends Attack_Base

@export var proj_scene: PackedScene
@export var proj_pool: Node

@export var flight_time: float = 1.5
@export var arc_height: float = 140.0


func set_proj_pool(pool: Node) -> void:
	proj_pool = pool


func do_attack() -> void:
	var new_projectile = proj_pool.spawn_projectile(proj_scene)
	new_projectile.setup(get_parent(), self.global_position, not get_parent().faction)
	new_projectile.set_properties_via_spawner({
		"damage": get_strike_damage(),
		"flight_time": flight_time,
		"arc_height": arc_height,
		"lifetime_val": flight_time,
	})
	new_projectile.set_target_position(target_unit.global_position)
	super()
