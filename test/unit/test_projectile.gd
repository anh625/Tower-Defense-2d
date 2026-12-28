extends GutTest

## Phần 5A: Unit Test bao phủ toàn bộ logic của res://scripts/entities/projectile.gd
## - Khởi tạo, set_target, activate (bay & kiếm khí), deactivate
## - Bay bám đuổi, chống đạn ma (spawn_id), nhận diện va chạm (owner & parent)
## - Cung Thủ (thường, crit, apply_hit_armor), Pháp Sư (Lv1/Lv2/Lv3), Kiếm Khí (Lv1/Lv2/Lv3)

const MOCK_PROJ_SCENE_PATH: String = "user://__gut_mock_projectile_p5.tscn"

var _mock_proj_scene: PackedScene
var _path: Path2D


func before_all() -> void:
	var p := Projectile.new()
	var sp := Sprite2D.new()
	sp.name = "Sprite2D"
	p.add_child(sp)
	sp.owner = p

	var packed := PackedScene.new()
	var pack_err: Error = packed.pack(p)
	p.free()
	assert_eq(pack_err, OK)

	var save_err: Error = ResourceSaver.save(packed, MOCK_PROJ_SCENE_PATH)
	assert_eq(save_err, OK)
	_mock_proj_scene = load(MOCK_PROJ_SCENE_PATH) as PackedScene
	assert_not_null(_mock_proj_scene)


func after_all() -> void:
	if FileAccess.file_exists(MOCK_PROJ_SCENE_PATH):
		DirAccess.remove_absolute(MOCK_PROJ_SCENE_PATH)


func before_each() -> void:
	ObjectPool.clear_all()

	# Đường thẳng dài 1000 px từ (0, 0) -> (1000, 0) để progress == global_position.x
	_path = Path2D.new()
	var curve := Curve2D.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(1000.0, 0.0))
	_path.curve = curve
	add_child_autofree(_path)


func after_each() -> void:
	ObjectPool.clear_all()


func _create_enemy(
	pos_x: float,
	max_hp: int = 500,
	armor: int = 0,
	disable_physics: bool = true
) -> Enemy:
	var ed := EnemyData.new()
	ed.enemy_id = "test_enemy"
	ed.max_hp = max_hp
	ed.armor = armor
	ed.move_speed = 0.0
	ed.base_regen_percent = 0.0

	var enemy := Enemy.new()
	enemy.data = ed

	var hurt_box := Area2D.new()
	hurt_box.name = "HurtBox"
	enemy.add_child(hurt_box)

	autofree(enemy)
	_path.add_child(enemy)
	if disable_physics:
		enemy.set_physics_process(false)
	enemy.progress = pos_x
	return enemy


func _create_projectile(
	with_sprite: bool = true,
	with_trail: bool = true,
	base_scale: Vector2 = Vector2.ONE,
	base_color: Color = Color.WHITE
) -> Projectile:
	var proj := Projectile.new()
	proj.source_scene = _mock_proj_scene

	if with_sprite:
		var sp := Sprite2D.new()
		sp.name = "Sprite2D"
		sp.scale = base_scale
		sp.modulate = base_color
		proj.add_child(sp)

	if with_trail:
		var trail := CPUParticles2D.new()
		trail.name = "TrailParticles"
		trail.emitting = false
		proj.add_child(trail)

	autofree(proj)
	add_child(proj)
	return proj


# ==============================================================================
# NHÓM 1: KHỞI TẠO, MỤC TIÊU & VÒNG ĐỜI OBJECT POOL
# ==============================================================================

func test_ready_saves_base_state_connects_signal_and_disables_physics() -> void:
	var base_scale := Vector2(2.0, 1.5)
	var base_color := Color(0.8, 0.9, 1.0, 1.0)
	var proj := _create_projectile(true, true, base_scale, base_color)

	assert_almost_eq(proj._base_speed, 650.0, 0.001)
	assert_eq(proj._base_sprite_scale, base_scale)
	assert_eq(proj._base_sprite_modulate, base_color)
	assert_true(proj.area_entered.is_connected(proj._on_area_entered))
	assert_false(proj.is_physics_processing())

	# Không có Sprite2D & TrailParticles vẫn khởi tạo an toàn
	var bare_proj := _create_projectile(false, false)
	assert_null(bare_proj.sprite)
	assert_null(bare_proj.trail_particles)
	assert_false(bare_proj.is_physics_processing())


