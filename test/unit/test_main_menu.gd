extends GutTest

## Phần 9A: Unit Test bao phủ toàn bộ logic của res://scripts/ui/main_menu.gd
## - Tự động sao lưu & khôi phục user://savegame.json (SaveManager) và trạng thái AudioServer
## - Dùng lớp SpyMainMenu kế thừa MainMenu chỉ để chặn 1 dòng change_scene_to_file() / hộp thoại OS khi cần

const SAVE_PATH: String = "user://savegame.json"
const TEST_BUS_NAME: String = "__GUT_MainMenuBus"


class SpyMainMenu extends MainMenu:
	var play_game_calls: int = 0
	var upload_save_calls: int = 0

	func play_game() -> void:
		play_game_calls += 1

	func on_upload_save_pressed() -> void:
		upload_save_calls += 1


var _created_menus: Array[MainMenu] = []
var _had_original_save: bool = false
var _original_save_content: String = ""
var _audio_backup: Dictionary = {}


func before_each() -> void:
	_created_menus.clear()
	get_tree().paused = false
	AudioManager.stop_bgm()

	# 1. Sao lưu file save thật
	_had_original_save = FileAccess.file_exists(SAVE_PATH)
	_original_save_content = ""
	if _had_original_save:
		var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if f:
			_original_save_content = f.get_as_text()
			f.close()
	SaveManager.reset_to_default()

	# 2. Sao lưu trạng thái âm lượng của các Audio Bus thật
	_audio_backup.clear()
	for bus_name in ["Master", "BGM", "SFX"]:
		var idx: int = AudioServer.get_bus_index(bus_name)
		if idx != -1:
			_audio_backup[bus_name] = {
				"mute": AudioServer.is_bus_mute(idx),
				"db": AudioServer.get_bus_volume_db(idx)
			}


func after_each() -> void:
	# 1. Gỡ và giải phóng sạch MainMenu TRƯỚC khi khôi phục SaveManager (tránh callback sau test)
	for m in _created_menus:
		if is_instance_valid(m):
			if m.get_parent():
				m.get_parent().remove_child(m)
			m.free()
	_created_menus.clear()

	# 2. Dừng âm thanh & mở khóa pause
	AudioManager.stop_bgm()
	for p in AudioManager.sfx_pool:
		if is_instance_valid(p):
			p.stop()
	get_tree().paused = false

	# 3. Xóa bus tạm & khôi phục AudioServer
	var test_idx: int = AudioServer.get_bus_index(TEST_BUS_NAME)
	if test_idx > 0:
		AudioServer.remove_bus(test_idx)

	for bus_name in _audio_backup.keys():
		var idx: int = AudioServer.get_bus_index(bus_name)
		if idx != -1:
			AudioServer.set_bus_mute(idx, _audio_backup[bus_name]["mute"])
			AudioServer.set_bus_volume_db(idx, _audio_backup[bus_name]["db"])

	# 4. Khôi phục nguyên trạng SaveManager và user://savegame.json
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


func _attach_menu_ui(menu: MainMenu) -> void:
	var btn_box := VBoxContainer.new()
	btn_box.name = "ButtonsContainer"
	for b_name in ["PlayBtn", "SettingBtn", "LoadBtn", "SaveBtn"]:
		var b := Button.new()
		b.name = b_name
		btn_box.add_child(b)
	menu.add_child(btn_box)

	var popup := PanelContainer.new()
	popup.name = "SettingsPopup"
	popup.visible = true
	var vbox := VBoxContainer.new()
	popup.add_child(vbox)

	for s_name in ["MasterSlider", "BgmSlider", "SfxSlider"]:
		var sl := HSlider.new()
		sl.name = s_name
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.01
		vbox.add_child(sl)

	var close_btn := Button.new()
	close_btn.name = "CloseSettingsBtn"
	vbox.add_child(close_btn)
	menu.add_child(popup)


func _build_main_menu(with_ui: bool = true) -> MainMenu:
	var menu := MainMenu.new()
	if with_ui:
		_attach_menu_ui(menu)
	_created_menus.append(menu)
	add_child(menu)
	return menu


func _build_spy_main_menu() -> SpyMainMenu:
	var menu := SpyMainMenu.new()
	_attach_menu_ui(menu)
	_created_menus.append(menu)
	add_child(menu)
	return menu


# ==============================================================================
# NHÓM 1: KHỞI TẠO & POPUP CÀI ĐẶT
# ==============================================================================

func test_ready_unpauses_plays_bgm_hides_settings_and_connects_signals() -> void:
	get_tree().paused = true
	var menu := _build_main_menu(true)

	assert_false(get_tree().paused, "_ready() phải đặt get_tree().paused = false")
	if ResourceLoader.exists(AudioManager.BGM_TRACKS["menu"]):
		assert_eq(AudioManager.current_bgm_name, "menu")
		assert_true(AudioManager.bgm_player.playing)

	assert_false(menu.settings_popup.visible, "SettingsPopup phải bị ẩn lúc khởi động")
	assert_true(menu.play_btn.pressed.is_connected(menu.play_game))
	assert_true(menu.setting_btn.pressed.is_connected(menu._on_setting_pressed))
	assert_true(menu.load_btn.pressed.is_connected(menu.on_upload_save_pressed))
	assert_true(menu.save_btn.pressed.is_connected(menu.on_download_save_pressed))
	assert_true(SaveManager.save_imported_success.is_connected(menu._on_save_imported_success))
	assert_true(SaveManager.save_import_failed.is_connected(menu._on_save_import_failed))


