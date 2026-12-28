extends GutTest

## Phần 4: Unit Test bao phủ toàn bộ logic của res://scripts/entities/tower.gd
## - Khởi tạo, nhân bản tài nguyên, vùng quét Area2D, dọn mục tiêu
## - 3 chế độ ngắm bắn (FIRST, STRONGEST, ARMORED) & đổi chế độ
## - Vòng lặp _physics_process, nâng cấp, kinh tế bán tháp, chỉ số & mô tả kỹ năng
## - 4 nhánh bắn đạn: Archer (Lv1-3 + bắn kép), Wizard (Lv1-3), Barrack (Lv1-3 + dash), Default

const MOCK_TOWER_PROJ_PATH: String = "user://__gut_mock_tower_proj.tscn"

var _mock_proj_scene: PackedScene
var _path: Path2D
var _tex_lv1: Texture2D
var _tex_lv2: Texture2D
var _tex_lv3: Texture2D
var _k_tex_lv1: Texture2D
var _k_tex_lv2: Texture2D
var _k_tex_lv3: Texture2D


func before_all() -> void:
	# Tạo PackedScene Projectile mẫu kèm Sprite2D để test đủ cả nhánh bay & kiếm khí
	var proj := Projectile.new()
	var sp := Sprite2D.new()
	sp.name = "Sprite2D"
	proj.add_child(sp)
	sp.owner = proj

	var packed := PackedScene.new()
	var pack_err: Error = packed.pack(proj)
	proj.free()
	assert_eq(pack_err, OK, "Không thể đóng gói mock Projectile scene")

	var save_err: Error = ResourceSaver.save(packed, MOCK_TOWER_PROJ_PATH)
	assert_eq(save_err, OK, "Không thể lưu mock Projectile scene tạm")
	_mock_proj_scene = load(MOCK_TOWER_PROJ_PATH) as PackedScene
	assert_not_null(_mock_proj_scene)

	_tex_lv1 = _make_dummy_texture(Color.RED)
	_tex_lv2 = _make_dummy_texture(Color.GREEN)
	_tex_lv3 = _make_dummy_texture(Color.BLUE)
	_k_tex_lv1 = _make_dummy_texture(Color.YELLOW)
	_k_tex_lv2 = _make_dummy_texture(Color.CYAN)
	_k_tex_lv3 = _make_dummy_texture(Color.MAGENTA)


func after_all() -> void:
	if FileAccess.file_exists(MOCK_TOWER_PROJ_PATH):
		DirAccess.remove_absolute(MOCK_TOWER_PROJ_PATH)


func before_each() -> void:
	_cleanup_active_projectiles()
	ObjectPool.clear_all()

	# Path2D chạy từ (-300, 0) đến (300, 0) (dài 600 px) đi qua gốc (0, 0) nơi đặt tháp
	_path = Path2D.new()
	var curve := Curve2D.new()
	curve.add_point(Vector2(-300.0, 0.0))
	curve.add_point(Vector2(300.0, 0.0))
	_path.curve = curve
	add_child_autofree(_path)


func after_each() -> void:
	_cleanup_active_projectiles()
	ObjectPool.clear_all()


func _make_dummy_texture(col: Color) -> ImageTexture:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)


func _get_proj_parent(tower: Tower = null) -> Node:
	if get_tree().current_scene:
		return get_tree().current_scene
	return tower.get_parent() if tower else self


func _get_active_projectiles(parent_node: Node) -> Array[Projectile]:
	var result: Array[Projectile] = []
	if not is_instance_valid(parent_node):
		return result
	for child in parent_node.get_children():
		if child is Projectile and is_instance_valid(child):
			result.append(child as Projectile)
	return result


func _cleanup_active_projectiles() -> void:
	var parent_node: Node = _get_proj_parent()
	for p in _get_active_projectiles(parent_node):
		p.deactivate()
		p.free()


func _make_tower_data(
	tower_id: String = "tower_archer",
	with_units: bool = false,
	with_proj: bool = true
) -> TowerData:
	var td := TowerData.new()
	td.tower_id = tower_id
	td.tower_name = "Tháp " + tower_id
	td.max_level = 3
	td.cost = 100
	td.sprites.assign([_tex_lv1, _tex_lv2, _tex_lv3])
	if with_units:
		td.unit_sprites.assign([_k_tex_lv1, _k_tex_lv2, _k_tex_lv3])
	td.base_damage.assign([20.0, 35.0, 55.0])
	td.attack_range.assign([150.0, 175.0, 200.0])
	td.attack_speed.assign([1.2, 1.4, 2.0])
	td.upgrade_cost.assign([75, 120])
	td.description.assign(["Mô tả Lv1", "Mô tả Lv2", "Mô tả Lv3"])
	td.projectile_scene = _mock_proj_scene if with_proj else null
	return td


