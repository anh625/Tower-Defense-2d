extends GutTest

## Phần 3: Unit Test bao phủ toàn bộ logic của res://scripts/entities/enemy.gd
## - Khởi tạo, kích hoạt / ngủ (ObjectPool)
## - Sát thương, giáp, xuyên giáp, phá giáp, bất tử, tử vong, chạm đích
## - Toàn bộ Debuff / Buff, màu trạng thái, 3 kỹ năng quái vật
## - Thanh máu 5 bậc và đồng bộ 15 icon trạng thái

var _path: Path2D


func before_each() -> void:
	_path = Path2D.new()
	var curve := Curve2D.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(100.0, 0.0)) # Đường đi dài đúng 100 px để dễ tính progress_ratio
	_path.curve = curve
	add_child_autofree(_path)


func after_each() -> void:
	ObjectPool.clear_all()


func _make_data(
	max_hp: int = 100,
	armor: int = 0,
	move_speed: float = 50.0,
	reward_gold: int = 10,
	base_damage: int = 1
) -> EnemyData:
	var ed := EnemyData.new()
	ed.enemy_id = "test_enemy"
	ed.enemy_name = "Quái Kiểm Thử"
	ed.max_hp = max_hp
	ed.armor = armor
	ed.move_speed = move_speed
	ed.reward_gold = reward_gold
	ed.base_damage = base_damage
	ed.base_regen_percent = 0.01
	return ed


func _create_enemy_with_ui(ed: EnemyData = null, disable_auto_physics: bool = true) -> Enemy:
	var enemy := Enemy.new()
	enemy.data = ed

	# Gắn đủ 10 node con UI/Va chạm khớp @onready của enemy.gd
	var sprite := Sprite2D.new()
	sprite.name = "Sprite2D"
	enemy.add_child(sprite)

	var hp_label := Label.new()
	hp_label.name = "HpEnemy"
	enemy.add_child(hp_label)

	var hit_armor_label := Label.new()
	hit_armor_label.name = "HitArmorLabel"
	enemy.add_child(hit_armor_label)

	var hit_shield_label := Label.new()
	hit_shield_label.name = "HitShieldLabel"
	enemy.add_child(hit_shield_label)

	var hp_bar := ProgressBar.new()
	hp_bar.name = "HpProgressBar"
	enemy.add_child(hp_bar)

	var hit_shield_badge := TextureRect.new()
	hit_shield_badge.name = "HitShieldBadge"
	enemy.add_child(hit_shield_badge)

	var hit_armor_badge := TextureRect.new()
	hit_armor_badge.name = "HitArmorBadge"
	enemy.add_child(hit_armor_badge)

	var hurt_box := Area2D.new()
	hurt_box.name = "HurtBox"
	enemy.add_child(hurt_box)

	var debuff_row := GridContainer.new()
	debuff_row.name = "DebuffRow"
	enemy.add_child(debuff_row)

	var buff_row := GridContainer.new()
	buff_row.name = "BuffRow"
	enemy.add_child(buff_row)

	# Đăng ký autofree trực tiếp để dù die()/reach_base() chuyển enemy sang ObjectPool vẫn 0 Orphans
	autofree(enemy)
	_path.add_child(enemy)

	# Tắt chạy tự động theo khung hình thật để các bài test gọi _physics_process(delta) chính xác tuyệt đối
	if disable_auto_physics:
		enemy.set_physics_process(false)
	return enemy


func _count_visible_slots(slots: Array[TextureRect]) -> int:
	var count: int = 0
	for s in slots:
		if is_instance_valid(s) and s.visible:
			count += 1
	return count


# ==============================================================================
# NHÓM 1: KHỞI TẠO & VÒNG ĐỜI OBJECT POOL
# ==============================================================================

func test_ready_without_data_uses_default_and_initializes_shared_styles() -> void:
	var enemy := _create_enemy_with_ui(null)

	assert_false(enemy.loop, "loop phải được tắt trong _ready()")
	assert_not_null(enemy.data, "Khi data == null phải tự khởi tạo EnemyData mặc định")
	assert_eq(enemy.current_hp, 100)
	assert_false(enemy.hit_armor_badge.visible)
	assert_false(enemy.hit_shield_badge.visible)
	assert_not_null(Enemy._shared_bg_style)
	assert_eq(Enemy._shared_fill_styles.size(), 5)


