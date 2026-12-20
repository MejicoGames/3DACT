class_name Player
extends CharacterBody3D

## Third-person locomotion motor.
##
## The body stays unrotated so the orbit camera can yaw on its own. Facing is
## applied only to Visual/Model — replace that node with an imported character
## and an AnimationTree. Drive the tree from get_horizontal_speed(),
## is_sprinting(), get_locomotion_state(), and get_facing_direction().
##
## Combat, dodge, and hitstun should call set_locomotion_enabled(false).
## Gravity still runs; horizontal velocity is left untouched so a dodge can
## own it until locomotion is enabled again.

enum LocomotionState {
	GROUNDED,
	AIRBORNE,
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

@export_group("Safety")
@export var fall_reset_height: float = -12.0

## When false, input no longer changes horizontal velocity, facing, or jumps.
var locomotion_enabled: bool = true

var _sprinting: bool = false
var _locomotion_state: LocomotionState = LocomotionState.GROUNDED
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _spawn_position: Vector3 = Vector3.ZERO

@onready var _model: Node3D = $Visual/Model
@onready var _camera_rig: OrbitCamera = $CameraRig


func _ready() -> void:
	add_to_group(&"player")
	_spawn_position = global_position
	_coyote_timer = coyote_time


func _physics_process(delta: float) -> void:
	_update_jump_timers(delta)
	var wish_dir: Vector3 = Vector3.ZERO
	if locomotion_enabled:
		wish_dir = _wish_direction(_read_move_input())
		_sprinting = Input.is_action_pressed(&"sprint") and not wish_dir.is_zero_approx()
	else:
		_sprinting = false

	_apply_gravity(delta)
	if locomotion_enabled:
		_apply_horizontal_motion(wish_dir, delta)
		_apply_jump_cut()
		_try_jump()

	move_and_slide()

	# Landing happens inside move_and_slide, so a buffered press is consumed
	# on the same physics frame the body becomes grounded.
	if locomotion_enabled and is_on_floor():
		_try_jump()
	if locomotion_enabled:
		_update_facing(wish_dir, delta)

	_refresh_locomotion_state()
	_reset_if_fallen()


func get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_sprinting() -> bool:
	return _sprinting


func get_locomotion_state() -> LocomotionState:
	return _locomotion_state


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
	var speed: float = sprint_speed if _sprinting else walk_speed
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(wish_dir * speed, _horizontal_accel(wish_dir) * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _horizontal_accel(wish_dir: Vector3) -> float:
	if not is_on_floor():
		return air_acceleration
	if wish_dir.is_zero_approx():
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


func _update_facing(wish_dir: Vector3, delta: float) -> void:
	if wish_dir.is_zero_approx():
		return
	var target_yaw: float = atan2(-wish_dir.x, -wish_dir.z)
	var weight: float = 1.0 - exp(-rotation_speed * delta)
	_model.rotation.y = lerp_angle(_model.rotation.y, target_yaw, weight)


func _refresh_locomotion_state() -> void:
	_locomotion_state = LocomotionState.GROUNDED if is_on_floor() else LocomotionState.AIRBORNE


func _reset_if_fallen() -> void:
	if global_position.y >= fall_reset_height:
		return
	global_position = _spawn_position
	velocity = Vector3.ZERO
	reset_physics_interpolation()