func _create_tower(
	td: TowerData = null,
	shared_shape: CircleShape2D = null,
	disable_auto_physics: bool = true
) -> Tower:
	var tower := Tower.new()
	tower.data = td
	tower.global_position = Vector2.ZERO

	var range_area := Area2D.new()
	range_area.name = "RangeArea"
	var col := CollisionShape2D.new()
	col.name = "CollisionShape2D"
	col.shape = shared_shape if shared_shape else CircleShape2D.new()
	range_area.add_child(col)
	tower.add_child(range_area)

	var sp := Sprite2D.new()
	sp.name = "Sprite2D"
	tower.add_child(sp)

	var muzzle := Marker2D.new()
	muzzle.name = "MuzzleMarker"
	muzzle.position = Vector2(10.0, -15.0)
	tower.add_child(muzzle)

	add_child_autofree(tower)
	if disable_auto_physics:
		tower.set_physics_process(false)
	return tower


func _create_enemy(
	prog: float = 200.0,
	hp: int = 500,
	armor: int = 0
) -> Enemy:
	var ed := EnemyData.new()
	ed.enemy_id = "test_enemy"
	ed.max_hp = hp
	ed.armor = armor
	ed.move_speed = 50.0
	ed.base_regen_percent = 0.0

	var enemy := Enemy.new()
	enemy.data = ed

	var hurt_box := Area2D.new()
	hurt_box.name = "HurtBox"
	enemy.add_child(hurt_box)

	autofree(enemy)
	_path.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.progress = prog
	return enemy


# ==============================================================================
# NHÓM 1: KHỞI TẠO & CÔ LẬP TÀI NGUYÊN
# ==============================================================================

func test_ready_duplicates_resources_sets_up_knights_visuals_and_prewarms() -> void:
	var shared_data := _make_tower_data("tower_barrack", true, true)
	var shared_shape := CircleShape2D.new()
	shared_shape.radius = 10.0

	var t1 := _create_tower(shared_data, shared_shape)
	var t2 := _create_tower(shared_data, shared_shape)

	# 1. Data & CircleShape2D phải được nhân bản độc lập giữa 2 tháp
	assert_ne(t1.data, shared_data, "data phải được duplicate(true)")
	assert_ne(t1.data, t2.data)
	assert_ne(t1.range_collision.shape, shared_shape, "CircleShape2D phải được duplicate độc lập")
	assert_ne(t1.range_collision.shape, t2.range_collision.shape)

	# Sửa bán kính tháp 1 không ảnh hưởng tháp 2
	(t1.range_collision.shape as CircleShape2D).radius = 999.0
	assert_almost_eq((t2.range_collision.shape as CircleShape2D).radius, 150.0, 0.001)

	# 2. Vốn đầu tư, hiệp sĩ, hình ảnh & prewarm pool
	assert_eq(t1.total_invested_gold, 100)
	assert_eq(t1.knight_guards.size(), 2)
	assert_same(t1.sprite.texture, t1.data.sprites[0]) # Kiểm tra tháp nạp đúng texture Lv1 từ bản data của chính nó
	assert_same(t1.knight_guards[0].texture, t1.data.unit_sprites[0]) # Kiểm tra Hiệp sĩ 1 nạp đúng texture Lv1
	assert_same(t1.knight_guards[1].texture, t1.data.unit_sprites[0]) # Kiểm tra Hiệp sĩ 2 nạp đúng texture Lv1

	var pool_key: String = _mock_proj_scene.resource_path
	assert_has(ObjectPool._projectile_pools, pool_key)
	assert_true(ObjectPool._projectile_pools[pool_key].size() >= 5, "Phải prewarm sẵn đạn vào ObjectPool")


func test_ready_with_null_data_and_setup_knight_guards_idempotency() -> void:
	var empty_tower := _create_tower(null)
	assert_eq(empty_tower.total_invested_gold, 0)
	assert_eq(empty_tower.knight_guards.size(), 0)
	empty_tower._setup_knight_guards()
	assert_eq(empty_tower.knight_guards.size(), 0)

	var barrack := _create_tower(_make_tower_data("tower_barrack", true, false))
	barrack._setup_knight_guards() # Gọi lần 2 -> không được tạo thêm hiệp sĩ
	assert_eq(barrack.knight_guards.size(), 2)
	assert_eq(barrack.knight_guards[0].position, Vector2(-28.0, 18.0))
	assert_eq(barrack.knight_guards[1].position, Vector2(28.0, 18.0))
	assert_eq(barrack.knight_guards[0].z_index, 2)


# ==============================================================================
# NHÓM 2: VÙNG QUÉT AREA2D & DỌN MỤC TIÊU
# ==============================================================================

