extends GutTest

## Phần 2B: Unit Test bao phủ logic trong res://scripts/autoload/audio_manager.gd
## Tạo file AudioStreamWAV tạm dưới user:// và Audio Bus tạm để không phụ thuộc tài nguyên đĩa hay bus sẵn có.

const AUDIO_MANAGER_SCRIPT := preload("res://scripts/autoload/audio_manager.gd")
const TEMP_BGM_1: String = "user://__gut_bgm_1.tres"
const TEMP_BGM_2: String = "user://__gut_bgm_2.tres"
const TEMP_SFX_1: String = "user://__gut_sfx_1.tres"
const TEMP_SFX_2: String = "user://__gut_sfx_2.tres"
const TEST_BUS_NAME: String = "__GUT_TestBus"

var _am: Node
var _test_bus_idx: int = -1


func before_all() -> void:
	_create_temp_audio_tres(TEMP_BGM_1, 2.0)
	_create_temp_audio_tres(TEMP_BGM_2, 2.0)
	_create_temp_audio_tres(TEMP_SFX_1, 2.0)
	_create_temp_audio_tres(TEMP_SFX_2, 2.0)


func after_all() -> void:
	for p in [TEMP_BGM_1, TEMP_BGM_2, TEMP_SFX_1, TEMP_SFX_2]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func before_each() -> void:
	_test_bus_idx = AudioServer.get_bus_index(TEST_BUS_NAME)
	if _test_bus_idx == -1:
		AudioServer.add_bus(AudioServer.bus_count)
		_test_bus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_test_bus_idx, TEST_BUS_NAME)

	_am = AUDIO_MANAGER_SCRIPT.new()
	add_child_autofree(_am)


func after_each() -> void:
	if is_instance_valid(_am):
		if _am.bgm_player:
			_am.bgm_player.stop()
		for player in _am.sfx_pool:
			if is_instance_valid(player):
				player.stop()

	var idx: int = AudioServer.get_bus_index(TEST_BUS_NAME)
	if idx > 0:
		AudioServer.remove_bus(idx)
	_test_bus_idx = -1


func _create_temp_audio_tres(path: String, duration_sec: float) -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 8000
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	var bytes := PackedByteArray()
	bytes.resize(int(8000 * duration_sec) * 2) # Im lặng 16-bit mono
	wav.data = bytes
	var err: Error = ResourceSaver.save(wav, path)
	assert_eq(err, OK, "Không thể tạo file âm thanh test tạm tại: " + path)


func _count_am_button_connections(btn: BaseButton) -> int:
	var count: int = 0
	for conn in btn.pressed.get_connections():
		var c: Callable = conn["callable"]
		if c.get_object() == _am and c.get_method() == &"_on_ui_button_pressed":
			count += 1
	return count


# ==============================================================================
# NHÓM 1: HẰNG SỐ & KHỞI TẠO
# ==============================================================================

func test_constants_contain_expected_tracks_and_pool_size() -> void:
	assert_eq(_am.SFX_POOL_SIZE, 8)
	for key in ["menu", "battle", "battle_1", "battle_2", "battle_3"]:
		assert_has(_am.BGM_TRACKS, key)
	for key in ["ui_click", "tower_place", "tower_shoot", "projectile_hit", "enemy_die", "wave_start", "victory", "defeat"]:
		assert_has(_am.SFX_SOUNDS, key)


func test_ready_sets_process_mode_creates_players_and_assigns_buses() -> void:
	assert_eq(_am.process_mode, Node.PROCESS_MODE_ALWAYS)
	assert_not_null(_am.bgm_player)
	assert_eq(_am.bgm_player.name, "BGMPlayer")

	var expected_bgm_bus: StringName = &"BGM" if AudioServer.get_bus_index("BGM") != -1 else &"Master"
	var expected_sfx_bus: StringName = &"SFX" if AudioServer.get_bus_index("SFX") != -1 else &"Master"
	assert_eq(_am.bgm_player.bus, expected_bgm_bus)

	assert_eq(_am.sfx_pool.size(), 8)
	for i in range(8):
		var p: AudioStreamPlayer = _am.sfx_pool[i]
		assert_eq(p.name, "SFXPlayer_%d" % i)
		assert_eq(p.bus, expected_sfx_bus)


