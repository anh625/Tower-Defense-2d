extends GutTest

## Phần 6: Unit Test bao phủ toàn bộ logic của res://scripts/levels/level.gd
## - Tự động sao lưu & khôi phục SaveManager (user://savegame.json) và trạng thái AudioServer
## - Luôn giải phóng get_tree().paused = false và dọn group "spawn_timers" sau mỗi bài test

const SAVE_PATH: String = "user://savegame.json"
const TEST_BUS_NAME: String = "__GUT_LevelAudioBus"


class DummyTowerPanel extends Node:
	var deselect_called: int = 0

	func deselect_tower() -> void:
		deselect_called += 1


var _mock_enemy_scene: PackedScene
var _spawn_timers_created: Array[Timer] = []
var _created_levels: Array[Level] = []

var _had_original_save: bool = false
var _original_save_content: String = ""
var _audio_backup: Dictionary = {}


func before_all() -> void:
	# Đóng gói Enemy mẫu tối giản để prewarm & spawn qua ObjectPool không cần load .tscn nặng
	var e := Enemy.new()
	var hb := Area2D.new()
	hb.name = "HurtBox"
	e.add_child(hb)
	hb.owner = e

	var packed := PackedScene.new()
	var err: Error = packed.pack(e)
	e.free()
	assert_eq(err, OK, "Không thể đóng gói Enemy mẫu cho test_level")
	_mock_enemy_scene = packed


func before_each() -> void:
	ObjectPool.clear_all()
	_spawn_timers_created.clear()
	_created_levels.clear()
	get_tree().paused = false

	# 1. Sao lưu file save thật của người chơi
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
	# 1. Tắt nhạc & mở khóa pause
	AudioManager.stop_bgm()
	for p in AudioManager.sfx_pool: # Dừng các hiệu ứng âm thanh đang phát để không chồng sang bài test sau
		if is_instance_valid(p): # Kiểm tra hợp lệ trước khi dừng
			p.stop() # Dừng kênh SFX
	get_tree().paused = false

	# 2. Gỡ sạch mọi Timer khỏi group "spawn_timers" trước khi giải phóng để không rò sang test sau
	for t in _spawn_timers_created:
		if is_instance_valid(t):
			t.stop()
			if t.is_in_group("spawn_timers"):
				t.remove_from_group("spawn_timers")
	_spawn_timers_created.clear()

	for lvl in _created_levels:
		if is_instance_valid(lvl):
			lvl.is_game_over = true
			if is_instance_valid(lvl.wave_countdown_timer):
				lvl.wave_countdown_timer.stop()
			if lvl.get_parent():
				lvl.get_parent().remove_child(lvl)
			lvl.free()
	_created_levels.clear()

	ObjectPool.clear_all()

	# 3. Xóa Audio Bus tạm & khôi phục các Audio Bus thật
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


func _make_enemy_data(hp: int = 100, reward: int = 20, dmg: int = 2) -> EnemyData:
	var ed := EnemyData.new()
	ed.enemy_id = "test_ufo"
	ed.max_hp = hp
	ed.move_speed = 0.0 # Đứng yên để không tự chạm đích trong khi test spawn/wave
	ed.reward_gold = reward
	ed.base_damage = dmg
	ed.base_regen_percent = 0.0
	return ed


func _make_sub_wave(
	ed: EnemyData,
	path_idx: int = 0,
	count: int = 2,
	delay_start: float = 0.0,
	interval: float = 0.05,
	delay_after: float = 0.05
) -> SubWaveData:
	var sw := SubWaveData.new()
	sw.enemy_data = ed
	sw.path_spawn_index = path_idx
	sw.enemy_count = count
	sw.delay_spawn_start_wave = delay_start
	sw.spawn_interval = interval
	sw.delay_after_subwave = delay_after
	return sw


func _make_level_data(
	level_id: int = 1,
	gold: int = 250,
	hp: int = 20,
	waves: Array[WaveData] = []
) -> LevelData:
	var ld := LevelData.new()
	ld.level_id = level_id
	ld.level_name = "Test Level %d" % level_id
	ld.starting_gold = gold
	ld.starting_base_hp = hp
	if waves.is_empty():
		var w1 := WaveData.new()
		w1.wave_index = 1
		var w2 := WaveData.new()
		w2.wave_index = 2
		ld.wave_configuration.assign([w1, w2])
	else:
		ld.wave_configuration.assign(waves)
	return ld


func _make_valid_path(path_name: String, y_offset: float = 0.0) -> Path2D:
	var p := Path2D.new()
	p.name = path_name
	var c := Curve2D.new()
	c.add_point(Vector2(0.0, y_offset))
	c.add_point(Vector2(200.0, y_offset))
	p.curve = c
	return p


