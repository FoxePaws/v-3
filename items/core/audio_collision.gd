extends AudioStreamPlayer3D

# Минимальная скорость для срабатывания звука (защита от дребезжания)
@export var min_impact_speed: float = 1.5
# Скорость для максимальной громкости
@export var max_impact_speed: float = 15.0
# Кулдаун между звуками (в секундах)
@export var cooldown: float = 0.1

var _parent_body: RigidBody3D
var _prev_velocity: Vector3 = Vector3.ZERO
var _can_play_sound: bool = true

func _ready() -> void:
	# Проверяем, что родитель — действительно RigidBody3D
	_parent_body = get_parent() as RigidBody3D
	if not _parent_body:
		push_warning("AudioStreamPlayer3D со звуком удара должен быть дочерним для RigidBody3D!")
		set_physics_process(false)
		return

	# Включаем мониторинг контактов у родителя (если не было включено в инспекторе)
	_parent_body.contact_monitor = true
	if _parent_body.max_contacts_reported < 4:
		_parent_body.max_contacts_reported = 4

	# Подписываемся на сигнал столкновения родителя
	_parent_body.body_entered.connect(_on_parent_body_entered)

func _physics_process(_delta: float) -> void:
	# Читаем скорость у родительского RigidBody3D до удара
	_prev_velocity = _parent_body.linear_velocity

func _on_parent_body_entered(_body: Node) -> void:
	if not _can_play_sound:
		return

	var impact_speed := _prev_velocity.length()

	if impact_speed >= min_impact_speed:
		var weight := clampf(inverse_lerp(min_impact_speed, max_impact_speed, impact_speed), 0.0, 1.0)
		volume_db = lerpf(-20.0, 0.0, weight)
		pitch_scale = randf_range(0.9, 1.1)
		play()

		_can_play_sound = false
		await get_tree().create_timer(cooldown).timeout
		_can_play_sound = true