func test_set_target_valid_and_null() -> void:
	var proj := _create_projectile()
	var enemy := _create_enemy(200.0)

	proj.set_target(enemy)
	assert_same(proj.target, enemy)
	assert_eq(proj.target_spawn_id, enemy.spawn_id)

	proj.set_target(null)
	assert_null(proj.target)
	assert_eq(proj.target_spawn_id, -1)


func test_activate_flying_visuals_rotation_trail_and_reset_between_uses() -> void:
	var base_scale := Vector2(2.0, 2.0)
	var proj := _create_projectile(true, true, base_scale, Color.WHITE)
	var enemy := _create_enemy(300.0)
	proj.global_position = Vector2(0.0, 0.0)
	proj.set_target(enemy)

	# 1. Đạn thường
	proj.activate()
	await wait_process_frames(1)
	assert_true(proj.is_active)
	assert_true(proj.visible)
	assert_true(proj.is_physics_processing())
	assert_true(proj.monitoring)
	assert_true(proj.trail_particles.emitting)
	assert_eq(proj.sprite.scale, base_scale)
	assert_eq(proj.sprite.modulate, Color.WHITE)
	assert_almost_eq(proj.rotation, 0.0, 0.001)

	# 2. Đạn Chí mạng (1.35x, màu vàng)
	proj.deactivate()
	proj.global_position = Vector2(300.0, 100.0)
	proj.set_target(enemy)
	proj.is_crit = true
	proj.activate()
	assert_eq(proj.sprite.scale, base_scale * 1.35)
	assert_eq(proj.sprite.modulate, Color(1.0, 0.85, 0.2, 1.0))
	assert_almost_eq(proj.rotation, -PI * 0.5, 0.001, "Đạn ở dưới quái phải xoay góc -90 độ hướng lên trên")

	# 3. Pháp Sư Lv2 (1.2x, màu xanh lam)
	proj.deactivate()
	proj.set_target(enemy)
	proj.is_wizard_magic = true
	proj.wizard_level = 2
	proj.activate()
	assert_eq(proj.sprite.scale, base_scale * 1.2)
	assert_eq(proj.sprite.modulate, Color(0.5, 0.85, 1.0, 1.0))

	# 4. Pháp Sư Lv3 (1.4x, màu tím)
	proj.deactivate()
	proj.set_target(enemy)
	proj.is_wizard_magic = true
	proj.wizard_level = 3
	proj.activate()
	assert_eq(proj.sprite.scale, base_scale * 1.4)
	assert_eq(proj.sprite.modulate, Color(0.9, 0.35, 1.0, 1.0))

	# 5. Tái sử dụng làm đạn thường -> phải khôi phục scale/modulate gốc, không bị nhân dồn
	proj.deactivate()
	proj.set_target(enemy)
	proj.activate()
	assert_eq(proj.sprite.scale, base_scale)
	assert_eq(proj.sprite.modulate, Color.WHITE)


