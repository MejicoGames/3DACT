class_name Player
extends CharacterBody3D

## Third-person locomotion motor.
##
## The body stays unrotated so the orbit camera can yaw on its own. Facing is
## applied only to Visual/Model — replace that node with an imported character
## and an AnimationTree. Drive the tree from get_horizontal_speed(),
## is_sprinting(), get_locomotion_state(), is_sliding(), and get_facing_direction().
##
## Combat, dodge, and hitstun should call set_locomotion_enabled(false).
## Gravity still runs; horizontal velocity is left untouched so a dodge can
## own it until locomotion is enabled again.
##
## Moving platforms are AnimatableBody3D nodes on the world layer. This motor
## keeps velocity relative to the platform; move_and_slide adds the platform
## motion, so riders are carried without injecting get_platform_velocity().

enum LocomotionState {
	GROUNDED,
	AIRBORNE,
	SLIDING,
}

@export_group("Movement")
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.5
@export var acceleration: float = 50.0
@export var deceleration: float = 46.0
@export var air_acceleration: float = 14.0
@export var rotation_speed: float = 14.0

@export_group("Jump")
@export var jump_velocity: float = 6.4
@export var coyote_time: float = 0.12
@export var jump_buffer_time: float = 0.12
@export var jump_cut_multiplier: float = 0.5
@export var rise_gravity_multiplier: float = 1.08
@export var fall_gravity_multiplier: float = 1.9
@export var terminal_fall_speed: float = 30.0

@export_group("Slopes")
## Floors steeper than this are walls. Keep it above the slide-start angle so
## steep slopes stay grounded while the motor handles the slide.
@export_range(50.0, 85.0, 0.5) var max_floor_degrees: float = 75.0
## Uphill grade at or below this keeps full speed.
@export_range(0.0, 80.0, 0.5) var full_speed_slope_degrees: float = 30.0
## Uphill grade where speed reaches min_slope_speed_scale. Grades past
## slide_start_degrees slide instead of using this scale.
@export_range(1.0, 85.0, 0.5) var min_speed_slope_degrees: float = 50.0
@export_range(0.05, 1.0, 0.01) var min_slope_speed_scale: float = 0.3
## Surface angle above this starts a downhill slide.
@export_range(1.0, 85.0, 0.5) var slide_start_degrees: float = 50.0
## While already sliding, keep sliding until the surface is below this angle.
@export_range(0.0, 85.0, 0.5) var slide_stop_degrees: float = 40.0
@export var slide_acceleration: float = 16.0
@export var slide_max_speed: float = 11.0

@export_group("Ledges")
@export var ledge_ray_start_height: float = 0.9
@export var ledge_ray_length: float = 1.8
@export var ledge_push_speed: float = 3.4
## A hit only counts when it is this close to the feet. Ground far below a ledge is ignored.
@export var ledge_support_gap: float = 0.45
## Skip the rim push when the floor is steeper than this.
## A capsule on a square corner reports a tilted normal (often near 30°), so this
## stays above that and below the slopes that should only slide.
@export_range(0.0, 80.0, 0.5) var ledge_max_slope_degrees: float = 55.0
## Misses shorter than this do not push, which ignores one-frame ray flicker.
@export var ledge_confirm_time: float = 0.05
@export_flags_3d_physics var ground_probe_mask: int = 1

@export_group("Safety")
@export var fall_reset_height: float = -12.0

## When false, input no longer changes horizontal velocity, facing, or jumps.
var locomotion_enabled: bool = true

var _sprinting: bool = false
var _sliding: bool = false
var _ledge_slipping: bool = false
var _locomotion_state: LocomotionState = LocomotionState.GROUNDED
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _ledge_miss_time: float = 0.0
var _ledge_push_dir: Vector3 = Vector3.ZERO
var _applied_speed_scale: float = 1.0
var _movement_slope_degrees: float = 0.0
var _surface_slope_degrees: float = 0.0
var _spawn_position: Vector3 = Vector3.ZERO

@onready var _model: Node3D = $Visual/Model
@onready var _camera_rig: OrbitCamera = $CameraRig


func _ready() -> void:
	add_to_group(&"player")
	floor_max_angle = deg_to_rad(max_floor_degrees)
	_spawn_position = global_position
	_coyote_timer = coyote_time


