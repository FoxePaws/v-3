class_name SeatController
extends Node3D

@export var priority: int = 0
@export var seat_area: Area3D
@export var sit_marker: Marker3D
@export var exit_marker: Marker3D
@export var left_foot_marker: Marker3D
@export var right_foot_marker: Marker3D

var occupant: Player = null

var _saved_parent: Node = null
var _saved_freeze: bool = false
var _saved_freeze_mode: int = 0
var _saved_collision_layer: int = 0
var _saved_collision_mask: int = 0

var _saved_player_left_ray_enabled: bool = false
var _saved_player_right_ray_enabled: bool = false
var _saved_leg_controller_processing: bool = false
var _saved_leg_left_ray_enabled: bool = false
var _saved_leg_right_ray_enabled: bool = false


func _ready() -> void:
	if seat_area == null:
		seat_area = get_node_or_null("SeatArea") as Area3D

	if seat_area == null:
		push_error("SeatController: не назначен SeatArea.")
		return

	seat_area.body_entered.connect(_on_body_entered)
	seat_area.body_exited.connect(_on_body_exited)


func is_available() -> bool:
	return occupant == null


func try_occupy(player: Player) -> bool:
	if player == null or not is_available():
		return false

	if sit_marker == null or left_foot_marker == null or right_foot_marker == null:
		push_error("SeatController: назначь SitMarker и маркеры обеих стоп.")
		return false

	var leg_controller := player.get_node_or_null(
		"procedural_leg"
	) as ProceduralLegController

	_saved_parent = player.get_parent()
	_saved_freeze = player.freeze
	_saved_freeze_mode = player.freeze_mode
	_saved_collision_layer = player.collision_layer
	_saved_collision_mask = player.collision_mask

	_saved_player_left_ray_enabled = (
		player.ground_ray_left != null
		and player.ground_ray_left.enabled
	)
	_saved_player_right_ray_enabled = (
		player.ground_ray_right != null
		and player.ground_ray_right.enabled
	)

	if leg_controller != null:
		_saved_leg_controller_processing = leg_controller.is_physics_processing()
		_saved_leg_left_ray_enabled = (
			leg_controller.left_ground_ray != null
			and leg_controller.left_ground_ray.enabled
		)
		_saved_leg_right_ray_enabled = (
			leg_controller.right_ground_ray != null
			and leg_controller.right_ground_ray.enabled
		)

	occupant = player
	player.is_seated = true
	player.linear_velocity = Vector3.ZERO
	player.angular_velocity = Vector3.ZERO

	# Отключаем столкновения игрока и лучи, связанные с опорой на землю.
	player.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	player.freeze = true
	player.collision_layer = 0
	player.collision_mask = 0

	if player.ground_ray_left != null:
		player.ground_ray_left.enabled = false
	if player.ground_ray_right != null:
		player.ground_ray_right.enabled = false

	if leg_controller != null:
		leg_controller.set_physics_process(false)

		if leg_controller.left_ground_ray != null:
			leg_controller.left_ground_ray.enabled = false
		if leg_controller.right_ground_ray != null:
			leg_controller.right_ground_ray.enabled = false

	# Прикрепляем к сиденью и задаём позу.
	player.reparent(self, true)
	player.global_transform = sit_marker.global_transform

	# Цели ног выставляются только при посадке, а не каждый кадр.
	if leg_controller != null:
		if leg_controller.left_ik_target != null:
			leg_controller.left_ik_target.global_transform = (
				left_foot_marker.global_transform
			)
		if leg_controller.right_ik_target != null:
			leg_controller.right_ik_target.global_transform = (
				right_foot_marker.global_transform
			)

	return true


func release_player(player: Player) -> void:
	if player == null or occupant != player:
		return

	if exit_marker != null:
		player.global_transform = exit_marker.global_transform

	player.is_seated = false

	if _saved_parent != null and is_instance_valid(_saved_parent):
		player.reparent(_saved_parent, true)

	player.collision_layer = _saved_collision_layer
	player.collision_mask = _saved_collision_mask
	player.freeze_mode = _saved_freeze_mode
	player.freeze = _saved_freeze
	player.linear_velocity = Vector3.ZERO
	player.angular_velocity = Vector3.ZERO
	player.sleeping = false

	var leg_controller := player.get_node_or_null(
		"procedural_leg"
	) as ProceduralLegController

	if player.ground_ray_left != null:
		player.ground_ray_left.enabled = _saved_player_left_ray_enabled
	if player.ground_ray_right != null:
		player.ground_ray_right.enabled = _saved_player_right_ray_enabled

	if leg_controller != null:
		if leg_controller.left_ground_ray != null:
			leg_controller.left_ground_ray.enabled = _saved_leg_left_ray_enabled
		if leg_controller.right_ground_ray != null:
			leg_controller.right_ground_ray.enabled = _saved_leg_right_ray_enabled

		leg_controller.set_physics_process(_saved_leg_controller_processing)

	occupant = null
	_saved_parent = null


func _on_body_entered(body: Node3D) -> void:
	var player := body as Player
	if player == null:
		return

	var controller := player.get_node_or_null(
		"SeatInteractionController"
	) as SeatInteractionController

	if controller != null:
		controller.add_nearby_seat(self)


func _on_body_exited(body: Node3D) -> void:
	var player := body as Player
	if player == null:
		return

	var controller := player.get_node_or_null(
		"SeatInteractionController"
	) as SeatInteractionController

	if controller != null:
		controller.remove_nearby_seat(self)