func test_ready_without_optional_ui_nodes_is_safe() -> void:
	get_tree().paused = true
	var bare_menu := _build_main_menu(false)

	assert_false(get_tree().paused)
	assert_null(bare_menu.play_btn)
	assert_null(bare_menu.settings_popup)
	assert_true(SaveManager.save_imported_success.is_connected(bare_menu._on_save_imported_success))
	bare_menu._on_setting_pressed() # Không crash khi settings_popup == null


func test_setting_button_toggles_and_close_button_hides_popup() -> void:
	var menu := _build_main_menu(true)
	assert_false(menu.settings_popup.visible)

	menu.setting_btn.pressed.emit()
	assert_true(menu.settings_popup.visible)

	menu.setting_btn.pressed.emit()
	assert_false(menu.settings_popup.visible)

	menu.setting_btn.pressed.emit()
	assert_true(menu.settings_popup.visible)
	menu.close_settings_btn.pressed.emit()
	assert_false(menu.settings_popup.visible)


# ==============================================================================
# NHÓM 2: ĐIỀU HƯỚNG & TÍCH HỢP SAVE MANAGER
# ==============================================================================

func test_play_button_triggers_play_game() -> void:
	var spy := _build_spy_main_menu()

	spy.play_btn.pressed.emit()
	assert_eq(spy.play_game_calls, 1, "Bấm PlayBtn phải gọi play_game() đúng 1 lần")


func test_save_button_exports_save_file_via_save_manager() -> void:
	var menu := _build_main_menu(true)
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)

	SaveManager.current_process.unlocked_levels.assign([1, 2])
	SaveManager.current_process.level_stars = {"1": 3, "2": 2}

	menu.save_btn.pressed.emit()

	assert_true(FileAccess.file_exists(SAVE_PATH), "Bấm SaveBtn phải gọi export_save_to_file() tạo tệp save")
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	var content: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(content)
	assert_true(parsed is Dictionary)
	assert_eq(parsed["unlocked_levels"], [1.0, 2.0])
	assert_eq(parsed["level_stars"], {"1": 3.0, "2": 2.0})


func test_load_button_triggers_upload_save_handler() -> void:
	var spy := _build_spy_main_menu()

	spy.load_btn.pressed.emit()
	assert_eq(spy.upload_save_calls, 1, "Bấm LoadBtn phải gọi on_upload_save_pressed() đúng 1 lần")


func test_save_import_signals_success_navigates_and_failed_stays_safe() -> void:
	var spy := _build_spy_main_menu()

	# 1. Nạp file thất bại -> không chuyển cảnh, không crash
	SaveManager.save_import_failed.emit("Lỗi cú pháp thử nghiệm")
	assert_eq(spy.play_game_calls, 0, "Khi import thất bại không được gọi play_game()")

	# 2. Nạp JSON hợp lệ qua SaveManager -> phát save_imported_success -> tự gọi play_game()
	var ok: bool = SaveManager.import_save_from_json('{"unlocked_levels": [1, 2], "level_stars": {"1": 3, "2": 1}}')
	assert_true(ok)
	assert_eq(spy.play_game_calls, 1, "Khi import thành công phải tự động gọi play_game()")


# ==============================================================================
# NHÓM 3: ÂM THANH & DỌN KẾT NỐI KHI THOÁT CẢNH
# ==============================================================================

func test_audio_sliders_and_bus_volume_helpers() -> void:
	AudioServer.add_bus(AudioServer.bus_count)
	var test_idx: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(test_idx, TEST_BUS_NAME)

	var menu := _build_main_menu(true)

	# 1. Kiểm tra trực tiếp _set_bus_volume_linear() & _get_bus_volume_linear() trên bus tạm
	menu._set_bus_volume_linear(TEST_BUS_NAME, 0.0)
	assert_true(AudioServer.is_bus_mute(test_idx))
	assert_almost_eq(menu._get_bus_volume_linear(TEST_BUS_NAME), 0.0, 0.001)

	menu._set_bus_volume_linear(TEST_BUS_NAME, 0.0005)
	assert_true(AudioServer.is_bus_mute(test_idx), "Ngưỡng <= 0.001 phải tự động mute")

	menu._set_bus_volume_linear(TEST_BUS_NAME, 0.5)
	assert_false(AudioServer.is_bus_mute(test_idx))
	assert_almost_eq(menu._get_bus_volume_linear(TEST_BUS_NAME), 0.5, 0.005)

	menu._set_bus_volume_linear(TEST_BUS_NAME, 1.0)
	assert_almost_eq(menu._get_bus_volume_linear(TEST_BUS_NAME), 1.0, 0.005)

	# 2. Bus không tồn tại -> bỏ qua khi set, trả mặc định 1.0 khi get
	menu._set_bus_volume_linear("BusKhongTonTai_999", 0.2)
	assert_almost_eq(menu._get_bus_volume_linear("BusKhongTonTai_999"), 1.0, 0.0001)

	# 3. Kéo thanh trượt MasterSlider -> cập nhật thẳng vào AudioServer bus Master
	menu.master_slider.value = 0.35
	assert_almost_eq(menu._get_bus_volume_linear("Master"), 0.35, 0.01)


func test_exit_tree_disconnects_save_manager_signals() -> void:
	var menu := _build_main_menu(true)
	assert_true(SaveManager.save_imported_success.is_connected(menu._on_save_imported_success))
	assert_true(SaveManager.save_import_failed.is_connected(menu._on_save_import_failed))

	menu.get_parent().remove_child(menu)

	assert_false(SaveManager.save_imported_success.is_connected(menu._on_save_imported_success))
	assert_false(SaveManager.save_import_failed.is_connected(menu._on_save_import_failed))
