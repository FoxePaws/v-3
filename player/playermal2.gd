class_name Player
extends RigidBody3D

signal jump_started
signal landed

@export_category("References")
@export var camera: Camera3D
@export var camera_3p: Camera3D
@export var camera_pivot: Node3D
@export var camera_pitch_pivot: Node3D
@export var ground_ray_left: RayCast3D
@export var ground_ray_right: RayCast3D
@export var axis_base: Node3D



@export var stats: PlayerStats
@export var equipment: EquipmentComponent
@export var inventory_ui: InventoryUI
@export var hud: Node

@export var right_hand: HandController
@export var left_hand: HandController
@export var hand_interaction_controller: HandInteractionController

@export var seat_interaction_controller: SeatInteractionController

@export var vehicle_interaction_controller: VehicleInteractionController


var is_seated: bool = false


@export_category("Movement")
@export var walk_speed: float = 4.0
@export var sprint_speed: float = 7.0
@export var crouch_speed_multiplier: float = 0.5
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
@export_range(1.0, 179.0, 1.0) var camera_max_yaw_degrees: float = 110.0



var active_hand: HandController = null
var hand_rotation_mode: bool = false
var hand_move_mode: bool = false
var cam: bool = false

# Базовые рассчитанные скорости. Обновляются при пересчёте PlayerStats.
var _stats_walk_speed: float = 4.0
var _stats_sprint_speed: float = 7.0
var _stats_jump_velocity: float = 5.0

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

	# Физическое тело может вращаться только вокруг вертикальной оси.
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	axis_lock_angular_y = false

	target_ray_gap = standing_ray_gap
	_last_body_yaw = rotation.y

	if ground_ray_left != null:
		ground_ray_left.add_exception(self)

	if ground_ray_right != null:
		ground_ray_right.add_exception(self)

	if stats != null:
		if not stats.stats_recalculated.is_connected(_on_stats_recalculated):
			stats.stats_recalculated.connect(_on_stats_recalculated)
		_on_stats_recalculated()

	if equipment != null:
		equipment.player = self

	if right_hand != null:
		right_hand.player = self
		right_hand.is_right_hand = true

	if left_hand != null:
		left_hand.player = self
		left_hand.is_right_hand = false

	if right_hand != null:
		right_hand.set_active(true, false)
		active_hand = right_hand

	if left_hand != null:
		left_hand.set_active(false, false)

	if inventory_ui != null:
		inventory_ui.setup(self)

	recalculate_equipment_stats()

	if hud != null and hud.has_method("bind_stats") and stats != null:
		hud.call("bind_stats", stats)

	if vehicle_interaction_controller != null:
		vehicle_interaction_controller.player = self


func _physics_process(delta: float) -> void:
	if is_seated:
		_jump_requested = false
		_update_camera_pitch(delta)
		return

	# Ниже остаётся существующий код без изменений.
	_compensate_actual_body_yaw()
	_jump_support_lock = maxf(0.0, _jump_support_lock - delta)
	_update_target_ray_gap()
	_update_ground_ray_data()
	_apply_horizontal_movement(delta)
	_update_body_yaw(delta)
	_update_camera_pitch(delta)


func _process(_delta: float) -> void:
	_update_heavy_item_support()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:

	if is_seated:
		_jump_requested = false
		_desired_yaw_rate = 0.0
		return

	if _jump_requested and _has_two_ground_hits():
		var can_jump := (
			stats == null
			or (
				not stats.is_willpower_depleted()
				and stats.consume_stamina(stats.jump_stamina_cost)
			)
		)

		if can_jump:
			var jump_speed := _stats_jump_velocity
			if stats != null:
				jump_speed = stats.get_jump_velocity()

			# Для RigidBody3D импульс равен изменению скорости,
			# умноженному на массу тела.
			state.apply_central_impulse(Vector3.UP * jump_speed * mass)
			_jump_support_lock = jump_support_lock_time
			_previously_supported = false
			jump_started.emit()

		_jump_requested = false
		return

	_jump_requested = false

	# Угловую скорость задаём в физическом callback.
	state.angular_velocity.y = _desired_yaw_rate

	if _jump_support_lock > 0.0:
		_previously_supported = false
		return

	# Виртуальная опора действует только при попадании обоих лучей.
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