func test_activate_resets_all_states_increments_spawn_id_and_updates_ui() -> void:
	var ed1 := _make_data(200, 5, 60.0)
	var enemy := _create_enemy_with_ui(ed1, false)
	var first_spawn_id: int = enemy.spawn_id

	# Bẩn hóa mọi trạng thái trước khi tái kích hoạt
	enemy.progress = 45.0
	enemy.speed_multiplier = 0.3
	enemy.freeze_timer = 4.0
	enemy.armor_debuff = 10
	enemy.armor_debuff_timer = 5.0
	enemy.armor_break_vuln = 0.5
	enemy.armor_break_timer = 3.0
	enemy.is_armor_break_immunity = true
	enemy.burn_timer = 4.0
	enemy.burn_percent_per_sec = 0.1
	enemy.is_immortal = true
	enemy.hit_armor = 7
	enemy.hit_shield = 5
	enemy.shield_break_vuln = 0.5
	enemy.regen_bonus = 0.4
	enemy.heal_reduction = 0.5
	enemy.speed_up_timer = 3.0
	enemy.is_dead = true

	var ed2 := _make_data(350, 12, 80.0)
	var tex := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	ed2.sprite_texture = tex
	ed2.stun_immunity = true
	#ed2.has_hit_shield_skill = true
	ed2.has_immortal_skill = true
	ed2.immortal_skill_cd = 12.0
	ed2.has_rest_skill = true
	ed2.rest_skill_cd = 25.0

	enemy.activate(ed2)
	assert_true(enemy.is_physics_processing()) # Kiểm tra activate() đã bật physics ngay lập tức
	enemy.set_physics_process(false) # Tắt tạm physics trước khi await để không tự chạy progress/cooldown trong lúc chờ deferred
	await wait_process_frames(1)

	assert_eq(enemy.spawn_id, first_spawn_id + 1)
	assert_false(enemy.is_dead)
	assert_almost_eq(enemy.progress, 0.0, 0.0001)
	assert_eq(enemy.current_hp, 350)
	assert_eq(enemy.hp_label.text, "350")
	assert_almost_eq(enemy.hp_progress_bar.max_value, 350.0, 0.001)
	assert_same(enemy.sprite.texture, tex)
	assert_eq(enemy.sprite.modulate, Color.WHITE)
	assert_true(enemy.is_in_group("enemies"))
	assert_true(enemy.visible)
	assert_true(enemy.hurt_box.monitorable)
	assert_true(enemy.hurt_box.monitoring)

	# Kiểm tra đã reset sạch trạng thái cũ và nạp đúng cấu hình skill mới
	assert_almost_eq(enemy.speed_multiplier, 1.0, 0.0001)
	assert_eq(enemy.armor_debuff, 0)
	assert_almost_eq(enemy.burn_timer, 0.0, 0.0001)
	assert_false(enemy.is_immortal)
	assert_eq(enemy.hit_armor, 0)
	assert_eq(enemy.hit_shield, 0)
	assert_true(enemy.is_stun_immunity)
	assert_false(enemy.is_hit_shield_ready)
	assert_almost_eq(enemy.immortal_cd, 12.0, 0.0001) # Kiểm tra chính xác immortal_cd sau activate()
	assert_almost_eq(enemy.rest_cd, 25.0, 0.0001) # Kiểm tra chính xác rest_cd sau activate()

	# Kiểm tra riêng trường hợp tái kích hoạt sang quái dùng skill hit_shield (không có immortal)
	var ed_shield := _make_data(150, 0, 75.0) # Tạo cấu hình quái có khiên tách biệt đúng luật game
	ed_shield.has_hit_shield_skill = true # Chỉ bật kỹ năng khiên đòn đánh
	enemy.activate(ed_shield) # Tái kích hoạt để kiểm tra _reset_all_states() chuyển đổi sang nhóm khiên
	enemy.set_physics_process(false) # Giữ nguyên trạng thái ngay sau activate() để kiểm tra
	assert_true(enemy.is_hit_shield_ready) # Sẵn sàng bật khiên ngay ở tick đầu tiên
	assert_almost_eq(enemy.immortal_cd, 0.0, 0.0001) # Quái nhóm khiên có immortal_cd = 0
	assert_almost_eq(enemy.rest_cd, 0.0, 0.0001) # Quái nhóm khiên có rest_cd = 0

func test_deactivate_disables_enemy_kills_tween_and_hides_icons() -> void:
	var ed := _make_data(200, 0, 0.0)
	ed.has_rest_skill = true
	var enemy := _create_enemy_with_ui(ed, false)

	enemy.apply_nebula_burn(0.05, 5.0)
	enemy._sync_status_icons()
	assert_gt(_count_visible_slots(enemy._debuff_slots), 0)

	enemy.is_rest_ready = true
	enemy.activate_rest(5.0)
	assert_not_null(enemy._rest_tween)
	assert_true(enemy._rest_tween.is_valid())

	enemy.deactivate()
	await wait_process_frames(1)

	assert_true(enemy.is_dead)
	assert_null(enemy._rest_tween)
	assert_false(enemy.is_in_group("enemies"))
	assert_false(enemy.visible)
	assert_false(enemy.is_physics_processing())
	assert_false(enemy.hurt_box.monitorable)
	assert_false(enemy.hurt_box.monitoring)
	assert_eq(_count_visible_slots(enemy._debuff_slots), 0)
	assert_eq(_count_visible_slots(enemy._buff_slots), 0)