func test_on_range_area_entered_filters_and_deduplicates() -> void:
	var tower := _create_tower(_make_tower_data())

	# 1. Area2D không thuộc Enemy -> bỏ qua
	var random_node := Node2D.new()
	var random_area := Area2D.new()
	random_node.add_child(random_area)
	add_child_autofree(random_node)
	tower._on_range_area_entered(random_area)
	assert_eq(tower.targets_in_range.size(), 0)

	# 2. Quái đã chết -> bỏ qua
	var dead_enemy := _create_enemy(100.0)
	dead_enemy.is_dead = true
	tower._on_range_area_entered(dead_enemy.hurt_box)
	assert_eq(tower.targets_in_range.size(), 0)

	# 3. Quái sống vào 2 lần -> chỉ thêm đúng 1 lần
	var alive_enemy := _create_enemy(150.0)
	tower._on_range_area_entered(alive_enemy.hurt_box)
	tower._on_range_area_entered(alive_enemy.hurt_box)
	assert_eq(tower.targets_in_range.size(), 1)
	assert_same(tower.targets_in_range[0], alive_enemy)


func test_on_range_area_exited_removes_enemy_and_updates_current_target() -> void:
	var tower := _create_tower(_make_tower_data())
	var e1 := _create_enemy(200.0)
	var e2 := _create_enemy(100.0)

	tower._on_range_area_entered(e1.hurt_box)
	tower._on_range_area_entered(e2.hurt_box)
	tower.current_target = e1

	# e2 thoát -> vẫn giữ current_target = e1
	tower._on_range_area_exited(e2.hurt_box)
	assert_eq(tower.targets_in_range.size(), 1)
	assert_same(tower.current_target, e1)

	# e1 thoát -> xóa luôn current_target
	tower._on_range_area_exited(e1.hurt_box)
	assert_eq(tower.targets_in_range.size(), 0)
	assert_null(tower.current_target)


func test_clean_invalid_targets_removes_dead_and_freed_enemies() -> void:
	var tower := _create_tower(_make_tower_data())
	var alive := _create_enemy(150.0)
	var dead := _create_enemy(200.0)
	dead.is_dead = true

	var doomed := Enemy.new()
	tower.targets_in_range.append(alive)
	tower.targets_in_range.append(dead)
	tower.targets_in_range.append(doomed)
	doomed.free() # Hủy sau khi đã đưa vào TypedArray Array[Enemy]

	tower._clean_invalid_targets()
	assert_eq(tower.targets_in_range.size(), 1)
	assert_same(tower.targets_in_range[0], alive)


# ==============================================================================
# NHÓM 3: THUẬT TOÁN CHỌN MỤC TIÊU & ĐỔI CHẾ ĐỘ
# ==============================================================================

func test_acquire_target_empty_cleanup_and_first_mode() -> void:
	var tower := _create_tower(_make_tower_data())
	assert_null(tower.acquire_target())

	var dead_front := _create_enemy(400.0)
	dead_front.is_dead = true
	var e_back := _create_enemy(120.0)
	var e_front := _create_enemy(350.0)

	tower.targets_in_range.assign([dead_front, e_back, e_front])
	tower.target_mode = Tower.TargetMode.FIRST

	var picked: Enemy = tower.acquire_target()
	assert_same(picked, e_front, "Chế độ FIRST phải chọn quái còn sống có progress lớn nhất")
	assert_eq(tower.targets_in_range.size(), 2, "Phải tự dọn quái chết khỏi targets_in_range")


func test_acquire_target_strongest_mode_with_armor_tiebreaker() -> void:
	var tower := _create_tower(_make_tower_data())
	tower.target_mode = Tower.TargetMode.STRONGEST

	var e_low := _create_enemy(300.0, 200, 30)
	var e_high_low_armor := _create_enemy(250.0, 500, 5)
	var e_high_high_armor := _create_enemy(100.0, 500, 20)

	tower.targets_in_range.assign([e_low, e_high_low_armor, e_high_high_armor])
	assert_same(
		tower.acquire_target(),
		e_high_high_armor,
		"STRONGEST phải chọn máu cao nhất, nếu bằng máu chọn giáp cao hơn"
	)


