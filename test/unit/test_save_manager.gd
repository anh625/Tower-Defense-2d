extends GutTest

## Phần 1B: Unit Test bao phủ toàn bộ logic của save_manager.gd
## Tự động sao lưu và khôi phục user://savegame.json sau mỗi bài test để không ảnh hưởng dữ liệu thật.

const SAVE_MANAGER_SCRIPT := preload("res://scripts/managers/save_manager.gd")
const SAVE_PATH: String = "user://savegame.json"
const TEMP_DESKTOP_IMPORT_PATH: String = "user://test_desktop_import_temp.json"

var _sm: Node
var _had_original_save_file: bool = false
var _original_save_content: String = ""


func before_each() -> void:
	# 1. Sao lưu file save thật (nếu có) trước khi chạy từng test
	_had_original_save_file = FileAccess.file_exists(SAVE_PATH)
	_original_save_content = ""
	if _had_original_save_file:
		var orig_file := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if orig_file:
			_original_save_content = orig_file.get_as_text()
			orig_file.close()
		DirAccess.remove_absolute(SAVE_PATH)

	# 2. Khởi tạo instance SaveManager độc lập và gắn vào cây Scene (chạy _ready())
	_sm = SAVE_MANAGER_SCRIPT.new()
	add_child_autofree(_sm)


func after_each() -> void:
	# Dọn file tạm nếu có
	if FileAccess.file_exists(TEMP_DESKTOP_IMPORT_PATH):
		DirAccess.remove_absolute(TEMP_DESKTOP_IMPORT_PATH)

	# Khôi phục nguyên trạng file user://savegame.json ban đầu
	if _had_original_save_file:
		var restore_file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if restore_file:
			restore_file.store_string(_original_save_content)
			restore_file.close()
	else:
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(SAVE_PATH)


func _write_raw_file(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	assert_not_null(f, "Không thể tạo file test tại: " + path)
	f.store_string(content)
	f.close()


func _read_raw_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return ""
	var text: String = f.get_as_text()
	f.close()
	return text


# ==============================================================================
# NHÓM 1: KHỞI TẠO, RESET & CÁC HÀM TRUY VẤN (GETTERS)
# ==============================================================================

func test_reset_to_default_restores_initial_state() -> void:
	_sm.current_process.unlocked_levels.assign([1, 2, 3])
	_sm.current_process.level_stars = {"1": 3, "2": 2, "3": 1}

	_sm.reset_to_default()

	var expected_levels: Array[int] = [1]
	assert_eq(_sm.current_process.unlocked_levels, expected_levels)
	assert_eq(_sm.current_process.level_stars, {"1": 0})


func test_get_process_data_returns_existing_and_recovers_from_null() -> void:
	_sm.current_process.unlocked_levels.assign([1, 2])
	var data: ProcessData = _sm.get_process_data()
	var expected_levels: Array[int] = [1, 2]
	assert_eq(data.unlocked_levels, expected_levels)

	# Guard khi current_process bị null
	_sm.current_process = null
	var recovered: ProcessData = _sm.get_process_data()
	var default_levels: Array[int] = [1]
	assert_not_null(recovered)
	assert_eq(recovered.unlocked_levels, default_levels)
	assert_eq(recovered.level_stars, {"1": 0})


func test_is_level_unlocked_normal_and_null_guard() -> void:
	assert_true(_sm.is_level_unlocked(1), "Mặc định màn 1 phải mở")
	assert_false(_sm.is_level_unlocked(2), "Mặc định màn 2 phải khóa")

	_sm.current_process = null
	assert_true(_sm.is_level_unlocked(1), "Khi current_process = null, màn 1 vẫn phải trả true")
	assert_false(_sm.is_level_unlocked(2), "Khi current_process = null, màn 2 phải trả false")


func test_get_level_stars_normal_missing_and_null_guard() -> void:
	_sm.current_process.level_stars = {"1": 3, "2": 1}

	assert_eq(_sm.get_level_stars(1), 3)
	assert_eq(_sm.get_level_stars(2), 1)
	assert_eq(_sm.get_level_stars(99), 0, "Màn chưa có trong level_stars phải trả 0")

	_sm.current_process = null
	assert_eq(_sm.get_level_stars(1), 0, "Khi current_process = null phải trả 0")


# ==============================================================================
# NHÓM 2: ĐỌC / GHI FILE CỤC BỘ (save_to_local & load_progress)
# ==============================================================================

func test_save_to_local_writes_valid_json_file() -> void:
	_sm.current_process.unlocked_levels.assign([1, 2])
	_sm.current_process.level_stars = {"1": 3, "2": 1}

	var ok: bool = _sm.save_to_local()

	assert_true(ok, "save_to_local() phải trả về true")
	assert_true(FileAccess.file_exists(SAVE_PATH), "File user://savegame.json phải được tạo")

	var parsed: Variant = JSON.parse_string(_read_raw_file(SAVE_PATH))
	assert_true(parsed is Dictionary)
	assert_eq(parsed["unlocked_levels"], [1.0, 2.0])
	assert_eq(parsed["level_stars"], {"1": 3.0, "2": 1.0})


func test_save_to_local_recovers_when_current_process_is_null() -> void:
	_sm.current_process = null

	var ok: bool = _sm.save_to_local()

	assert_true(ok)
	assert_not_null(_sm.current_process)
	assert_true(_sm.is_level_unlocked(1))
	assert_true(FileAccess.file_exists(SAVE_PATH))


func test_load_progress_creates_default_file_when_missing() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)

	_sm.current_process.unlocked_levels.assign([1, 2, 3])
	var loaded: ProcessData = _sm.load_progress()

	var expected_levels: Array[int] = [1]
	assert_eq(loaded.unlocked_levels, expected_levels)
	assert_eq(loaded.level_stars, {"1": 0})
	assert_true(FileAccess.file_exists(SAVE_PATH), "Phải tự tạo file mặc định khi chưa tồn tại")