## Dựng Level với đầy đủ Node con cần thiết (Path2D, Timers, HUD, Result/Pause/Settings Popups)
func _build_level(
	ld: LevelData = null,
	path_count: int = 1,
	with_enemy_scene: bool = false,
	with_popups: bool = false,
	nested_single_path: bool = false
) -> Level:
	var lvl := Level.new()
	lvl.level_data = ld
	lvl.enemy_base_scene = _mock_enemy_scene if with_enemy_scene else null

	# 1. Đường đi Path2D
	if nested_single_path:
		var holder := Node2D.new()
		holder.name = "PathHolder"
		holder.add_child(_make_valid_path("EnemyPath", 0.0))
		lvl.add_child(holder)
	else:
		for i in range(path_count):
			var p_name: String = "EnemyPath" if i == 0 else "EnemyPath_%d" % i
			lvl.add_child(_make_valid_path(p_name, float(i) * 100.0))

	# 2. Spawn Timers (thuộc group "spawn_timers")
	var timer_count: int = 1 if nested_single_path else path_count
	for i in range(timer_count):
		var st := Timer.new()
		st.name = "SpawnTimer_%d" % i
		st.one_shot = true
		st.add_to_group("spawn_timers")
		lvl.add_child(st)
		_spawn_timers_created.append(st)

	# 3. WaveCountdownTimer & HUD cơ bản
	var wc := Timer.new()
	wc.name = "WaveCountdownTimer"
	wc.one_shot = true
	lvl.add_child(wc)

	for lbl_name in ["HpLabel", "GoldLabel", "WaveLabel", "EnemyLabel"]:
		var lbl := Label.new()
		lbl.name = lbl_name
		lvl.add_child(lbl)

	var early_btn := Button.new()
	early_btn.name = "EarlyWaveBtn"
	lvl.add_child(early_btn)

	# 4. Các Popup & nút bấm (tùy chọn để test riêng UI mà không pause ngoài ý muốn)
	if with_popups:
		var dummy_panel := DummyTowerPanel.new()
		dummy_panel.name = "TowerPanel"
		lvl.add_child(dummy_panel)

		var result_popup := Control.new()
		result_popup.name = "ResultPopup"
		result_popup.visible = true
		var title_lbl := Label.new()
		title_lbl.name = "TitleLabel"
		result_popup.add_child(title_lbl)
		var stars_lbl := Label.new()
		stars_lbl.name = "StarsLabel"
		result_popup.add_child(stars_lbl)
		var stars_box := HBoxContainer.new()
		stars_box.name = "StarsBox"
		for i in range(3):
			var sr := TextureRect.new()
			sr.name = "Star_%d" % i
			stars_box.add_child(sr)
		result_popup.add_child(stars_box)
		for b_name in ["RestartBtn", "NextLevelBtn", "MenuBtn"]:
			var b := Button.new()
			b.name = b_name
			result_popup.add_child(b)
		lvl.add_child(result_popup)

		var pause_btn := Button.new()
		pause_btn.name = "Pause"
		lvl.add_child(pause_btn)
		var setting_btn := Button.new()
		setting_btn.name = "Setting"
		lvl.add_child(setting_btn)

		var pause_popup := Control.new()
		pause_popup.name = "PausePopup"
		pause_popup.visible = true
		for b_name in ["ResumeBtn", "PauseRestartBtn", "PauseMenuBtn"]:
			var b := Button.new()
			b.name = b_name
			pause_popup.add_child(b)
		lvl.add_child(pause_popup)

		var settings_popup := Control.new()
		settings_popup.name = "SettingsPopup"
		settings_popup.visible = true
		for s_name in ["MasterSlider", "BgmSlider", "SfxSlider"]:
			var sl := HSlider.new()
			sl.name = s_name
			sl.min_value = 0.0
			sl.max_value = 1.0
			sl.step = 0.01
			settings_popup.add_child(sl)
		var close_btn := Button.new()
		close_btn.name = "CloseSettingsBtn"
		settings_popup.add_child(close_btn)
		lvl.add_child(settings_popup)

	_created_levels.append(lvl)
	add_child(lvl)
	return lvl


# ==============================================================================
# NHÓM 1: KHỞI TẠO, KẾT NỐI NODE & GIAO DIỆN HUD
# ==============================================================================