func _physics_process(delta: float) -> void:
	_update_jump_timers(delta)
	_update_slide_state()
	_update_ledge(delta)

	var wish_dir: Vector3 = Vector3.ZERO
	if locomotion_enabled:
		wish_dir = _wish_direction(_read_move_input())
		_sprinting = (
			Input.is_action_pressed(&"sprint")
			and not wish_dir.is_zero_approx()
			and not _sliding
		)
	else:
		_sprinting = false

	_apply_gravity(delta)
	if locomotion_enabled:
		if _sliding and is_on_floor():
			_apply_slide(delta)
		else:
			_apply_horizontal_motion(wish_dir, delta)
		_apply_jump_cut()
		_try_jump()

	move_and_slide()

	# Landing happens inside move_and_slide, so a buffered press is consumed
	# on the same physics frame the body becomes grounded.
	if locomotion_enabled and is_on_floor():
		_try_jump()
	if locomotion_enabled:
		if _sliding and is_on_floor():
			_update_facing(_downhill_direction(), delta)
		else:
			_update_facing(wish_dir, delta)

	_refresh_locomotion_state()
	_reset_if_fallen()


func get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_sprinting() -> bool:
	return _sprinting


func is_sliding() -> bool:
	return _sliding


func is_ledge_slipping() -> bool:
	return _ledge_slipping


func get_locomotion_state() -> LocomotionState:
	return _locomotion_state


func get_surface_slope_degrees() -> float:
	return _surface_slope_degrees


func get_movement_slope_degrees() -> float:
	return _movement_slope_degrees


func get_applied_speed_scale() -> float:
	return _applied_speed_scale


## Speed multiplier for an uphill grade. 30° and below stay at 1. 50° is 0.3.
func get_slope_speed_scale(directional_degrees: float) -> float:
	if min_speed_slope_degrees <= full_speed_slope_degrees:
		if directional_degrees <= full_speed_slope_degrees:
			return 1.0
		return min_slope_speed_scale
	var blend: float = smoothstep(
		full_speed_slope_degrees,
		min_speed_slope_degrees,
		directional_degrees
	)
	return lerpf(1.0, min_slope_speed_scale, blend)


func get_facing_direction() -> Vector3:
	return -_model.global_transform.basis.z


func set_locomotion_enabled(enabled: bool) -> void:
	locomotion_enabled = enabled


func _read_move_input() -> Vector2:
	return Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")


func _wish_direction(input_dir: Vector2) -> Vector3:
	if input_dir.length_squared() < 0.0001:
		return Vector3.ZERO
	var direction: Vector3 = _camera_rig.get_yaw_basis() * Vector3(input_dir.x, 0.0, input_dir.y)
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		return Vector3.ZERO
	return direction.normalized()


func _update_jump_timers(delta: float) -> void:
	if is_on_floor():
		_coyote_timer = coyote_time
	else:
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)

	if locomotion_enabled and Input.is_action_just_pressed(&"jump"):
		_jump_buffer_timer = jump_buffer_time
	else:
		_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)


func _update_slide_state() -> void:
	if not is_on_floor():
		_surface_slope_degrees = 0.0
		return
	_surface_slope_degrees = _measure_surface_slope_degrees()
	var stop_degrees: float = minf(slide_stop_degrees, slide_start_degrees - 0.5)
	# A hair of margin keeps a ramp built at exactly 50° in the slow-walk zone.
	var start_degrees: float = slide_start_degrees + 0.2
	if _sliding:
		if _surface_slope_degrees < stop_degrees:
			_sliding = false
	elif _surface_slope_degrees > start_degrees:
		_sliding = true


func _update_ledge(delta: float) -> void:
	_ledge_slipping = false
	_ledge_push_dir = Vector3.ZERO
	if not locomotion_enabled or not is_on_floor() or _sliding:
		_ledge_miss_time = 0.0
		return
	if _surface_slope_degrees > ledge_max_slope_degrees:
		_ledge_miss_time = 0.0
		return
	if _center_ray_hits_ground():
		_ledge_miss_time = 0.0
		return
	_ledge_miss_time += delta
	if _ledge_miss_time < ledge_confirm_time:
		return
	_ledge_push_dir = _overhang_direction()
	_ledge_slipping = not _ledge_push_dir.is_zero_approx()


func _center_ray_hits_ground() -> bool:
	return _is_support_height(_ground_point_below(global_position))


func _overhang_direction() -> Vector3:
	var contact: Vector3 = _support_contact()
	var away: Vector3 = global_position - contact
	away.y = 0.0
	if away.length_squared() < 0.0004:
		return Vector3.ZERO
	return away.normalized()


func _support_contact() -> Vector3:
	var best_alignment: float = 0.35
	var contact := global_position
	var found: bool = false
	for index: int in get_slide_collision_count():
		var slide: KinematicCollision3D = get_slide_collision(index)
		var alignment: float = slide.get_normal().dot(Vector3.UP)
		if alignment > best_alignment:
			best_alignment = alignment
			contact = slide.get_position()
			found = true
	if found:
		return contact
	# Standing still often produces no slide contacts. Sample around the feet.
	var accumulated := Vector3.ZERO
	var hits: int = 0
	var sample_radius: float = 0.3
	for step: int in 8:
		var angle: float = TAU * float(step) / 8.0
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * sample_radius
		var point: Vector3 = _ground_point_below(global_position + offset)
		if _is_support_height(point):
			accumulated += point
			hits += 1
	if hits == 0:
		return global_position
	return accumulated / float(hits)