# ==============================================================================
# NHÓM 2: QUẢN LÝ NHẠC NỀN (BGM)
# ==============================================================================

func test_play_bgm_plays_valid_stream_path() -> void:
	_am.play_bgm(TEMP_BGM_1)

	assert_eq(_am.current_bgm_name, TEMP_BGM_1)
	assert_not_null(_am.bgm_player.stream)
	assert_true(_am.bgm_player.playing)
	assert_false(_am.bgm_player.stream_paused)


func test_play_bgm_keeps_same_track_and_switches_new_track() -> void:
	_am.play_bgm(TEMP_BGM_1)
	var first_stream: AudioStream = _am.bgm_player.stream
	_am.bgm_player.stream_paused = true

	# Gọi lại cùng bài đang phát -> giữ nguyên stream và bỏ tạm dừng
	_am.play_bgm(TEMP_BGM_1)
	assert_same(_am.bgm_player.stream, first_stream)
	assert_false(_am.bgm_player.stream_paused)

	# Đổi sang bài khác -> cập nhật track và stream mới
	_am.play_bgm(TEMP_BGM_2)
	assert_eq(_am.current_bgm_name, TEMP_BGM_2)
	assert_eq(_am.bgm_player.stream.resource_path, TEMP_BGM_2)
	assert_true(_am.bgm_player.playing)


func test_play_bgm_missing_track_does_not_override_current() -> void:
	_am.play_bgm(TEMP_BGM_1)
	var first_stream: AudioStream = _am.bgm_player.stream

	_am.play_bgm("track_khong_ton_tai_999")

	assert_eq(_am.current_bgm_name, TEMP_BGM_1)
	assert_same(_am.bgm_player.stream, first_stream)


func test_stop_bgm_stops_clears_name_and_resets_pause() -> void:
	_am.play_bgm(TEMP_BGM_1)
	_am.bgm_player.stream_paused = true

	_am.stop_bgm()

	assert_false(_am.bgm_player.playing)
	assert_false(_am.bgm_player.stream_paused)
	assert_eq(_am.current_bgm_name, "")


# ==============================================================================
# NHÓM 3: QUẢN LÝ HIỆU ỨNG ÂM THANH (SFX) & JINGLE
# ==============================================================================

func test_play_sfx_valid_and_missing_file() -> void:
	_am.play_sfx("sfx_khong_ton_tai_999")
	for p in _am.sfx_pool:
		assert_false(p.playing)

	_am.play_sfx(TEMP_SFX_1)
	assert_true(_am.sfx_pool[0].playing)
	assert_eq(_am.sfx_pool[0].stream.resource_path, TEMP_SFX_1)


func test_play_sfx_fills_pool_and_overwrites_index_0_when_full() -> void:
	for i in range(8):
		_am.play_sfx(TEMP_SFX_1)
	for i in range(8):
		assert_true(_am.sfx_pool[i].playing, "Kênh SFXPlayer_%d phải đang phát" % i)

	# Phát tiếng thứ 9 khi cả 8 kênh đều bận -> ghi đè lên kênh 0
	_am.play_sfx(TEMP_SFX_2)
	assert_eq(_am.sfx_pool[0].stream.resource_path, TEMP_SFX_2)
	assert_true(_am.sfx_pool[0].playing)