# ==============================================================================
# NHÓM 2: SÁT THƯƠNG, GIÁP, XUYÊN GIÁP, BẤT TỬ, CHẾT & CHẠM ĐÍCH
# ==============================================================================

func test_take_damage_armor_reduction_and_minimum_one_damage() -> void:
	var enemy := _create_enemy_with_ui(_make_data(100, 10))

	# 30 - 10 = 20 -> 100 - 20 = 80
	enemy.take_damage(30.0)
	assert_eq(enemy.current_hp, 80)

	# 5 - 10 = -5 -> tối thiểu 1 damage -> 80 - 1 = 79
	enemy.take_damage(5.0)
	assert_eq(enemy.current_hp, 79)


func test_take_damage_armor_debuff_and_armor_penetration_clamping() -> void:
	var enemy := _create_enemy_with_ui(_make_data(200, 20))
	enemy.armor_debuff = 6 # reduced_armor = 20 - 6 = 14

	# armor_penetration = 0.5 -> effective_armor = 14 * 0.5 = 7 -> dmg = 30 - 7 = 23 -> HP = 177
	enemy.take_damage(30.0, 0.5)
	assert_eq(enemy.current_hp, 177)

	# armor_penetration = 1.5 -> kẹp 1.0 -> effective_armor = 0 -> dmg = 30 -> HP = 147
	enemy.take_damage(30.0, 1.5)
	assert_eq(enemy.current_hp, 147)

	# armor_penetration = -0.5 -> kẹp 0.0 -> effective_armor = 14 -> dmg = 30 - 14 = 16 -> HP = 131
	enemy.take_damage(30.0, -0.5)
	assert_eq(enemy.current_hp, 131)


func test_take_damage_vulnerability_multipliers() -> void:
	var enemy := _create_enemy_with_ui(_make_data(200, 0))
	enemy.shield_break_vuln = 0.5
	enemy.armor_break_vuln = 0.2

	# 20 * 1.5 * 1.2 = 36 -> 200 - 36 = 164
	enemy.take_damage(20.0)
	assert_eq(enemy.current_hp, 164)


func test_take_damage_ignored_when_immortal_or_dead() -> void:
	var enemy := _create_enemy_with_ui(_make_data(100, 0))
	watch_signals(enemy)

	enemy.is_immortal = true
	enemy.take_damage(999.0)
	assert_eq(enemy.current_hp, 100)
	assert_signal_not_emitted(enemy, "died")

	enemy.is_immortal = false
	enemy.is_dead = true
	enemy.take_damage(999.0)
	assert_eq(enemy.current_hp, 100)
	assert_signal_not_emitted(enemy, "died")


func test_die_emits_reward_once_and_ignores_further_calls() -> void:
	var enemy := _create_enemy_with_ui(_make_data(50, 0, 50.0, 45))
	watch_signals(enemy)

	enemy.take_damage(60.0)
	enemy.take_damage(50.0)
	enemy.die()

	assert_true(enemy.is_dead)
	assert_signal_emit_count(enemy, "died", 1)
	assert_signal_emitted_with_parameters(enemy, "died", [45])


func test_physics_movement_and_reach_base_emits_damage_once() -> void:
	var enemy := _create_enemy_with_ui(_make_data(100, 0, 50.0, 10, 4))
	watch_signals(enemy)

	# Đường dài 100 px, tốc độ 50 px/s -> sau 1.0s đi được 50 px
	enemy._physics_process(1.0)
	assert_almost_eq(enemy.progress, 50.0, 0.01)
	assert_false(enemy.is_dead)
	assert_signal_not_emitted(enemy, "reached_base")

	# Thêm 1.0s nữa -> chạm đích 100 px (progress_ratio >= 1.0)
	enemy._physics_process(1.0)
	enemy.reach_base() # Gọi trùng không được phát thêm

	assert_true(enemy.is_dead)
	assert_signal_emit_count(enemy, "reached_base", 1)
	assert_signal_emitted_with_parameters(enemy, "reached_base", [4])


# ==============================================================================
# NHÓM 3: DEBUFF, HỒI MÁU & MÀU TRẠNG THÁI
# ==============================================================================

