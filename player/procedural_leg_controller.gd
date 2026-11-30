class_name ProceduralLegController
extends Node3D

signal foot_contact(foot_index: int, world_position: Vector3)

@export_category("Player")
@export var player: Player

@export_category("Left leg")
@export var left_orbit_axis: Node3D
@export var left_orbit_marker: Node3D
@export var left_ground_ray: RayCast3D
@export var left_ik_target: Node3D

@export_category("Right leg")
@export var right_orbit_axis: Node3D
@export var right_orbit_marker: Node3D
@export var right_ground_ray: RayCast3D
@export var right_ik_target: Node3D

@export_category("Ray settings")
@export var ray_start_height: float = 0.35
@export var ray_length: float = 1.5
@export var foot_surface_offset: float = 0.03

@export_category("Orbit radius from speed")
@export var radius_per_speed: float = 0.0875
@export var walking_radius_multiplier: float = 1.0
@export var crouching_radius_multiplier: float = 0.5
@export var running_radius_multiplier: float = 1.5
@export var maximum_orbit_radius: float = 0.8
@export var minimum_orbit_radius: float = 0.05
@export var radius_transition_speed: float = 5.0

@export_category("Orbit movement")
@export var maximum_orbit_speed: float = 12.0
@export var movement_direction_threshold: float = 0.1
@export var direction_turn_speed: float = 8.0

@export_category("Step sound")
@export var step_audio: AudioStreamPlayer3D

var _current_radius: float = 0.0
var _left_was_at_ground: bool = false
var _right_was_at_ground: bool = false
var _left_ray_base_x: float = 0.0
var _right_ray_base_x: float = 0.0


func _ready() -> void:
	if left_ground_ray != null:
		_left_ray_base_x = left_ground_ray.position.x
		_configure_ray(left_ground_ray)

	if right_ground_ray != null:
		_right_ray_base_x = right_ground_ray.position.x
		_configure_ray(right_ground_ray)


func _physics_process(delta: float) -> void:
	if player == null:
		return

	var target_radius := _get_target_radius()
	_current_radius = move_toward(
		_current_radius,
		target_radius,
		radius_transition_speed * delta
	)

	_set_orbit_radius(left_orbit_marker, _current_radius)
	_set_orbit_radius(right_orbit_marker, _current_radius)

	_update_controller_direction(delta)
	_rotate_orbits(delta)

	_update_foot(
		left_orbit_marker,
		left_ground_ray,
		left_ik_target,
		_left_ray_base_x,
		0,
		delta
	)

	_update_foot(
		right_orbit_marker,
		right_ground_ray,
		right_ik_target,
		_right_ray_base_x,
		1,
		delta
	)


func _update_controller_direction(delta: float) -> void:
	var input_vector := Input.get_vector(
		&"move_left",
		&"move_right",
		&"move_forward",
		&"move_backward"
	)

	if input_vector.length() < movement_direction_threshold:
		return

	if player.camera == null:
		return

	var camera_forward := -player.camera.global_basis.z
	var camera_right := -player.camera.global_basis.x

	camera_forward.y = 0.0
	camera_right.y = 0.0

	camera_forward = camera_forward.normalized()
	camera_right = camera_right.normalized()

	var world_direction := (
		camera_right * input_vector.x
		+ camera_forward * -input_vector.y
	).normalized()

	var local_direction := (
		player.global_basis.inverse() * world_direction
	).normalized()

	var raw_yaw := atan2(local_direction.x, -local_direction.z)
	var target_yaw := wrapf(raw_yaw, -PI, PI)
	var yaw_limit := deg_to_rad(95.0)

	# Складываем направление назад в переднюю полусферу,
	# чтобы контроллер ног не разворачивался на 180 градусов.
	if target_yaw > yaw_limit:
		target_yaw -= PI
	elif target_yaw < -yaw_limit:
		target_yaw += PI

	var current_yaw := wrapf(rotation.y, -PI, PI)
	var weight := 1.0 - exp(-direction_turn_speed * delta)
	rotation.y = lerp_angle(current_yaw, target_yaw, weight)