func test_deactivate_resets_all_properties_and_kills_slash_tween() -> void:
	var proj := _create_projectile()
	var enemy := _create_enemy(200.0)

	# Gán bẩn toàn bộ biến của cả 3 nhánh
	proj.speed = 999.0
	proj.damage = 123.0
	proj.set_target(enemy)
	proj.is_active = true
	proj.visible = true
	proj.is_crit = true
	proj.apply_hit_armor = true
	proj.is_sword_slash = true
	proj.slash_level = 3
	proj.slash_radius = 130.0
	proj.max_slash_targets = 6
	proj.is_wizard_magic = true
	proj.wizard_level = 3
	proj.armor_penetration = 1.0
	proj.magic_splash_radius = 95.0
	proj.magic_splash_ratio = 0.65
	proj.applies_nebula_burn = true
	proj.percent_hp_dmg_bonus = 0.08
	proj.cap_percent_hp_dmg_bonus = 220.0
	proj.trail_particles.emitting = true

	var dummy_tween: Tween = proj.create_tween()
	dummy_tween.tween_interval(5.0)
	proj._slash_tween = dummy_tween

	proj.deactivate()
	await wait_process_frames(1)

	assert_false(proj.is_active)
	assert_false(proj.visible)
	assert_false(proj.is_physics_processing())
	assert_false(proj.monitoring)
	assert_false(proj.trail_particles.emitting)
	assert_null(proj._slash_tween)
	assert_false(dummy_tween.is_valid())

	assert_almost_eq(proj.speed, 650.0, 0.001)
	assert_almost_eq(proj.damage, 10.0, 0.001)
	assert_null(proj.target)
	assert_eq(proj.target_spawn_id, -1)
	assert_false(proj.is_crit)
	assert_false(proj.apply_hit_armor)
	assert_false(proj.is_sword_slash)
	assert_eq(proj.slash_level, 1)
	assert_almost_eq(proj.slash_radius, 65.0, 0.001)
	assert_eq(proj.max_slash_targets, 3)
	assert_false(proj.is_wizard_magic)
	assert_eq(proj.wizard_level, 1)
	assert_almost_eq(proj.armor_penetration, 0.0, 0.001)
	assert_almost_eq(proj.magic_splash_radius, 0.0, 0.001)
	assert_almost_eq(proj.magic_splash_ratio, 0.5, 0.001)
	assert_false(proj.applies_nebula_burn)
	assert_almost_eq(proj.percent_hp_dmg_bonus, 0.0, 0.001)
	assert_almost_eq(proj.cap_percent_hp_dmg_bonus, 0.0, 0.001)


# ==============================================================================
# NHÓM 2: DI CHUYỂN BÁM ĐUỔI & NHẬN DIỆN VA CHẠM
# ==============================================================================

func test_physics_process_movement_and_inactive_or_slash_guards() -> void:
	var proj := _create_projectile()
	var enemy := _create_enemy(300.0)
	proj.global_position = Vector2(0.0, 0.0)
	proj.speed = 500.0
	proj.set_target(enemy)

	# 1. Chưa active -> đứng yên
	proj._physics_process(0.1)
	assert_eq(proj.global_position, Vector2.ZERO)

	# 2. Là kiếm khí -> đứng yên
	proj.is_active = true
	proj.is_sword_slash = true
	proj._physics_process(0.1)
	assert_eq(proj.global_position, Vector2.ZERO)

	# 3. Đạn bay hợp lệ -> tiến đúng 500 * 0.1 = 50 px theo hướng (1, 0)
	proj.is_sword_slash = false
	proj._physics_process(0.1)
	assert_almost_eq(proj.global_position.x, 50.0, 0.01)
	assert_almost_eq(proj.global_position.y, 0.0, 0.01)
	assert_almost_eq(proj.rotation, 0.0, 0.001)


func test_physics_process_returns_to_pool_on_invalid_dead_or_respawned_target() -> void:
	# Nhánh 1: target == null
	var p1 := _create_projectile()
	p1.is_active = true
	p1.visible = true
	p1.target = null
	p1._physics_process(0.016)
	assert_false(p1.is_active)
	assert_false(p1.visible)

	# Nhánh 2: target đã chết
	var p2 := _create_projectile()
	var e_dead := _create_enemy(200.0)
	p2.set_target(e_dead)
	p2.is_active = true
	e_dead.is_dead = true
	p2._physics_process(0.016)
	assert_false(p2.is_active)

	# Nhánh 3: target vừa tái sinh từ pool (spawn_id khác) -> chống đạn ma
	var p3 := _create_projectile()
	var e_respawned := _create_enemy(200.0)
	p3.set_target(e_respawned)
	p3.is_active = true
	e_respawned.spawn_id += 1
	p3._physics_process(0.016)
	assert_false(p3.is_active)

	await wait_process_frames(2)
	assert_eq(p1.get_parent(), ObjectPool._projectile_container)
	assert_eq(p2.get_parent(), ObjectPool._projectile_container)
	assert_eq(p3.get_parent(), ObjectPool._projectile_container)