func test_acquire_target_armored_mode_priorities_and_guards() -> void:
	var archer := _create_tower(_make_tower_data("tower_archer"))
	archer.target_mode = Tower.TargetMode.ARMORED
	archer.current_level = 3

	var e_plain := _create_enemy(300.0, 500, 5)
	var e_heavy_armor := _create_enemy(250.0, 500, 30)
	var e_hit_armor := _create_enemy(200.0, 500, 10)
	e_hit_armor.hit_armor = 4
	var e_shield := _create_enemy(150.0, 500, 0)
	e_shield.hit_shield = 3

	# Tầng 1: Có hit_shield ưu tiên cao nhất
	archer.targets_in_range.assign([e_plain, e_heavy_armor, e_hit_armor, e_shield])
	assert_same(archer.acquire_target(), e_shield)

	# Tầng 2: Không có khiên -> ưu tiên hit_armor > 0
	archer.targets_in_range.assign([e_plain, e_heavy_armor, e_hit_armor])
	assert_same(archer.acquire_target(), e_hit_armor)

	# Tầng 3: Không có khiên/hit_armor -> chỉ Archer Lv3 chọn giáp gốc cao hơn
	archer.targets_in_range.assign([e_plain, e_heavy_armor])
	assert_same(archer.acquire_target(), e_heavy_armor)

	# Archer Lv2 không kích hoạt ưu tiên giáp gốc -> giữ nguyên phần tử đầu (e_plain)
	archer.current_level = 2
	assert_same(archer.acquire_target(), e_plain)

	# Wizard Lv3 cũng không kích hoạt ưu tiên giáp gốc của Archer
	var wizard := _create_tower(_make_tower_data("tower_wizard"))
	wizard.target_mode = Tower.TargetMode.ARMORED
	wizard.current_level = 3
	wizard.targets_in_range.assign([e_plain, e_heavy_armor])
	assert_same(wizard.acquire_target(), e_plain)

	# Guard khi data == null không được crash
	var null_tower := _create_tower(null)
	null_tower.target_mode = Tower.TargetMode.ARMORED
	null_tower.current_level = 3
	null_tower.targets_in_range.assign([e_plain, e_heavy_armor])
	assert_same(null_tower.acquire_target(), e_plain)


func test_cycle_target_mode_and_mode_names() -> void:
	var tower := _create_tower(_make_tower_data())
	var e_first := _create_enemy(400.0, 100, 0)
	var e_strong := _create_enemy(150.0, 800, 0)
	var e_shield := _create_enemy(100.0, 100, 0)
	e_shield.hit_shield = 5
	tower.targets_in_range.assign([e_first, e_strong, e_shield])

	assert_eq(tower.target_mode, Tower.TargetMode.FIRST)
	assert_eq(tower.get_target_mode_name(), "Đi đầu")

	tower.cycle_target_mode()
	assert_eq(tower.target_mode, Tower.TargetMode.STRONGEST)
	assert_eq(tower.get_target_mode_name(), "Mạnh nhất")
	assert_same(tower.current_target, e_strong)

	tower.cycle_target_mode()
	assert_eq(tower.target_mode, Tower.TargetMode.ARMORED)
	assert_eq(tower.get_target_mode_name(), "Có khiên")
	assert_same(tower.current_target, e_shield)

	tower.cycle_target_mode()
	assert_eq(tower.target_mode, Tower.TargetMode.FIRST)
	assert_eq(tower.get_target_mode_name(), "Đi đầu")
	assert_same(tower.current_target, e_first)


# ==============================================================================
# NHÓM 4: VÒNG LẶP VẬT LÝ _physics_process()
# ==============================================================================

func test_physics_process_cooldown_idle_bob_and_auto_shoot() -> void:
	var tower := _create_tower(_make_tower_data("tower_wizard", true, true))
	var enemy := _create_enemy(450.0, 500)
	tower.targets_in_range.append(enemy)
	tower.attack_cooldown = 0.5

	# Frame 1: Đang hồi chiêu -> giảm cooldown, hiệp sĩ nhún nhảy, chưa bắn
	var y_before: float = tower.knight_guards[0].position.y
	tower._physics_process(0.2)
	assert_almost_eq(tower.attack_cooldown, 0.3, 0.001)
	assert_same(tower.current_target, enemy)
	assert_ne(tower.knight_guards[0].position.y, y_before, "Hiệp sĩ phải nhún nhảy khi không dash")
	assert_eq(_get_active_projectiles(_get_proj_parent(tower)).size(), 0)

	# Khi đang dash -> không chạy hoạt ảnh nhún nhảy idle
	tower.is_knight_dashing = true
	var bob_before: float = tower.idle_bob_time
	tower._physics_process(0.1)
	assert_almost_eq(tower.idle_bob_time, bob_before, 0.0001)

	# Hết cooldown -> tự gọi shoot() và nạp lại cooldown = 1.0 / 1.2
	tower.is_knight_dashing = false
	tower._physics_process(0.25)
	assert_eq(_get_active_projectiles(_get_proj_parent(tower)).size(), 1)
	assert_almost_eq(tower.attack_cooldown, 1.0 / 1.2, 0.001)


# ==============================================================================
# NHÓM 5: KINH TẾ, CHỈ SỐ THEO CẤP & NÂNG CẤP
# ==============================================================================

