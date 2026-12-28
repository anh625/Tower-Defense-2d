extends GutTest

## Phần 7B: Unit Test bao phủ toàn bộ logic của res://scripts/ui/tower_panel.gd
## - Tự động liên kết Level/GridSystem, khởi tạo nút mua & Popup nâng cấp
## - Chế độ Preview đặt tháp, _process(), request_place_tower(), cancel_preview()
## - Tìm tháp theo ô & thân trên, chọn/bỏ chọn tháp, kẹp vị trí Popup trong màn hình
## - Nâng cấp, Bán tháp, đổi chế độ mục tiêu, đồng bộ nút theo vàng, _unhandled_input() và _draw()

var _tex_archer: Texture2D
var _tex_wizard: Texture2D
var _tex_barrack: Texture2D


func before_all() -> void:
	_tex_archer = _make_dummy_texture(Color.ORANGE)
	_tex_wizard = _make_dummy_texture(Color.PURPLE)
	_tex_barrack = _make_dummy_texture(Color.STEEL_BLUE)


func after_each() -> void:
	AudioManager.stop_bgm()
	for p in AudioManager.sfx_pool:
		if is_instance_valid(p):
			p.stop()
	ObjectPool.clear_all()


func _make_dummy_texture(col: Color) -> ImageTexture:
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)


func _make_tower_data(
	id: String,
	t_name: String,
	cost: int,
	tex: Texture2D,
	desc_list: Array[String] = ["Kỹ năng Lv1", "Kỹ năng Lv2", "Kỹ năng Lv3"]
) -> TowerData:
	var td := TowerData.new()
	td.tower_id = id
	td.tower_name = t_name
	td.max_level = 3
	td.cost = cost
	td.sprites.assign([tex, tex, tex])
	td.base_damage.assign([20.0, 35.0, 55.0])
	td.attack_range.assign([150.0, 175.0, 200.0])
	td.attack_speed.assign([1.2, 1.4, 1.6])
	td.upgrade_cost.assign([75, 120])
	td.description.assign(desc_list)
	td.projectile_scene = null
	return td


func _create_mock_tower(td: TowerData, cell: Vector2i, world_pos: Vector2) -> Tower:
	var tower := Tower.new()
	tower.data = td
	tower.cell_pos = cell
	tower.global_position = world_pos

	var range_area := Area2D.new()
	range_area.name = "RangeArea"
	var col := CollisionShape2D.new()
	col.name = "CollisionShape2D"
	col.shape = CircleShape2D.new()
	range_area.add_child(col)
	tower.add_child(range_area)

	var sp := Sprite2D.new()
	sp.name = "Sprite2D"
	tower.add_child(sp)

	var muzzle := Marker2D.new()
	muzzle.name = "MuzzleMarker"
	tower.add_child(muzzle)

	add_child_autofree(tower)
	tower.set_physics_process(false)
	return tower