func test_apply_freeze_slow_priority_immunity_and_expiration() -> void:
	var enemy := _create_enemy_with_ui(_make_data(100, 0, 50.0))

	# Áp làm chậm mạnh 0.4 trong 2.0s
	enemy.apply_freeze(0.4, 2.0)
	assert_almost_eq(enemy.speed_multiplier, 0.4, 0.0001)
	assert_almost_eq(enemy.freeze_timer, 2.0, 0.0001)

	# Slow yếu hơn (0.7 > 0.4) -> bỏ qua
	enemy.apply_freeze(0.7, 10.0)
	assert_almost_eq(enemy.speed_multiplier, 0.4, 0.0001)
	assert_almost_eq(enemy.freeze_timer, 2.0, 0.0001)

	# Cùng tỉ lệ 0.4 -> gia hạn lên 4.0s
	enemy.apply_freeze(0.4, 4.0)
	assert_almost_eq(enemy.freeze_timer, 4.0, 0.0001)

	# Hết thời gian trong _physics_process() -> hồi tốc độ về 1.0
	enemy._physics_process(4.1)
	assert_almost_eq(enemy.speed_multiplier, 1.0, 0.0001)
	assert_almost_eq(enemy.freeze_timer, 0.0, 0.0001)

	# Miễn nhiễm làm chậm -> không bị slow
	enemy.is_slow_immunity = true
	enemy.apply_freeze(0.5, 3.0)
	assert_almost_eq(enemy.speed_multiplier, 1.0, 0.0001)


func test_apply_freeze_stun_scaling_and_temporary_stun_immunity() -> void:
	# Chọn max_hp = 3100 -> ratio_hp = 1.0 -> stun duration = 0.4 + 0.4 / 2 = 0.6s, stun_immunity_timer ≈ 2.0s
	var enemy := _create_enemy_with_ui(_make_data(3100, 0, 50.0))

	enemy.apply_freeze(0.01, 5.0)
	assert_almost_eq(enemy.speed_multiplier, 0.01, 0.0001)
	assert_almost_eq(enemy.freeze_timer, 0.6, 0.001)
	assert_true(enemy.is_stun_immunity)
	assert_almost_eq(enemy.stun_immunity_timer, 2.0, 0.01)

	# Bị choáng bồi thêm khi đang miễn choáng -> bị chặn
	enemy.apply_freeze(0.0, 10.0)
	assert_almost_eq(enemy.speed_multiplier, 0.01, 0.0001)
	assert_almost_eq(enemy.freeze_timer, 0.6, 0.001)

	# Chờ hết stun_immunity_timer -> khôi phục về data.stun_immunity (false)
	enemy._physics_process(2.1)
	assert_false(enemy.is_stun_immunity)
	assert_almost_eq(enemy.stun_immunity_timer, 0.0, 0.0001)


func test_apply_armor_debuff_keeps_max_and_expires() -> void:
	var enemy := _create_enemy_with_ui(_make_data(100, 15))

	enemy.apply_armor_debuff(8, 3.0)
	enemy.apply_armor_debuff(5, 5.0) # Giáp trừ nhỏ hơn (5 < 8), thời gian dài hơn (5 > 3)

	assert_eq(enemy.armor_debuff, 8)
	assert_almost_eq(enemy.armor_debuff_timer, 5.0, 0.0001)

	enemy._physics_process(5.1)
	assert_eq(enemy.armor_debuff, 0)
	assert_almost_eq(enemy.armor_debuff_timer, 0.0, 0.0001)


func test_hit_armor_lifecycle_cancel_and_armor_break_trigger() -> void:
	# 1. Quái không có giáp -> bỏ qua
	var no_armor_enemy := _create_enemy_with_ui(_make_data(100, 0))
	no_armor_enemy.apply_hit_armor(2.0)
	assert_eq(no_armor_enemy.hit_armor, 0)

	# 2. Quái có giáp 20 -> test hủy khi hết hit_armor_timer
	var enemy := _create_enemy_with_ui(_make_data(500, 20))
	enemy.apply_hit_armor(1.5)
	assert_eq(enemy.hit_armor, 20)
	assert_true(enemy.hit_armor_badge.visible)
	assert_eq(enemy.hit_armor_label.text, "20")

	enemy._physics_process(1.6)
	assert_eq(enemy.hit_armor, 0)
	assert_false(enemy.hit_armor_badge.visible)

	# 3. Kích hoạt lại và đánh tụt hết hit_armor -> kích hoạt apply_armor_break_debuff()
	enemy.apply_hit_armor(5.0)
	enemy.hit_armor = 2
	enemy.take_damage(25.0) # hit_armor 2 -> 1
	assert_eq(enemy.hit_armor, 1)
	assert_false(enemy.is_armor_break_immunity)

	enemy.take_damage(25.0) # hit_armor 1 -> 0 -> kích hoạt phá giáp!
	assert_eq(enemy.hit_armor, 0)
	assert_false(enemy.hit_armor_badge.visible)
	assert_almost_eq(enemy.armor_break_vuln, 0.2, 0.0001) # 20 / 100
	assert_almost_eq(enemy.armor_break_timer, 5.0, 0.0001)
	assert_true(enemy.is_armor_break_immunity)
	assert_eq(enemy.armor_debuff, 20)
	assert_almost_eq(enemy.speed_multiplier, 0.8, 0.0001) # 1.0 - 0.2

	# Khi đang miễn phá giáp -> không áp được hit_armor mới
	enemy.apply_hit_armor(2.0)
	assert_eq(enemy.hit_armor, 0)

	# Hết thời gian phá giáp & miễn phá giáp
	enemy._physics_process(5.1)
	assert_almost_eq(enemy.armor_break_vuln, 0.0, 0.0001)
	assert_false(enemy.is_armor_break_immunity)