func test_stat_getters_clamping_and_null_or_empty_defaults() -> void:
	var null_tower := _create_tower(null)
	assert_almost_eq(null_tower.get_current_range(), 150.0, 0.001)
	assert_almost_eq(null_tower.get_current_damage(), 10.0, 0.001)
	assert_almost_eq(null_tower.get_current_attack_speed(), 1.0, 0.001)
	assert_eq(null_tower.get_skill_description(), "")
	assert_true(null_tower.is_max_level())
	assert_eq(null_tower.get_upgrade_cost(), 0)
	assert_eq(null_tower.get_sell_value(), 0)

	# Mảng rỗng -> dùng giá trị mặc định an toàn
	var empty_td := TowerData.new()
	empty_td.base_damage.clear()
	empty_td.attack_range.clear()
	empty_td.attack_speed.clear()
	empty_td.description.clear()
	empty_td.upgrade_cost.clear()
	var empty_arr_tower := _create_tower(empty_td)
	assert_almost_eq(empty_arr_tower.get_current_range(), 150.0, 0.001)
	assert_almost_eq(empty_arr_tower.get_current_damage(), 10.0, 0.001)
	assert_almost_eq(empty_arr_tower.get_current_attack_speed(), 1.0, 0.001)
	assert_eq(empty_arr_tower.get_skill_description(), "")
	assert_eq(empty_arr_tower.get_upgrade_cost(), 0)

	# Kẹp chỉ số khi current_level vượt độ dài mảng
	var short_td := _make_tower_data()
	short_td.base_damage.assign([15.0])
	short_td.attack_range.assign([160.0])
	short_td.attack_speed.assign([1.5])
	short_td.description.assign(["Chỉ có 1 dòng"])
	var short_tower := _create_tower(short_td)
	short_tower.current_level = 3
	assert_almost_eq(short_tower.get_current_damage(), 15.0, 0.001)
	assert_almost_eq(short_tower.get_current_range(), 160.0, 0.001)
	assert_almost_eq(short_tower.get_current_attack_speed(), 1.5, 0.001)
	assert_eq(short_tower.get_skill_description(), "Chỉ có 1 dòng")


func test_upgrade_sell_values_visuals_and_max_level_guard() -> void:
	var tower := _create_tower(_make_tower_data("tower_barrack", true, false))

	# Cấp 1: cost=100, upgrade=75, sell=int(100*0.7)=70
	assert_eq(tower.current_level, 1)
	assert_false(tower.is_max_level())
	assert_eq(tower.get_upgrade_cost(), 75)
	assert_eq(tower.get_sell_value(), 70)
	assert_eq(tower.get_sell_refund(), 70)
	assert_eq(tower.get_skill_description(), "Mô tả Lv1")

	# Nâng lên Cấp 2: invested=175, upgrade=120, sell=int(175*0.7)=122, range=175
	tower.upgrade()
	assert_eq(tower.current_level, 2)
	assert_eq(tower.total_invested_gold, 175)
	assert_eq(tower.get_upgrade_cost(), 120)
	assert_eq(tower.get_sell_value(), 122)
	assert_eq(tower.get_sell_refund(), 122)
	assert_almost_eq((tower.range_collision.shape as CircleShape2D).radius, 175.0, 0.001)
	assert_same(tower.sprite.texture, tower.data.sprites[1]) # Kiểm tra đổi sang đúng texture Lv2
	assert_same(tower.knight_guards[0].texture, tower.data.unit_sprites[1]) # Kiểm tra Hiệp sĩ đổi sang đúng texture Lv2
	assert_eq(tower.get_skill_description(), "Mô tả Lv2")

	# Nâng lên Cấp 3 (tối đa): invested=295, upgrade=0, sell=int(295*0.7)=206, range=200
	tower.upgrade()
	assert_eq(tower.current_level, 3)
	assert_true(tower.is_max_level())
	assert_eq(tower.total_invested_gold, 295)
	assert_eq(tower.get_upgrade_cost(), 0)
	assert_eq(tower.get_sell_value(), 206)
	assert_eq(tower.get_sell_refund(), 206)
	assert_almost_eq((tower.range_collision.shape as CircleShape2D).radius, 200.0, 0.001)
	assert_same(tower.sprite.texture, tower.data.sprites[2]) # Kiểm tra đổi sang đúng texture Lv3
	assert_same(tower.knight_guards[1].texture, tower.data.unit_sprites[2]) # Kiểm tra Hiệp sĩ đổi sang đúng texture Lv3
	assert_eq(tower.get_skill_description(), "Mô tả Lv3")

	# Gọi upgrade() thêm khi đã đạt tối đa -> không thay đổi gì
	tower.upgrade()
	assert_eq(tower.current_level, 3)
	assert_eq(tower.total_invested_gold, 295)

	# Gọi upgrade() khi data == null -> không crash
	var null_tower := _create_tower(null)
	null_tower.upgrade()
	assert_eq(null_tower.current_level, 1)