## Dựng trọn bộ môi trường Level + GridSystem + TowerPanel (không cần .tscn ngoài trừ lúc test request_place_tower)
func _build_panel_env(
	starting_gold: int = 250,
	with_towers_container: bool = true,
	auto_bind_from_parent: bool = false
) -> Dictionary:
	var lvl := Level.new()
	lvl.level_data = null
	lvl.current_golds = starting_gold

	var wc := Timer.new()
	wc.name = "WaveCountdownTimer"
	wc.one_shot = true
	lvl.add_child(wc)

	var grid := GridSystem.new()
	grid.name = "GridSystem"
	lvl.add_child(grid)

	var towers_container: Node2D = null
	if with_towers_container:
		towers_container = Node2D.new()
		towers_container.name = "TowersContainer"
		lvl.add_child(towers_container)

	var archer_td := _make_tower_data("tower_archer", "Tháp Cung", 100, _tex_archer)
	var wizard_td := _make_tower_data("tower_wizard", "Tháp Pháp Sư", 130, _tex_wizard)
	var barrack_td := _make_tower_data("tower_barrack", "Tháp Kiếm", 110, _tex_barrack)

	var panel := TowerPanel.new()
	panel.name = "TowerPanel"
	panel.archer_data = archer_td
	panel.wizard_data = wizard_td
	panel.barrack_data = barrack_td
	if not auto_bind_from_parent:
		panel.level_node = lvl
		panel.grid_system = grid

	var indicator := Node2D.new()
	indicator.name = "PreviewIndicator"
	indicator.visible = true
	var p_sprite := Sprite2D.new()
	p_sprite.name = "Sprite2D"
	indicator.add_child(p_sprite)
	panel.add_child(indicator)

	for b_name in ["BtnArcher", "BtnWizard", "BtnBarrack"]:
		var b := Button.new()
		b.name = b_name
		panel.add_child(b)

	var popup := PanelContainer.new()
	popup.name = "UpgradePopup"
	popup.visible = true
	popup.custom_minimum_size = Vector2(200.0, 150.0)
	var vbox := VBoxContainer.new()
	popup.add_child(vbox)

	var title_lbl := Label.new()
	title_lbl.name = "TitleTowerLabel"
	vbox.add_child(title_lbl)

	var stats_lbl := Label.new()
	stats_lbl.name = "StatsLabel"
	vbox.add_child(stats_lbl)

	for b_name in ["BtnTargetMode", "BtnUpgrade", "BtnSell", "BtnClose"]:
		var b := Button.new()
		b.name = b_name
		vbox.add_child(b)

	panel.add_child(popup)
	lvl.add_child(panel)
	add_child_autofree(lvl)

	return {
		"level": lvl,
		"grid": grid,
		"panel": panel,
		"towers_container": towers_container,
		"archer_data": archer_td,
		"wizard_data": wizard_td,
		"barrack_data": barrack_td
	}


# ==============================================================================
# NHÓM 1: KHỞI TẠO & CHẾ ĐỘ PREVIEW
# ==============================================================================

func test_ready_auto_binds_nodes_sets_labels_and_initial_button_states() -> void:
	# Vàng = 115 -> mở Archer (100) & Barrack (110), khóa Wizard (130)
	var env := _build_panel_env(115, true, true)
	var panel: TowerPanel = env["panel"]
	var lvl: Level = env["level"]
	var grid: GridSystem = env["grid"]

	assert_same(panel.level_node, lvl, "_ready() phải tự tìm thấy Level cha")
	assert_same(panel.grid_system, grid, "_ready() phải tự tìm thấy GridSystem anh em")
	assert_false(panel.preview_indicator.visible)
	assert_eq(panel.preview_sprite.position, Vector2(0.0, -44.0))
	assert_false(panel.upgrade_popup.visible)
	assert_eq(panel.title_label.modulate, Color(0.424, 0.541, 0.0, 1.0))

	assert_eq(panel.btn_archer.text, "100V")
	assert_eq(panel.btn_wizard.text, "130V")
	assert_eq(panel.btn_barrack.text, "110V")
	assert_false(panel.btn_archer.disabled)
	assert_false(panel.btn_barrack.disabled)
	assert_true(panel.btn_wizard.disabled)


func test_buy_buttons_start_and_cancel_placement_preview() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var archer_td: TowerData = env["archer_data"]
	var wizard_td: TowerData = env["wizard_data"]
	var barrack_td: TowerData = env["barrack_data"]

	# Guard null -> không bật preview
	panel.start_placement_preview(null)
	assert_false(panel.is_previewing)

	# Đang mở UpgradePopup của một tháp -> bấm mua tháp phải tự deselect_tower()
	var existing_tower := _create_mock_tower(archer_td, Vector2i(0, 0), Vector2(50.0, 47.0))
	panel.select_tower(existing_tower)
	assert_true(panel.upgrade_popup.visible)

	panel.btn_archer.pressed.emit()
	assert_null(panel.selected_tower, "Bắt đầu preview phải bỏ chọn tháp cũ")
	assert_false(panel.upgrade_popup.visible)
	assert_true(panel.is_previewing)
	assert_same(panel.current_preview_type, archer_td)
	assert_true(panel.preview_indicator.visible)
	assert_same(panel.preview_sprite.texture, _tex_archer)

	panel.btn_wizard.pressed.emit()
	assert_same(panel.current_preview_type, wizard_td)
	assert_same(panel.preview_sprite.texture, _tex_wizard)

	panel.btn_barrack.pressed.emit()
	assert_same(panel.current_preview_type, barrack_td)
	assert_same(panel.preview_sprite.texture, _tex_barrack)

	# Hủy preview
	panel.cancel_preview()
	assert_false(panel.is_previewing)
	assert_null(panel.current_preview_type)
	assert_false(panel.preview_indicator.visible)


