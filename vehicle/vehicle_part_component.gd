class_name VehiclePartComponent
extends ItemComponent

@export var part_type: StringName = &""
@export var requires_empty_slot_ids: Array[StringName] = []
@export var blocks_slot_ids: Array[StringName] = []
@export var mount_marker: Marker3D