func test_ready_full_setup_connects_nodes_buttons_and_hides_popups() -> void:
	var lvl := _build_level(_make_level_data(1, 300, 15), 2, false, true)

	assert_eq(lvl.enemy_paths.size(), 2)
	assert_eq(lvl.spawn_timers.size(), 2)
	assert_true(lvl.wave_countdown_timer.timeout.is_connected(lvl._on_wave_countdown_timeout))
	assert_true(lvl.early_wave_btn.pressed.is_connected(lvl.call_wave_early))

	assert_false(lvl.result_popup.visible)
	assert_false(lvl.pause_popup.visible)
	assert_false(lvl.settings_popup.visible)
	assert_eq(lvl.pause_btn.process_mode, Node.PROCESS_MODE_ALWAYS)
	assert_eq(lvl.setting_btn.process_mode, Node.PROCESS_MODE_ALWAYS)

	# Xác nhận đã kết nối đầy đủ các nút điều hướng cảnh và popup
	assert_true(lvl.restart_btn.pressed.is_connected(lvl._on_restart_pressed))
	assert_true(lvl.next_level_btn.pressed.is_connected(lvl._on_next_level_pressed))
	assert_true(lvl.menu_btn.pressed.is_connected(lvl._on_menu_pressed))
	assert_true(lvl.pause_restart_btn.pressed.is_connected(lvl._on_restart_pressed))
	assert_true(lvl.pause_menu_btn.pressed.is_connected(lvl._on_menu_pressed))
	assert_true(lvl.resume_btn.pressed.is_connected(lvl._on_resume_pressed))
	assert_true(lvl.close_settings_btn.pressed.is_connected(lvl._on_close_settings_pressed))


func test_ready_nested_enemy_path_fallback_and_null_level_data() -> void:
	var lvl := _build_level(null, 1, false, false, true)

	assert_eq(lvl.enemy_paths.size(), 1, "Phải tìm được EnemyPath lồng sâu qua fallback")
	assert_eq(lvl.enemy_paths[0].name, "EnemyPath")
	assert_null(lvl.level_data)


func test_initialize_level_sets_resources_emits_signals_and_prewarms_pool() -> void:
	var ld := _make_level_data(1, 320, 18)
	var lvl := _build_level(null, 1, true, false)
	watch_signals(lvl)

	lvl.initialize_level(ld)

	assert_eq(lvl.current_golds, 320)
	assert_eq(lvl.current_hp, 18)
	assert_eq(lvl.current_wave, 0)
	assert_eq(lvl.early_wave_btn.text, "Bắt đầu")
	assert_eq(ObjectPool._enemy_pool.size(), 30, "Phải prewarm sẵn 30 quái khi có enemy_base_scene")
	assert_signal_emitted_with_parameters(lvl, "gold_changed", [320])
	assert_signal_emitted_with_parameters(lvl, "base_hp_changed", [18])
	assert_signal_emitted_with_parameters(lvl, "wave_changed", [0, 2])
	assert_signal_emitted_with_parameters(lvl, "alive_enemies_changed", [0])


func test_economy_can_afford_spend_and_add_gold() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20))
	watch_signals(lvl)

	assert_true(lvl.can_afford(250))
	assert_false(lvl.can_afford(251))

	assert_true(lvl.spend_gold(100))
	assert_eq(lvl.current_golds, 150)
	assert_signal_emitted_with_parameters(lvl, "gold_changed", [150])

	assert_false(lvl.spend_gold(300))
	assert_eq(lvl.current_golds, 150)
	assert_signal_emit_count(lvl, "gold_changed", 1)

	lvl.add_gold(65)
	assert_eq(lvl.current_golds, 215)
	assert_signal_emitted_with_parameters(lvl, "gold_changed", [215])


func test_hud_labels_update_on_signals() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20))

	lvl.gold_changed.emit(180)
	lvl.base_hp_changed.emit(12)
	lvl.wave_changed.emit(2, 5)
	lvl.alive_enemies_changed.emit(7)

	assert_eq(lvl.gold_label.text, "Vàng: 180")
	assert_eq(lvl.hp_label.text, "Máu: 12")
	assert_eq(lvl.wave_label.text, "Đợt: 2/5")
	assert_eq(lvl.enemy_label.text, "UFO: 7")


# ==============================================================================
# NHÓM 2: ĐẾM NGƯỢC WAVE, GỌI SỚM & LUỒNG SINH QUÁI ĐA ĐƯỜNG
# ==============================================================================