func test_process_snaps_preview_and_updates_valid_invalid_tint() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var grid: GridSystem = env["grid"]
	var archer_td: TowerData = env["archer_data"]

	# Chưa preview -> thoát sớm không thay đổi vị trí
	panel.preview_indicator.global_position = Vector2(999.0, 999.0)
	panel._process(0.016)
	assert_eq(panel.preview_indicator.global_position, Vector2(999.0, 999.0))

	# Đang preview trên ô trống dưới vị trí con trỏ chuột hiện tại -> màu xanh hợp lệ
	var mpos: Vector2 = panel.get_global_mouse_position()
	var mcell: Vector2i = grid.world_to_cell(mpos)
	panel.start_placement_preview(archer_td)
	panel._process(0.016)

	assert_eq(panel.preview_cell, mcell)
	assert_eq(panel.preview_indicator.global_position, grid.cell_to_world(mcell))
	assert_true(panel.is_valid_position)
	assert_eq(panel.preview_sprite.modulate, Color(0.2, 1.0, 0.2, 0.7))

	# Chiếm đúng ô đó -> màu đỏ không hợp lệ
	var blocker := _create_mock_tower(archer_td, mcell, grid.cell_to_world(mcell))
	grid.register_tower(mcell, blocker)
	panel._process(0.016)

	assert_false(panel.is_valid_position)
	assert_eq(panel.preview_sprite.modulate, Color(1.0, 0.2, 0.2, 0.7))


# ==============================================================================
# NHÓM 2: ĐẶT THÁP (request_place_tower)
# ==============================================================================

func test_request_place_tower_success_with_container_and_fallback_to_level() -> void:
	# 1. Có TowersContainer -> tháp mới nằm trong TowersContainer
	var env1 := _build_panel_env(250, true)
	var panel1: TowerPanel = env1["panel"]
	var lvl1: Level = env1["level"]
	var grid1: GridSystem = env1["grid"]
	var container1: Node2D = env1["towers_container"]

	panel1.start_placement_preview(env1["archer_data"])
	var ok1: bool = panel1.request_place_tower(Vector2(150.0, 120.0)) # Ô (1, 1) -> tâm (150, 141)

	assert_true(ok1)
	assert_eq(lvl1.current_golds, 150)
	assert_false(panel1.is_previewing, "Đặt thành công phải tự tắt preview")
	assert_eq(container1.get_child_count(), 1)
	var built1: Tower = container1.get_child(0) as Tower
	assert_not_null(built1)
	assert_eq(built1.cell_pos, Vector2i(1, 1))
	assert_eq(built1.scale, Vector2(0.4, 0.4))
	assert_eq(built1.global_position, Vector2(150.0, 141.0))
	assert_same(grid1.occupied_cells[Vector2i(1, 1)], built1)

	# 2. Không có TowersContainer -> fallback gắn trực tiếp vào level_node
	var env2 := _build_panel_env(250, false)
	var panel2: TowerPanel = env2["panel"]
	var lvl2: Level = env2["level"]
	var grid2: GridSystem = env2["grid"]

	panel2.start_placement_preview(env2["barrack_data"])
	var ok2: bool = panel2.request_place_tower(Vector2(20.0, 20.0)) # Ô (0, 0)

	assert_true(ok2)
	assert_eq(lvl2.current_golds, 140)
	assert_has(grid2.occupied_cells, Vector2i(0, 0))
	var built2: Tower = grid2.occupied_cells[Vector2i(0, 0)] as Tower
	assert_same(built2.get_parent(), lvl2)


