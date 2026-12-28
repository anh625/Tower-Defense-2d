extends GutTest

## Phần 5B: Unit Test bao phủ toàn bộ logic của res://scripts/entities/explosion_fx.gd

const EXPLOSION_FX_SCRIPT := preload("res://scripts/entities/explosion_fx.gd")

var _created_fx: Array[CPUParticles2D] = []


func before_each() -> void:
	_created_fx.clear()
	ObjectPool.clear_all()


func after_each() -> void:
	# Xóa mọi node thử nghiệm khỏi pool toàn cục trước khi GUT tự giải phóng để không để lại ref hỏng
	for fx in _created_fx:
		if is_instance_valid(fx): # Chỉ xóa khỏi pool khi instance còn hợp lệ
			ObjectPool._explosion_pool.erase(fx)
	_created_fx.clear()
	ObjectPool.clear_all()


func _create_fx(pooled: bool) -> CPUParticles2D:
	var fx: CPUParticles2D = EXPLOSION_FX_SCRIPT.new()
	fx.is_pooled = pooled
	fx.emitting = false
	_created_fx.append(fx)
	add_child_autofree(fx)
	return fx


func test_ready_standalone_mode_starts_emitting() -> void:
	var fx := _create_fx(false)

	assert_true(fx.one_shot, "one_shot phải luôn bật true trong _ready()")
	assert_true(fx.finished.is_connected(fx._on_finished), "Phải nối tín hiệu finished tới _on_finished()")
	assert_true(fx.emitting, "Chế độ độc lập (is_pooled = false) phải tự động bật emitting")


func test_ready_pooled_mode_waits_inactive() -> void:
	var fx := _create_fx(true)

	assert_true(fx.one_shot)
	assert_true(fx.finished.is_connected(fx._on_finished))
	assert_false(fx.emitting, "Chế độ Pool (is_pooled = true) không được tự phát ngay trong _ready()")


func test_play_at_updates_transform_color_and_starts_emitting() -> void:
	var fx := _create_fx(true)
	fx.visible = false
	fx.emitting = false

	var target_pos := Vector2(150.0, 90.0)
	var target_scale := Vector2(1.5, 1.5)
	var target_color := Color(1.0, 0.5, 0.1, 1.0)

	fx.play_at(target_pos, target_scale, target_color)

	assert_eq(fx.global_position, target_pos)
	assert_eq(fx.scale, target_scale)
	assert_eq(fx.color, target_color)
	assert_true(fx.visible)
	assert_true(fx.emitting)


func test_on_finished_pooled_returns_to_object_pool() -> void:
	var fx := _create_fx(true)
	fx.play_at(Vector2(50.0, 50.0), Vector2.ONE, Color.WHITE)
	ObjectPool._active_explosions = 1

	# Kích hoạt đúng tín hiệu finished để kiểm tra cả kết nối signal lẫn hàm _on_finished()
	fx.finished.emit()
	await wait_process_frames(2)

	assert_true(is_instance_valid(fx), "Chế độ Pool không được queue_free() node")
	assert_false(fx.visible)
	assert_false(fx.emitting)
	assert_eq(ObjectPool._active_explosions, 0)
	assert_true(ObjectPool._explosion_pool.has(fx), "Phải trả node về ObjectPool._explosion_pool")


func test_on_finished_standalone_queues_free() -> void:
	var fx := _create_fx(false)

	fx.finished.emit()
	await wait_process_frames(2)

	assert_false(is_instance_valid(fx), "Chế độ độc lập phải gọi queue_free() khi phát xong")
