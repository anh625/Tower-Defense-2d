extends GutTest

## Phần 9B: Unit Test bao phủ toàn bộ logic của res://scripts/ui/level_select.gd (class_name SelectLevel)
## - Tự động sao lưu & khôi phục user://savegame.json (SaveManager)
## - Kiểm thử hiển thị khóa/mở, LockIcon1..3, ảnh sao STAR_FILLED/STAR_EMPTY, độ mờ modulate.a và tự làm mới theo tín hiệu

const SAVE_PATH: String = "user://savegame.json"


class SpySelectLevel extends SelectLevel:
	var back_calls: int = 0
	var requested_levels: Array[int] = []

	func go_to_main_menu() -> void:
		back_calls += 1

	func go_to_level(level_id: int) -> void:
		requested_levels.append(level_id)


var _created_selects: Array[SelectLevel] = []
var _had_original_save: bool = false
var _original_save_content: String = ""


func before_each() -> void:
	_created_selects.clear()
	get_tree().paused = false

	_had_original_save = FileAccess.file_exists(SAVE_PATH)
	_original_save_content = ""
	if _had_original_save:
		var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if f:
			_original_save_content = f.get_as_text()
			f.close()
	SaveManager.reset_to_default()


func after_each() -> void:
	# 1. Gỡ và giải phóng SelectLevel TRƯỚC khi khôi phục SaveManager
	for s in _created_selects:
		if is_instance_valid(s):
			if s.get_parent():
				s.get_parent().remove_child(s)
			s.free()
	_created_selects.clear()

	for p in AudioManager.sfx_pool:
		if is_instance_valid(p):
			p.stop()
	get_tree().paused = false

	# 2. Khôi phục nguyên trạng SaveManager và user://savegame.json
	if _had_original_save:
		var rf := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if rf:
			rf.store_string(_original_save_content)
			rf.close()
		SaveManager.load_progress()
	else:
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(SAVE_PATH)
		SaveManager.reset_to_default()


func _attach_level_select_ui(sl: SelectLevel, with_lock_icons: bool = true) -> void:
	var back := Button.new()
	back.name = "BackBtn"
	sl.add_child(back)

	var cards := HBoxContainer.new()
	cards.name = "LevelsContainer"
	for i in range(1, 4):
		var card := VBoxContainer.new()
		card.name = "Level%dCard" % i

		var btn := Button.new()
		btn.name = "Level%dBtn" % i
		btn.icon = SelectLevel.LOCK_ICON
		if with_lock_icons:
			var lock := TextureRect.new()
			lock.name = "LockIcon%d" % i
			btn.add_child(lock)
		card.add_child(btn)

		var stars_box := HBoxContainer.new()
		stars_box.name = "Stars%dContainer" % i
		for s_idx in range(3):
			var star_rect := TextureRect.new()
			star_rect.name = "Star_%d" % (s_idx + 1)
			stars_box.add_child(star_rect)
		card.add_child(stars_box)

		cards.add_child(card)
	sl.add_child(cards)


func _build_select_level(with_ui: bool = true, with_lock_icons: bool = true) -> SelectLevel:
	var sl := SelectLevel.new()
	if with_ui:
		_attach_level_select_ui(sl, with_lock_icons)
	_created_selects.append(sl)
	add_child(sl)
	return sl


func _build_spy_select_level() -> SpySelectLevel:
	var sl := SpySelectLevel.new()
	_attach_level_select_ui(sl, true)
	_created_selects.append(sl)
	add_child(sl)
	return sl


func _assert_stars_box_textures(stars_box: HBoxContainer, expected_filled: int) -> void:
	var children := stars_box.get_children()
	assert_eq(children.size(), 3)
	for i in range(3):
		var sr := children[i] as TextureRect
		var expected_tex: Texture2D = SelectLevel.STAR_FILLED if i < expected_filled else SelectLevel.STAR_EMPTY
		assert_same(sr.texture, expected_tex, "Ngôi sao thứ %d không khớp texture mong đợi" % (i + 1))


