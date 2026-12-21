class_name OrbitCamera
extends Node3D

## Third-person orbit camera.
##
## Mouse yaw rotates this rig. Pitch rotates the child SpringArm3D, which casts
## along its local +Z against the world layer and pulls the camera in before it
## clips through floors or walls. [method get_yaw_basis] is the pitch-free basis
## used for camera-relative movement.
##
## Esc (ui_cancel) releases the cursor. A click in the viewport captures it again.

@export_group("Look")
@export var mouse_sensitivity: float = 0.0028
@export var min_pitch_degrees: float = -58.0
@export var max_pitch_degrees: float = 18.0
@export var initial_pitch_degrees: float = -16.0

@export_group("Arm")
@export var spring_length: float = 4.35
@export var camera_margin: float = 0.2
@export_flags_3d_physics var world_collision_mask: int = 1

var _pitch: float = 0.0

@onready var _spring_arm: SpringArm3D = $SpringArm3D


func _ready() -> void:
	_pitch = deg_to_rad(initial_pitch_degrees)
	_spring_arm.spring_length = spring_length
	_spring_arm.margin = camera_margin
	_spring_arm.collision_mask = world_collision_mask
	_spring_arm.rotation = Vector3(_pitch, 0.0, 0.0)
	_exclude_player_body()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		_capture_on_click(event as InputEventMouseButton)
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_apply_look((event as InputEventMouseMotion).relative)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Horizontal basis: local +X is right, local -Z is the camera's flattened forward.
func get_yaw_basis() -> Basis:
	var forward: Vector3 = -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.000001:
		forward = Vector3(0.0, 0.0, -1.0)
	else:
		forward = forward.normalized()
	var right: Vector3 = forward.cross(Vector3.UP).normalized()
	return Basis(right, Vector3.UP, -forward)


func _apply_look(relative: Vector2) -> void:
	rotate_y(-relative.x * mouse_sensitivity)
	_pitch -= relative.y * mouse_sensitivity
	_pitch = clampf(_pitch, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))
	_spring_arm.rotation.x = _pitch


func _capture_on_click(button: InputEventMouseButton) -> void:
	if not button.pressed or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_viewport().set_input_as_handled()


func _exclude_player_body() -> void:
	var body: Node = get_parent()
	if body is CollisionObject3D:
		_spring_arm.add_excluded_object((body as CollisionObject3D).get_rid())