func test_request_place_tower_guards_blocked_cell_and_insufficient_gold() -> void:
	var env := _build_panel_env(50, true)
	var panel: TowerPanel = env["panel"]
	var lvl: Level = env["level"]
	var grid: GridSystem = env["grid"]
	var archer_td: TowerData = env["archer_data"]

	# 1. Chưa chọn current_preview_type -> false
	assert_false(panel.request_place_tower(Vector2(50.0, 47.0)))

	# 2. Ô đã bị chiếm -> hủy preview, trả false, không trừ vàng
	var blocker := _create_mock_tower(archer_td, Vector2i(0, 0), Vector2(50.0, 47.0))
	grid.register_tower(Vector2i(0, 0), blocker)
	panel.start_placement_preview(archer_td)
	assert_false(panel.request_place_tower(Vector2(50.0, 47.0)))
	assert_false(panel.is_previewing, "Đặt vào ô bị chặn phải gọi cancel_preview()")
	assert_eq(lvl.current_golds, 50)

	# 3. Ô trống nhưng không đủ vàng (50 < 100) -> trả false, không đăng ký ô
	panel.start_placement_preview(archer_td)
	assert_false(panel.request_place_tower(Vector2(150.0, 141.0)))
	assert_false(grid.occupied_cells.has(Vector2i(1, 1)))
	assert_eq(lvl.current_golds, 50)

	# 4. Thiếu grid_system -> trả false
	panel.grid_system = null
	assert_false(panel.request_place_tower(Vector2(250.0, 200.0)))


# ==============================================================================
# NHÓM 3: CHỌN THÁP, POPUP THÔNG TIN, NÂNG CẤP, BÁN & ĐỔI MỤC TIÊU
# ==============================================================================

func test_get_tower_at_mouse_cell_hit_upper_body_hit_freed_and_null_grid() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var grid: GridSystem = env["grid"]
	var archer_td: TowerData = env["archer_data"]

	var tower_pos: Vector2 = grid.cell_to_world(Vector2i(2, 2)) # (250, 235)
	var tower := _create_mock_tower(archer_td, Vector2i(2, 2), tower_pos)
	grid.register_tower(Vector2i(2, 2), tower)

	# 1. Trúng trực tiếp trong ô (2, 2)
	assert_same(panel._get_tower_at_mouse(tower_pos), tower)

	# 2. Click vào phần thân trên vượt lên ô (2, 1): world_pos = (250, 180) -> + (0, 20) = (250, 200), cách 35 px <= 45 px
	assert_same(panel._get_tower_at_mouse(Vector2(250.0, 180.0)), tower)

	# 3. Click quá xa (> 45 px) -> null
	assert_null(panel._get_tower_at_mouse(Vector2(500.0, 500.0)))

	# 4. Ô chứa ref tháp đã bị free() -> trả null an toàn không crash
	var freed_tower := Tower.new()
	grid.register_tower(Vector2i(5, 5), freed_tower)
	freed_tower.free()
	assert_null(panel._get_tower_at_mouse(grid.cell_to_world(Vector2i(5, 5))))

	# 5. Thiếu grid_system -> trả null
	panel.grid_system = null
	assert_null(panel._get_tower_at_mouse(tower_pos))


