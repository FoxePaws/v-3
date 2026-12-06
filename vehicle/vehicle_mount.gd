class_name VehicleMount
extends ItemContainer

@export var slot_id: StringName = &""
@export var allowed_part_types: Array[StringName] = []
@export var attachment_point: Marker3D

var _aligned_instance_id: String = ""


func _ready() -> void:
	capacity = 1
	hide_item_models = false
	super._ready()


func _process(_delta: float) -> void:
	# При загрузке сохранения SaveManager кладёт предмет через ItemContainer.
	# Выравниваем установленную деталь один раз, когда она появилась в слоте.
	var installed := get_installed_part()
	if installed == null:
		_aligned_instance_id = ""
		return

	if installed.instance_id != _aligned_instance_id:
		align_installed_part(installed)


func get_installed_part() -> ItemInstance:
	return get_item_at(0)


func get_vehicle_chassis() -> VehicleChassis:
	if item == null:
		return null

	return item.get_component(VehicleChassis) as VehicleChassis


func align_installed_part(part: ItemInstance) -> void:
	if part == null:
		return

	if attachment_point == null:
		push_warning(
			"VehicleMount '%s': не назначен AttachmentPoint." % slot_id
		)
		_aligned_instance_id = part.instance_id
		return

	var part_component := (
		part.get_component(VehiclePartComponent) as VehiclePartComponent
	)

	var part_marker_local := Transform3D.IDENTITY
	if part_component != null and part_component.mount_marker != null:
		part_marker_local = (
			part.global_transform.affine_inverse()
			* part_component.mount_marker.global_transform
		)

	part.global_transform = (
		attachment_point.global_transform
		* part_marker_local.affine_inverse()
	)

	_aligned_instance_id = part.instance_id
