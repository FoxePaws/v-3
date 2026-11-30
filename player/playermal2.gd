class_name Player
extends RigidBody3D

signal jump_started
signal landed

@export_category("References")
@export var camera: Camera3D
@export var camera_pivot: Node3D
@export var ground_ray_left: RayCast3D
@export var ground_ray_right: RayCast3D

@export_category("Movement")
@export var walk_speed: float = 4.0
@export var sprint_speed: float = 7.0
@export var crouch_speed: float = 2.0
@export var slow_walk_multiplier: float = 0.55
@export var ground_acceleration: float = 18.0
@export var air_acceleration: float = 5.0
@export var jump_impulse: float = 5.0
@export var jump_support_lock_time: float = 0.25



@export_category("Virtual Ground Support")
@export var standing_ray_gap: float = 0.35
@export var crouching_ray_gap: float = 0.22
@export var deep_crouch_ray_gap: float = 0.12
@export var support_stiffness: float = 8.0
@export var support_damping: float = 7.0
@export var max_support_correction: float = 4.0
@export var axis_base: Node3D


@export_category("Body Rotation")
@export var body_turn_speed: float = 5.0
@export var camera_dead_zone_degrees: float = 35.0


@export_category("Camera")
@export var mouse_sensitivity: float = 0.0025
@export var min_pitch_degrees: float = -85.0
@export var max_pitch_degrees: float = 85.0
@export var vertical_body_follow_speed: float = 5.0
@export var vertical_dead_zone_lower_degrees: float = -25.0
@export var vertical_dead_zone_upper_degrees: float = 25.0
@export var min_body_pitch_degrees: float = -35.0
@export var max_body_pitch_degrees: float = 35.0
@export var camera_pitch_pivot: Node3D # назначить ноду "of"





# Значение, используемое виртуальной опорой в _integrate_forces().
var target_ray_gap: float = 0.35

var view_pitch: float = 0.0

var _left_ground_gap: float = 0.0
var _right_ground_gap: float = 0.0
var _has_left_ground_hit: bool = false
var _has_right_ground_hit: bool = false
var _previously_supported: bool = false
var _jump_requested: bool = false
var _jump_support_lock: float = 0.0
var _desired_yaw_rate: float = 0.0
var _last_body_yaw: float = 0.0


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	can_sleep = false

	# Оставляем физическому телу вращение только вокруг вертикальной оси.
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	axis_lock_angular_y = false

	target_ray_gap = standing_ray_gap
	_last_body_yaw = rotation.y

	if ground_ray_left != null:
		ground_ray_left.add_exception(self)

	if ground_ray_right != null:
		ground_ray_right.add_exception(self)

func _physics_process(delta: float) -> void:
	_compensate_actual_body_yaw()

	_jump_support_lock = maxf(0.0, _jump_support_lock - delta)
	_update_target_ray_gap()
	_update_ground_ray_data()
	_apply_horizontal_movement(delta)
	_update_body_yaw(delta)
	_update_camera_pitch(delta)

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _jump_requested and _has_two_ground_hits():
		state.apply_central_impulse(Vector3.UP * jump_impulse * mass)
		_jump_requested = false
		_jump_support_lock = jump_support_lock_time
		_previously_supported = false
		jump_started.emit()
		return

	_jump_requested = false

	# Угловую скорость тела задаём здесь, в физическом callback.
	state.angular_velocity.y = _desired_yaw_rate

	if _jump_support_lock > 0.0:
		_previously_supported = false
		return

	# Опора компенсирует гравитацию только при попадании обоих лучей.
	if not _has_two_ground_hits():
		_previously_supported = false
		return

	var measured_gap: float = (_left_ground_gap + _right_ground_gap) * 0.5
	var height_error: float = target_ray_gap - measured_gap
	var gravity_magnitude: float = -state.total_gravity.dot(Vector3.UP)
	var vertical_speed: float = state.linear_velocity.dot(Vector3.UP)

	var correction: float = (
		support_stiffness * height_error
		- support_damping * vertical_speed
	)

	correction = clampf(
		correction,
		-gravity_magnitude,
		max_support_correction
	)

	var upward_acceleration: float = gravity_magnitude + correction
	state.apply_central_force(Vector3.UP * upward_acceleration * mass)

	if not _previously_supported:
		landed.emit()

	_previously_supported = true

func _compensate_actual_body_yaw() -> void:
	var current_body_yaw := rotation.y
	var actual_yaw_delta := wrapf(
		current_body_yaw - _last_body_yaw,
		-PI,
		PI
	)

	_last_body_yaw = current_body_yaw

	if camera_pivot == null or is_zero_approx(actual_yaw_delta):
		return

	# Тело уже повернулось на actual_yaw_delta.
	# Компенсируем только этот реально пройденный угол.
	camera_pivot.rotation.y = wrapf(
		camera_pivot.rotation.y - actual_yaw_delta,
		-PI,
		PI
	)



func _update_target_ray_gap() -> void:
	var axis_base_height := 0.0

	if Input.is_action_pressed(&"crouch"):
		if Input.is_action_pressed(&"slow_walk"):
			target_ray_gap = deep_crouch_ray_gap
			axis_base_height = 0.5
		else:
			target_ray_gap = crouching_ray_gap
			axis_base_height = 0.3
	else:
		target_ray_gap = standing_ray_gap
		axis_base_height = 0.0

	if axis_base != null:
		var axis_position := axis_base.position
		axis_position.y = axis_base_height
		axis_base.position = axis_position


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return

	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return

	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_rotate_camera_by_mouse(
				(event as InputEventMouseMotion).relative
			)

	if event.is_action_pressed(&"jump"):
		_jump_requested = true