# ==============================================================================
# NHÓM 1: HẰNG SỐ, KHỞI TẠO & HIỂN THỊ TRẠNG THÁI MÀN CHƠI
# ==============================================================================

func test_constants_and_ready_unpauses_and_connects_signals() -> void:
	assert_not_null(SelectLevel.STAR_FILLED)
	assert_not_null(SelectLevel.STAR_EMPTY)
	assert_not_null(SelectLevel.LOCK_ICON)

	get_tree().paused = true
	var sl := _build_select_level(true)

	assert_false(get_tree().paused, "_ready() phải đặt get_tree().paused = false")
	assert_true(sl.back_btn.pressed.is_connected(sl.go_to_main_menu))
	assert_true(SaveManager.save_imported_success.is_connected(sl.refresh_level_buttons))
	assert_gt(sl.level_1_btn.pressed.get_connections().size(), 0)
	assert_gt(sl.level_2_btn.pressed.get_connections().size(), 0)
	assert_gt(sl.level_3_btn.pressed.get_connections().size(), 0)


func test_refresh_level_buttons_default_state() -> void:
	var sl := _build_select_level(true)

	# Màn 1: mở khóa, 0 sao
	assert_false(sl.level_1_btn.disabled)
	assert_eq(sl.level_1_btn.text, "LEVEL 1")
	assert_null(sl.level_1_btn.icon)
	assert_false(sl.level_1_btn.get_node("LockIcon1").visible)
	assert_almost_eq(sl.stars_1_container.modulate.a, 1.0, 0.001)
	_assert_stars_box_textures(sl.stars_1_container, 0)

	# Màn 2 & 3: đang khóa, hiện LockIcon, hàng sao mờ alpha = 0.4
	for pair in [[sl.level_2_btn, sl.stars_2_container, "LEVEL 2", "LockIcon2"], [sl.level_3_btn, sl.stars_3_container, "LEVEL 3", "LockIcon3"]]:
		var btn: Button = pair[0]
		var box: HBoxContainer = pair[1]
		assert_true(btn.disabled)
		assert_eq(btn.text, pair[2])
		assert_null(btn.icon)
		assert_true(btn.get_node(pair[3]).visible)
		assert_almost_eq(box.modulate.a, 0.4, 0.001)
		_assert_stars_box_textures(box, 0)


func test_update_single_level_ui_partial_unlock_and_locked_stars_hidden() -> void:
	SaveManager.current_process.unlocked_levels.assign([1, 2])
	# Cố tình gán level_stars["3"] = 3 dù Màn 3 vẫn đang khóa -> vẫn phải hiện 0 sao đầy
	SaveManager.current_process.level_stars = {"1": 3, "2": 2, "3": 3}

	var sl := _build_select_level(true)

	assert_false(sl.level_1_btn.disabled)
	assert_false(sl.level_1_btn.get_node("LockIcon1").visible)
	assert_almost_eq(sl.stars_1_container.modulate.a, 1.0, 0.001)
	_assert_stars_box_textures(sl.stars_1_container, 3)

	assert_false(sl.level_2_btn.disabled)
	assert_false(sl.level_2_btn.get_node("LockIcon2").visible)
	assert_almost_eq(sl.stars_2_container.modulate.a, 1.0, 0.001)
	_assert_stars_box_textures(sl.stars_2_container, 2)

	assert_true(sl.level_3_btn.disabled)
	assert_true(sl.level_3_btn.get_node("LockIcon3").visible)
	assert_almost_eq(sl.stars_3_container.modulate.a, 0.4, 0.001)
	_assert_stars_box_textures(sl.stars_3_container, 0)


func test_refresh_level_buttons_all_three_levels_unlocked() -> void:
	SaveManager.current_process.unlocked_levels.assign([1, 2, 3])
	SaveManager.current_process.level_stars = {"1": 3, "2": 1, "3": 2}

	var sl := _build_select_level(true)

	assert_false(sl.level_1_btn.disabled)
	assert_false(sl.level_2_btn.disabled)
	assert_false(sl.level_3_btn.disabled)
	assert_false(sl.level_1_btn.get_node("LockIcon1").visible)
	assert_false(sl.level_2_btn.get_node("LockIcon2").visible)
	assert_false(sl.level_3_btn.get_node("LockIcon3").visible)
	assert_almost_eq(sl.stars_3_container.modulate.a, 1.0, 0.001)
	_assert_stars_box_textures(sl.stars_1_container, 3)
	_assert_stars_box_textures(sl.stars_2_container, 1)
	_assert_stars_box_textures(sl.stars_3_container, 2)


