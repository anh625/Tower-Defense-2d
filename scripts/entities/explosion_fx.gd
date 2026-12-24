extends CPUParticles2D

var is_pooled: bool = false


func _ready() -> void:
	one_shot = true
	if not finished.is_connected(_on_finished):
		finished.connect(_on_finished)
	if not is_pooled:
		emitting = true


func play_at(pos: Vector2, fx_scale: Vector2, fx_color: Color) -> void:
	global_position = pos
	scale = fx_scale
	color = fx_color
	visible = true
	restart()
	emitting = true


func _on_finished() -> void:
	if is_pooled:
		ObjectPool.return_explosion_vfx(self)
	else:
		queue_free()