func test_nebula_burn_clamping_immortal_kill_and_expiration() -> void:
	# 1. Quái máu nhỏ (50 HP) -> kẹp sàn tối thiểu 2 sát thương/tick
	var small_enemy := _create_enemy_with_ui(_make_data(50, 0))
	small_enemy.apply_nebula_burn(0.01, 1.0) # 50 * 0.01 * 0.5 = 0.25 -> kẹp về 2
	small_enemy._physics_process(0.5)
	assert_eq(small_enemy.current_hp, 48)

	# 2. Quái máu lớn (5000 HP) -> kẹp trần tối đa 25 sát thương/tick
	var big_ed := _make_data(5000, 0)
	big_ed.base_regen_percent = 0.0 # Cô lập hoàn toàn cơ chế đốt máu khỏi tự hồi máu
	var big_enemy := _create_enemy_with_ui(big_ed) # Khởi tạo quái với dữ liệu đã tắt hồi máu
	big_enemy.apply_nebula_burn(0.1, 1.2) # 5000 * 0.1 * 0.5 = 250 -> kẹp về 25
	big_enemy._physics_process(0.5)
	assert_eq(big_enemy.current_hp, 4975)

	# Đang bất tử -> không mất máu khi burn tick
	big_enemy.is_immortal = true
	big_enemy._physics_process(0.5)
	assert_eq(big_enemy.current_hp, 4975)

	# Hết thời gian burn -> xóa burn_percent_per_sec
	big_enemy.is_immortal = false
	big_enemy._physics_process(0.3)
	assert_almost_eq(big_enemy.burn_timer, 0.0, 0.0001)
	assert_almost_eq(big_enemy.burn_percent_per_sec, 0.0, 0.0001)

	# 3. Đốt chết quái phát tín hiệu died
	var low_hp_enemy := _create_enemy_with_ui(_make_data(100, 0, 0.0, 30))
	low_hp_enemy.current_hp = 2
	watch_signals(low_hp_enemy)
	low_hp_enemy.apply_nebula_burn(0.05, 2.0)
	low_hp_enemy._physics_process(0.5)
	assert_true(low_hp_enemy.is_dead)
	assert_signal_emitted_with_parameters(low_hp_enemy, "died", [30])


func test_self_recovery_ultra_regeneration_and_heal_reduction() -> void:
	var ed := _make_data(1000, 0, 0.0)
	ed.base_regen_percent = 0.05 # 50 HP/giây
	var enemy := _create_enemy_with_ui(ed)
	enemy.current_hp = 500

	# Hồi máu thường: 500 + 50 = 550
	enemy._physics_process(1.0)
	assert_eq(enemy.current_hp, 550)

	# Kèm siêu hồi phục (+30%): int(50 * 1.3) = 65 -> 550 + 65 = 615
	enemy.activate_ultra_regeneration(0.3, 1.5)
	enemy._physics_process(1.0)
	assert_eq(enemy.current_hp, 615)

	# Kèm giảm hồi máu 50%: int(50 * 1.3 * 0.5) = 32 -> 615 + 32 = 647
	enemy.apply_heal_reduction(0.5, 0.8)
	enemy.self_recovery()
	assert_eq(enemy.current_hp, 647)

	# Giảm hồi máu 100% -> không hồi thêm
	enemy.apply_heal_reduction(1.0, 0.5)
	enemy.self_recovery()
	assert_eq(enemy.current_hp, 647)

	# Hết cả 2 timer -> regen_bonus & heal_reduction về 0 và kẹp trần max_hp
	enemy._physics_process(1.0)
	assert_almost_eq(enemy.regen_bonus, 0.0, 0.0001)
	assert_almost_eq(enemy.heal_reduction, 0.0, 0.0001)

	enemy.current_hp = 990
	enemy.self_recovery()
	assert_eq(enemy.current_hp, 1000, "Hồi máu không được vượt quá max_hp")