func _update_ground_ray_data() -> void:
	_has_left_ground_hit = false
	_has_right_ground_hit = false

	if ground_ray_left != null and ground_ray_left.enabled:
		ground_ray_left.force_raycast_update()
		_has_left_ground_hit = ground_ray_left.is_colliding()

		if _has_left_ground_hit:
			_left_ground_gap = (
				ground_ray_left.global_position.y
				- ground_ray_left.get_collision_point().y
			)

	if ground_ray_right != null and ground_ray_right.enabled:
		ground_ray_right.force_raycast_update()
		_has_right_ground_hit = ground_ray_right.is_colliding()

		if _has_right_ground_hit:
			_right_ground_gap = (
				ground_ray_right.global_position.y
				- ground_ray_right.get_collision_point().y
			)


func _has_two_ground_hits() -> bool:
	return _has_left_ground_hit and _has_right_ground_hit


func _apply_horizontal_movement(delta: float) -> void:
	if camera == null:
		return

	var input_vector: Vector2 = Input.get_vector(
		&"move_left",
		&"move_right",
		&"move_forward",
		&"move_backward"
	)

	var camera_forward: Vector3 = -camera.global_basis.z
	var camera_right: Vector3 = camera.global_basis.x

	camera_forward.y = 0.0
	camera_right.y = 0.0

	camera_forward = camera_forward.normalized()
	camera_right = camera_right.normalized()

	var move_direction: Vector3 = (
		camera_right * input_vector.x
		+ camera_forward * -input_vector.y
	)

	if move_direction.length_squared() > 1.0:
		move_direction = move_direction.normalized()

	var target_speed: float = _get_move_speed()

	if Input.is_action_pressed(&"slow_walk"):
		target_speed *= slow_walk_multiplier

	var target_velocity: Vector3 = move_direction * target_speed
	var current_velocity := Vector3(linear_velocity.x, 0.0, linear_velocity.z)

	var acceleration: float = ground_acceleration
	if not _has_two_ground_hits():
		acceleration = air_acceleration

	var velocity_difference: Vector3 = target_velocity - current_velocity
	var required_acceleration: Vector3 = (
		velocity_difference / maxf(delta, 0.0001)
	)
	required_acceleration = required_acceleration.limit_length(acceleration)

	apply_central_force(required_acceleration * mass)


func _get_move_speed() -> float:
	# Присед имеет приоритет над бегом, если действия зажаты одновременно.
	if Input.is_action_pressed(&"crouch"):
		return crouch_speed

	if Input.is_action_pressed(&"sprint"):
		return sprint_speed

	return walk_speed

func _update_body_yaw(_delta: float) -> void:
	if camera_pivot == null:
		_desired_yaw_rate = 0.0
		return

	var camera_offset := wrapf(
		camera_pivot.rotation.y,
		-PI,
		PI
	)

	var dead_zone := deg_to_rad(camera_dead_zone_degrees)

	# При движении мёртвая зона уменьшается, но не до нуля:
	# иначе даже микроскопическая ошибка постоянно запускает поворот.
	if _has_movement_input():
		dead_zone = deg_to_rad(2.0)

	if absf(camera_offset) <= dead_zone:
		_desired_yaw_rate = 0.0
		return

	var turn_error := (
		absf(camera_offset) - dead_zone
	) * signf(camera_offset)

	# Небольшая угловая ошибка даёт небольшую скорость;
	# крупная ограничивается body_turn_speed.
	var turn_gain := 20.0
	_desired_yaw_rate = clampf(
		turn_error * turn_gain,
		-body_turn_speed,
		body_turn_speed
	)



func _update_camera_pitch(delta: float) -> void:
	if camera_pivot == null or camera_pitch_pivot == null:
		return

	var lower_dead_zone := deg_to_rad(vertical_dead_zone_lower_degrees)
	var upper_dead_zone := deg_to_rad(vertical_dead_zone_upper_degrees)
	var pivot_target_pitch := 0.0

	if view_pitch < lower_dead_zone:
		pivot_target_pitch = view_pitch - lower_dead_zone
	elif view_pitch > upper_dead_zone:
		pivot_target_pitch = view_pitch - upper_dead_zone

	pivot_target_pitch = clampf(
		pivot_target_pitch,
		deg_to_rad(min_body_pitch_degrees),
		deg_to_rad(max_body_pitch_degrees)
	)

	var blend := 1.0 - exp(-vertical_body_follow_speed * delta)
	camera_pivot.rotation.x = lerp_angle(
		camera_pivot.rotation.x,
		pivot_target_pitch,
		blend
	)

	# Наклон на обоих узлах в сумме соответствует view_pitch.
	camera_pitch_pivot.rotation.x = view_pitch - camera_pivot.rotation.x



func _rotate_camera_by_mouse(relative: Vector2) -> void:
	if camera_pivot == null:
		return

	camera_pivot.rotation.y -= relative.x * mouse_sensitivity

	view_pitch -= relative.y * mouse_sensitivity
	view_pitch = clampf(
		view_pitch,
		deg_to_rad(min_pitch_degrees),
		deg_to_rad(max_pitch_degrees)
	)


func _has_movement_input() -> bool:
	var input_vector: Vector2 = Input.get_vector(
		&"move_left",
		&"move_right",
		&"move_forward",
		&"move_backward"
	)
	return input_vector.length_squared() > 0.0