func _unhandled_input(event: InputEvent) -> void:
	
	if event.is_action_pressed(&"sit_toggle"):
		if seat_interaction_controller != null:
			seat_interaction_controller.toggle_seat()
		get_viewport().set_input_as_handled()
		return

	
	if event.is_action_pressed(&"inventory"):
		if inventory_ui != null:
			inventory_ui.toggle_player_ui()
		get_viewport().set_input_as_handled()
		return

	if inventory_ui != null and inventory_ui.is_ui_open():
		if event.is_action_pressed(&"ui_cancel"):
			inventory_ui.close_player_ui()
			inventory_ui.close_all_container_windows()
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"cam"):
		_toggle_camera()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"interact"):
		_try_open_container()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"jump"):
		_jump_requested = true
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"drop_item"):
		if active_hand != null:
			active_hand.drop_item()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"transfer_item"):
		transfer_item()
		get_viewport().set_input_as_handled()
		return

	# При открытом курсоре сначала возвращаем захват мыши.
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event.is_action_pressed(&"ui_cancel"):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton:
			var mouse_event := event as InputEventMouseButton
			if mouse_event.pressed:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				get_viewport().set_input_as_handled()
		return

	if (
		vehicle_interaction_controller != null
		and vehicle_interaction_controller.handle_input(event)
	):
		get_viewport().set_input_as_handled()
		return



	if (
		hand_interaction_controller != null
		and hand_interaction_controller.handle_input(event)
	):
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"right_hand_active"):
		_switch_active_hand(right_hand)
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"left_hand_active"):
		_switch_active_hand(left_hand)
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"reset_hand_position"):
		if active_hand != null:
			active_hand.reset_hand_position()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"move_hand"):
		if active_hand != null and not hand_rotation_mode:
			hand_move_mode = true
			active_hand.set_move_mode(true)
		get_viewport().set_input_as_handled()
		return

	if event.is_action_released(&"move_hand"):
		hand_move_mode = false
		if active_hand != null:
			active_hand.set_move_mode(false)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		if _handle_hand_mouse_button(event as InputEventMouseButton):
			return


	if event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
		return

	if event.is_action_pressed(&"grab_item"):
		if active_hand != null:
			active_hand.try_grab()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"throw_item"):
		_throw_active_hand_item()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"primary_action"):
		if active_hand != null:
			active_hand.use_primary_action()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_released(&"primary_action"):
		if active_hand != null and active_hand.held_item != null:
			active_hand.held_item.on_primary_action_released()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"secondary_action"):
		if active_hand != null:
			active_hand.use_secondary_action()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()

func _handle_hand_mouse_button(event: InputEventMouseButton) -> bool:
	if event.button_index == MOUSE_BUTTON_MIDDLE:
		if active_hand != null:
			hand_rotation_mode = event.pressed
			active_hand.set_rotation_mode(hand_rotation_mode)

			# Рука не может одновременно вращаться и перемещаться.
			if hand_rotation_mode:
				hand_move_mode = false
				active_hand.set_move_mode(false)
			elif Input.is_action_pressed(&"move_hand"):
				hand_move_mode = true
				active_hand.set_move_mode(true)

		get_viewport().set_input_as_handled()
		return true

	if active_hand == null or not event.pressed:
		return false

	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		active_hand.adjust_distance(1.0)
		get_viewport().set_input_as_handled()
		return true

	if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		active_hand.adjust_distance(-1.0)
		get_viewport().set_input_as_handled()
		return true

	return false


func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	if active_hand != null and hand_rotation_mode:
		active_hand.rotate_by_mouse(event.relative)
		get_viewport().set_input_as_handled()
		return

	if active_hand != null and hand_move_mode:
		active_hand.move_by_mouse(event.relative)
		get_viewport().set_input_as_handled()
		return

	_rotate_camera_by_mouse(event.relative)


func _toggle_camera() -> void:
	if camera_3p == null or camera == null:
		return

	cam = not cam
	camera_3p.set_current(cam)
	camera.set_current(not cam)


func _on_stats_recalculated() -> void:
	if stats == null:
		return

	# Stats уже учёл экипировку, вес и активные модификаторы.
	_stats_walk_speed = stats.walk_speed
	_stats_sprint_speed = stats.sprint_speed
	_stats_jump_velocity = stats.jump_velocity


func recalculate_equipment_stats() -> void:
	if stats == null:
		return

	var equipped_components: Array[ItemEquip] = []

	if equipment != null:
		for item_variant: Variant in equipment.slots.values():
			var item_instance := item_variant as ItemInstance
			if item_instance == null:
				continue

			var component := item_instance.get_component(ItemEquip) as ItemEquip
			if component != null:
				equipped_components.append(component)

	stats.set_equipment_components(equipped_components)