func test_on_area_entered_resolves_owner_parent_and_filters_invalid() -> void:
	var target_enemy := _create_enemy(200.0, 500, 0)
	var other_enemy := _create_enemy(300.0, 500, 0)

	# Tạo 1 Area2D lồng trong Node trung gian nhưng có owner = target_enemy để test nhánh get_owner()
	var wrapper := Node2D.new()
	target_enemy.add_child(wrapper)
	var owned_area := Area2D.new()
	wrapper.add_child(owned_area)
	owned_area.owner = target_enemy

	var random_area := Area2D.new()
	add_child_autofree(random_area)

	# 1. Các trường hợp bị chặn (không gây sát thương)
	var proj := _create_projectile()
	proj.damage = 40.0
	proj.set_target(target_enemy)

	proj.is_active = false
	proj._on_area_entered(target_enemy.hurt_box) # Chưa active
	proj.is_active = true
	proj.is_sword_slash = true
	proj._on_area_entered(target_enemy.hurt_box) # Là kiếm khí
	proj.is_sword_slash = false
	proj._on_area_entered(random_area) # Area lạ không thuộc Enemy
	proj._on_area_entered(other_enemy.hurt_box) # Quái không phải target
	target_enemy.is_dead = true
	proj._on_area_entered(target_enemy.hurt_box) # Target đã chết
	target_enemy.is_dead = false
	target_enemy.spawn_id += 1
	proj._on_area_entered(target_enemy.hurt_box) # Sai spawn_id
	assert_eq(target_enemy.current_hp, 500)

	# 2. Hợp lệ qua nhánh fallback get_parent() (hurt_box không có owner)
	proj.set_target(target_enemy)
	proj._on_area_entered(target_enemy.hurt_box)
	assert_eq(target_enemy.current_hp, 460)
	assert_false(proj.is_active)

	# 3. Hợp lệ qua nhánh get_owner() (owned_area lồng dưới wrapper)
	var proj2 := _create_projectile()
	proj2.damage = 30.0
	proj2.set_target(target_enemy)
	proj2.is_active = true
	proj2._on_area_entered(owned_area)
	assert_eq(target_enemy.current_hp, 430)
	assert_false(proj2.is_active)


# ==============================================================================
# NHÓM 3: XỬ LÝ VA CHẠM — CUNG THỦ & PHÁP SƯ
# ==============================================================================

func test_hit_target_normal_crit_hit_armor_vfx_and_double_hit_guard() -> void:
	var enemy := _create_enemy(200.0, 500, 10)

	# 1. Đạn Cung thường kèm apply_hit_armor = true (damage 30, giáp 10 -> mất 20 HP)
	var p_normal := _create_projectile()
	p_normal.global_position = Vector2(195.0, 0.0)
	p_normal.damage = 30.0
	p_normal.apply_hit_armor = true
	p_normal.is_active = true

	var vfx_normal: CPUParticles2D = ObjectPool._explosion_pool.back()
	p_normal.hit_target(enemy)
	p_normal.hit_target(enemy) # Gọi trùng phải bị chặn bởi is_active = false

	assert_eq(enemy.current_hp, 480)
	assert_eq(enemy.hit_armor, 9, "apply_hit_armor() phải chạy trước take_damage() nên hit_armor từ 10 giảm còn 9")
	assert_eq(vfx_normal.global_position, Vector2(195.0, 0.0))
	assert_eq(vfx_normal.scale, Vector2(0.7, 0.7))
	assert_eq(vfx_normal.color, Color(1.0, 0.6, 0.1, 1.0))

	# 2. Đạn Cung Chí mạng (damage 30 * 2 = 60, giáp 10 -> mất 50 HP; VFX vàng 1.1x)
	var p_crit := _create_projectile()
	p_crit.global_position = Vector2(200.0, 0.0)
	p_crit.damage = 30.0
	p_crit.is_crit = true
	p_crit.is_active = true

	var vfx_crit: CPUParticles2D = ObjectPool._explosion_pool.back()
	p_crit.hit_target(enemy)

	assert_eq(enemy.current_hp, 430)
	assert_eq(vfx_crit.scale, Vector2(1.1, 1.1))
	assert_eq(vfx_crit.color, Color(1.0, 0.8, 0.1, 1.0))


