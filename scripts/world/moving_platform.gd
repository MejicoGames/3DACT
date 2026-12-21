class_name MovingPlatform
extends AnimatableBody3D

## Linear ping-pong platform moved in _physics_process before the player.
##
## Constant speed is what Jolt's AnimatableBody3D reports cleanly between
## physics ticks, so a rider stays put on the deck instead of lagging behind
## a speeding-up sine wave. sync_to_physics feeds that motion to
## CharacterBody3D.move_and_slide. This node uses a lower physics priority
## than the player so the deck pose is current first.

@export var travel_distance: float = 4.0
@export var cycle_seconds: float = 4.0
@export var move_axis: Vector3 = Vector3(1, 0, 0)
## Initial offset along the travel, from -1 (one end) to 1 (the other).
@export_range(-1.0, 1.0, 0.01) var start_phase: float = 0.0
@export var platform_color: Color = Color(0.3, 0.66, 0.72, 1)

var _origin: Vector3 = Vector3.ZERO
var _offset: float = 0.0
var _direction: float = 1.0
var _axis: Vector3 = Vector3.RIGHT


func _ready() -> void:
	sync_to_physics = true
	collision_layer = 1
	collision_mask = 1
	process_physics_priority = -20
	_axis = move_axis
	if _axis.length_squared() < 0.0001:
		_axis = Vector3.RIGHT
	_axis = _axis.normalized()
	_origin = global_position
	var half: float = maxf(travel_distance, 0.0) * 0.5
	_offset = clampf(start_phase, -1.0, 1.0) * half
	_apply_color()


func _physics_process(delta: float) -> void:
	var half: float = maxf(travel_distance, 0.0) * 0.5
	if half <= 0.001:
		return
	var speed: float = (travel_distance * 2.0) / maxf(cycle_seconds, 0.05)
	_offset += _direction * speed * delta
	if _offset >= half:
		_offset = half
		_direction = -1.0
	elif _offset <= -half:
		_offset = -half
		_direction = 1.0
	global_position = _origin + _axis * _offset


func _apply_color() -> void:
	var mesh_instance: MeshInstance3D = get_node_or_null("Mesh") as MeshInstance3D
	if mesh_instance == null:
		return
	var material := StandardMaterial3D.new()
	material.albedo_color = platform_color
	material.roughness = 0.62
	mesh_instance.material_override = material