func test_load_progress_reads_existing_valid_file() -> void:
	_write_raw_file(SAVE_PATH, '{"unlocked_levels": [1, 2, 3], "level_stars": {"1": 3, "2": 2, "3": 1}}')
	watch_signals(_sm)

	var loaded: ProcessData = _sm.load_progress()

	var expected_levels: Array[int] = [1, 2, 3]
	assert_eq(loaded.unlocked_levels, expected_levels)
	assert_eq(loaded.level_stars, {"1": 3, "2": 2, "3": 1})
	assert_signal_emit_count(_sm, "save_imported_success", 1)


func test_load_progress_corrupted_file_falls_back_to_default() -> void:
	_write_raw_file(SAVE_PATH, "{day_la_json_bi_hong")
	watch_signals(_sm)

	var loaded: ProcessData = _sm.load_progress()

	var expected_levels: Array[int] = [1]
	assert_eq(loaded.unlocked_levels, expected_levels, "File lỗi phải khôi phục về mặc định [1]")
	assert_eq(loaded.level_stars, {"1": 0})
	assert_signal_emitted(_sm, "save_import_failed")

	# Kiểm tra file trên đĩa đã được ghi đè sạch bằng JSON mặc định hợp lệ
	var rewritten: Variant = JSON.parse_string(_read_raw_file(SAVE_PATH))
	assert_true(rewritten is Dictionary, "File trên đĩa phải được ghi đè lại thành JSON hợp lệ")


# ==============================================================================
# NHÓM 3: LƯU TIẾN TRÌNH & MỞ KHÓA MÀN (save_progress)
# ==============================================================================

func test_save_progress_unlocks_next_level_and_persists() -> void:
	_sm.save_progress(1, 2)

	assert_eq(_sm.get_level_stars(1), 2)
	assert_true(_sm.is_level_unlocked(2), "Đạt > 0 sao màn 1 phải mở khóa màn 2")
	assert_eq(_sm.get_level_stars(2), 0, "Màn 2 mới mở khóa phải khởi tạo 0 sao")

	# Xác nhận đã ghi xuống đĩa bằng cách nạp lại
	var reloaded: ProcessData = _sm.load_progress()
	assert_true(reloaded.unlocked_levels.has(2))
	assert_eq(int(reloaded.level_stars["1"]), 2)