func test_save_imported_success_signal_auto_refreshes_ui() -> void:
	var sl := _build_select_level(true)
	assert_true(sl.level_2_btn.disabled)
	assert_true(sl.level_3_btn.disabled)

	# Nạp file save mới qua SaveManager -> tín hiệu save_imported_success tự cập nhật UI
	var ok: bool = SaveManager.import_save_from_json('{"unlocked_levels": [1, 2, 3], "level_stars": {"1": 2, "2": 3, "3": 1}}')
	assert_true(ok)

	assert_false(sl.level_2_btn.disabled)
	assert_false(sl.level_3_btn.disabled)
	_assert_stars_box_textures(sl.stars_1_container, 2)
	_assert_stars_box_textures(sl.stars_2_container, 3)
	_assert_stars_box_textures(sl.stars_3_container, 1)


# ==============================================================================
# NHÓM 2: PHÒNG VỆ NULL / BIÊN, ĐIỀU HƯỚNG & DỌN KẾT NỐI
# ==============================================================================

func test_update_single_level_ui_handles_missing_nodes_and_out_of_bounds_id() -> void:
	# 1. SelectLevel không có LockIcon con -> không báo lỗi get_node()
	var sl_no_locks := _build_select_level(true, false)
	assert_false(sl_no_locks.level_1_btn.disabled)
	assert_true(sl_no_locks.level_2_btn.disabled)

	# 2. SelectLevel trống hoàn toàn + gọi _update_single_level_ui với level_id vượt biên [1..3]
	var sl_bare := _build_select_level(false)
	var stray_btn := Button.new()
	add_child_autofree(stray_btn)
	sl_bare._update_single_level_ui(0, stray_btn, null)
	sl_bare._update_single_level_ui(4, stray_btn, null)
	sl_bare._update_single_level_ui(1, null, null)
	assert_eq(stray_btn.text, "LEVEL 4")


func test_go_to_level_blocks_locked_and_handles_missing_scene() -> void:
	var sl := _build_select_level(true)
	var scene_before: Node = get_tree().current_scene

	# 1. Màn 2 đang khóa -> thoát sớm không chuyển cảnh
	sl.go_to_level(2)
	assert_same(get_tree().current_scene, scene_before)

	# 2. Màn 99 được mở khóa nhưng không tồn tại file level_99.tscn -> vào nhánh else an toàn
	SaveManager.current_process.unlocked_levels.append(99)
	assert_false(ResourceLoader.exists("res://scenes/levels/level_99.tscn"))
	sl.go_to_level(99)
	assert_same(get_tree().current_scene, scene_before)


func test_navigation_buttons_and_upload_method_binding() -> void:
	SaveManager.current_process.unlocked_levels.assign([1, 2, 3])
	var spy := _build_spy_select_level()

	spy.back_btn.pressed.emit()
	assert_eq(spy.back_calls, 1, "Bấm BackBtn phải gọi go_to_main_menu()")

	spy.level_1_btn.pressed.emit()
	spy.level_2_btn.pressed.emit()
	spy.level_3_btn.pressed.emit()
	var expected_reqs: Array[int] = [1, 2, 3]
	assert_eq(spy.requested_levels, expected_reqs, "3 nút Level phải truyền đúng level_id 1, 2, 3")
	assert_true(spy.has_method("on_upload_save_pressed"))


func test_exit_tree_disconnects_save_manager_signal() -> void:
	var sl := _build_select_level(true)
	assert_true(SaveManager.save_imported_success.is_connected(sl.refresh_level_buttons))

	sl.get_parent().remove_child(sl)

	assert_false(SaveManager.save_imported_success.is_connected(sl.refresh_level_buttons))
