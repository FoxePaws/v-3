extends CanvasLayer

@onready var controls_helpui: PanelContainer = $PanelContainer

var is_open: bool = false
var current_tween: Tween

func _ready() -> void:
	# Делаем окно полностью прозрачным и слегка уменьшенным на старте
	controls_helpui.modulate.a = 0.0
	controls_helpui.scale = Vector2(0.9, 0.9)
	controls_helpui.hide()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("Controls_HelpUI"):
		toggle_window()
		
func toggle_window() -> void:
	is_open = not is_open
	
	# Если предыдущая анимация еще идет (игрок быстро жмет кнопку), прерываем её
	if current_tween and current_tween.is_valid():
		current_tween.kill()
	
	# Создаем новый Tween и настраиваем плавность (замедление в конце)
	current_tween = create_tween().set_parallel(true)
	current_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	
	if is_open:
		controls_helpui.show()
		# Плавно возвращаем непрозрачность и нормальный масштаб за 0.25 секунды
		current_tween.tween_property(controls_helpui, "modulate:a", 1.0, 0.25)
		current_tween.tween_property(controls_helpui, "scale", Vector2.ONE, 0.25)
	else:
		# Плавно делаем прозрачным и чуть уменьшаем
		current_tween.tween_property(controls_helpui, "modulate:a", 0.0, 0.2)
		current_tween.tween_property(controls_helpui, "scale", Vector2(0.9, 0.9), 0.2)
		# Прячем узел полностью только ПОСЛЕ завершения анимации
		current_tween.chain().tween_callback(controls_helpui.hide)
