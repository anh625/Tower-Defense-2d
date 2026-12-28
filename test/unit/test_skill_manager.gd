extends GutTest

## Phần 8A: Unit Test bao phủ toàn bộ logic của res://scripts/managers/skill_manager.gd
## - Giá trị cấu hình mặc định & bộ đếm hồi chiêu (_update_cooldowns / _process)
## - Kỹ năng Mưa thiên thạch: quét AoE trong bán kính, biên, lọc quái chết/node lạ, VFX nổ & sóng xung kích
## - Kỹ năng Đóng băng toàn bản đồ: làm chậm toàn bộ quái, tôn trọng slow_immunity, lớp phủ sương băng

var _path: Path2D
var _preexisting_scene_children: Array[Node] = []


func before_each() -> void:
	ObjectPool.clear_all()

	# Ghi nhận danh sách con hiện có của current_scene để dọn sạch VFX sinh thêm sau mỗi test
	_preexisting_scene_children.clear()
	if get_tree().current_scene:
		for child in get_tree().current_scene.get_children():
			_preexisting_scene_children.append(child)

	# Đường thẳng dài 1000 px từ (0, 0) -> (1000, 0) để progress == global_position.x
	_path = Path2D.new()
	var curve := Curve2D.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(1000.0, 0.0))
	_path.curve = curve
	add_child_autofree(_path)


func after_each() -> void:
	for p in AudioManager.sfx_pool:
		if is_instance_valid(p):
			p.stop()

	# Dọn sạch mọi node VFX (CPUParticles2D, shockwave Node2D, frost CanvasLayer) sinh ra trên current_scene
	if get_tree().current_scene:
		for child in get_tree().current_scene.get_children():
			if not _preexisting_scene_children.has(child) and is_instance_valid(child):
				child.get_parent().remove_child(child)
				child.free()
	_preexisting_scene_children.clear()
	ObjectPool.clear_all()


func _create_skill_manager(disable_auto_process: bool = true) -> SkillManager:
	var sm := SkillManager.new()
	add_child_autofree(sm)
	if disable_auto_process:
		sm.set_process(false)
	return sm


func _create_enemy(
	pos_x: float,
	max_hp: int = 200,
	armor: int = 0,
	slow_immune: bool = false
) -> Enemy:
	var ed := EnemyData.new()
	ed.enemy_id = "test_enemy"
	ed.max_hp = max_hp
	ed.armor = armor
	ed.move_speed = 0.0
	ed.base_regen_percent = 0.0
	ed.slow_immunity = slow_immune

	var enemy := Enemy.new()
	enemy.data = ed
	autofree(enemy)
	_path.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.progress = pos_x
	return enemy


func _get_new_scene_children() -> Array[Node]:
	var added: Array[Node] = []
	if get_tree().current_scene:
		for child in get_tree().current_scene.get_children():
			if not _preexisting_scene_children.has(child) and is_instance_valid(child):
				added.append(child)
	return added


# ==============================================================================
# NHÓM 1: KHỞI TẠO & BỘ ĐẾM HỒI CHIÊU (COOLDOWN)
# ==============================================================================

func test_default_values_and_ready_flags() -> void:
	var sm := _create_skill_manager()

	assert_almost_eq(sm.max_meteor_cooldown, 15.0, 0.0001)
	assert_almost_eq(sm.max_freeze_cooldown, 20.0, 0.0001)
	assert_almost_eq(sm.meteor_radius, 120.0, 0.0001)
	assert_almost_eq(sm.meteor_damage, 80.0, 0.0001)
	assert_almost_eq(sm.freeze_duration, 4.0, 0.0001)
	assert_almost_eq(sm.freeze_slow_ratio, 0.2, 0.0001)
	assert_almost_eq(sm.meteor_cooldown, 0.0, 0.0001)
	assert_almost_eq(sm.freeze_cooldown, 0.0, 0.0001)
	assert_true(sm.is_meteor_ready)
	assert_true(sm.is_freeze_ready)


func test_process_does_not_emit_when_both_skills_ready() -> void:
	var sm := _create_skill_manager()
	watch_signals(sm)

	sm._process(1.0)

	assert_almost_eq(sm.meteor_cooldown, 0.0, 0.0001)
	assert_almost_eq(sm.freeze_cooldown, 0.0, 0.0001)
	assert_signal_not_emitted(sm, "cooldown_updated")