func test_wizard_lv1_single_target_armor_pen_and_vfx() -> void:
	var main_e := _create_enemy(200.0, 500, 20)
	var near_e := _create_enemy(230.0, 500, 20)

	var orb := _create_projectile()
	orb.damage = 20.0
	orb.is_wizard_magic = true
	orb.wizard_level = 1
	orb.armor_penetration = 0.5 # Giáp 20 xuyên 50% còn 10 -> sát thương 20 - 10 = 10
	orb.magic_splash_radius = 0.0
	orb.is_active = true

	var vfx: CPUParticles2D = ObjectPool._explosion_pool.back()
	orb.hit_target(main_e)

	assert_eq(main_e.current_hp, 490)
	assert_eq(near_e.current_hp, 500, "Pháp sư Lv1 không nổ lan")
	assert_eq(vfx.scale, Vector2(0.85, 0.85))
	assert_eq(vfx.color, Color(0.6, 0.4, 1.0, 1.0))
	assert_eq(ObjectPool._active_lightnings.size(), 0)


func test_wizard_lv2_percent_hp_bonus_cap_and_splash_aoe() -> void:
	var main_e := _create_enemy(200.0, 1000, 50) # Bonus 6% = 60 (< cap 105) -> 35 + 60 = 95
	var splash_e := _create_enemy(250.0, 5000, 50) # Bonus 6% = 300 -> kẹp cap 105 -> (35+105)*0.5 = 70
	var out_e := _create_enemy(300.0, 500, 50) # Cách 100 px > 75 px -> không trúng
	var dead_e := _create_enemy(210.0, 500, 0)
	dead_e.is_dead = true

	var orb := _create_projectile()
	orb.damage = 35.0
	orb.is_wizard_magic = true
	orb.wizard_level = 2
	orb.armor_penetration = 1.0
	orb.magic_splash_radius = 75.0
	orb.magic_splash_ratio = 0.5
	orb.applies_nebula_burn = false
	orb.percent_hp_dmg_bonus = 0.06
	orb.cap_percent_hp_dmg_bonus = 105.0
	orb.is_active = true

	var vfx: CPUParticles2D = ObjectPool._explosion_pool.back()
	orb.hit_target(main_e)

	assert_eq(main_e.current_hp, 905)
	assert_eq(splash_e.current_hp, 4930)
	assert_eq(out_e.current_hp, 500)
	assert_eq(dead_e.current_hp, 500)
	assert_almost_eq(main_e.burn_timer, 0.0, 0.0001)
	assert_eq(ObjectPool._active_lightnings.size(), 0)
	assert_eq(vfx.scale, Vector2(1.25, 1.25))
	assert_eq(vfx.color, Color(0.6, 0.4, 1.0, 1.0))