func test_update_status_color_priority_order() -> void:
	var enemy := _create_enemy_with_ui(_make_data(100, 10))

	# 1. Mặc định: Trắng
	enemy._update_status_color()
	assert_eq(enemy.sprite.modulate, Color.WHITE)

	# 2. Chỉ Armor Debuff: Cam
	enemy.armor_debuff_timer = 2.0
	enemy._update_status_color()
	assert_eq(enemy.sprite.modulate, Color(1.0, 0.65, 0.3, 1.0))

	# 3. Freeze + Armor Debuff: Tím nhạt
	enemy.freeze_timer = 2.0
	enemy._update_status_color()
	assert_eq(enemy.sprite.modulate, Color(0.75, 0.5, 1.0, 1.0))

	# 4. Chỉ Freeze: Xanh băng
	enemy.armor_debuff_timer = 0.0
	enemy._update_status_color()
	assert_eq(enemy.sprite.modulate, Color(0.3, 0.8, 1.0, 1.0))

	# 5. Burn (ưu tiên cao nhất): Tím tinh vân
	enemy.burn_timer = 2.0
	enemy._update_status_color()
	assert_eq(enemy.sprite.modulate, Color(0.85, 0.35, 1.0, 1.0))


# ==============================================================================
# NHÓM 4: KỸ NĂNG QUÁI VẬT (SHIELD, IMMORTAL, REST)
# ==============================================================================

func test_hit_shield_skill_absorb_break_cancel_and_cooldown() -> void:
	var ed := _make_data(500, 15, 0.0)
	ed.slow_immunity = true
	ed.has_hit_shield_skill = true
	ed.hit_shield = 2
	ed.break_shield_duration = 4.0
	ed.hit_shield_skill_cd = 6.0 # Nhỏ hơn duration * 2 = 8.0 để test maxf()
	var enemy := _create_enemy_with_ui(ed)

	# Frame đầu: is_hit_shield_ready = true -> tự kích hoạt khiên
	enemy._physics_process(0.016)
	assert_false(enemy.is_hit_shield_ready)
	assert_eq(enemy.hit_shield, 2)
	assert_true(enemy.is_immortal)
	assert_true(enemy.hit_shield_badge.visible)
	assert_eq(enemy.hit_shield_label.text, "2")

	# Đòn 1: giảm khiên còn 1, không mất máu
	enemy.take_damage(100.0)
	assert_eq(enemy.hit_shield, 1)
	assert_eq(enemy.current_hp, 500)
	assert_eq(enemy.hit_shield_label.text, "1")

	# Đòn 2: vỡ khiên -> gọi break_shield()
	enemy.take_damage(100.0)
	assert_eq(enemy.hit_shield, 0)
	assert_false(enemy.hit_shield_badge.visible)
	assert_false(enemy.is_immortal)
	assert_almost_eq(enemy.shield_break_vuln, 0.5, 0.0001)
	assert_almost_eq(enemy.shield_break_timer, 4.0, 0.0001)
	assert_almost_eq(enemy.hit_shield_cd, 8.0, 0.0001) # max(6.0, 4.0 * 2.0)
	assert_false(enemy.is_slow_immunity, "Vỡ khiên phải tạm gỡ slow_immunity để áp làm chậm")
	assert_almost_eq(enemy.speed_multiplier, 0.5, 0.0001)
	assert_eq(enemy.armor_debuff, 15)

	# Sau 4.1s: hết shield_break_timer -> gọi cancel_break_shield()
	enemy._physics_process(4.1)
	assert_almost_eq(enemy.shield_break_vuln, 0.0, 0.0001)
	assert_almost_eq(enemy.shield_break_timer, 0.0, 0.0001)

	# Thêm 4.0s nữa: hết hit_shield_cd -> bật lại is_hit_shield_ready
	enemy._physics_process(4.0)
	assert_true(enemy.is_hit_shield_ready)
	assert_almost_eq(enemy.hit_shield_cd, 0.0, 0.0001)


func test_immortal_skill_cooldown_clamped_duration_and_cancel() -> void:
	var ed := _make_data(300, 0, 0.0)
	ed.has_immortal_skill = true
	ed.immortal_skill_cd = 10.0
	ed.immortal_skill_duration = 99.0 # Vượt cd / 1.25 = 8.0 -> phải bị kẹp về 8.0
	var enemy := _create_enemy_with_ui(ed)

	assert_almost_eq(enemy.immortal_cd, 10.0, 0.0001)
	assert_false(enemy.is_immortal)

	# Frame 1: hết CD -> bật cờ is_immortal_ready
	enemy._physics_process(10.0)
	assert_true(enemy.is_immortal_ready)

	# Frame 2: kích hoạt bất tử và kẹp thời gian về 8.0s (sau đó trừ 0.01s trong cùng frame)
	enemy._physics_process(0.01)
	assert_true(enemy.is_immortal)
	assert_false(enemy.is_immortal_ready)
	assert_almost_eq(enemy.immortal_timer, 7.99, 0.001)

	# Hết 8.0s -> tự gọi cancel_immortal()
	enemy._physics_process(8.0)
	assert_false(enemy.is_immortal)
	assert_almost_eq(enemy.immortal_timer, 0.0, 0.0001)