# ==============================================================================
# NHÓM 6: TẤN CÔNG & SINH ĐẠN (4 NHÁNH)
# ==============================================================================

func test_shoot_guards_speed_clamp_and_default_branch() -> void:
	var enemy := _create_enemy(500.0, 500)

	# 1. Thiếu data hoặc thiếu projectile_scene -> thoát sớm
	var no_data := _create_tower(null)
	no_data.current_target = enemy
	no_data.shoot()
	assert_almost_eq(no_data.attack_cooldown, 0.0, 0.0001)

	var no_proj := _create_tower(_make_tower_data("tower_archer", false, false))
	no_proj.current_target = enemy
	no_proj.shoot()
	assert_almost_eq(no_proj.attack_cooldown, 0.0, 0.0001)

	# 2. Nhánh mặc định (else) kèm attack_speed = 0.0 -> kẹp mẫu 0.01 (cooldown = 100.0)
	var custom_td := _make_tower_data("tower_custom", false, true)
	custom_td.attack_speed.assign([0.0, 1.0, 1.0])
	var custom_tower := _create_tower(custom_td)
	custom_tower.current_target = enemy

	custom_tower.shoot()
	assert_almost_eq(custom_tower.attack_cooldown, 100.0, 0.001)

	var projs: Array[Projectile] = _get_active_projectiles(_get_proj_parent(custom_tower))
	assert_eq(projs.size(), 1)
	assert_false(projs[0].is_wizard_magic)
	assert_false(projs[0].is_sword_slash)
	assert_almost_eq(projs[0].damage, 20.0, 0.001)
	assert_same(projs[0].target, enemy)
	assert_eq(projs[0].global_position, custom_tower.muzzle_marker.global_position)


func test_get_secondary_target_single_dead_and_nearest() -> void:
	var tower := _create_tower(_make_tower_data("tower_archer"))
	var e_primary := _create_enemy(300.0) # tọa độ (0, 0)
	var e_near := _create_enemy(340.0)    # cách 40 px
	var e_far := _create_enemy(480.0)     # cách 180 px

	# Chỉ có 1 mục tiêu -> trả lại chính nó
	tower.targets_in_range.assign([e_primary])
	assert_same(tower._get_secondary_target(e_primary), e_primary)

	# Nhiều mục tiêu -> chọn con sống gần primary nhất
	tower.targets_in_range.assign([e_primary, e_far, e_near])
	assert_same(tower._get_secondary_target(e_primary), e_near)

	# Các con khác đều đã chết -> trả lại chính primary
	e_near.is_dead = true
	e_far.is_dead = true
	assert_same(tower._get_secondary_target(e_primary), e_primary)


func test_archer_tower_levels_1_2_3_and_double_shot() -> void:
	var tower := _create_tower(_make_tower_data("tower_archer"))
	var e_primary := _create_enemy(520.0, 1000) # tọa độ (220, 0) - đủ xa để đạn chưa chạm trong 0.12s
	var e_secondary := _create_enemy(560.0, 1000) # tọa độ (260, 0)
	tower.targets_in_range.assign([e_primary, e_secondary])
	tower.current_target = e_primary

	# 1. Level 1: 1 mũi tên, speed=700, không crit, không apply_hit_armor
	tower.shoot()
	var lv1_projs: Array[Projectile] = _get_active_projectiles(_get_proj_parent(tower))
	assert_eq(lv1_projs.size(), 1)
	assert_almost_eq(lv1_projs[0].speed, 700.0, 0.001)
	assert_almost_eq(lv1_projs[0].damage, 20.0, 0.001)
	assert_false(lv1_projs[0].is_crit)
	assert_false(lv1_projs[0].apply_hit_armor)
	_cleanup_active_projectiles()

	# 2. Level 2: 25% crit, apply_hit_armor = false (dùng seed cố định cho kết quả xác định)
	tower.upgrade()
	seed(2026)
	var saw_crit_lv2: bool = false
	var saw_normal_lv2: bool = false
	for i in range(30):
		tower._spawn_archer_arrow(e_primary, Vector2.ZERO)
		var p_list: Array[Projectile] = _get_active_projectiles(_get_proj_parent(tower))
		var arrow: Projectile = p_list[p_list.size() - 1]
		assert_false(arrow.apply_hit_armor)
		if arrow.is_crit:
			saw_crit_lv2 = true
		else:
			saw_normal_lv2 = true
		arrow.deactivate()
		arrow.free()
	assert_true(saw_crit_lv2 and saw_normal_lv2, "Archer Lv2 phải phát sinh cả phát bắn thường lẫn Chí mạng")

	# 3. Level 3: Bắn kép (2 mũi tên cách nhau 0.08s), bật apply_hit_armor = true
	tower.upgrade()
	tower.current_target = e_primary
	tower.shoot()
	assert_eq(_get_active_projectiles(_get_proj_parent(tower)).size(), 1, "Ngay lúc shoot() phải có mũi tên đầu tiên")

	await wait_seconds(0.12)
	var lv3_projs: Array[Projectile] = _get_active_projectiles(_get_proj_parent(tower))
	assert_eq(lv3_projs.size(), 2, "Sau 0.08s Archer Lv3 phải bắn thêm mũi tên thứ 2")
	assert_same(lv3_projs[0].target, e_primary)
	assert_same(lv3_projs[1].target, e_secondary, "Mũi tên thứ 2 phải hướng tới mục tiêu phụ gần nhất")
	assert_true(lv3_projs[0].apply_hit_armor)
	assert_true(lv3_projs[1].apply_hit_armor)
	_cleanup_active_projectiles()

	# 4. Archer Lv3: Nếu mục tiêu chính chết trước 0.08s -> mũi tên 2 fallback sang acquire_target()
	tower.current_target = e_primary
	tower.shoot()
	e_primary.is_dead = true
	await wait_seconds(0.12)
	var fallback_projs: Array[Projectile] = _get_active_projectiles(_get_proj_parent(tower))
	assert_true(fallback_projs.size() >= 1)
	var second_arrow: Projectile = fallback_projs[fallback_projs.size() - 1]
	assert_same(second_arrow.target, e_secondary, "Khi mục tiêu chính chết trước 0.08s phải chuyển sang mục tiêu còn sống")