func test_wizard_lv3_nebula_burn_and_max_three_lightning_chains() -> void:
	var main_e := _create_enemy(200.0, 1000, 20) # 55 + 80 = 135 -> HP = 865
	var sec_1 := _create_enemy(220.0, 500, 20)   # (55 + 40) * 0.65 = 61.75 -> 61 -> HP = 439
	var sec_2 := _create_enemy(230.0, 500, 20)
	var sec_3 := _create_enemy(240.0, 500, 20)
	var sec_4 := _create_enemy(250.0, 500, 20)
	var out_e := _create_enemy(400.0, 500, 20)

	var orb := _create_projectile()
	orb.damage = 55.0
	orb.is_wizard_magic = true
	orb.wizard_level = 3
	orb.armor_penetration = 1.0
	orb.magic_splash_radius = 95.0
	orb.magic_splash_ratio = 0.65
	orb.applies_nebula_burn = true
	orb.percent_hp_dmg_bonus = 0.08
	orb.cap_percent_hp_dmg_bonus = 220.0
	orb.is_active = true

	var vfx: CPUParticles2D = ObjectPool._explosion_pool.back()
	orb.hit_target(main_e)

	assert_eq(main_e.current_hp, 865)
	assert_almost_eq(main_e.burn_percent_per_sec, 0.06, 0.0001)
	assert_almost_eq(main_e.burn_timer, 3.5, 0.001)
	assert_eq(vfx.color, Color(0.95, 0.25, 1.0, 1.0))

	# Cả 4 quái phụ đều chịu sát thương lan, nhưng chỉ tối đa 3 quái được giật sét & đốt máu
	var burned_secondaries: int = 0
	for s in [sec_1, sec_2, sec_3, sec_4]:
		assert_eq(s.current_hp, 439)
		if s.burn_timer > 0.0:
			burned_secondaries += 1
			assert_almost_eq(s.burn_percent_per_sec, 0.03, 0.0001)
			assert_almost_eq(s.burn_timer, 2.5, 0.001)
	assert_eq(burned_secondaries, 3, "Pháp sư Lv3 chỉ đốt & giật sét tối đa 3 mục tiêu phụ")
	assert_eq(ObjectPool._active_lightnings.size(), 3)
	assert_eq(out_e.current_hp, 500)

	# Kiểm tra nhánh quái chính chết ngay khi trúng đòn -> bỏ qua đốt máu trên quái chính
	var fragile_e := _create_enemy(700.0, 50, 0)
	var orb2 := _create_projectile()
	orb2.damage = 80.0
	orb2.is_wizard_magic = true
	orb2.wizard_level = 3
	orb2.applies_nebula_burn = true
	orb2.is_active = true
	orb2.hit_target(fragile_e)
	assert_true(fragile_e.is_dead)
	assert_almost_eq(fragile_e.burn_timer, 0.0, 0.0001)


# ==============================================================================
# NHÓM 4: KIẾM KHÍ CHÉM LAN (SWORD SLASH AOE)
# ==============================================================================

func test_sword_slash_lv1_and_lv2_aoe_target_cap_slow_and_auto_return() -> void:
	# 1. Kiếm Khí Lv1: max_slash_targets = 3 trong 5 quái đứng gần + 1 quái ngoài tầm
	var e_target := _create_enemy(200.0, 500, 0)
	var e_fragile := _create_enemy(210.0, 15, 0) # Sẽ chết ngay khi trúng 20 dmg
	var e_in_1 := _create_enemy(220.0, 500, 0)
	var e_in_2 := _create_enemy(230.0, 500, 0)
	var e_out := _create_enemy(400.0, 500, 0)

	var slash1 := _create_projectile()
	slash1.global_position = Vector2(200.0, 0.0)
	slash1.is_sword_slash = true
	slash1.slash_level = 1
	slash1.slash_radius = 115.0
	slash1.max_slash_targets = 3
	slash1.damage = 20.0
	slash1.set_target(e_target)
	slash1.activate()

	assert_false(slash1.is_physics_processing())
	assert_false(slash1.trail_particles.emitting)
	assert_eq(e_target.current_hp, 480)
	assert_almost_eq(e_target.speed_multiplier, 0.75, 0.001)
	assert_almost_eq(e_target.freeze_timer, 1.2, 0.001)
	assert_eq(e_out.current_hp, 500)

	# Đếm đúng 3 quái chịu sát thương (gồm e_target + 2 quái phụ trong tầm)
	var hit_count: int = 0
	for e in [e_target, e_fragile, e_in_1, e_in_2]:
		if e.current_hp < e.data.max_hp:
			hit_count += 1
	assert_eq(hit_count, 3, "Kiếm khí Lv1 chỉ được chém tối đa max_slash_targets = 3")
	if e_fragile.is_dead:
		assert_almost_eq(e_fragile.freeze_timer, 0.0, 0.0001, "Quái chết ngay không được áp hiệu ứng khống chế")

	# Chờ tween 0.22s kết thúc -> tự trả về ObjectPool
	await wait_seconds(0.28)
	assert_false(slash1.is_active)
	assert_eq(slash1.get_parent(), ObjectPool._projectile_container)

	# 2. Kiếm Khí Lv2: màu xanh cyan, làm chậm 0.65 trong 2.0s
	var e_lv2 := _create_enemy(600.0, 500, 0)
	var slash2 := _create_projectile()
	slash2.global_position = Vector2(600.0, 0.0)
	slash2.is_sword_slash = true
	slash2.slash_level = 2
	slash2.slash_radius = 120.0
	slash2.max_slash_targets = 4
	slash2.damage = 35.0
	slash2.set_target(e_lv2)
	slash2.activate()

	assert_almost_eq(slash2.sprite.modulate.r, 0.4, 0.01)
	assert_almost_eq(slash2.sprite.modulate.g, 0.9, 0.01)
	assert_almost_eq(slash2.sprite.modulate.b, 1.0, 0.01)
	assert_eq(e_lv2.current_hp, 465)
	assert_almost_eq(e_lv2.speed_multiplier, 0.65, 0.001)
	assert_almost_eq(e_lv2.freeze_timer, 2.0, 0.001)

	slash2.deactivate()