func test_save_progress_keeps_highest_stars_only() -> void:
	_sm.save_progress(1, 2)
	_sm.save_progress(1, 1) # Thấp hơn kỷ lục cũ
	assert_eq(_sm.get_level_stars(1), 2, "Không được làm tụt số sao đã đạt")

	_sm.save_progress(1, 3) # Cao hơn kỷ lục cũ
	assert_eq(_sm.get_level_stars(1), 3, "Phải cập nhật khi đạt số sao cao hơn")


func test_save_progress_clamps_stars_and_zero_star_does_not_unlock_next() -> void:
	# 0 sao & số âm -> không mở khóa màn kế tiếp
	_sm.save_progress(1, 0)
	assert_eq(_sm.get_level_stars(1), 0)
	assert_false(_sm.is_level_unlocked(2), "0 sao không được mở khóa màn 2")

	_sm.save_progress(1, -4)
	assert_eq(_sm.get_level_stars(1), 0)
	assert_false(_sm.is_level_unlocked(2), "Số sao âm không được mở khóa màn 2")

	# Số sao > 3 -> kẹp về 3 và mở khóa màn kế tiếp
	_sm.save_progress(2, 9)
	assert_eq(_sm.get_level_stars(2), 3, "Số sao > 3 phải bị kẹp về 3")
	assert_true(_sm.is_level_unlocked(2))
	assert_true(_sm.is_level_unlocked(3))


func test_save_progress_handles_null_process_and_non_sequential_level() -> void:
	_sm.current_process = null

	_sm.save_progress(3, 2)

	assert_not_null(_sm.current_process)
	assert_true(_sm.is_level_unlocked(1))
	assert_true(_sm.is_level_unlocked(3), "Phải tự thêm level_id vào unlocked_levels nếu chưa có")
	assert_true(_sm.is_level_unlocked(4), "Phải mở khóa màn kế tiếp (3 + 1 = 4)")
	assert_eq(_sm.get_level_stars(3), 2)
	assert_eq(_sm.get_level_stars(4), 0)


# ==============================================================================
# NHÓM 4: IMPORT / EXPORT JSON & CALLBACKS DESKTOP / WEB
# ==============================================================================

func test_import_save_from_json_valid_and_recovers_from_null() -> void:
	_sm.current_process = null
	watch_signals(_sm)

	var valid_json: String = '{"unlocked_levels": [1, 2, 3], "level_stars": {"1": 3, "2": 2, "3": 0}}'
	var ok: bool = _sm.import_save_from_json(valid_json)

	assert_true(ok)
	assert_true(_sm.is_level_unlocked(3))
	assert_eq(_sm.get_level_stars(1), 3)
	assert_eq(_sm.get_level_stars(2), 2)
	assert_signal_emit_count(_sm, "save_imported_success", 1)
	assert_signal_not_emitted(_sm, "save_import_failed")


func test_import_save_from_json_rejects_syntax_error() -> void:
	_sm.save_progress(1, 2)
	watch_signals(_sm)

	var ok: bool = _sm.import_save_from_json('{"unlocked_levels": [1, 2')

	assert_false(ok)
	assert_eq(_sm.get_level_stars(1), 2, "Dữ liệu cũ phải được giữ nguyên khi import lỗi")
	assert_signal_emitted_with_parameters(_sm, "save_import_failed", ["File JSON bị lỗi cú pháp!"])
	assert_signal_not_emitted(_sm, "save_imported_success")


func test_import_save_from_json_rejects_missing_fields_or_non_dict_root() -> void:
	watch_signals(_sm)

	assert_false(_sm.import_save_from_json('[1, 2, 3]'))
	assert_false(_sm.import_save_from_json('{"unlocked_levels": [1]}'))
	assert_false(_sm.import_save_from_json('{"level_stars": {"1": 3}}'))

	assert_signal_emit_count(_sm, "save_import_failed", 3)
	assert_signal_emitted_with_parameters(
		_sm,
		"save_import_failed",
		["Cấu trúc file save thiếu trường dữ liệu bắt buộc!"]
	)
	assert_signal_not_emitted(_sm, "save_imported_success")


