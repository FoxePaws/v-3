class_name SeatInteractionController
extends Node

@export var player: Player

var nearby_seats: Array[SeatController] = []
var current_seat: SeatController = null


func _ready() -> void:
	if player == null:
		player = get_parent() as Player


func add_nearby_seat(seat: SeatController) -> void:
	if seat == null or nearby_seats.has(seat):
		return

	nearby_seats.append(seat)


func remove_nearby_seat(seat: SeatController) -> void:
	nearby_seats.erase(seat)


func toggle_seat() -> void:
	if player == null:
		return

	if current_seat != null:
		current_seat.release_player(player)
		current_seat = null
		return

	var best_seat: SeatController = null

	for seat in nearby_seats:
		if not is_instance_valid(seat) or not seat.is_available():
			continue

		if best_seat == null or seat.priority > best_seat.priority:
			best_seat = seat

	if best_seat == null:
		return

	if best_seat.try_occupy(player):
		current_seat = best_seat