func test_update_cooldowns_decrements_clamps_and_restores_ready_flags() -> void:
	var sm := _create_skill_manager()
	sm.is_meteor_ready = false
	sm.meteor_cooldown = 5.0
	sm.is_freeze_ready = false
	sm.freeze_cooldown = 8.0
	watch_signals(sm)

	# Nhịp 1: giảm 3.0s -> còn (2.0, 5.0)
	sm._process(3.0)
	assert_almost_eq(sm.meteor_cooldown, 2.0, 0.001)
	assert_almost_eq(sm.freeze_cooldown, 5.0, 0.001)
	assert_false(sm.is_meteor_ready)
	assert_false(sm.is_freeze_ready)
	assert_signal_emit_count(sm, "cooldown_updated", 1)

	# Nhịp 2: giảm 3.0s -> meteor kẹp về 0.0 & sẵn sàng, freeze còn 2.0
	sm._process(3.0)
	assert_almost_eq(sm.meteor_cooldown, 0.0, 0.001)
	assert_almost_eq(sm.freeze_cooldown, 2.0, 0.001)
	assert_true(sm.is_meteor_ready)
	assert_false(sm.is_freeze_ready)
	assert_signal_emit_count(sm, "cooldown_updated", 2)

	# Nhịp 3: giảm 5.0s -> freeze kẹp về 0.0 & sẵn sàng
	sm._process(5.0)
	assert_almost_eq(sm.freeze_cooldown, 0.0, 0.001)
	assert_true(sm.is_freeze_ready)
	assert_signal_emit_count(sm, "cooldown_updated", 3)

	# Nhịp 4: cả 2 đã sẵn sàng -> không phát tín hiệu nữa
	sm._process(1.0)
	assert_signal_emit_count(sm, "cooldown_updated", 3)


# ==============================================================================
# NHÓM 2: KỸ NĂNG 1 — MƯA THIÊN THẠCH (METEOR STRIKE)
# ==============================================================================

func test_cast_meteor_strike_aoe_damage_boundary_and_filtering() -> void:
	var sm := _create_skill_manager()
	watch_signals(sm)

	var target_pos := Vector2(200.0, 0.0) # meteor_radius = 120 -> phạm vi [80, 320]
	var e_center := _create_enemy(200.0, 200, 0)  # Cách 0 px -> trúng (-80 HP = 120)
	var e_edge := _create_enemy(320.0, 200, 0)    # Đúng rìa 120 px -> trúng (-80 HP = 120)
	var e_fragile := _create_enemy(150.0, 50, 0)  # Trong tầm, 50 HP -> chết ngay
	var e_outside := _create_enemy(321.0, 200, 0) # Cách 121 px -> ngoài tầm (vẫn 200 HP)
	var e_dead := _create_enemy(200.0, 200, 0)
	e_dead.is_dead = true

	# Node thường nằm lẫn trong group "enemies" -> bỏ qua an toàn
	var fake_node := Node2D.new()
	fake_node.add_to_group("enemies")
	add_child_autofree(fake_node)

	sm.cast_meteor_strike(target_pos)

	assert_false(sm.is_meteor_ready)
	assert_almost_eq(sm.meteor_cooldown, 15.0, 0.001)
	assert_signal_emitted_with_parameters(sm, "cooldown_updated", [15.0, 0.0])

	assert_eq(e_center.current_hp, 120)
	assert_eq(e_edge.current_hp, 120, "Quái nằm đúng rìa distance == meteor_radius phải trúng đòn")
	assert_true(e_fragile.is_dead)
	assert_eq(e_outside.current_hp, 200, "Quái ngoài bán kính không được mất máu")
	assert_eq(e_dead.current_hp, 200, "Quái đã chết không được nhận thêm sát thương")


func test_cast_meteor_strike_ignored_when_on_cooldown() -> void:
	var sm := _create_skill_manager()
	sm.is_meteor_ready = false
	sm.meteor_cooldown = 7.5
	var enemy := _create_enemy(200.0, 200, 0)
	watch_signals(sm)

	sm.cast_meteor_strike(Vector2(200.0, 0.0))

	assert_eq(enemy.current_hp, 200)
	assert_almost_eq(sm.meteor_cooldown, 7.5, 0.001)
	assert_signal_not_emitted(sm, "cooldown_updated")