func _rotate_orbits(delta: float) -> void:
	if _current_radius < minimum_orbit_radius:
		return

	var horizontal_velocity := Vector3(
		player.linear_velocity.x,
		0.0,
		player.linear_velocity.z
	)
	var horizontal_speed := horizontal_velocity.length()

	if horizontal_speed < 0.05:
		return

	var angular_speed := minf(
		horizontal_speed / maxf(_current_radius, 0.001),
		maximum_orbit_speed
	)

	# Определяем, движется ли игрок вперёд или назад относительно
	# направления контроллера ног.
	var controller_forward := -global_basis.z
	controller_forward.y = 0.0
	controller_forward = controller_forward.normalized()

	var movement_direction := horizontal_velocity.normalized()
	var forward_amount := controller_forward.dot(movement_direction)
	var direction_sign := 1.0

	if forward_amount < 0.0:
		direction_sign = -1.0

	if left_orbit_axis != null:
		left_orbit_axis.rotate_x(
			-angular_speed * direction_sign * delta
		)

	if right_orbit_axis != null:
		right_orbit_axis.rotate_x(
			-angular_speed * direction_sign * delta
		)


func _get_target_radius() -> float:
	var horizontal_speed := Vector2(
		player.linear_velocity.x,
		player.linear_velocity.z
	).length()

	if horizontal_speed < 0.1:
		return 0.0

	var mode_multiplier := walking_radius_multiplier

	# Присед имеет приоритет, если одновременно зажаты crouch и sprint.
	if Input.is_action_pressed(&"crouch"):
		mode_multiplier = crouching_radius_multiplier
	elif Input.is_action_pressed(&"sprint"):
		mode_multiplier = running_radius_multiplier

	var target_radius := (
		horizontal_speed
		* radius_per_speed
		* mode_multiplier
	)

	return minf(target_radius, maximum_orbit_radius)


func _set_orbit_radius(marker: Node3D, radius: float) -> void:
	if marker == null:
		return

	var marker_position := marker.position
	marker_position.z = -absf(radius)
	marker.position = marker_position


func _update_foot(
	orbit_marker: Node3D,
	ground_ray: RayCast3D,
	ik_target: Node3D,
	ray_base_x: float,
	foot_index: int,
	delta: float
) -> void:
	if orbit_marker == null:
		return
	if ground_ray == null:
		return
	if ik_target == null:
		return

	# Луч берёт только локальную Z-координату орбитального маркера.
	var marker_in_controller := to_local(orbit_marker.global_position)
	var ray_local_position := ground_ray.position
	ray_local_position.x = ray_base_x
	ray_local_position.y = ray_start_height
	ray_local_position.z = marker_in_controller.z

	ground_ray.position = ray_local_position
	ground_ray.target_position = Vector3.DOWN * ray_length
	ground_ray.force_raycast_update()

	var target_world := orbit_marker.global_position
	var has_ground := ground_ray.is_colliding()
	var contact_world := Vector3.ZERO

	if has_ground:
		contact_world = ground_ray.get_collision_point()

	var was_at_limit: bool
	if foot_index == 0:
		was_at_limit = _left_was_at_ground
	else:
		was_at_limit = _right_was_at_ground

	var weight := 1.0 - exp(-12.0 * delta)

	# Сначала рассчитываем, куда IK-цель переместилась бы без ограничения.
	var next_world := ik_target.global_position.lerp(target_world, weight)
	var at_ground_limit := false

	if has_ground:
		var ground_limit_y := contact_world.y + foot_surface_offset

		# Если движение цели уводит её под поверхность, нога упирается в ограничение.
		at_ground_limit = next_world.y <= ground_limit_y
		next_world.y = maxf(next_world.y, ground_limit_y)

	ik_target.global_position = next_world

	if foot_index == 0:
		_left_was_at_ground = at_ground_limit
	else:
		_right_was_at_ground = at_ground_limit

	# Звук — только при первом попадании в ограничение, не каждый кадр.
	if at_ground_limit and not was_at_limit:
		_emit_step(foot_index, contact_world)



func _configure_ray(ray: RayCast3D) -> void:
	ray.target_position = Vector3.DOWN * ray_length
	ray.enabled = true

	if player != null:
		ray.add_exception(player)


func _emit_step(foot_index: int, world_position: Vector3) -> void:
	foot_contact.emit(foot_index, world_position)

	if step_audio != null:
		step_audio.global_position = world_position
		step_audio.play()