func test_wave_countdown_timeout_starts_next_wave() -> void:
	var ed := _make_enemy_data()
	var w1 := WaveData.new()
	w1.sub_waves.assign([_make_sub_wave(ed, 0, 1, 0.0, 0.05, 0.05)])
	var lvl := _build_level(_make_level_data(1, 250, 20, [w1]), 1, true)
	watch_signals(lvl)

	lvl.start_wave_countdown(0.05)
	assert_false(lvl.wave_countdown_timer.is_stopped())

	await wait_seconds(0.12)
	assert_eq(lvl.current_wave, 1)
	assert_signal_emitted_with_parameters(lvl, "wave_changed", [1, 1])


func test_call_wave_early_bonus_from_param_and_timer() -> void:
	var ed := _make_enemy_data()
	var w1 := WaveData.new()
	w1.sub_waves.assign([_make_sub_wave(ed, 0, 1)])
	var w2 := WaveData.new()
	w2.sub_waves.assign([_make_sub_wave(ed, 0, 1)])
	var w3 := WaveData.new()
	w3.sub_waves.assign([_make_sub_wave(ed, 0, 1)])

	var lvl := _build_level(_make_level_data(1, 250, 20, [w1, w2, w3]), 1, true)
	lvl.current_wave = 1
	lvl.paths_spawned_count = 1
	lvl.alive_enemies_count = 1
	lvl.early_wave_btn.visible = true
	lvl.wave_countdown_timer.start(10.0)
	watch_signals(lvl)

	# Nhánh 1: Tham số time_left_next_wave (20s) > timer (10s) -> +10G
	lvl.call_wave_early(0.02, 20.0)
	assert_eq(lvl.current_golds, 260)
	assert_false(lvl.early_wave_btn.visible)
	assert_true(lvl.wave_countdown_timer.is_stopped())
	assert_signal_emitted_with_parameters(lvl, "gold_changed", [260])

	await wait_seconds(0.15) # Chờ đủ thời gian để timer 0.02s chắc chắn hết hạn
	await wait_process_frames(2) # Đảm bảo ít nhất 2 khung hình idle đã xử lý callback start_wave(2)
	assert_eq(lvl.current_wave, 2)

	# Nhánh 2: Dùng trực tiếp wave_countdown_timer.time_left (~21s -> +10G)
	lvl.paths_spawned_count = 1
	lvl.wave_countdown_timer.start(21.0)
	lvl.call_wave_early(0.02, 0.0)
	assert_eq(lvl.current_golds, 270)

	await wait_seconds(0.15) # Chờ đủ thời gian cho timer gọi wave kế tiếp
	await wait_process_frames(2) # Đảm bảo khung hình idle đã xử lý callback start_wave(3)
	assert_eq(lvl.current_wave, 3)


func test_call_wave_early_guards_and_game_over_cancellation() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20))
	watch_signals(lvl)

	# 1. Đang spawn chưa xong
	lvl.current_wave = 1
	lvl.paths_spawned_count = 0
	lvl.call_wave_early(0.02, 20.0)
	assert_eq(lvl.current_golds, 250)

	# 2. Đã ở wave cuối
	lvl.current_wave = 2
	lvl.paths_spawned_count = 1
	lvl.call_wave_early(0.02, 20.0)
	assert_eq(lvl.current_golds, 250)

	# 3. level_data == null
	var saved_ld: LevelData = lvl.level_data
	lvl.level_data = null
	lvl.call_wave_early(0.02, 20.0)
	assert_eq(lvl.current_golds, 250)
	assert_signal_not_emitted(lvl, "gold_changed")

	# 4. Bật is_game_over giữa lúc timer time_delay đang chờ -> không gọi start_wave()
	lvl.level_data = saved_ld
	lvl.current_wave = 1
	lvl.paths_spawned_count = 1
	lvl.call_wave_early(0.05, 10.0)
	lvl.is_game_over = true
	await wait_seconds(0.1)
	assert_eq(lvl.current_wave, 1, "Không được chuyển sang Wave 2 khi đã Game Over")


func test_start_wave_valid_and_out_of_bounds_index() -> void:
	var ed := _make_enemy_data()
	var w1 := WaveData.new()
	w1.sub_waves.assign([_make_sub_wave(ed, 0, 1, 0.5)])
	var lvl := _build_level(_make_level_data(1, 250, 20, [w1]), 1, true)
	watch_signals(lvl)

	# Vượt quá tổng số wave -> bỏ qua
	lvl.start_wave(99)
	assert_eq(lvl.current_wave, 0)
	assert_signal_not_emitted(lvl, "wave_changed")

	# Wave 1 hợp lệ
	lvl.early_wave_btn.visible = true
	lvl.is_fisrt_start_wave_countdown_in_wave = false
	lvl.start_wave(1)
	assert_eq(lvl.current_wave, 1)
	assert_false(lvl.early_wave_btn.visible)
	assert_eq(lvl.early_wave_btn.text, "Gọi Wave Sớm")
	assert_true(lvl.is_fisrt_start_wave_countdown_in_wave)
	assert_same(lvl.current_wave_data, w1)
	assert_signal_emitted_with_parameters(lvl, "wave_changed", [1, 1])