func test_select_and_deselect_tower_clamps_popup_in_viewport() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var archer_td: TowerData = env["archer_data"]
	var vp_size: Vector2 = panel.get_viewport_rect().size

	# Guard null
	panel.select_tower(null)
	assert_null(panel.selected_tower)
	assert_false(panel.upgrade_popup.visible)

	# 1. Tháp ở sát góc trên-trái (0, 0) -> Popup bị kẹp tối thiểu (10, 10)
	var top_left_tower := _create_mock_tower(archer_td, Vector2i(0, 0), Vector2(0.0, 0.0))
	panel.select_tower(top_left_tower)
	assert_same(panel.selected_tower, top_left_tower)
	assert_true(panel.upgrade_popup.visible)
	assert_almost_eq(panel.upgrade_popup.global_position.x, 10.0, 0.1)
	assert_almost_eq(panel.upgrade_popup.global_position.y, 10.0, 0.1)

	# 2. Tháp ở quá góc dưới-phải -> Popup bị kẹp không tràn viền phải/dưới
	var bottom_right_tower := _create_mock_tower(archer_td, Vector2i(20, 20), vp_size + Vector2(300.0, 300.0))
	panel.select_tower(bottom_right_tower)
	assert_true(panel.upgrade_popup.global_position.x <= vp_size.x - panel.upgrade_popup.size.x - 10.0 + 0.1)
	assert_true(panel.upgrade_popup.global_position.y <= vp_size.y - panel.upgrade_popup.size.y - 10.0 + 0.1)

	# 3. Bấm BtnClose -> gọi deselect_tower()
	panel.btn_close.pressed.emit()
	assert_null(panel.selected_tower)
	assert_false(panel.upgrade_popup.visible)


func test_update_upgrade_popup_ui_stats_descriptions_and_max_level() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var lvl: Level = env["level"]
	var archer_td: TowerData = env["archer_data"]

	# Guard khi selected_tower == null -> không crash
	panel._update_upgrade_popup_ui()

	# 1. Lv.1/3 đủ vàng nâng cấp (250 >= 75), có mô tả kỹ năng
	var tower := _create_mock_tower(archer_td, Vector2i(1, 1), Vector2(150.0, 141.0))
	panel.select_tower(tower)
	assert_eq(panel.title_label.text, "Tháp Cung (Lv.1/3)")
	assert_eq(panel.stats_label.text, "Sát thương: 20\nTầm bắn: 60\nTốc đánh: 1.20/s\nKỹ năng Lv1")
	assert_eq(panel.btn_upgrade.text, "Nâng cấp (75V)")
	assert_false(panel.btn_upgrade.disabled)
	assert_eq(panel.btn_sell.text, "Bán (+70V)")
	assert_eq(panel.btn_target_mode.text, "Mục tiêu: Đi đầu")

	# 2. Không đủ vàng (50 < 75) và mô tả rỗng (không thêm \n thừa)
	lvl.current_golds = 50
	tower.data.description[0] = ""
	panel._update_upgrade_popup_ui()
	assert_eq(panel.stats_label.text, "Sát thương: 20\nTầm bắn: 60\nTốc đánh: 1.20/s")
	assert_true(panel.btn_upgrade.disabled)

	# 3. Đạt cấp tối đa Lv.3/3
	tower.upgrade()
	tower.upgrade()
	lvl.current_golds = 999
	panel._update_upgrade_popup_ui()
	assert_eq(panel.title_label.text, "Tháp Cung (Lv.3/3)")
	assert_eq(panel.btn_upgrade.text, "Đã đạt cấp tối đa")
	assert_true(panel.btn_upgrade.disabled)
	assert_eq(panel.btn_sell.text, "Bán (+206V)")


func test_on_upgrade_pressed_guards_and_success() -> void:
	var env := _build_panel_env(100)
	var panel: TowerPanel = env["panel"]
	var lvl: Level = env["level"]
	var archer_td: TowerData = env["archer_data"]

	# Guard chưa chọn tháp
	panel._on_upgrade_pressed()
	assert_eq(lvl.current_golds, 100)

	var tower := _create_mock_tower(archer_td, Vector2i(1, 1), Vector2(150.0, 141.0))
	panel.select_tower(tower)

	# Nâng Lv.1 -> Lv.2 tốn 75V (100 -> 25)
	panel.btn_upgrade.pressed.emit()
	assert_eq(tower.current_level, 2)
	assert_eq(lvl.current_golds, 25)
	assert_eq(panel.title_label.text, "Tháp Cung (Lv.2/3)")
	assert_eq(panel.btn_sell.text, "Bán (+122V)")

	# Không đủ vàng lên Lv.3 (25 < 120) -> giữ nguyên Lv.2
	panel._on_upgrade_pressed()
	assert_eq(tower.current_level, 2)
	assert_eq(lvl.current_golds, 25)

	# Cấp đủ vàng lên Lv.3 (200 -> 80) rồi thử bấm thêm khi đã max cấp
	lvl.current_golds = 200
	panel._on_upgrade_pressed()
	assert_eq(tower.current_level, 3)
	assert_eq(lvl.current_golds, 80)

	panel._on_upgrade_pressed()
	assert_eq(tower.current_level, 3)
	assert_eq(lvl.current_golds, 80)