func test_wizard_tower_levels_1_2_3_orb_stats() -> void:
	var tower := _create_tower(_make_tower_data("tower_wizard"))
	var enemy := _create_enemy(550.0, 1000)
	tower.current_target = enemy

	# Level 1: xuyên 50% giáp, không nổ lan, không burn
	tower.shoot()
	var orb1: Projectile = _get_active_projectiles(_get_proj_parent(tower))[0]
	assert_true(orb1.is_wizard_magic)
	assert_eq(orb1.wizard_level, 1)
	assert_almost_eq(orb1.speed, 460.0, 0.001)
	assert_almost_eq(orb1.damage, 20.0, 0.001)
	assert_almost_eq(orb1.armor_penetration, 0.5, 0.001)
	assert_almost_eq(orb1.magic_splash_radius, 0.0, 0.001)
	assert_false(orb1.applies_nebula_burn)
	_cleanup_active_projectiles()

	# Level 2: xuyên 100%, splash 75/0.5, bonus 6% cap = 3 * 35 = 105
	tower.upgrade()
	tower.shoot()
	var orb2: Projectile = _get_active_projectiles(_get_proj_parent(tower))[0]
	assert_eq(orb2.wizard_level, 2)
	assert_almost_eq(orb2.armor_penetration, 1.0, 0.001)
	assert_almost_eq(orb2.magic_splash_radius, 75.0, 0.001)
	assert_almost_eq(orb2.magic_splash_ratio, 0.5, 0.001)
	assert_false(orb2.applies_nebula_burn)
	assert_almost_eq(orb2.percent_hp_dmg_bonus, 0.06, 0.001)
	assert_almost_eq(orb2.cap_percent_hp_dmg_bonus, 105.0, 0.001)
	_cleanup_active_projectiles()

	# Level 3: xuyên 100%, splash 95/0.65, burn=true, bonus 8% cap = 4 * 55 = 220
	tower.upgrade()
	tower.shoot()
	var orb3: Projectile = _get_active_projectiles(_get_proj_parent(tower))[0]
	assert_eq(orb3.wizard_level, 3)
	assert_almost_eq(orb3.armor_penetration, 1.0, 0.001)
	assert_almost_eq(orb3.magic_splash_radius, 95.0, 0.001)
	assert_almost_eq(orb3.magic_splash_ratio, 0.65, 0.001)
	assert_true(orb3.applies_nebula_burn)
	assert_almost_eq(orb3.percent_hp_dmg_bonus, 0.08, 0.001)
	assert_almost_eq(orb3.cap_percent_hp_dmg_bonus, 220.0, 0.001)