func test_spawn_wave_routine_empty_subwaves_completes_wave() -> void:
	var empty_w1 := WaveData.new()
	var empty_w2 := WaveData.new()
	var lvl := _build_level(_make_level_data(1, 250, 20, [empty_w1, empty_w2]), 2, false)
	lvl.current_wave = 2
	lvl.alive_enemies_count = 0
	watch_signals(lvl)

	lvl.spawn_wave_routine(empty_w2)

	assert_eq(lvl.paths_spawned_count, 2)
	assert_true(lvl.is_game_over)
	assert_signal_emitted(lvl, "game_won")


func test_spawn_wave_routine_multi_path_skips_zero_count_and_spawns_all() -> void:
	var ed := _make_enemy_data(100, 15, 1)
	var sw_zero := _make_sub_wave(ed, 0, 0, 0.0, 0.01, 0.01) # Bị bỏ qua
	var sw_1 := _make_sub_wave(ed, 0, 2, 0.01, 0.01, 0.01)    # Kẹp interval/delay >= 0.05s
	var sw_2 := _make_sub_wave(ed, 0, 1, 0.01, 0.05, 0.05)    # SubWave kế tiếp trên cùng Path 0

	var w1 := WaveData.new()
	w1.sub_waves.assign([sw_zero, sw_1, sw_2])
	var w2 := WaveData.new()
	w2.sub_waves.assign([_make_sub_wave(ed, 1, 1)])

	var lvl := _build_level(_make_level_data(1, 250, 20, [w1, w2]), 2, true)
	lvl.start_wave(1)

	# Chờ đủ thời gian để 3 quái sinh tuần tự (0.01 + 0.05 + 0.05 + 0.01 ≈ 0.12s -> chờ 0.35s)
	await wait_seconds(0.35)

	assert_eq(lvl.alive_enemies_count, 3, "Phải bỏ qua SubWave count=0 và sinh đủ 3 quái trên Path 0")
	assert_eq(lvl.paths_spawned_count, 2, "Path 1 trống + Path 0 sinh xong -> paths_spawned_count = 2")
	assert_true(lvl.spawn_timers[0].is_stopped())
	assert_eq(lvl.enemy_paths[0].get_child_count(), 3)
	assert_eq(lvl.enemy_paths[1].get_child_count(), 0)


func test_spawn_single_enemy_clamps_path_index_and_avoids_duplicate_signals_on_reuse() -> void:
	var ed := _make_enemy_data(100, 30, 1)
	var lvl := _build_level(_make_level_data(1, 250, 20), 2, true)
	lvl.current_wave = 1
	lvl.paths_spawned_count = 0

	# 1. Sinh trên Path 0, Path 1 và kẹp index 99 -> Path 1
	lvl.spawn_single_enemy(_make_sub_wave(ed, 0, 1))
	lvl.spawn_single_enemy(_make_sub_wave(ed, 1, 1))
	lvl.spawn_single_enemy(_make_sub_wave(ed, 99, 1))

	assert_eq(lvl.alive_enemies_count, 3)
	assert_eq(lvl.enemy_paths[0].get_child_count(), 1)
	assert_eq(lvl.enemy_paths[1].get_child_count(), 2)

	# 2. Diệt quái trên Path 0 để trả về ObjectPool, sau đó tái sử dụng đúng nó
	var first_enemy: Enemy = lvl.enemy_paths[0].get_child(0) as Enemy
	first_enemy.die() # +30G (250 -> 280), alive: 3 -> 2
	await wait_process_frames(2)

	assert_eq(lvl.current_golds, 280)
	assert_eq(lvl.alive_enemies_count, 2)

	# Làm trống bớt pool để chắc chắn lần gọi tiếp theo tái sử dụng chính first_enemy
	ObjectPool._enemy_pool.clear()
	ObjectPool._enemy_pool.append(first_enemy)
	lvl.spawn_single_enemy(_make_sub_wave(ed, 0, 1)) # alive: 2 -> 3
	var reused: Enemy = lvl.enemy_paths[0].get_child(0) as Enemy
	assert_same(reused, first_enemy)

	# Diệt lần 2: nếu nối trùng tín hiệu sẽ cộng 60G và trừ 2 quái -> phải chỉ cộng 30G và trừ 1
	reused.die()
	assert_eq(lvl.current_golds, 310, "Tái sử dụng Enemy từ Pool không được cộng vàng 2 lần")
	assert_eq(lvl.alive_enemies_count, 2, "Tái sử dụng Enemy từ Pool không được giảm alive_enemies_count 2 lần")