func test_play_sfx_with_pause_bgm_and_jingle_finished_resumes_bgm() -> void:
	_am.play_bgm(TEMP_BGM_1)
	_am.play_sfx(TEMP_SFX_1, true)

	assert_true(_am.bgm_player.stream_paused, "BGM phải tạm dừng khi phát jingle với pause_bgm = true")
	assert_true(_am.sfx_pool[0].finished.is_connected(_am._on_jingle_finished))

	_am._on_jingle_finished()
	assert_false(_am.bgm_player.stream_paused, "BGM phải tiếp tục phát sau khi gọi _on_jingle_finished()")


func test_play_sfx_pause_bgm_when_not_playing_and_null_stream_guard() -> void:
	_am.stop_bgm()
	_am.play_sfx(TEMP_SFX_1, true)

	assert_false(_am.bgm_player.stream_paused)
	assert_false(_am.sfx_pool[0].finished.is_connected(_am._on_jingle_finished))

	_am.bgm_player.stream = null
	_am._on_jingle_finished() # Không crash khi stream bị null
	assert_false(_am.bgm_player.stream_paused)


# ==============================================================================
# NHÓM 4: TỰ ĐỘNG GẮN SFX CLICK CHO NÚT UI
# ==============================================================================

func test_node_added_and_connect_buttons_recursive() -> void:
	var root := Control.new()
	var vbox := VBoxContainer.new()
	var btn_1 := Button.new()
	var lbl := Label.new()
	var hbox := HBoxContainer.new()
	var btn_2 := Button.new()
	root.add_child(vbox)
	vbox.add_child(btn_1)
	vbox.add_child(lbl)
	vbox.add_child(hbox)
	hbox.add_child(btn_2)

	# Kiểm tra duyệt đệ quy khi cây con chưa vào SceneTree
	_am._connect_buttons_recursive(root)
	assert_eq(_count_am_button_connections(btn_1), 1)
	assert_eq(_count_am_button_connections(btn_2), 1)
	root.free()

	# Kiểm tra tự động nối qua signal node_added khi thêm vào SceneTree
	var dynamic_btn := Button.new()
	add_child_autofree(dynamic_btn)
	assert_eq(_count_am_button_connections(dynamic_btn), 1)

	var dynamic_label := Label.new()
	add_child_autofree(dynamic_label) # Không lỗi với Node thường


func test_connect_button_sfx_does_not_duplicate_connection() -> void:
	var btn := Button.new()
	_am._connect_button_sfx(btn)
	_am._connect_button_sfx(btn)

	assert_eq(_count_am_button_connections(btn), 1, "Gọi nhiều lần trên cùng nút chỉ được nối đúng 1 lần")
	btn.free()


# ==============================================================================
# NHÓM 5: ĐIỀU CHỈNH ÂM LƯỢNG AUDIO BUS
# ==============================================================================

func test_set_and_get_volume_on_valid_bus() -> void:
	_am.set_volume(TEST_BUS_NAME, 0.0)
	assert_true(AudioServer.is_bus_mute(_test_bus_idx))
	assert_almost_eq(_am.get_volume(TEST_BUS_NAME), 0.0, 0.0001)

	_am.set_volume(TEST_BUS_NAME, 0.0005)
	assert_true(AudioServer.is_bus_mute(_test_bus_idx), "Ngưỡng <= 0.001 phải tự động mute")
	assert_almost_eq(_am.get_volume(TEST_BUS_NAME), 0.0, 0.0001)

	_am.set_volume(TEST_BUS_NAME, 0.5)
	assert_false(AudioServer.is_bus_mute(_test_bus_idx))
	assert_almost_eq(_am.get_volume(TEST_BUS_NAME), 0.5, 0.001)

	_am.set_volume(TEST_BUS_NAME, 1.0)
	assert_false(AudioServer.is_bus_mute(_test_bus_idx))
	assert_almost_eq(_am.get_volume(TEST_BUS_NAME), 1.0, 0.001)


func test_set_and_get_volume_on_missing_bus() -> void:
	_am.set_volume("BusKhongTonTai_999", 0.25)
	assert_almost_eq(_am.get_volume("BusKhongTonTai_999"), 1.0, 0.0001)