func test_barrack_tower_without_knights_levels_1_2_3_and_fallback() -> void:
	var tower := _create_tower(_make_tower_data("tower_barrack", false, true))
	var enemy := _create_enemy(450.0, 1000) # tọa độ (150, 0)
	tower.targets_in_range.append(enemy)
	tower.current_target = enemy

	# Level 1: max_slash_targets=3, slash_radius=115
	tower.shoot()
	var s1: Projectile = _get_active_projectiles(_get_proj_parent(tower))[0]
	assert_true(s1.is_sword_slash)
	assert_eq(s1.slash_level, 1)
	assert_eq(s1.max_slash_targets, 3)
	assert_almost_eq(s1.slash_radius, 115.0, 0.001)
	assert_eq(s1.global_position, enemy.global_position)
	assert_almost_eq(s1.rotation, (enemy.global_position - tower.global_position).angle(), 0.001)
	_cleanup_active_projectiles()

	# Level 2: max_slash_targets=4, slash_radius=120
	tower.upgrade()
	tower.shoot()
	var s2: Projectile = _get_active_projectiles(_get_proj_parent(tower))[0]
	assert_eq(s2.slash_level, 2)
	assert_eq(s2.max_slash_targets, 4)
	assert_almost_eq(s2.slash_radius, 120.0, 0.001)
	_cleanup_active_projectiles()

	# Level 3: max_slash_targets=6, slash_radius=130
	tower.upgrade()
	tower.shoot()
	var s3: Projectile = _get_active_projectiles(_get_proj_parent(tower))[0]
	assert_eq(s3.slash_level, 3)
	assert_eq(s3.max_slash_targets, 6)
	assert_almost_eq(s3.slash_radius, 130.0, 0.001)
	_cleanup_active_projectiles()

	# Fallback khi truyền null vào _spawn_sword_slash_at() -> tự lấy từ acquire_target()
	tower._spawn_sword_slash_at(null)
	assert_eq(_get_active_projectiles(_get_proj_parent(tower)).size(), 1)
	_cleanup_active_projectiles()

	# Không còn mục tiêu sống nào -> bỏ qua an toàn
	enemy.is_dead = true
	tower._spawn_sword_slash_at(null)
	assert_eq(_get_active_projectiles(_get_proj_parent(tower)).size(), 0)


func test_barrack_knight_dash_alternation_flip_and_spawn_id_fallback() -> void:
	var tower := _create_tower(_make_tower_data("tower_barrack", true, true))
	var e_left := _create_enemy(100.0, 1000)  # tọa độ (-200, 0) -> bên trái tháp
	var e_right := _create_enemy(500.0, 1000) # tọa độ (200, 0) -> bên phải tháp
	tower.targets_in_range.assign([e_left, e_right])

	# Lần 1: Hiệp sĩ 0 lao sang trái (flip_h = true)
	tower.current_target = e_left
	tower.shoot()
	assert_true(tower.is_knight_dashing)
	assert_eq(tower.next_knight_idx, 1)
	assert_true(tower.knight_guards[0].flip_h, "Chém quái bên trái phải lật flip_h = true")

	await wait_seconds(0.28)
	assert_false(tower.is_knight_dashing, "Sau 0.24s dash phải trả is_knight_dashing = false")
	assert_almost_eq(tower.knight_guards[0].position.x, -28.0, 0.5)
	_cleanup_active_projectiles()

	# Lần 2: Hiệp sĩ 1 lao sang phải (flip_h = false); đổi spawn_id + đánh dấu e_right chết giữa đường
	tower.current_target = e_right
	tower.shoot()
	assert_eq(tower.next_knight_idx, 2)
	assert_false(tower.knight_guards[1].flip_h, "Chém quái bên phải phải để flip_h = false")

	e_right.spawn_id += 1
	e_right.is_dead = true # Đảm bảo acquire_target() chỉ còn e_left hợp lệ
	await wait_seconds(0.14)

	var slashes: Array[Projectile] = _get_active_projectiles(_get_proj_parent(tower))
	assert_eq(slashes.size(), 1)
	assert_same(slashes[0].target, e_left, "Khi mục tiêu cũ đổi spawn_id/chết phải tự chuyển kiếm khí sang e_left")

	await wait_seconds(0.16)
	assert_false(tower.is_knight_dashing)


func test_spawn_helpers_ignore_null_or_dead_targets() -> void:
	var tower := _create_tower(_make_tower_data("tower_archer", true, true))
	var dead_enemy := _create_enemy(300.0, 100)
	dead_enemy.is_dead = true

	tower._spawn_wizard_orb(null)
	tower._spawn_wizard_orb(dead_enemy)
	tower._perform_barrack_strike(null)
	tower._perform_barrack_strike(dead_enemy)
	tower._spawn_archer_arrow(null, Vector2.ZERO)
	tower._spawn_archer_arrow(dead_enemy, Vector2.ZERO)
	tower._spawn_default_projectile(null)
	tower._spawn_default_projectile(dead_enemy)

	assert_eq(_get_active_projectiles(_get_proj_parent(tower)).size(), 0)
