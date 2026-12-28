extends GutTest

## Phần 7A: Unit Test bao phủ toàn bộ logic của res://scripts/managers/grid_system.gd
## - Tự động tìm TileMapLayer anh em trong _ready()
## - Chuyển đổi tọa độ world_to_cell / cell_to_world (chế độ tính tay & chế độ TileMapLayer)
## - Kiểm tra ô hợp lệ can_place_at (chiếm chỗ & custom data "buildable")
## - Đăng ký / hủy đăng ký tháp (register_tower / unregister_tower)


func _create_tilemap_with_buildable_layer(
	scale_val: Vector2 = Vector2(0.4, 0.4),
	pos_offset: Vector2 = Vector2.ZERO
) -> TileMapLayer:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(250, 235)
	ts.add_custom_data_layer()
	ts.set_custom_data_layer_name(0, "buildable")
	ts.set_custom_data_layer_type(0, TYPE_BOOL)

	var img := Image.create(500, 235, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var tex := ImageTexture.create_from_image(img)

	var atlas := TileSetAtlasSource.new()
	atlas.texture = tex
	atlas.texture_region_size = Vector2i(250, 235)
	atlas.create_tile(Vector2i(0, 0)) # Ô xây được (buildable = true)
	atlas.create_tile(Vector2i(1, 0)) # Ô đường/vật cản (buildable = false)
	ts.add_source(atlas, 0)

	atlas.get_tile_data(Vector2i(0, 0), 0).set_custom_data("buildable", true)
	atlas.get_tile_data(Vector2i(1, 0), 0).set_custom_data("buildable", false)

	var tml := TileMapLayer.new()
	tml.name = "TileMapLayer"
	tml.tile_set = ts
	tml.scale = scale_val
	tml.position = pos_offset
	return tml


func _create_dummy_tower() -> Tower:
	var t := Tower.new()
	autofree(t)
	return t


# ==============================================================================
# NHÓM 1: KHỞI TẠO (_ready)
# ==============================================================================

func test_ready_auto_finds_sibling_preserves_assigned_and_handles_missing() -> void:
	# 1. Tự tìm node anh em tên "TileMapLayer" khi tilemap_layer ban đầu null
	var host_auto := Node2D.new()
	var sibling_tml := _create_tilemap_with_buildable_layer()
	var grid_auto := GridSystem.new()
	host_auto.add_child(sibling_tml)
	host_auto.add_child(grid_auto)
	add_child_autofree(host_auto)
	assert_same(grid_auto.tilemap_layer, sibling_tml, "_ready() phải tự tìm thấy TileMapLayer anh em")

	# 2. Đã gán sẵn tilemap_layer riêng -> không bị ghi đè bởi node anh em
	var host_explicit := Node2D.new()
	var other_tml := _create_tilemap_with_buildable_layer()
	var explicit_tml := _create_tilemap_with_buildable_layer()
	explicit_tml.name = "CustomMap"
	var grid_explicit := GridSystem.new()
	grid_explicit.tilemap_layer = explicit_tml
	host_explicit.add_child(other_tml)
	host_explicit.add_child(explicit_tml)
	host_explicit.add_child(grid_explicit)
	add_child_autofree(host_explicit)
	assert_same(grid_explicit.tilemap_layer, explicit_tml, "Không được ghi đè tilemap_layer đã gán sẵn")

	# 3. Không có TileMapLayer anh em -> giữ null an toàn (chế độ fallback)
	var host_empty := Node2D.new()
	var grid_empty := GridSystem.new()
	host_empty.add_child(grid_empty)
	add_child_autofree(host_empty)
	assert_null(grid_empty.tilemap_layer)


# ==============================================================================
# NHÓM 2: CHUYỂN ĐỔI TỌA ĐỘ (world_to_cell & cell_to_world)
# ==============================================================================

func test_world_to_cell_without_tilemap_boundaries_and_negatives() -> void:
	var grid := GridSystem.new()
	add_child_autofree(grid)

	assert_eq(grid.cell_size, Vector2(100.0, 94.0))
	assert_eq(grid.world_to_cell(Vector2(0.0, 0.0)), Vector2i(0, 0))
	assert_eq(grid.world_to_cell(Vector2(99.9, 93.9)), Vector2i(0, 0))
	assert_eq(grid.world_to_cell(Vector2(100.0, 94.0)), Vector2i(1, 1))
	assert_eq(grid.world_to_cell(Vector2(250.0, 188.0)), Vector2i(2, 2))
	assert_eq(grid.world_to_cell(Vector2(-1.0, -1.0)), Vector2i(-1, -1), "floori phải làm tròn xuống với tọa độ âm")
	assert_eq(grid.world_to_cell(Vector2(-100.0, -94.0)), Vector2i(-1, -1))
	assert_eq(grid.world_to_cell(Vector2(-100.1, -94.1)), Vector2i(-2, -2))


func test_cell_to_world_without_tilemap_and_custom_cell_size() -> void:
	var grid := GridSystem.new()
	add_child_autofree(grid)

	assert_eq(grid.cell_to_world(Vector2i(0, 0)), Vector2(50.0, 47.0))
	assert_eq(grid.cell_to_world(Vector2i(2, 3)), Vector2(250.0, 329.0))
	assert_eq(grid.cell_to_world(Vector2i(-1, -2)), Vector2(-50.0, -141.0))

	grid.cell_size = Vector2(80.0, 60.0)
	assert_eq(grid.cell_to_world(Vector2i(1, 2)), Vector2(120.0, 150.0))


func test_coordinate_conversion_with_scaled_and_offset_tilemap_layer() -> void:
	var host := Node2D.new()
	var tml := _create_tilemap_with_buildable_layer(Vector2(0.4, 0.4), Vector2(50.0, 20.0))
	var grid := GridSystem.new()
	host.add_child(tml)
	host.add_child(grid)
	add_child_autofree(host)

	for cell in [Vector2i(0, 0), Vector2i(3, 2), Vector2i(-2, 4)]:
		var expected_world: Vector2 = tml.to_global(tml.map_to_local(cell))
		var actual_world: Vector2 = grid.cell_to_world(cell)
		assert_almost_eq(actual_world.x, expected_world.x, 0.01)
		assert_almost_eq(actual_world.y, expected_world.y, 0.01)
		assert_eq(grid.world_to_cell(actual_world), cell, "Chuyển đổi khứ hồi qua TileMapLayer phải trả về đúng ô gốc")


# ==============================================================================
# NHÓM 3: KIỂM TRA Ô HỢP LỆ & QUẢN LÝ CHIẾM Ô (can_place_at, register, unregister)
# ==============================================================================

func test_can_place_at_without_tilemap_checks_occupied_and_null_entry() -> void:
	var grid := GridSystem.new()
	add_child_autofree(grid)
	var cell := Vector2i(2, 1)

	assert_true(grid.can_place_at(cell), "Ô trống phải đặt được")

	var tower := _create_dummy_tower()
	grid.register_tower(cell, tower)
	assert_false(grid.can_place_at(cell), "Ô đã có tháp phải trả false")

	grid.occupied_cells[cell] = null
	assert_true(grid.can_place_at(cell), "Ô có giá trị null trong occupied_cells vẫn cho phép đặt")


func test_can_place_at_with_tilemap_layer_custom_data_buildable() -> void:
	var host := Node2D.new()
	var tml := _create_tilemap_with_buildable_layer()
	tml.set_cell(Vector2i(1, 1), 0, Vector2i(0, 0)) # buildable = true
	tml.set_cell(Vector2i(2, 1), 0, Vector2i(1, 0)) # buildable = false
	var grid := GridSystem.new()
	host.add_child(tml)
	host.add_child(grid)
	add_child_autofree(host)

	assert_false(grid.can_place_at(Vector2i(9, 9)), "Ô rỗng không có tile phải trả false")
	assert_false(grid.can_place_at(Vector2i(2, 1)), "Ô có custom data buildable = false phải trả false")
	assert_true(grid.can_place_at(Vector2i(1, 1)), "Ô có custom data buildable = true và trống phải trả true")

	var tower := _create_dummy_tower()
	grid.register_tower(Vector2i(1, 1), tower)
	assert_false(grid.can_place_at(Vector2i(1, 1)), "Ô buildable = true nhưng đã có tháp phải trả false")


func test_register_and_unregister_tower_lifecycle() -> void:
	var grid := GridSystem.new()
	add_child_autofree(grid)

	var cell := Vector2i(1, 2)
	var t1 := _create_dummy_tower()
	var t2 := _create_dummy_tower()

	grid.register_tower(cell, t1)
	assert_same(grid.occupied_cells[cell], t1)
	assert_false(grid.can_place_at(cell))

	# Ghi đè tháp mới vào cùng ô
	grid.register_tower(cell, t2)
	assert_same(grid.occupied_cells[cell], t2)

	# Hủy đăng ký ô -> giải phóng chỗ
	grid.unregister_tower(cell)
	assert_false(grid.occupied_cells.has(cell))
	assert_true(grid.can_place_at(cell))

	# Hủy đăng ký ô không tồn tại -> không phát sinh lỗi
	grid.unregister_tower(Vector2i(99, 99))
	assert_eq(grid.occupied_cells.size(), 0)