# ==============================================================================
# NHÓM 3: XỬ LÝ QUÁI CHẾT / CHẠM ĐÍCH, THẮNG / THUA & TÍNH SAO
# ==============================================================================

func test_on_enemy_died_adds_gold_and_decrements_alive_count() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20))
	lvl.current_wave = 1
	lvl.paths_spawned_count = 0
	lvl.alive_enemies_count = 3
	watch_signals(lvl)

	lvl._on_enemy_died(35)

	assert_eq(lvl.current_golds, 285)
	assert_eq(lvl.alive_enemies_count, 2)
	assert_signal_emitted_with_parameters(lvl, "gold_changed", [285])
	assert_signal_emitted_with_parameters(lvl, "alive_enemies_changed", [2])
	assert_false(lvl.is_game_over)


func test_on_enemy_reached_base_reduces_hp_clamps_zero_and_triggers_defeat() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20))
	lvl.current_wave = 1
	lvl.paths_spawned_count = 0
	lvl.alive_enemies_count = 2
	watch_signals(lvl)

	lvl._on_enemy_reached_base(6)
	assert_eq(lvl.current_hp, 14)
	assert_eq(lvl.alive_enemies_count, 1)
	assert_false(lvl.is_game_over)
	assert_signal_emitted_with_parameters(lvl, "base_hp_changed", [14])

	lvl._on_enemy_reached_base(20)
	assert_eq(lvl.current_hp, 0, "Máu nhà chính không được âm")
	assert_true(lvl.is_game_over)
	assert_signal_emitted_with_parameters(lvl, "base_hp_changed", [0])
	assert_signal_emitted(lvl, "game_lost")


func test_check_wave_completion_mid_wave_countdown_and_auto_advance() -> void:
	var ed := _make_enemy_data()
	var w1 := WaveData.new()
	w1.sub_waves.assign([_make_sub_wave(ed, 0, 1)])
	var w2 := WaveData.new()
	w2.sub_waves.assign([_make_sub_wave(ed, 0, 1, 0.5)])

	var lvl := _build_level(_make_level_data(1, 250, 20, [w1, w2]), 1, true)
	lvl.current_wave = 1
	lvl.paths_spawned_count = 1
	lvl.alive_enemies_count = 1
	lvl.early_wave_btn.visible = false
	lvl.is_fisrt_start_wave_countdown_in_wave = true

	# 1. Sinh xong Wave 1 nhưng còn 1 quái sống -> mở đếm ngược 60s & hiện nút gọi sớm
	lvl._check_wave_completion()
	assert_true(lvl.early_wave_btn.visible)
	assert_false(lvl.is_fisrt_start_wave_countdown_in_wave)
	assert_true(lvl.wave_countdown_timer.time_left > 55.0)

	# Thu ngắn timer xuống 0.05s để không phải chờ 1s thật khi test bước dọn sạch wave
	lvl.wave_countdown_timer.start(0.05)

	# 2. Diệt nốt con quái cuối -> ẩn nút, reset cờ và tự chuyển sang Wave 2
	lvl._on_enemy_died(10)
	assert_false(lvl.early_wave_btn.visible)
	assert_true(lvl.is_fisrt_start_wave_countdown_in_wave)

	await wait_seconds(0.12)
	assert_eq(lvl.current_wave, 2)


func test_completed_wave_mid_and_final_wave() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20))
	watch_signals(lvl)

	# Chưa phải wave cuối -> đếm ngược 5.0s
	lvl.current_wave = 1
	lvl._completed_wave()
	assert_false(lvl.wave_countdown_timer.is_stopped())
	assert_almost_eq(lvl.wave_countdown_timer.time_left, 5.0, 0.2)
	assert_false(lvl.is_game_over)

	# Đã là wave cuối -> kích hoạt chiến thắng
	lvl.current_wave = 2
	lvl._completed_wave()
	assert_true(lvl.is_game_over)
	assert_signal_emit_count(lvl, "game_won", 1)