func test_rest_skill_dispels_buffs_and_triggers_speed_up_after_tween() -> void:
	var ed := _make_data(500, 10, 0.0)
	ed.has_rest_skill = true
	ed.rest_skill_duration = 5.0
	ed.rest_skill_cd = 6.0 # Nhỏ hơn duration * 2 = 10.0 -> rest_cd phải lấy 10.0
	var enemy := _create_enemy_with_ui(ed)

	# Gắn sẵn các debuff để kiểm tra dispel_all_debuff()
	enemy.armor_break_vuln = 0.3
	enemy.armor_break_timer = 4.0
	enemy.shield_break_vuln = 0.5
	enemy.shield_break_timer = 4.0
	enemy.armor_debuff = 10
	enemy.armor_debuff_timer = 4.0
	enemy.speed_multiplier = 0.4
	enemy.freeze_timer = 4.0

	# Đếm hết rest_cd -> bật is_rest_ready -> frame tiếp theo kích hoạt activate_rest()
	enemy._physics_process(6.0)
	assert_true(enemy.is_rest_ready)
	enemy._physics_process(0.01)

	assert_false(enemy.is_rest_ready)
	assert_almost_eq(enemy.armor_break_vuln, 0.0, 0.0001)
	assert_almost_eq(enemy.shield_break_vuln, 0.0, 0.0001)
	assert_eq(enemy.armor_debuff, 0)
	assert_true(enemy.is_stun_immunity)
	assert_true(enemy.is_slow_immunity)
	assert_almost_eq(enemy.regen_bonus, 0.3, 0.0001)
	assert_almost_eq(enemy.ultra_regeneration_timer, 4.99, 0.05)
	assert_almost_eq(enemy.rest_cd, 9.99, 0.05)

	# Chờ 0.55s để _rest_tween (0.5s) gọi callback speed_up(1.0, 4.4)
	await wait_seconds(0.55)
	assert_almost_eq(enemy.speed_multiplier, 2.0, 0.0001, "Sau 0.5s tween phải tăng tốc lên 2.0")
	assert_almost_eq(enemy.speed_up_timer, 4.4, 0.001)

	# Hết speed_up_timer -> hồi tốc độ mặc định 1.0
	enemy._physics_process(4.5)
	assert_almost_eq(enemy.speed_multiplier, 1.0, 0.0001)
	assert_almost_eq(enemy.speed_up_timer, 0.0, 0.0001)


func test_rest_tween_cancelled_on_pool_reuse_does_not_speed_up_new_enemy() -> void:
	var ed := _make_data(300, 0, 0.0)
	ed.has_rest_skill = true
	ed.rest_skill_duration = 5.0
	var enemy := _create_enemy_with_ui(ed)

	enemy.is_rest_ready = true
	enemy.activate_rest(5.0)

	# Thu hồi và tái kích hoạt ngay trong lúc tween cũ đang chờ 0.5s
	enemy.deactivate()
	enemy.activate(_make_data(300, 0, 0.0))
	enemy.set_physics_process(false)

	await wait_seconds(0.55)
	assert_almost_eq(enemy.speed_multiplier, 1.0, 0.0001, "Tween cũ không được làm tăng tốc quái mới tái sinh")


# ==============================================================================
# NHÓM 5: GIAO DIỆN THANH MÁU 5 BẬC & ĐỒNG BỘ ICON TRẠNG THÁI
# ==============================================================================

func test_update_hp_ui_all_five_tiers() -> void:
	var enemy := _create_enemy_with_ui(_make_data(15000, 0))

	# Tier 4 (> 10000)
	assert_eq(enemy.tier, 4)
	assert_almost_eq(enemy.hp_progress_bar.value, 15000.0, 0.001)
	assert_same(enemy.hp_progress_bar.get_theme_stylebox("fill"), Enemy._shared_fill_styles[4])

	# Tier 3 (<= 10000)
	enemy.current_hp = 10000
	enemy._update_hp_ui()
	assert_eq(enemy.tier, 3)
	assert_same(enemy.hp_progress_bar.get_theme_stylebox("fill"), Enemy._shared_fill_styles[3])

	# Tier 2 (<= 5000)
	enemy.current_hp = 5000
	enemy._update_hp_ui()
	assert_eq(enemy.tier, 2)
	assert_same(enemy.hp_progress_bar.get_theme_stylebox("fill"), Enemy._shared_fill_styles[2])

	# Tier 1 (<= 1000)
	enemy.current_hp = 1000
	enemy._update_hp_ui()
	assert_eq(enemy.tier, 1)
	assert_same(enemy.hp_progress_bar.get_theme_stylebox("fill"), Enemy._shared_fill_styles[1])

	# Tier 0 (<= 100)
	enemy.current_hp = 100
	enemy._update_hp_ui()
	assert_eq(enemy.tier, 0)
	assert_same(enemy.hp_progress_bar.get_theme_stylebox("fill"), Enemy._shared_fill_styles[0])