func test_sword_slash_lv3_heal_reduction_stun_followup_slow_and_spawn_id_guard() -> void:
	# Dùng max_hp = 3100 để thời gian choáng tự tính = 0.60s (hết sạch trước mốc timer 0.80s), bật physics với move_speed = 0
	var e_keep := _create_enemy(200.0, 3100, 0, false)
	var e_respawn := _create_enemy(230.0, 3100, 0, false)

	var slash3 := _create_projectile()
	slash3.global_position = Vector2(200.0, 0.0)
	slash3.is_sword_slash = true
	slash3.slash_level = 3
	slash3.slash_radius = 130.0
	slash3.max_slash_targets = 6
	slash3.damage = 55.0
	slash3.set_target(e_keep)
	slash3.activate()

	assert_almost_eq(slash3.sprite.modulate.r, 1.0, 0.01)
	assert_almost_eq(slash3.sprite.modulate.g, 0.55, 0.01)
	assert_almost_eq(slash3.sprite.modulate.b, 0.15, 0.01)
	assert_eq(e_keep.current_hp, 3045)
	assert_almost_eq(e_keep.heal_reduction, 0.8, 0.001)
	assert_almost_eq(e_keep.heal_reduction_timer, 2.0, 0.05)
	assert_almost_eq(e_keep.speed_multiplier, 0.01, 0.001, "Lv3 phải gây choáng ngay lúc chém")

	# Giả lập e_respawn bị thu hồi và tái sinh với spawn_id mới trong lúc timer 0.8s đang chạy
	e_respawn.activate(e_respawn.data)
	e_respawn.progress = 230.0

	await wait_seconds(0.88)

	assert_almost_eq(e_keep.speed_multiplier, 0.55, 0.001, "Sau 0.8s quái giữ nguyên spawn_id phải chuyển sang làm chậm 0.55")
	assert_true(e_keep.freeze_timer > 1.0)
	assert_almost_eq(e_respawn.speed_multiplier, 1.0, 0.001, "Quái đổi spawn_id không được bị timer cũ làm chậm nhầm")


func test_sword_slash_without_sprite_and_null_target_fallback() -> void:
	var e_near := _create_enemy(240.0, 300, 0)

	var bare_slash := _create_projectile(false, false)
	bare_slash.global_position = Vector2(200.0, 0.0)
	bare_slash.is_sword_slash = true
	bare_slash.slash_level = 1
	bare_slash.slash_radius = 100.0
	bare_slash.max_slash_targets = 3
	bare_slash.damage = 25.0
	bare_slash.set_target(null)
	bare_slash.activate()

	assert_eq(e_near.current_hp, 275, "Dù target == null vẫn phải chém trúng quái đứng trong bán kính")

	await wait_seconds(0.16)
	assert_false(bare_slash.is_active, "Nhánh không có Sprite2D phải tự trả về Pool sau 0.1s")
	assert_eq(bare_slash.get_parent(), ObjectPool._projectile_container)