func test_on_sell_pressed_guards_and_full_refund_flow() -> void:
	var env := _build_panel_env(100)
	var panel: TowerPanel = env["panel"]
	var lvl: Level = env["level"]
	var grid: GridSystem = env["grid"]
	var archer_td: TowerData = env["archer_data"]

	# Guard chưa chọn tháp
	panel._on_sell_pressed()
	assert_eq(lvl.current_golds, 100)

	var cell := Vector2i(2, 1)
	var tower := _create_mock_tower(archer_td, cell, grid.cell_to_world(cell))
	tower.upgrade() # Tổng vốn 175 -> hoàn 70% = 122V
	grid.register_tower(cell, tower)
	panel.select_tower(tower)

	panel.btn_sell.pressed.emit()
	await wait_process_frames(2)

	assert_eq(lvl.current_golds, 222, "Phải cộng hoàn trả 122V vào 100V thành 222V")
	assert_false(grid.occupied_cells.has(cell), "Phải hủy đăng ký ô trên GridSystem")
	assert_true(grid.can_place_at(cell))
	assert_null(panel.selected_tower)
	assert_false(panel.upgrade_popup.visible)
	assert_false(is_instance_valid(tower), "Tháp đã bán phải bị queue_free()")


func test_on_level_gold_changed_updates_buy_and_open_upgrade_buttons() -> void:
	var env := _build_panel_env(50)
	var panel: TowerPanel = env["panel"]
	var lvl: Level = env["level"]
	var archer_td: TowerData = env["archer_data"]

	var tower := _create_mock_tower(archer_td, Vector2i(1, 1), Vector2(150.0, 141.0))
	panel.select_tower(tower) # Upgrade cost = 75V
	assert_true(panel.btn_upgrade.disabled)
	assert_true(panel.btn_archer.disabled)
	assert_true(panel.btn_barrack.disabled)
	assert_true(panel.btn_wizard.disabled)

	# Cộng thêm 55V -> 105V: mở Upgrade (75) và Archer (100), vẫn khóa Barrack (110) và Wizard (130)
	lvl.add_gold(55)
	assert_false(panel.btn_upgrade.disabled)
	assert_false(panel.btn_archer.disabled)
	assert_true(panel.btn_barrack.disabled)
	assert_true(panel.btn_wizard.disabled)

	# Cộng thêm 45V -> 150V: mở cả 3 nút mua
	lvl.add_gold(45)
	assert_false(panel.btn_barrack.disabled)
	assert_false(panel.btn_wizard.disabled)


func test_on_target_mode_pressed_guard_and_cycles_labels() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var archer_td: TowerData = env["archer_data"]

	# Guard chưa chọn tháp -> không crash
	panel._on_target_mode_pressed()

	var tower := _create_mock_tower(archer_td, Vector2i(1, 1), Vector2(150.0, 141.0))
	panel.select_tower(tower)
	assert_eq(panel.btn_target_mode.text, "Mục tiêu: Đi đầu")

	panel.btn_target_mode.pressed.emit()
	assert_eq(panel.btn_target_mode.text, "Mục tiêu: Mạnh nhất")

	panel.btn_target_mode.pressed.emit()
	assert_eq(panel.btn_target_mode.text, "Mục tiêu: Có khiên")

	panel.btn_target_mode.pressed.emit()
	assert_eq(panel.btn_target_mode.text, "Mục tiêu: Đi đầu")


# ==============================================================================
# NHÓM 4: SỰ KIỆN ĐẦU VÀO (_unhandled_input) & VẼ TẦM BẮN (_draw)
# ==============================================================================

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