func _apply_horizontal_movement(delta: float) -> void:
	if camera == null:
		return

	var input_vector := Input.get_vector(
		&"move_left",
		&"move_right",
		&"move_forward",
		&"move_backward"
	)

	var camera_forward := -camera.global_basis.z
	var camera_right := camera.global_basis.x
	camera_forward.y = 0.0
	camera_right.y = 0.0
	camera_forward = camera_forward.normalized()
	camera_right = camera_right.normalized()

	var move_direction := (
		camera_right * input_vector.x
		+ camera_forward * -input_vector.y
	)

	if move_direction.length_squared() > 1.0:
		move_direction = move_direction.normalized()

	var target_speed := _get_move_speed()
	if Input.is_action_pressed(&"slow_walk"):
		target_speed *= slow_walk_multiplier

	var target_velocity := move_direction * target_speed
	var current_velocity := Vector3(linear_velocity.x, 0.0, linear_velocity.z)

	var acceleration := ground_acceleration
	if not _has_two_ground_hits():
		acceleration = air_acceleration

	var required_acceleration := (
		(target_velocity - current_velocity)
		/ maxf(delta, 0.0001)
	).limit_length(acceleration)

	apply_central_force(required_acceleration * mass)

	if (
		stats != null
		and move_direction.length_squared() > 0.0
		and Input.is_action_pressed(&"sprint")
		and not Input.is_action_pressed(&"crouch")
	):
		stats.consume_stamina(stats.sprint_stamina_per_second * delta)


func _get_move_speed() -> float:
	var speed := _stats_walk_speed

	if stats != null and stats.is_exhausted():
		speed *= stats.exhausted_walk_multiplier

	if Input.is_action_pressed(&"crouch"):
		speed = _stats_walk_speed * crouch_speed_multiplier
		if stats != null and stats.is_exhausted():
			speed *= stats.exhausted_walk_multiplier
	elif Input.is_action_pressed(&"sprint"):
		speed = _stats_sprint_speed
		if stats != null and stats.is_exhausted():
			speed *= stats.exhausted_sprint_multiplier

	return maxf(speed, 0.0)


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