func test_import_save_from_json_rejects_invalid_field_types() -> void:
	watch_signals(_sm)

	assert_false(_sm.import_save_from_json('{"unlocked_levels": "not_array", "level_stars": {}}'))
	assert_false(_sm.import_save_from_json('{"unlocked_levels": [1], "level_stars": [1, 2]}'))

	assert_signal_emit_count(_sm, "save_import_failed", 2)
	assert_signal_emitted_with_parameters(
		_sm,
		"save_import_failed",
		["Kiểu dữ liệu trong file save không hợp lệ!"]
	)
	assert_signal_not_emitted(_sm, "save_imported_success")


func test_export_save_to_file_desktop_writes_local_file() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)

	_sm.current_process.unlocked_levels.assign([1, 2])
	_sm.current_process.level_stars = {"1": 3, "2": 2}

	_sm.export_save_to_file()

	assert_true(FileAccess.file_exists(SAVE_PATH), "export_save_to_file() phải ghi file cục bộ trên Desktop")
	var parsed: Variant = JSON.parse_string(_read_raw_file(SAVE_PATH))
	assert_true(parsed is Dictionary)
	assert_eq(parsed["level_stars"], {"1": 3.0, "2": 2.0})


func test_on_desktop_file_selected_all_branches() -> void:
	watch_signals(_sm)

	# 1. Người dùng bấm Cancel (status = false)
	_sm._on_desktop_file_selected(false, PackedStringArray([TEMP_DESKTOP_IMPORT_PATH]), 0)
	assert_signal_not_emitted(_sm, "save_imported_success")
	assert_signal_not_emitted(_sm, "save_import_failed")

	# 2. Danh sách file chọn bị rỗng
	_sm._on_desktop_file_selected(true, PackedStringArray(), 0)
	assert_signal_not_emitted(_sm, "save_imported_success")

	# 3. Đường dẫn file không tồn tại
	_sm._on_desktop_file_selected(true, PackedStringArray(["user://khong_ton_tai_999.json"]), 0)
	assert_signal_not_emitted(_sm, "save_imported_success")

	# 4. File hợp lệ
	_write_raw_file(TEMP_DESKTOP_IMPORT_PATH, '{"unlocked_levels": [1, 2], "level_stars": {"1": 3, "2": 1}}')
	_sm._on_desktop_file_selected(true, PackedStringArray([TEMP_DESKTOP_IMPORT_PATH]), 0)
	assert_true(_sm.is_level_unlocked(2))
	assert_eq(_sm.get_level_stars(1), 3)
	assert_signal_emit_count(_sm, "save_imported_success", 1)

	# 5. File JSON bị hỏng
	_write_raw_file(TEMP_DESKTOP_IMPORT_PATH, "{loi_file")
	_sm._on_desktop_file_selected(true, PackedStringArray([TEMP_DESKTOP_IMPORT_PATH]), 0)
	assert_signal_emit_count(_sm, "save_import_failed", 1)


func test_on_file_loaded_from_browser_all_branches() -> void:
	watch_signals(_sm)

	# 1. Mảng args rỗng -> bỏ qua
	_sm._on_file_loaded_from_browser([])
	assert_signal_not_emitted(_sm, "save_imported_success")
	assert_signal_not_emitted(_sm, "save_import_failed")

	# 2. Args chứa chuỗi JSON hợp lệ
	_sm._on_file_loaded_from_browser(['{"unlocked_levels": [1, 2, 3], "level_stars": {"1": 2, "2": 3, "3": 1}}'])
	assert_true(_sm.is_level_unlocked(3))
	assert_eq(_sm.get_level_stars(2), 3)
	assert_signal_emit_count(_sm, "save_imported_success", 1)

	# 3. Args chứa chuỗi JSON lỗi
	_sm._on_file_loaded_from_browser(["not_json"])
	assert_signal_emit_count(_sm, "save_import_failed", 1)
