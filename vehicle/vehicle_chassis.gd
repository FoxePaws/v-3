class_name VehicleChassis
extends ItemComponent


func get_mounts() -> Array[VehicleMount]:
	var result: Array[VehicleMount] = []

	if item == null:
		return result

	for component: ItemComponent in item.get_components():
		if component is VehicleMount:
			result.append(component as VehicleMount)

	return result


func find_mount(slot_id: StringName) -> VehicleMount:
	for mount: VehicleMount in get_mounts():
		if mount.slot_id == slot_id:
			return mount

	return null


func is_mount_locked(target: VehicleMount) -> bool:
	if target == null:
		return true

	for mount: VehicleMount in get_mounts():
		var installed := mount.get_installed_part()
		if installed == null:
			continue

		var part_component := (
			installed.get_component(VehiclePartComponent)
			as VehiclePartComponent
		)
		if part_component == null:
			continue

		if part_component.blocks_slot_ids.has(target.slot_id):
			return true

	return false


func can_install(
	target: VehicleMount,
	part: ItemInstance
) -> bool:
	if target == null or part == null:
		return false
	if target.get_vehicle_chassis() != self:
		return false
	if target.get_installed_part() != null:
		return false
	if is_mount_locked(target):
		return false

	var part_component := (
		part.get_component(VehiclePartComponent) as VehiclePartComponent
	)
	if part_component == null:
		return false

	if (
		not target.allowed_part_types.is_empty()
		and not target.allowed_part_types.has(part_component.part_type)
	):
		return false

	for required_id: StringName in part_component.requires_empty_slot_ids:
		var required_mount := find_mount(required_id)
		if required_mount == null:
			return false
		if required_mount.get_installed_part() != null:
			return false

	for blocked_id: StringName in part_component.blocks_slot_ids:
		var blocked_mount := find_mount(blocked_id)
		if blocked_mount == null or blocked_mount == target:
			return false

	# Блокируемые слоты могут быть заняты — это намеренно.
	return true


func install_part(
	target: VehicleMount,
	part: ItemInstance
) -> bool:
	if not can_install(target, part):
		return false

	if not target.add_item(part, 0):
		return false

	target.align_installed_part(part)
	return true


func can_remove(target: VehicleMount) -> bool:
	if target == null or target.get_vehicle_chassis() != self:
		return false
	if target.get_installed_part() == null:
		return false

	return not is_mount_locked(target)


func remove_part(target: VehicleMount) -> ItemInstance:
	if not can_remove(target):
		return null

	var part := target.get_installed_part()
	if not target.remove_item(part):
		return null

	return part