func _update_body_yaw(_delta: float) -> void:
	if camera_pivot == null:
		_desired_yaw_rate = 0.0
		return

	var camera_offset := wrapf(camera_pivot.rotation.y, -PI, PI)
	var dead_zone := deg_to_rad(camera_dead_zone_degrees)

	# При движении оставляем небольшую, но ненулевую мёртвую зону.
	if _has_movement_input():
		dead_zone = deg_to_rad(2.0)

	if absf(camera_offset) <= dead_zone:
		_desired_yaw_rate = 0.0
		return

	var turn_error := (
		absf(camera_offset) - dead_zone
	) * signf(camera_offset)

	var turn_gain := 20.0
	_desired_yaw_rate = clampf(
		turn_error * turn_gain,
		-body_turn_speed,
		body_turn_speed
	)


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

	# Компенсируем реальный поворот тела, а не запрошенную скорость.
	camera_pivot.rotation.y = wrapf(
		camera_pivot.rotation.y - actual_yaw_delta,
		-PI,
		PI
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

	# Наклон камеры разделён между camera_pivot и узлом of.
	camera_pitch_pivot.rotation.x = view_pitch - camera_pivot.rotation.x

func _rotate_camera_by_mouse(relative: Vector2) -> void:
	if camera_pivot == null:
		return

	camera_pivot.rotation.y -= relative.x * mouse_sensitivity
	_limit_camera_yaw()

	view_pitch -= relative.y * mouse_sensitivity
	view_pitch = clampf(
		view_pitch,
		deg_to_rad(min_pitch_degrees),
		deg_to_rad(max_pitch_degrees)
	)


func _limit_camera_yaw() -> void:
	if camera_pivot == null:
		return

	var max_yaw := deg_to_rad(camera_max_yaw_degrees)
	camera_pivot.rotation.y = clampf(
		wrapf(camera_pivot.rotation.y, -PI, PI),
		-max_yaw,
		max_yaw
	)


func _has_movement_input() -> bool:
	var input_vector := Input.get_vector(
		&"move_left",
		&"move_right",
		&"move_forward",
		&"move_backward"
	)
	return input_vector.length_squared() > 0.0


func _switch_active_hand(hand: HandController) -> void:
	if hand == null:
		return

	if active_hand == hand:
		hand.set_active(false, true)
		active_hand = null
		hand_rotation_mode = false
		hand_move_mode = false
		return

	if active_hand != null:
		active_hand.set_active(false, false)

	hand_rotation_mode = false
	hand_move_mode = false
	hand.set_active(true, false)
	active_hand = hand


func _throw_active_hand_item() -> void:
	if active_hand == null or active_hand.held_item == null or camera == null:
		return

	var item: ItemInstance = active_hand.held_item
	active_hand.held_item = null
	item.reparent(get_tree().current_scene, true)
	item.enable_collision()
	item.on_throw(-camera.global_basis.z, item.throw_force)


func transfer_item() -> void:
	if right_hand == null or left_hand == null:
		return

	if right_hand.held_item != null and left_hand.held_item == null:
		if not right_hand.held_item.is_heavy():
			_move_item_between_hands(right_hand, left_hand)
		return

	if left_hand.held_item != null and right_hand.held_item == null:
		if not left_hand.held_item.is_heavy():
			_move_item_between_hands(left_hand, right_hand)
		return

	if right_hand.held_item == null or left_hand.held_item == null:
		return
	if right_hand.held_item.is_heavy() or left_hand.held_item.is_heavy():
		return

	_swap_hand_items()


func _move_item_between_hands(
	from_hand: HandController,
	to_hand: HandController
) -> void:
	if from_hand == null or to_hand == null:
		return
	if from_hand.held_item == null or to_hand.held_item != null:
		return
	if to_hand.held_item_point == null:
		return

	var item: ItemInstance = from_hand.held_item
	from_hand.held_item = null
	to_hand.held_item = item
	item.reparent(to_hand.held_item_point, false)
	_attach_item_to_hand(item, to_hand)
	item.current_hand = to_hand


func _swap_hand_items() -> void:
	var right_item: ItemInstance = right_hand.held_item
	var left_item: ItemInstance = left_hand.held_item

	if right_item == null or left_item == null:
		return
	if right_hand.held_item_point == null or left_hand.held_item_point == null:
		return

	right_hand.held_item = left_item
	left_hand.held_item = right_item

	left_item.reparent(right_hand.held_item_point, false)
	_attach_item_to_hand(left_item, right_hand)
	left_item.current_hand = right_hand

	right_item.reparent(left_hand.held_item_point, false)
	_attach_item_to_hand(right_item, left_hand)
	right_item.current_hand = left_hand


func _attach_item_to_hand(
	item: ItemInstance,
	hand: HandController
) -> void:
	if item == null or hand == null or hand.held_item_point == null:
		return

	var grip_point := item.primary_grip_point
	if not hand.is_right_hand:
		grip_point = item.secondary_grip_point

	if grip_point == null:
		item.global_transform = hand.held_item_point.global_transform
		return

	item.global_transform = (
		hand.held_item_point.global_transform
		* grip_point.transform.affine_inverse()
	)


func _update_heavy_item_support() -> void:
	_update_support_for_hand(right_hand, left_hand)
	_update_support_for_hand(left_hand, right_hand)


func _update_support_for_hand(
	holding_hand: HandController,
	support_hand: HandController
) -> void:
	if holding_hand == null or support_hand == null:
		return

	if support_hand.is_active:
		_clear_hand_support(support_hand)
		return

	if holding_hand.held_item == null:
		_clear_hand_support(support_hand)
		return

	var item: ItemInstance = holding_hand.held_item
	if not item.is_heavy() or item.secondary_grip_point == null:
		_clear_hand_support(support_hand)
		return

	if support_hand.held_item != null or support_hand.held_item_point == null:
		_clear_hand_support(support_hand)
		return

	support_hand.supporting_heavy_item = item

	var target_grip: Transform3D = (
		item.global_transform
		* item.secondary_grip_point.transform
	)
	var target_hand_transform: Transform3D = (
		target_grip
		* support_hand.held_item_point.transform.affine_inverse()
	)
	support_hand.global_transform = target_hand_transform


func _clear_hand_support(hand: HandController) -> void:
	if hand == null or hand.supporting_heavy_item == null:
		return

	hand.supporting_heavy_item = null

	if not hand.is_active:
		hand.transform = hand.base_local_transform


func _try_open_container() -> void:
	if camera == null or inventory_ui == null:
		return

	var ray_from := camera.global_position
	var ray_to := ray_from - camera.global_basis.z * 3.0
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to)
	query.exclude = [get_rid()]
	query.collide_with_bodies = true
	query.collide_with_areas = true

	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return

	var node := result.get("collider") as Node
	while node != null:
		var container := node.get_node_or_null("ItemContainer") as ItemContainer
		if container != null:
			inventory_ui.open_container(container)
			return
		node = node.get_parent()