func _ground_point_below(at: Vector3) -> Vector3:
	var world: World3D = get_world_3d()
	if world == null:
		return Vector3(0.0, -1000.0, 0.0)
	var origin: Vector3 = Vector3(at.x, global_position.y + ledge_ray_start_height, at.z)
	var query := PhysicsRayQueryParameters3D.create(
		origin,
		origin + Vector3(0.0, -ledge_ray_length, 0.0),
		ground_probe_mask
	)
	query.exclude = [get_rid()]
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return Vector3(0.0, -1000.0, 0.0)
	return hit["position"]


func _is_support_height(point: Vector3) -> bool:
	return point.y >= global_position.y - ledge_support_gap


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = 0.0
		return
	if is_on_ceiling() and velocity.y > 0.0:
		velocity.y = 0.0

	var scale: float = fall_gravity_multiplier if velocity.y < 0.0 else rise_gravity_multiplier
	velocity += get_gravity() * scale * delta
	if velocity.y < -terminal_fall_speed:
		velocity.y = -terminal_fall_speed


func _apply_horizontal_motion(wish_dir: Vector3, delta: float) -> void:
	_movement_slope_degrees = _directional_slope_degrees(wish_dir)
	_applied_speed_scale = 1.0
	if is_on_floor() and not wish_dir.is_zero_approx():
		_applied_speed_scale = get_slope_speed_scale(_movement_slope_degrees)
	var speed: float = (sprint_speed if _sprinting else walk_speed) * _applied_speed_scale
	var target: Vector3 = wish_dir * speed + _ledge_push_dir * ledge_push_speed
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(target, _horizontal_accel(wish_dir) * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _apply_slide(delta: float) -> void:
	_movement_slope_degrees = _surface_slope_degrees
	_applied_speed_scale = 0.0
	var downhill: Vector3 = _downhill_direction()
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(downhill * slide_max_speed, slide_acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _horizontal_accel(wish_dir: Vector3) -> float:
	if not is_on_floor():
		return air_acceleration
	if wish_dir.is_zero_approx() and _ledge_push_dir.is_zero_approx():
		return deceleration
	return acceleration


func _apply_jump_cut() -> void:
	if Input.is_action_just_released(&"jump") and velocity.y > 0.0:
		velocity.y *= jump_cut_multiplier


func _try_jump() -> void:
	if _jump_buffer_timer <= 0.0:
		return
	if not is_on_floor() and _coyote_timer <= 0.0:
		return
	velocity.y = jump_velocity
	_jump_buffer_timer = 0.0
	_coyote_timer = 0.0
	_sliding = false
	_ledge_slipping = false
	_ledge_push_dir = Vector3.ZERO
	_ledge_miss_time = 0.0


func _update_facing(wish_dir: Vector3, delta: float) -> void:
	if wish_dir.is_zero_approx():
		return
	var target_yaw: float = atan2(-wish_dir.x, -wish_dir.z)
	var weight: float = 1.0 - exp(-rotation_speed * delta)
	_model.rotation.y = lerp_angle(_model.rotation.y, target_yaw, weight)


func _refresh_locomotion_state() -> void:
	if not is_on_floor():
		_locomotion_state = LocomotionState.AIRBORNE
	elif _sliding:
		_locomotion_state = LocomotionState.SLIDING
	else:
		_locomotion_state = LocomotionState.GROUNDED


func _reset_if_fallen() -> void:
	if global_position.y >= fall_reset_height:
		return
	global_position = _spawn_position
	velocity = Vector3.ZERO
	_sliding = false
	_ledge_slipping = false
	_ledge_push_dir = Vector3.ZERO
	_ledge_miss_time = 0.0
	reset_physics_interpolation()


func _measure_surface_slope_degrees() -> float:
	return rad_to_deg(acos(clampf(get_floor_normal().dot(Vector3.UP), -1.0, 1.0)))


## Signed grade along move_dir. Positive is uphill.
func _directional_slope_degrees(move_dir: Vector3) -> float:
	if not is_on_floor():
		return 0.0
	var horizontal: Vector3 = Vector3(move_dir.x, 0.0, move_dir.z)
	if horizontal.length_squared() < 0.0001:
		return 0.0
	horizontal = horizontal.normalized()
	var normal: Vector3 = get_floor_normal()
	if normal.y <= 0.001:
		return 90.0
	var grade: float = -(normal.dot(horizontal)) / normal.y
	return rad_to_deg(atan(grade))


func _downhill_direction() -> Vector3:
	var normal: Vector3 = get_floor_normal()
	var downhill := Vector3(normal.x, 0.0, normal.z)
	if downhill.length_squared() < 0.0001:
		return Vector3.ZERO
	return downhill.normalized()