func test_unhandled_input_preview_mode_cancel_and_place() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var lvl: Level = env["level"]
	var grid: GridSystem = env["grid"]
	var archer_td: TowerData = env["archer_data"]

	# 1. Chuột phải hủy preview
	panel.start_placement_preview(archer_td)
	panel._unhandled_input(_make_mouse_click(MOUSE_BUTTON_RIGHT))
	assert_false(panel.is_previewing)

	# 2. Phím ESC hủy preview
	panel.start_placement_preview(archer_td)
	panel._unhandled_input(_make_key_press(KEY_ESCAPE))
	assert_false(panel.is_previewing)

	# 3. Chuột trái xác nhận đặt tháp tại ô dưới con trỏ chuột hiện tại
	var mcell: Vector2i = grid.world_to_cell(panel.get_global_mouse_position())
	panel.start_placement_preview(archer_td)
	panel._unhandled_input(_make_mouse_click(MOUSE_BUTTON_LEFT))

	assert_false(panel.is_previewing)
	assert_eq(lvl.current_golds, 150)
	assert_has(grid.occupied_cells, mcell)


func test_unhandled_input_select_and_deselect_tower() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var grid: GridSystem = env["grid"]
	var archer_td: TowerData = env["archer_data"]

	var mpos: Vector2 = panel.get_global_mouse_position()
	var mcell: Vector2i = grid.world_to_cell(mpos)
	var tower := _create_mock_tower(archer_td, mcell, grid.cell_to_world(mcell))
	grid.register_tower(mcell, tower)

	# 1. Chuột trái trúng tháp -> mở Popup chọn tháp
	panel._unhandled_input(_make_mouse_click(MOUSE_BUTTON_LEFT))
	assert_same(panel.selected_tower, tower)
	assert_true(panel.upgrade_popup.visible)

	# 2. Chuột phải -> bỏ chọn tháp
	panel._unhandled_input(_make_mouse_click(MOUSE_BUTTON_RIGHT))
	assert_null(panel.selected_tower)
	assert_false(panel.upgrade_popup.visible)

	# 3. Chọn lại rồi bấm ESC -> bỏ chọn tháp
	panel.select_tower(tower)
	panel._unhandled_input(_make_key_press(KEY_ESCAPE))
	assert_null(panel.selected_tower)

	# 4. Chọn lại, dời tháp đi nơi khác rồi Chuột trái vào vùng trống -> bỏ chọn tháp
	panel.select_tower(tower)
	grid.unregister_tower(mcell)
	tower.global_position = mpos + Vector2(500.0, 500.0)
	panel._unhandled_input(_make_mouse_click(MOUSE_BUTTON_LEFT))
	assert_null(panel.selected_tower)


func test_draw_all_states_without_errors() -> void:
	var env := _build_panel_env(250)
	var panel: TowerPanel = env["panel"]
	var archer_td: TowerData = env["archer_data"]

	# 1. Rảnh
	panel.queue_redraw()
	await wait_process_frames(1)

	# 2. Preview hợp lệ & không hợp lệ
	panel.start_placement_preview(archer_td)
	panel.is_valid_position = true
	panel.queue_redraw()
	await wait_process_frames(1)

	panel.is_valid_position = false
	panel.queue_redraw()
	await wait_process_frames(1)

	# 3. Preview với attack_range rỗng (kiểm tra guard chống Index Out of Bounds)
	var empty_range_td := _make_tower_data("tower_empty", "Empty", 100, _tex_archer)
	empty_range_td.attack_range.clear()
	panel.start_placement_preview(empty_range_td)
	panel.queue_redraw()
	await wait_process_frames(1)
	panel.cancel_preview()

	# 4. Đang chọn tháp
	var tower := _create_mock_tower(archer_td, Vector2i(1, 1), Vector2(150.0, 141.0))
	panel.select_tower(tower)
	panel.queue_redraw()
	await wait_process_frames(1)

	assert_same(panel.selected_tower, tower)