func test_status_icons_cache_sync_and_slot_reuse() -> void:
	# 1. Toàn bộ 15 khóa ICON_INDEX trả về AtlasTexture hợp lệ, khóa lạ trả null
	for key in Enemy.ICON_INDEX.keys():
		var icon_tex: AtlasTexture = Enemy._get_status_icon(key)
		assert_not_null(icon_tex, "Phải lấy được AtlasTexture cho icon: " + str(key))
	assert_null(Enemy._get_status_icon("khong_ton_tai_999"))

	var enemy := _create_enemy_with_ui(_make_data(500, 10))

	# 2. Bật đồng thời 5 debuff (stun, armor_break, shield_break, burn, heal_reduction)
	enemy.freeze_timer = 2.0
	enemy.speed_multiplier = 0.01 # <= 0.05 -> stun
	enemy.armor_break_timer = 2.0
	enemy.shield_break_timer = 2.0
	enemy.burn_timer = 2.0
	enemy.heal_reduction_timer = 2.0

	# Bật đồng thời 5 buff (immortal không khiên, ultra_regen, speed_up, armor_immune, cc_immune gộp)
	enemy.is_immortal = true
	enemy.hit_shield = 0
	enemy.ultra_regeneration_timer = 2.0
	enemy.speed_up_timer = 2.0
	enemy.is_armor_break_immunity = true
	enemy.is_stun_immunity = true
	enemy.is_slow_immunity = true

	enemy._sync_status_icons()
	assert_eq(_count_visible_slots(enemy._debuff_slots), 5)
	assert_eq(_count_visible_slots(enemy._buff_slots), 5)
	assert_same(enemy._debuff_slots[0].texture, Enemy._get_status_icon("stun"))
	assert_same(enemy._buff_slots[4].texture, Enemy._get_status_icon("cc_immune"))

	var debuff_pool_size: int = enemy._debuff_slots.size()

	# 3. Đổi sang slow (> 0.05), bật hit_shield (ẩn icon immortal), chỉ giữ slow_immune -> tái sử dụng slot cũ
	enemy.speed_multiplier = 0.5
	enemy.armor_break_timer = 0.0
	enemy.shield_break_timer = 0.0
	enemy.burn_timer = 0.0
	enemy.heal_reduction_timer = 0.0
	enemy.hit_shield = 3
	enemy.ultra_regeneration_timer = 0.0
	enemy.speed_up_timer = 0.0
	enemy.is_armor_break_immunity = false
	enemy.is_stun_immunity = false
	enemy.is_slow_immunity = true

	enemy._sync_status_icons()
	assert_eq(enemy._debuff_slots.size(), debuff_pool_size, "Không được tạo thêm node TextureRect mới")
	assert_eq(_count_visible_slots(enemy._debuff_slots), 1)
	assert_same(enemy._debuff_slots[0].texture, Enemy._get_status_icon("slow"))
	assert_eq(_count_visible_slots(enemy._buff_slots), 1)
	assert_same(enemy._buff_slots[0].texture, Enemy._get_status_icon("slow_immune"))


func test_physics_process_ignores_dead_and_throttles_status_sync_interval() -> void:
	var enemy := _create_enemy_with_ui(_make_data(200, 0, 50.0))

	# 1. Khi is_dead = true -> đứng yên hoàn toàn
	enemy.is_dead = true
	enemy.freeze_timer = 2.0
	enemy._physics_process(1.0)
	assert_almost_eq(enemy.progress, 0.0, 0.0001)
	assert_almost_eq(enemy.freeze_timer, 2.0, 0.0001)

	# 2. Khi còn sống -> chỉ đồng bộ icon khi tích lũy >= 0.1s (STATUS_SYNC_INTERVAL)
	enemy.is_dead = false
	enemy.freeze_timer = 0.0
	enemy.burn_timer = 2.0
	enemy._status_sync_timer = 0.0
	enemy._clear_status_icons()

	enemy._physics_process(0.05) # Chưa đủ 0.1s -> chưa sync
	assert_eq(_count_visible_slots(enemy._debuff_slots), 0)
	assert_almost_eq(enemy._status_sync_timer, 0.05, 0.0001)

	enemy._physics_process(0.06) # Tổng 0.11s >= 0.1s -> đồng bộ và reset bộ đếm về 0
	assert_eq(_count_visible_slots(enemy._debuff_slots), 1)
	assert_almost_eq(enemy._status_sync_timer, 0.0, 0.0001)