func test_victory_conditions_saves_progress_and_triggers_once() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20))
	watch_signals(lvl)

	# 1. Wave cuối chưa sinh xong -> không thắng
	lvl.current_wave = 2
	lvl.paths_spawned_count = 0
	lvl.alive_enemies_count = 1
	lvl._on_enemy_died(10)
	assert_false(lvl.is_game_over)

	# 2. Wave cuối sinh xong nhưng vẫn còn 1 quái sống -> không thắng
	lvl.paths_spawned_count = 1
	lvl.alive_enemies_count = 2
	lvl._on_enemy_died(10)
	assert_false(lvl.is_game_over)

	# 3. Quái cuối chạm nhà gây 4 sát thương (nhà còn 16/20 HP = 80% -> 2 sao) -> Thắng & lưu SaveManager
	lvl.spawn_timers[0].start(10.0)
	lvl.wave_countdown_timer.start(10.0)
	lvl._on_enemy_reached_base(4)

	# Gọi lặp không phát lần 2
	lvl._on_level_victory()

	assert_true(lvl.is_game_over)
	assert_true(lvl.spawn_timers[0].is_stopped())
	assert_true(lvl.wave_countdown_timer.is_stopped())
	assert_signal_emit_count(lvl, "game_won", 1)
	assert_signal_not_emitted(lvl, "game_lost")
	assert_eq(SaveManager.get_level_stars(1), 2, "Phải lưu 2 sao cho Màn 1 vào SaveManager")
	assert_true(SaveManager.is_level_unlocked(2), "Thắng Màn 1 phải mở khóa Màn 2 trong SaveManager")


func test_defeat_takes_priority_over_victory_and_triggers_once() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20))
	lvl.current_wave = 2
	lvl.paths_spawned_count = 1
	lvl.alive_enemies_count = 1
	lvl.current_hp = 3
	lvl.spawn_timers[0].start(10.0)
	lvl.wave_countdown_timer.start(10.0)
	watch_signals(lvl)

	# Quái cuối của wave cuối phá sập nhà chính -> phải Thua, không được Thắng
	lvl._on_enemy_reached_base(5)
	lvl._on_enemy_reached_base(5)
	lvl._on_level_victory()

	assert_eq(lvl.current_hp, 0)
	assert_true(lvl.is_game_over)
	assert_true(lvl.spawn_timers[0].is_stopped())
	assert_true(lvl.wave_countdown_timer.is_stopped())
	assert_signal_emit_count(lvl, "game_lost", 1)
	assert_signal_not_emitted(lvl, "game_won")


func test_calculate_stars_all_thresholds_and_fallbacks() -> void:
	var ld := _make_level_data(1, 250, 20)
	var lvl := _build_level(ld)

	lvl.current_hp = 20
	assert_eq(lvl.calculate_stars(), 3, "100% HP -> 3 sao")
	lvl.current_hp = 19
	assert_eq(lvl.calculate_stars(), 2, "95% HP -> 2 sao")
	lvl.current_hp = 10
	assert_eq(lvl.calculate_stars(), 2, "50% HP -> 2 sao")
	lvl.current_hp = 9
	assert_eq(lvl.calculate_stars(), 1, "45% HP -> 1 sao")
	lvl.current_hp = 1
	assert_eq(lvl.calculate_stars(), 1, "5% HP -> 1 sao")

	ld.starting_base_hp = 0
	assert_eq(lvl.calculate_stars(), 1, "starting_base_hp <= 0 -> fallback 1 sao")

	lvl.level_data = null
	assert_eq(lvl.calculate_stars(), 1, "level_data == null -> fallback 1 sao")


# ==============================================================================
# NHÓM 4: POPUP KẾT QUẢ, PAUSE, SETTINGS, ÂM THANH & _exit_tree()
# ==============================================================================

func test_show_result_popup_victory_final_level_and_defeat() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20), 1, false, true)
	var dummy_panel := lvl.find_child("TowerPanel", true, false) as DummyTowerPanel
	var star_rects := lvl.stars_box.get_children()

	# 1. Chiến thắng Màn 1 với 2 sao -> hiện NextLevelBtn, 2 sao vàng + 1 sao rỗng, gọi deselect_tower()
	lvl.show_result_popup(true, 2)
	assert_true(lvl.result_popup.visible)
	assert_true(get_tree().paused)
	assert_eq(dummy_panel.deselect_called, 1)
	assert_eq(lvl.title_label.text, "CHIẾN THẮNG!")
	assert_eq(lvl.title_label.get_theme_color("font_color"), Color("#ffd166"))
	assert_true(lvl.stars_box.visible)
	assert_same((star_rects[0] as TextureRect).texture, lvl.star_filled_tex)
	assert_same((star_rects[1] as TextureRect).texture, lvl.star_filled_tex)
	assert_same((star_rects[2] as TextureRect).texture, lvl.star_empty_tex)
	assert_true(lvl.next_level_btn.visible)
	get_tree().paused = false

	# 2. Chiến thắng Màn 3 (màn cuối) với 3 sao -> ẩn NextLevelBtn
	lvl.level_data.level_id = 3
	lvl.show_result_popup(true, 3)
	assert_false(lvl.next_level_btn.visible)
	assert_same((star_rects[2] as TextureRect).texture, lvl.star_filled_tex)
	get_tree().paused = false

	# 3. Thất bại -> ẩn StarsBox và NextLevelBtn
	lvl.show_result_popup(false, 0)
	assert_eq(lvl.title_label.text, "THẤT BẠI!")
	assert_eq(lvl.title_label.get_theme_color("font_color"), Color("#ff6b6b"))
	assert_false(lvl.stars_box.visible)
	assert_false(lvl.next_level_btn.visible)
	assert_true(get_tree().paused)
	get_tree().paused = false


