class_name VehicleInteractionController
extends Node

@export_flags_3d_physics var interaction_collision_mask: int = 1
@export var interaction_distance: float = 3.0
@export var required_tool_kind: StringName = &"wrench"

var player: Player


func _ready() -> void:
	player = get_parent() as Player


func handle_input(event: InputEvent) -> bool:
	if not event is InputEventMouseButton:
		return false

	var mouse_event := event as InputEventMouseButton
	if (
		mouse_event.button_index != MOUSE_BUTTON_LEFT
		or not mouse_event.pressed
	):
		return false

	var mount := _get_mount_under_cursor()
	if mount == null:
		return false

	# Клик по слоту обрабатываем здесь, не запускаем обычное действие руки.
	_try_interact_with_mount(mount)
	return true


func _try_interact_with_mount(mount: VehicleMount) -> void:
	if player == null or player.active_hand == null:
		return

	var chassis := mount.get_vehicle_chassis()
	if chassis == null:
		return

	var primary_hand := player.active_hand
	var secondary_hand := (
		player.left_hand
		if primary_hand == player.right_hand
		else player.right_hand
	)

	if secondary_hand == null:
		return

	var installed := mount.get_installed_part()

	if installed == null:
		_try_install(chassis, mount, primary_hand, secondary_hand)
	else:
		_try_remove(chassis, mount, primary_hand, secondary_hand)


func _try_install(
	chassis: VehicleChassis,
	mount: VehicleMount,
	part_hand: HandController,
	key_hand: HandController
) -> void:
	var part := part_hand.held_item
	if part == null or key_hand.held_item == null:
		return
	if not _is_required_tool(key_hand.held_item):
		return

	part_hand.held_item = null

	if chassis.install_part(mount, part):
		return

	# Если установка не прошла, предмет остаётся в руке.
	part_hand.held_item = part


func _try_remove(
	chassis: VehicleChassis,
	mount: VehicleMount,
	key_hand: HandController,
	free_hand: HandController
) -> void:
	if key_hand.held_item == null or not _is_required_tool(key_hand.held_item):
		return
	if free_hand.held_item != null:
		return

	var part := chassis.remove_part(mount)
	if part == null:
		return

	_put_item_in_hand(part, free_hand)


func _is_required_tool(candidate: ItemInstance) -> bool:
	var tool := candidate.get_component(ToolItemComponent) as ToolItemComponent
	return tool != null and tool.tool_kind == required_tool_kind


func _put_item_in_hand(
	part: ItemInstance,
	hand: HandController
) -> void:
	if part == null or hand == null or hand.held_item_point == null:
		return

	hand.held_item = part
	part.current_holder = hand
	part.current_hand = hand
	part.disable_collision()
	part.reparent(hand.held_item_point, false)
	hand._attach_item_to_hand(part)


func _get_mount_under_cursor() -> VehicleMount:
	if player == null or player.camera == null:
		return null

	var ray_from := player.camera.global_position
	var ray_to := (
		ray_from
		- player.camera.global_basis.z * interaction_distance
	)

	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to)
	query.collision_mask = interaction_collision_mask
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.exclude = [player]

	var result := (
		player.get_world_3d().direct_space_state.intersect_ray(query)
	)
	if result.is_empty():
		return null

	var node := result.get("collider") as Node
	while node != null:
		if node is VehicleMount:
			return node as VehicleMount
		node = node.get_parent()

	return null
