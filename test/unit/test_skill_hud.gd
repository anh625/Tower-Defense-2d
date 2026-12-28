extends GutTest

## Phần 8B: Unit Test bao phủ toàn bộ logic của res://scripts/ui/skill_hud.gd
## - Khởi tạo _ready() (gán sẵn SkillManager, tự tìm trên current_scene và không có SkillManager)
## - Cập nhật UI hồi chiêu (modulate, overlay, nhãn giây "%.1fs")
## - Nút Mưa thiên thạch, nút Đóng băng, vòng ngắm AoEReticle, _process(), _unhandled_input(), vẽ & rung nút

var _preexisting_scene_children: Array[Node] = []


func before_each() -> void:
	ObjectPool.clear_all()
	_preexisting_scene_children.clear()
	if get_tree().current_scene:
		for child in get_tree().current_scene.get_children():
			_preexisting_scene_children.append(child)


func after_each() -> void:
	for p in AudioManager.sfx_pool:
		if is_instance_valid(p):
			p.stop()

	if get_tree().current_scene:
		for child in get_tree().current_scene.get_children():
			if not _preexisting_scene_children.has(child) and is_instance_valid(child):
				child.get_parent().remove_child(child)
				child.free()
	_preexisting_scene_children.clear()
	ObjectPool.clear_all()


func _build_hud(sm: SkillManager = null, disable_auto_process: bool = true) -> SkillHUD:
	var hud := SkillHUD.new()
	hud.skill_manager = sm

	var btn_meteor := Button.new()
	btn_meteor.name = "BtnMeteor"
	btn_meteor.position = Vector2(50.0, 50.0)
	var m_overlay := ProgressBar.new()
	m_overlay.name = "MeteorCooldownOverlay"
	m_overlay.step = 0.01
	var m_label := Label.new()
	m_label.name = "MeteorTimerLabel"
	btn_meteor.add_child(m_overlay)
	btn_meteor.add_child(m_label)
	hud.add_child(btn_meteor)

	var btn_freeze := Button.new()
	btn_freeze.name = "BtnFreeze"
	btn_freeze.position = Vector2(150.0, 50.0)
	var f_overlay := ProgressBar.new()
	f_overlay.name = "FreezeCooldownOverlay"
	f_overlay.step = 0.01
	var f_label := Label.new()
	f_label.name = "FreezeTimerLabel"
	btn_freeze.add_child(f_overlay)
	btn_freeze.add_child(f_label)
	hud.add_child(btn_freeze)

	var reticle := Node2D.new()
	reticle.name = "AoEReticle"
	reticle.visible = true
	hud.add_child(reticle)

	add_child_autofree(hud)
	if disable_auto_process:
		hud.set_process(false)
	return hud


func _make_mouse_click(btn_idx: MouseButton) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn_idx
	ev.pressed = true
	return ev