func test_pause_and_settings_popup_toggling_and_game_over_guard() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20), 1, false, true)

	# Mở Pause
	lvl._on_pause_btn_pressed()
	assert_true(lvl.pause_popup.visible)
	assert_true(get_tree().paused)

	# Đang mở Pause bấm Setting -> đóng Pause, mở Settings, vẫn paused
	lvl._on_setting_btn_pressed()
	assert_false(lvl.pause_popup.visible)
	assert_true(lvl.settings_popup.visible)
	assert_true(get_tree().paused)

	# Bấm Close Settings -> đóng Settings, bỏ paused
	lvl._on_close_settings_pressed()
	assert_false(lvl.settings_popup.visible)
	assert_false(get_tree().paused)

	# Mở Settings rồi bấm Pause -> đóng Settings, mở Pause
	lvl._on_setting_btn_pressed()
	lvl._on_pause_btn_pressed()
	assert_false(lvl.settings_popup.visible)
	assert_true(lvl.pause_popup.visible)
	assert_true(get_tree().paused)

	# Bấm Resume -> đóng Pause, bỏ paused
	lvl._on_resume_pressed()
	assert_false(lvl.pause_popup.visible)
	assert_false(get_tree().paused)

	# Khi is_game_over = true -> cả 2 nút đều bị chặn
	lvl.is_game_over = true
	lvl._on_pause_btn_pressed()
	lvl._on_setting_btn_pressed()
	assert_false(lvl.pause_popup.visible)
	assert_false(lvl.settings_popup.visible)
	assert_false(get_tree().paused)


func test_audio_sliders_and_bus_volume_helpers() -> void:
	AudioServer.add_bus(AudioServer.bus_count)
	var test_idx: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(test_idx, TEST_BUS_NAME)

	var lvl := _build_level(_make_level_data(1, 250, 20), 1, false, true)

	# 1. Test trực tiếp _set_bus_volume_linear() & _get_bus_volume_linear() trên bus tạm
	lvl._set_bus_volume_linear(TEST_BUS_NAME, 0.0)
	assert_true(AudioServer.is_bus_mute(test_idx))
	assert_almost_eq(lvl._get_bus_volume_linear(TEST_BUS_NAME), 0.0, 0.001)

	lvl._set_bus_volume_linear(TEST_BUS_NAME, 0.0005)
	assert_true(AudioServer.is_bus_mute(test_idx), "Ngưỡng <= 0.001 phải tự động mute")

	lvl._set_bus_volume_linear(TEST_BUS_NAME, 0.6)
	assert_false(AudioServer.is_bus_mute(test_idx))
	assert_almost_eq(lvl._get_bus_volume_linear(TEST_BUS_NAME), 0.6, 0.005)

	# 2. Bus không tồn tại -> bỏ qua khi set và trả mặc định 1.0 khi get
	lvl._set_bus_volume_linear("BusKhongTonTai_999", 0.3)
	assert_almost_eq(lvl._get_bus_volume_linear("BusKhongTonTai_999"), 1.0, 0.0001)

	# 3. Kéo thanh trượt MasterSlider -> cập nhật thẳng vào AudioServer bus Master
	lvl.master_slider.value = 0.4
	assert_almost_eq(lvl._get_bus_volume_linear("Master"), 0.4, 0.01)


func test_exit_tree_clears_object_pool() -> void:
	var lvl := _build_level(_make_level_data(1, 250, 20), 1, true, false)
	assert_eq(ObjectPool._enemy_pool.size(), 30)

	# Tháo Level khỏi Scene Tree -> kích hoạt _exit_tree() -> gọi ObjectPool.clear_all()
	lvl.get_parent().remove_child(lvl)
	assert_eq(ObjectPool._enemy_pool.size(), 0, "_exit_tree() phải dọn sạch _enemy_pool")