func test_spawn_meteor_vfx_creates_particles_and_auto_frees_shockwave() -> void:
	var sm := _create_skill_manager()
	var target_pos := Vector2(250.0, 150.0)

	sm.cast_meteor_strike(target_pos)

	var added: Array[Node] = _get_new_scene_children()
	var found_fx: CPUParticles2D = null
	var found_shockwave: Node2D = null
	for n in added:
		if n is CPUParticles2D:
			found_fx = n as CPUParticles2D
		elif n is Node2D:
			found_shockwave = n as Node2D

	if ResourceLoader.exists(SkillManager.EXPLOSION_FX_PATH):
		assert_not_null(found_fx, "Phải sinh hiệu ứng hạt nổ CPUParticles2D")
		assert_eq(found_fx.global_position, target_pos)
		assert_eq(found_fx.scale, Vector2(3.5, 3.5))
		assert_eq(found_fx.color, Color(1.0, 0.35, 0.1, 1.0))

	assert_not_null(found_shockwave, "Phải sinh sóng xung kích Node2D")
	assert_eq(found_shockwave.global_position, target_pos)
	assert_gt(found_shockwave.draw.get_connections().size(), 0)

	# Chờ 0.55s > 0.45s để xác nhận shockwave tự queue_free()
	await wait_seconds(0.55)
	assert_false(is_instance_valid(found_shockwave), "Shockwave phải tự giải phóng sau 0.45s")


# ==============================================================================
# NHÓM 3: KỸ NĂNG 2 — ĐÓNG BĂNG TOÀN BẢN ĐỒ (FREEZE ALL)
# ==============================================================================

func test_cast_freeze_all_slows_all_valid_enemies_and_respects_immunity() -> void:
	var sm := _create_skill_manager()
	watch_signals(sm)

	var e_left := _create_enemy(50.0, 200, 0, false)
	var e_right := _create_enemy(950.0, 200, 0, false)
	var e_immune := _create_enemy(500.0, 200, 0, true)
	var e_dead := _create_enemy(300.0, 200, 0, false)
	e_dead.is_dead = true

	var fake_node := Node2D.new()
	fake_node.add_to_group("enemies")
	add_child_autofree(fake_node)

	sm.cast_freeze_all()

	assert_false(sm.is_freeze_ready)
	assert_almost_eq(sm.freeze_cooldown, 20.0, 0.001)
	assert_signal_emitted_with_parameters(sm, "cooldown_updated", [0.0, 20.0])

	assert_almost_eq(e_left.speed_multiplier, 0.2, 0.001)
	assert_almost_eq(e_left.freeze_timer, 4.0, 0.001)
	assert_almost_eq(e_right.speed_multiplier, 0.2, 0.001)
	assert_almost_eq(e_right.freeze_timer, 4.0, 0.001)
	assert_almost_eq(e_immune.speed_multiplier, 1.0, 0.001, "Quái có slow_immunity không được bị làm chậm")
	assert_almost_eq(e_dead.speed_multiplier, 1.0, 0.001)


func test_cast_freeze_all_ignored_when_on_cooldown() -> void:
	var sm := _create_skill_manager()
	sm.is_freeze_ready = false
	sm.freeze_cooldown = 9.0
	var enemy := _create_enemy(200.0, 200, 0, false)
	watch_signals(sm)

	sm.cast_freeze_all()

	assert_almost_eq(enemy.speed_multiplier, 1.0, 0.001)
	assert_almost_eq(sm.freeze_cooldown, 9.0, 0.001)
	assert_signal_not_emitted(sm, "cooldown_updated")


func test_spawn_freeze_screen_vfx_creates_overlay_and_auto_frees() -> void:
	var sm := _create_skill_manager()
	sm.freeze_duration = 0.15

	sm.cast_freeze_all()

	var added: Array[Node] = _get_new_scene_children()
	var found_canvas: CanvasLayer = null
	for n in added:
		if n is CanvasLayer:
			found_canvas = n as CanvasLayer
			break

	assert_not_null(found_canvas, "Phải tạo CanvasLayer sương băng")
	assert_eq(found_canvas.layer, 5)
	assert_eq(found_canvas.get_child_count(), 1)
	var frost_rect := found_canvas.get_child(0) as ColorRect
	assert_not_null(frost_rect)
	assert_eq(frost_rect.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_almost_eq(frost_rect.color.r, 0.4, 0.01)
	assert_almost_eq(frost_rect.color.g, 0.85, 0.01)
	assert_almost_eq(frost_rect.color.b, 1.0, 0.01)

	# Chờ 0.25s > 0.15s để xác nhận lớp băng tự queue_free()
	await wait_seconds(0.25)
	assert_false(is_instance_valid(found_canvas), "CanvasLayer sương băng phải tự giải phóng sau freeze_duration")