func _make_key_press(code: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	return ev


# ==============================================================================
# NHÓM 1: KHỞI TẠO & CẬP NHẬT UI COOLDOWN
# ==============================================================================

func test_ready_connects_signals_sets_overlay_max_and_initial_state() -> void:
	var sm := SkillManager.new()
	sm.max_meteor_cooldown = 15.0
	sm.max_freeze_cooldown = 20.0
	add_child_autofree(sm)
	sm.set_process(false)

	var hud := _build_hud(sm)

	assert_same(hud.skill_manager, sm)
	assert_true(hud.btn_meteor.pressed.is_connected(hud.on_meteor_pressed))
	assert_true(hud.btn_freeze.pressed.is_connected(hud.on_freeze_pressed))
	assert_true(sm.cooldown_updated.is_connected(hud.update_skill_cooldowns))
	assert_almost_eq(hud.meteor_cooldown_overlay.max_value, 15.0, 0.001)
	assert_almost_eq(hud.freeze_cooldown_overlay.max_value, 20.0, 0.001)
	assert_false(hud.aoe_reticle.visible)
	assert_true(hud.aoe_reticle.draw.is_connected(hud._on_aoe_reticle_draw))
	assert_false(hud.meteor_cooldown_overlay.visible)
	assert_false(hud.freeze_cooldown_overlay.visible)


func test_ready_auto_finds_skill_manager_and_handles_missing_manager() -> void:
	# 1. Không có SkillManager nào -> không crash, bấm nút chỉ rung an toàn
	var hud_no_sm := _build_hud(null)
	assert_null(hud_no_sm.skill_manager)
	hud_no_sm.on_meteor_pressed()
	hud_no_sm.on_freeze_pressed()
	assert_false(hud_no_sm.is_targeting_meteor)

	# 2. Gắn node tên "SkillManager" vào current_scene -> SkillHUD tự tìm thấy trong _ready()
	if get_tree().current_scene:
		var auto_sm := SkillManager.new()
		auto_sm.name = "SkillManager"
		get_tree().current_scene.add_child(auto_sm)
		auto_sm.set_process(false)

		var hud_auto := _build_hud(null)
		assert_same(hud_auto.skill_manager, auto_sm, "SkillHUD phải tự tìm SkillManager trong current_scene")


func test_update_skill_cooldowns_formats_labels_overlays_and_modulate() -> void:
	var sm := SkillManager.new()
	add_child_autofree(sm)
	sm.set_process(false)
	var hud := _build_hud(sm)

	# 1. Cả 2 sẵn sàng (0.0, 0.0)
	hud.update_skill_cooldowns(0.0, 0.0)
	assert_eq(hud.btn_meteor.modulate, Color.WHITE)
	assert_false(hud.meteor_cooldown_overlay.visible)
	assert_false(hud.meteor_timer_label.visible)
	assert_eq(hud.btn_freeze.modulate, Color.WHITE)
	assert_false(hud.freeze_cooldown_overlay.visible)
	assert_false(hud.freeze_timer_label.visible)

	# 2. Chỉ Meteor hồi chiêu (12.34, 0.0)
	hud.update_skill_cooldowns(12.34, 0.0)
	assert_eq(hud.btn_meteor.modulate, Color(0.65, 0.65, 0.65, 1.0))
	assert_true(hud.meteor_cooldown_overlay.visible)
	assert_almost_eq(hud.meteor_cooldown_overlay.value, 12.34, 0.02)
	assert_true(hud.meteor_timer_label.visible)
	assert_eq(hud.meteor_timer_label.text, "12.3s")
	assert_eq(hud.btn_freeze.modulate, Color.WHITE)
	assert_false(hud.freeze_timer_label.visible)

	# 3. Cả 2 cùng hồi chiêu (5.5, 18.2)
	hud.update_skill_cooldowns(5.5, 18.2)
	assert_eq(hud.meteor_timer_label.text, "5.5s")
	assert_eq(hud.btn_freeze.modulate, Color(0.65, 0.65, 0.65, 1.0))
	assert_true(hud.freeze_cooldown_overlay.visible)
	assert_almost_eq(hud.freeze_cooldown_overlay.value, 18.2, 0.02)
	assert_true(hud.freeze_timer_label.visible)
	assert_eq(hud.freeze_timer_label.text, "18.2s")


# ==============================================================================
# NHÓM 2: TƯƠNG TÁC NÚT BẤM & CHẾ ĐỘ NGẮM VÒNG AOE
# ==============================================================================

func test_on_meteor_pressed_toggles_targeting_without_consuming_cooldown() -> void:
	var sm := SkillManager.new()
	add_child_autofree(sm)
	sm.set_process(false)
	var hud := _build_hud(sm)

	# Bấm lần 1 -> bật ngắm
	hud.btn_meteor.pressed.emit()
	assert_true(hud.is_targeting_meteor)
	assert_true(hud.aoe_reticle.visible)
	assert_true(sm.is_meteor_ready)

	# Bấm lần 2 -> tắt ngắm, vẫn còn sẵn sàng
	hud.btn_meteor.pressed.emit()
	assert_false(hud.is_targeting_meteor)
	assert_false(hud.aoe_reticle.visible)
	assert_true(sm.is_meteor_ready)


func test_on_meteor_pressed_on_cooldown_shakes_button_and_blocks_targeting() -> void:
	var sm := SkillManager.new()
	sm.is_meteor_ready = false
	add_child_autofree(sm)
	sm.set_process(false)
	var hud := _build_hud(sm)
	var orig_x: float = hud.btn_meteor.position.x

	hud.btn_meteor.pressed.emit()
	assert_false(hud.is_targeting_meteor)
	assert_false(hud.aoe_reticle.visible)

	await wait_seconds(0.16)
	assert_almost_eq(hud.btn_meteor.position.x, orig_x, 0.01, "Sau khi rung 0.12s nút phải quay về đúng vị trí X gốc")


func test_on_freeze_pressed_cancels_targeting_casts_and_handles_cooldown() -> void:
	var sm := SkillManager.new()
	sm.freeze_duration = 0.2
	add_child_autofree(sm)
	sm.set_process(false)
	var hud := _build_hud(sm)

	# Đang ngắm thiên thạch -> bấm Đóng băng phải hủy ngắm & kích hoạt đóng băng ngay
	hud.start_meteor_targeting()
	hud.btn_freeze.pressed.emit()

	assert_false(hud.is_targeting_meteor, "Kích hoạt Đóng băng phải tự gọi cancel_targeting()")
	assert_false(hud.aoe_reticle.visible)
	assert_false(sm.is_freeze_ready)
	assert_true(hud.freeze_timer_label.visible)
	assert_eq(hud.freeze_timer_label.text, "20.0s")

	# Bấm lần 2 khi đang hồi chiêu -> rung nút, không lỗi
	var orig_x: float = hud.btn_freeze.position.x
	hud.btn_freeze.pressed.emit()
	await wait_seconds(0.16)
	assert_almost_eq(hud.btn_freeze.position.x, orig_x, 0.01)


func test_process_moves_reticle_only_when_targeting() -> void:
	var sm := SkillManager.new()
	add_child_autofree(sm)
	sm.set_process(false)
	var hud := _build_hud(sm)

	hud.aoe_reticle.global_position = Vector2(999.0, 999.0)
	hud._process(0.016)
	assert_eq(hud.aoe_reticle.global_position, Vector2(999.0, 999.0), "Chưa bật ngắm không được di chuyển reticle")

	hud.is_targeting_meteor = true
	var expected_mouse: Vector2 = hud.get_global_mouse_position()
	hud._process(0.016)
	assert_eq(hud.aoe_reticle.global_position, expected_mouse)


# ==============================================================================
# NHÓM 3: XỬ LÝ INPUT (_unhandled_input), VẼ VÒNG NGẮM & RUNG NÚT
# ==============================================================================

func test_unhandled_input_ignores_inactive_and_cancels_on_right_click_or_escape() -> void:
	var sm := SkillManager.new()
	add_child_autofree(sm)
	sm.set_process(false)
	var hud := _build_hud(sm)

	# Chưa ngắm -> bỏ qua click trái
	hud._unhandled_input(_make_mouse_click(MOUSE_BUTTON_LEFT))
	assert_true(sm.is_meteor_ready)

	# Đang ngắm -> Chuột phải hủy ngắm, không tốn hồi chiêu
	hud.start_meteor_targeting()
	hud._unhandled_input(_make_mouse_click(MOUSE_BUTTON_RIGHT))
	assert_false(hud.is_targeting_meteor)
	assert_false(hud.aoe_reticle.visible)
	assert_true(sm.is_meteor_ready)

	# Đang ngắm -> Phím ESC hủy ngắm, không tốn hồi chiêu
	hud.start_meteor_targeting()
	hud._unhandled_input(_make_key_press(KEY_ESCAPE))
	assert_false(hud.is_targeting_meteor)
	assert_false(hud.aoe_reticle.visible)
	assert_true(sm.is_meteor_ready)


func test_unhandled_input_left_click_casts_meteor_at_mouse_and_updates_hud() -> void:
	var sm := SkillManager.new()
	add_child_autofree(sm)
	sm.set_process(false)
	var hud := _build_hud(sm)

	# Đặt 1 quái đứng đúng tại vị trí con trỏ chuột hiện tại để kiểm tra sát thương rơi trúng
	var mpos: Vector2 = hud.get_global_mouse_position()
	var path := Path2D.new()
	var curve := Curve2D.new()
	curve.add_point(mpos)
	curve.add_point(mpos + Vector2(200.0, 0.0))
	path.curve = curve
	add_child_autofree(path)

	var ed := EnemyData.new()
	ed.max_hp = 200
	ed.armor = 0
	ed.move_speed = 0.0
	ed.base_regen_percent = 0.0
	var enemy := Enemy.new()
	enemy.data = ed
	autofree(enemy)
	path.add_child(enemy)
	enemy.set_physics_process(false)

	hud.start_meteor_targeting()
	hud._unhandled_input(_make_mouse_click(MOUSE_BUTTON_LEFT))

	assert_false(hud.is_targeting_meteor)
	assert_false(hud.aoe_reticle.visible)
	assert_false(sm.is_meteor_ready)
	assert_eq(enemy.current_hp, 120, "Click chuột trái phải thả thiên thạch trúng quái tại vị trí chuột")
	assert_true(hud.meteor_timer_label.visible)
	assert_eq(hud.meteor_timer_label.text, "15.0s")


func test_aoe_reticle_draw_and_shake_button_null_guard() -> void:
	var sm := SkillManager.new()
	sm.meteor_radius = 150.0
	add_child_autofree(sm)
	sm.set_process(false)
	var hud := _build_hud(sm)

	# 1. Vẽ vòng ngắm với SkillManager hợp lệ (radius = 150)
	hud.start_meteor_targeting()
	hud.aoe_reticle.queue_redraw()
	await wait_process_frames(2)

	# 2. Vẽ vòng ngắm với skill_manager = null (fallback radius = 120)
	hud.skill_manager = null
	hud.aoe_reticle.queue_redraw()
	await wait_process_frames(2)

	# 3. Guard _shake_button(null) không crash
	hud._shake_button(null)
	assert_true(hud.aoe_reticle.visible)
