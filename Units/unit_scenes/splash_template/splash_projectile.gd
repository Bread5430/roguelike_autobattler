extends Base_Projectile

## Lobbed splash: short visual parabola, then AOE explode on landing.

@export var flight_time: float = 1.0
@export var arc_height: float = 30.0

var _start_pos: Vector2 = Vector2.ZERO
var _end_pos: Vector2 = Vector2.ZERO
var _flight_elapsed: float = 0.0
var _in_flight: bool = false
var _exploding: bool = false


func on_spawned() -> void:
	is_active = true
	_in_flight = false
	_exploding = false
	_flight_elapsed = 0.0
	monitoring = false
	if col_shape:
		col_shape.disabled = true
	sprite.animation = &"default"
	if trail_particles:
		trail_particles.emitting = SettingsManager.particles_enabled


func set_target_position(target_position: Vector2) -> void:
	_start_pos = global_position
	_end_pos = target_position
	_flight_elapsed = 0.0
	_in_flight = true
	_exploding = false
	var to_end: Vector2 = _end_pos - _start_pos
	if to_end.length_squared() > 0.0001:
		direction = to_end.normalized()
		rotation = direction.angle()
	# On-spot callers (e.g. death splash) should detonate immediately.
	var duration: float = flight_time
	if to_end.length_squared() < 1.0:
		duration = 0.01
	lifetime.start(duration)


func _physics_process(delta: float) -> void:
	if not is_active or not _in_flight or _exploding:
		return
	_flight_elapsed += delta
	var t: float = clampf(_flight_elapsed / maxf(flight_time, 0.001), 0.0, 1.0)
	var flat: Vector2 = _start_pos.lerp(_end_pos, t)
	var height: float = -sin(t * PI) * arc_height
	global_position = flat + Vector2(0.0, height)


func _on_lifetime_timeout() -> void:
	_in_flight = false
	_exploding = true
	global_position = _end_pos
	monitoring = true
	if col_shape:
		col_shape.disabled = false
	# Minor Bug - explode triggers returnto pool even if
	# the projectile has already been pooled when battle ends
	# by proj_pool.return_all_active
	animation.play("explode")


func _on_body_entered(body) -> void:
	if body.faction == target_faction:
		activate_hit_effect(body)
		# Do not return to pool since this needs to hit multiple things
