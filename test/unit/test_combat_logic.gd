extends GutTest

## Unit Test Suite kiểm thử toàn bộ logic tính sát thương, trừ máu, giáp, khiên,
## hiệu ứng trạng thái và đạn/kỹ năng của Tháp & Quái trên code thật (không Mock).

var _tracked_enemies: Array[Enemy] = []
var _scene_children_snapshot: Array[Node] = []


func before_each() -> void:
	_tracked_enemies.clear()
	_scene_children_snapshot.clear()
	if get_tree().current_scene:
		for child in get_tree().current_scene.get_children():
			_scene_children_snapshot.append(child)


func after_each() -> void:
	# Gỡ toàn bộ quái của test hiện tại khỏi group "enemies" để không ảnh hưởng test sau
	for enemy in _tracked_enemies:
		if is_instance_valid(enemy) and enemy.is_in_group("enemies"):
			enemy.remove_from_group("enemies")
	_tracked_enemies.clear()

	# Dọn sạch đạn, VFX (CPUParticles2D), tia sét (Line2D) được spawn trực tiếp vào current_scene
	if get_tree().current_scene:
		for child in get_tree().current_scene.get_children():
			if not _scene_children_snapshot.has(child) and is_instance_valid(child):
				child.free()
	_scene_children_snapshot.clear()


# ==============================================================================
# HELPER BUILDERS (Dựng đủ Node con bắt buộc của @onready mà không sửa code gốc)
# ==============================================================================

func _create_enemy_data(
	max_hp: int = 200,
	armor: int = 0,
	move_speed: float = 100.0,
	reward_gold: int = 25,
	base_damage: int = 1,
	base_regen_percent: float = 0.0
) -> EnemyData:
	var d := EnemyData.new()
	d.enemy_id = "test_enemy"
	d.enemy_name = "Test Enemy"
	d.max_hp = max_hp
	d.armor = armor
	d.move_speed = move_speed
	d.reward_gold = reward_gold
	d.base_damage = base_damage
	d.base_regen_percent = base_regen_percent
	return d


func _create_enemy(enemy_data: EnemyData, spawn_pos: Vector2 = Vector2.ZERO) -> Enemy:
	var path := Path2D.new()
	var curve := Curve2D.new()
	curve.add_point(Vector2.ZERO)
	curve.add_point(Vector2(10000.0, 0.0))
	path.curve = curve

	var enemy := Enemy.new()
	enemy.loop = false
	enemy.data = enemy_data

	# Các Node con bắt buộc để Enemy._ready(), take_damage(), activate_shield(), apply_hit_armor() không bị null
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

	var shield_badge := TextureRect.new()
	shield_badge.name = "HitShieldBadge"
	enemy.add_child(shield_badge)

	var armor_badge := TextureRect.new()
	armor_badge.name = "HitArmorBadge"
	enemy.add_child(armor_badge)

	path.add_child(enemy)
	add_child_autofree(path)
	path.global_position = spawn_pos

	# Tắt _physics_process tự động để test chủ động điều khiển delta chính xác
	enemy.set_physics_process(false)
	_tracked_enemies.append(enemy)
	return enemy


func _create_projectile_packed_scene() -> PackedScene:
	var proj := Projectile.new()
	var packed := PackedScene.new()
	packed.pack(proj)
	proj.free()
	return packed


func _create_tower_data(
	tower_id: String = "tower_archer",
	damages: Array[float] = [20.0, 35.0, 55.0],
	ranges: Array[float] = [150.0, 175.0, 200.0],
	speeds: Array[float] = [1.2, 1.4, 1.6],
	cost: int = 100,
	upgrade_costs: Array[int] = [75, 120]
) -> TowerData:
	var d := TowerData.new()
	d.tower_id = tower_id
	d.tower_name = tower_id
	d.max_level = 3
	d.cost = cost
	d.base_damage = damages
	d.attack_range = ranges
	d.attack_speed = speeds
	d.upgrade_cost = upgrade_costs
	d.projectile_scene = _create_projectile_packed_scene()
	return d


func _create_tower(tower_data: TowerData, pos: Vector2 = Vector2.ZERO) -> Tower:
	var tower := Tower.new()
	tower.data = tower_data

	# Các Node con bắt buộc cho @onready trong Tower._ready()
	var range_area := Area2D.new()
	range_area.name = "RangeArea"
	var col := CollisionShape2D.new()
	col.name = "CollisionShape2D"
	var circle := CircleShape2D.new()
	circle.radius = 100.0
	col.shape = circle
	range_area.add_child(col)
	tower.add_child(range_area)

	var sprite := Sprite2D.new()
	sprite.name = "Sprite2D"
	tower.add_child(sprite)

	var muzzle := Marker2D.new()
	muzzle.name = "MuzzleMarker"
	tower.add_child(muzzle)

	add_child_autofree(tower)
	tower.global_position = pos
	tower.set_physics_process(false)
	return tower


func _create_projectile(damage: float = 10.0) -> Projectile:
	var proj := Projectile.new()
	proj.damage = damage
	add_child_autofree(proj)
	proj.set_physics_process(false)
	return proj


func _get_newest_spawned_projectile() -> Projectile:
	var root: Node = get_tree().current_scene if get_tree().current_scene else self
	var children: Array[Node] = root.get_children()
	for i in range(children.size() - 1, -1, -1):
		if children[i] is Projectile and not _scene_children_snapshot.has(children[i]):
			return children[i] as Projectile
	return null


# ==============================================================================
# NHÓM 1: SÁT THƯƠNG CƠ BẢN, TRỪ GIÁP, XUYÊN GIÁP & VÒNG ĐỜI QUÁI
# ==============================================================================

func test_enemy_initial_hp_and_state() -> void:
	var enemy := _create_enemy(_create_enemy_data(250, 10))
	assert_eq(enemy.current_hp, 250, "Máu khởi tạo phải bằng data.max_hp")
	assert_false(enemy.is_dead, "Quái mới sinh phải có is_dead = false")
	assert_true(enemy.is_in_group("enemies"), "Quái phải được đưa vào group 'enemies'")


func test_take_damage_with_armor_reduction() -> void:
	var enemy := _create_enemy(_create_enemy_data(200, 15))
	enemy.take_damage(40.0) # 40 - 15 = 25
	assert_eq(enemy.current_hp, 175, "Máu còn lại phải là 200 - (40 - 15) = 175")


func test_minimum_damage_is_one_when_armor_exceeds_damage() -> void:
	var enemy := _create_enemy(_create_enemy_data(100, 50))
	enemy.take_damage(10.0) # max(1.0, 10 - 50) = 1
	assert_eq(enemy.current_hp, 99, "Dù giáp cao hơn sát thương, quái vẫn phải mất tối thiểu 1 HP")


func test_armor_debuff_and_penetration_order_and_expiry() -> void:
	var enemy := _create_enemy(_create_enemy_data(200, 40))
	# Giáp gốc 40 -> trừ phẳng 10 còn 30 -> xuyên 50% còn 15 -> dmg = 50 - 15 = 35
	enemy.apply_armor_debuff(10, 5.0)
	enemy.take_damage(50.0, 0.5)
	assert_eq(enemy.current_hp, 165, "Công thức: 50 - ((40 - 10) * 0.5) = 35 dmg -> còn 165 HP")

	# Hết thời gian debuff giáp
	enemy._physics_process(5.1)
	assert_eq(enemy.armor_debuff, 0, "armor_debuff phải về 0 khi hết thời gian")
	enemy.take_damage(50.0, 0.0) # 50 - 40 = 10
	assert_eq(enemy.current_hp, 155, "Sau khi hết trừ giáp, giáp quay lại 40 -> mất 10 HP")


func test_armor_penetration_clamped_between_0_and_1() -> void:
	var enemy := _create_enemy(_create_enemy_data(200, 30))
	# Xuyên giáp > 1.0 phải được kẹp ở 1.0 (giáp hiệu dụng = 0, không bị âm giáp)
	enemy.take_damage(50.0, 1.5)
	assert_eq(enemy.current_hp, 150, "Xuyên giáp 1.5 bị kẹp thành 1.0 -> gây đúng 50 dmg")

	# Xuyên giáp < 0.0 phải được kẹp ở 0.0 (giữ nguyên giáp 30)
	enemy.take_damage(50.0, -0.5)
	assert_eq(enemy.current_hp, 130, "Xuyên giáp -0.5 bị kẹp thành 0.0 -> gây 50 - 30 = 20 dmg")


func test_enemy_dies_emits_gold_and_ignores_further_damage() -> void:
	var enemy := _create_enemy(_create_enemy_data(100, 5, 100.0, 35))
	watch_signals(enemy)

	enemy.take_damage(110.0) # 110 - 5 = 105 >= 100 -> chết
	assert_true(enemy.is_dead, "is_dead phải là true khi HP <= 0")
	assert_signal_emitted_with_parameters(enemy, "died", [35])

	var hp_after_death: int = enemy.current_hp
	enemy.take_damage(50.0)
	assert_eq(enemy.current_hp, hp_after_death, "Quái đã chết không bị trừ máu thêm")
	assert_signal_emit_count(enemy, "died", 1, "Signal died chỉ được phát đúng 1 lần")


func test_enemy_reaches_base_emits_base_damage() -> void:
	var enemy := _create_enemy(_create_enemy_data(100, 0, 100.0, 10, 3))
	watch_signals(enemy)

	enemy.reach_base()
	assert_true(enemy.is_dead, "Quái lọt nhà chính phải chuyển is_dead = true")
	assert_signal_emitted_with_parameters(enemy, "reached_base", [3])


# ==============================================================================
# NHÓM 2: KHIÊN CHẶN ĐÒN, PHÁ GIÁP, BẤT TỬ, ĐỐT MÁU, HỒI MÁU & KHỐNG CHẾ
# ==============================================================================

func test_hit_shield_blocks_hits_and_applies_break_debuffs() -> void:
	var d := _create_enemy_data(500, 20)
	d.has_hit_shield_skill = true
	d.hit_shield = 3
	d.break_shield_duration = 5.0
	d.hit_shield_skill_cd = 20.0
	d.slow_immunity = true

	var enemy := _create_enemy(d)
	assert_true(enemy.is_hit_shield_ready, "Quái có skill khiên phải sẵn sàng ngay khi _ready()")

	# Kích hoạt khiên trong _physics_process
	enemy._physics_process(0.016)
	assert_eq(enemy.hit_shield, 3, "Khiên phải có 3 lớp chặn đòn")
	assert_true(enemy.is_immortal, "Khi đang bật khiên, is_immortal phải là true")

	# 2 đòn đầu trừ khiên, không trừ máu
	enemy.take_damage(100.0)
	enemy.take_damage(100.0)
	assert_eq(enemy.hit_shield, 1, "Sau 2 đòn, khiên còn 1")
	assert_eq(enemy.current_hp, 500, "Đòn đánh vào khiên không được trừ máu")

	# Đòn thứ 3 phá vỡ khiên (vẫn return không trừ máu, nhưng bật debuff vỡ khiên)
	enemy.take_damage(100.0)
	assert_eq(enemy.hit_shield, 0, "Khiên về 0")
	assert_eq(enemy.current_hp, 500, "Đòn phá khiên vẫn bị khiên chặn sát thương máu")
	assert_false(enemy.is_immortal, "Vỡ khiên phải tắt is_immortal")
	assert_almost_eq(enemy.shield_break_vuln, 0.5, 0.001, "Vỡ khiên tăng 50% sát thương nhận vào")
	assert_eq(enemy.armor_debuff, 20, "Vỡ khiên trừ toàn bộ giáp gốc")
	assert_almost_eq(enemy.speed_multiplier, 0.5, 0.001, "Vỡ khiên làm chậm 50% dù có slow_immunity")
	assert_false(enemy.is_slow_immunity, "Vỡ khiên tạm tắt miễn làm chậm")

	# Đòn thứ 4 hưởng đủ trừ giáp về 0 và +50% sát thương: (100 - 0) * 1.5 = 150
	enemy.take_damage(100.0)
	assert_eq(enemy.current_hp, 350, "Đòn sau khi vỡ khiên phải gây 100 * 1.5 = 150 dmg")


func test_shield_break_vuln_resets_when_timer_expires() -> void:
	var d := _create_enemy_data(500, 20)
	d.has_hit_shield_skill = true
	d.hit_shield = 1
	d.break_shield_duration = 5.0
	d.hit_shield_skill_cd = 20.0

	var enemy := _create_enemy(d)
	enemy._physics_process(0.016) # Bật khiên
	enemy.take_damage(10.0)       # Phá khiên -> shield_break_vuln = 0.5, timer = 5.0
	assert_almost_eq(enemy.shield_break_vuln, 0.5, 0.001)

	# Hết 5 giây vỡ khiên
	enemy._physics_process(5.1)
	assert_almost_eq(enemy.shield_break_timer, 0.0, 0.001, "Timer vỡ khiên phải về 0")
	assert_almost_eq(
		enemy.shield_break_vuln,
		0.0,
		0.001,
		"Hết thời gian vỡ khiên thì shield_break_vuln phải trở về 0.0"
	)


func test_hit_armor_break_triggers_vuln_and_zero_armor_on_breaking_hit() -> void:
	var enemy := _create_enemy(_create_enemy_data(1000, 25))
	enemy.apply_hit_armor(5.0)
	assert_eq(enemy.hit_armor, 25, "hit_armor ban đầu phải bằng data.armor (25)")

	# 24 đòn đầu: mỗi đòn gây 40 - 25 = 15 dmg (tổng 360)
	for i in range(24):
		enemy.take_damage(40.0)
	assert_eq(enemy.hit_armor, 1, "Sau 24 đòn, hit_armor còn 1")
	assert_eq(enemy.current_hp, 640, "Máu sau 24 đòn phải là 1000 - 360 = 640")

	# Đòn thứ 25 phá điểm yếu giáp NGAY TRƯỚC bước trừ máu:
	# armor_debuff = 25 -> giáp = 0; armor_break_vuln = 25/100 = 0.25 -> dmg = 40 * 1.25 = 50
	enemy.take_damage(40.0)
	assert_eq(enemy.hit_armor, 0, "hit_armor về 0")
	assert_eq(enemy.current_hp, 590, "Đòn phá giáp phải hưởng ngay +25% vuln & 0 giáp -> 50 dmg")
	assert_almost_eq(enemy.armor_break_vuln, 0.25, 0.001, "armor_break_vuln = armor / 100 = 0.25")
	assert_almost_eq(enemy.speed_multiplier, 0.75, 0.001, "Vỡ giáp làm chậm về 1 - 0.25 = 0.75")
	assert_true(enemy.is_armor_break_immunity, "Phải bật miễn phá giáp trong lúc đang vỡ giáp")

	# Đang miễn phá giáp -> gọi apply_hit_armor không được tạo lại
	enemy.apply_hit_armor(5.0)
	assert_eq(enemy.hit_armor, 0, "Không được gắn hit_armor khi đang is_armor_break_immunity")

	# Hết 5s vỡ giáp -> reset debuff & miễn nhiễm
	enemy._physics_process(5.1)
	assert_almost_eq(enemy.armor_break_vuln, 0.0, 0.001, "armor_break_vuln về 0 sau khi hết giờ")
	assert_false(enemy.is_armor_break_immunity, "Hết miễn phá giáp sau 5s")


func test_hit_armor_ignored_when_enemy_has_zero_armor() -> void:
	var enemy := _create_enemy(_create_enemy_data(200, 0))
	enemy.apply_hit_armor(5.0)
	assert_eq(enemy.hit_armor, 0, "Quái 0 giáp không thể bị gắn hit_armor")


func test_shield_break_and_armor_break_vulnerabilities_multiply() -> void:
	var d := _create_enemy_data(1000, 25)
	d.has_hit_shield_skill = true
	d.hit_shield = 1
	d.break_shield_duration = 5.0
	var enemy := _create_enemy(d)

	enemy._physics_process(0.016) # Bật khiên
	enemy.take_damage(10.0)       # Phá khiên -> shield_break_vuln = 0.5, armor_debuff = 25
	enemy.apply_armor_break_debuff(5.0) # armor_break_vuln = 0.25

	# (80 - 0) * (1 + 0.5) * (1 + 0.25) = 80 * 1.5 * 1.25 = 150
	enemy.take_damage(80.0)
	assert_eq(enemy.current_hp, 850, "2 hệ số cộng dồn sát thương phải nhân với nhau: 80 * 1.5 * 1.25 = 150")


func test_immortal_skill_blocks_direct_and_burn_damage() -> void:
	var d := _create_enemy_data(500, 0)
	d.has_immortal_skill = true
	d.immortal_skill_duration = 2.0
	d.immortal_skill_cd = 10.0
	var enemy := _create_enemy(d)

	assert_false(enemy.is_immortal, "Ban đầu chưa bật bất tử")
	enemy._physics_process(10.0) # Hết cooldown -> is_immortal_ready = true
	enemy._physics_process(0.1)  # Kích hoạt bất tử (timer còn 1.9s)
	assert_true(enemy.is_immortal, "Sau khi hồi chiêu phải kích hoạt is_immortal")

	# Chặn sát thương trực tiếp
	enemy.take_damage(200.0)
	assert_eq(enemy.current_hp, 500, "Trạng thái bất tử phải chặn toàn bộ sát thương trực tiếp")

	# Chặn sát thương đốt máu Tinh Vân
	enemy.apply_nebula_burn(0.06, 3.0)
	enemy._physics_process(0.5) # Nhịp đốt 0.5s khi vẫn còn 1.4s bất tử
	assert_eq(enemy.current_hp, 500, "Trạng thái bất tử phải chặn cả sát thương đốt máu")

	# Hết thời gian bất tử (1.4s còn lại)
	enemy._physics_process(1.5)
	assert_false(enemy.is_immortal, "Hết duration phải hủy trạng thái bất tử")
	enemy.take_damage(100.0)
	assert_eq(enemy.current_hp, 400, "Sau khi hết bất tử phải nhận sát thương bình thường")


func test_nebula_burn_ignores_armor_and_clamps_between_2_and_25() -> void:
	var low_hp := _create_enemy(_create_enemy_data(50, 999))
	var mid_hp := _create_enemy(_create_enemy_data(500, 999))
	var high_hp := _create_enemy(_create_enemy_data(5000, 999))

	low_hp.apply_nebula_burn(0.06, 2.0)  # 50 * 0.06 * 0.5 = 1.5 -> kẹp tối thiểu 2
	mid_hp.apply_nebula_burn(0.06, 2.0)  # 500 * 0.06 * 0.5 = 15
	high_hp.apply_nebula_burn(0.06, 2.0) # 5000 * 0.06 * 0.5 = 150 -> kẹp tối đa 25

	low_hp._physics_process(0.5)
	mid_hp._physics_process(0.5)
	high_hp._physics_process(0.5)

	assert_eq(low_hp.current_hp, 48, "Đốt máu bỏ qua giáp và kẹp tối thiểu 2 dmg/nhịp")
	assert_eq(mid_hp.current_hp, 485, "Đốt máu quái 500 HP ở 6%/s phải trừ 15 HP mỗi 0.5s")
	assert_eq(high_hp.current_hp, 4975, "Đốt máu bỏ qua giáp và kẹp tối đa 25 dmg/nhịp")


func test_self_recovery_ultra_regen_and_heal_reduction() -> void:
	# 1600 * 0.0625 = 100 HP/s (số nhị phân chính xác tuyệt đối, tránh sai số float)
	var enemy := _create_enemy(_create_enemy_data(1600, 0, 100.0, 10, 1, 0.0625))
	enemy.take_damage(800.0)
	assert_eq(enemy.current_hp, 800)

	# Hồi máu thường: +100
	enemy._physics_process(1.0)
	assert_eq(enemy.current_hp, 900, "Tự hồi phục thường phải cộng 100 HP")

	# Siêu hồi phục (+100% -> 200 HP/s)
	enemy.activate_ultra_regeneration(1.0, 3.0)
	enemy._physics_process(1.0)
	assert_eq(enemy.current_hp, 1100, "Siêu hồi phục +100% phải cộng 200 HP")

	# Giảm hồi máu 75% (200 * 0.25 = 50 HP/s)
	enemy.apply_heal_reduction(0.75, 2.0)
	enemy._physics_process(1.0)
	assert_eq(enemy.current_hp, 1150, "Giảm hồi máu 75% khi đang siêu hồi phục phải cộng 50 HP")

	# Không được hồi vượt quá max_hp
	enemy.current_hp = 1580
	enemy.heal_reduction = 0.0
	enemy._physics_process(1.0)
	assert_eq(enemy.current_hp, 1600, "Hồi máu không được vượt quá data.max_hp")


func test_dispel_all_debuff_clears_armor_shield_and_slow() -> void:
	var enemy := _create_enemy(_create_enemy_data(500, 20))
	enemy.apply_armor_debuff(15, 5.0)
	enemy.apply_armor_break_debuff(5.0)
	enemy.shield_break_vuln = 0.5
	enemy.shield_break_timer = 5.0

	enemy.dispel_all_debuff()

	assert_eq(enemy.armor_debuff, 0, "dispel phải xóa armor_debuff")
	assert_almost_eq(enemy.armor_break_vuln, 0.0, 0.001, "dispel phải xóa armor_break_vuln")
	assert_almost_eq(enemy.shield_break_vuln, 0.0, 0.001, "dispel phải xóa shield_break_vuln")
	assert_almost_eq(enemy.speed_multiplier, 1.0, 0.001, "dispel phải khôi phục tốc độ về 1.0")
	assert_almost_eq(enemy.freeze_timer, 0.0, 0.001, "dispel phải xóa freeze_timer")


func test_stun_duration_scales_with_hp_and_grants_stun_immunity() -> void:
	# Với max_hp = 3100: duration = 0.4 + 0.4 / (1 + (3100/3100)^2) = 0.6s
	var boss := _create_enemy(_create_enemy_data(3100, 0))
	boss.apply_freeze(0.01, 5.0)

	assert_almost_eq(boss.speed_multiplier, 0.01, 0.001, "Choáng phải đặt speed_multiplier = 0.01")
	assert_almost_eq(boss.freeze_timer, 0.6, 0.001, "Thời gian choáng quái 3100 HP phải giảm còn 0.6s")
	assert_true(boss.is_stun_immunity, "Sau khi dính choáng phải bật miễn choáng")

	# Làm chậm yếu hơn (0.5 > 0.01) không được ghi đè hiệu ứng mạnh hơn
	boss.apply_freeze(0.5, 4.0)
	assert_almost_eq(boss.speed_multiplier, 0.01, 0.001, "Slow yếu hơn không được ghi đè choáng")


# ==============================================================================
# NHÓM 3: LOGIC THÁP — NÂNG CẤP, CHỌN MỤC TIÊU & CẤU HÌNH ĐẠN THEO CẤP
# ==============================================================================

func test_tower_stats_upgrade_and_sell_values() -> void:
	var tower := _create_tower(_create_tower_data())

	# Level 1
	assert_eq(tower.current_level, 1)
	assert_almost_eq(tower.get_current_damage(), 20.0, 0.001)
	assert_almost_eq(tower.get_current_range(), 150.0, 0.001)
	assert_almost_eq(tower.get_current_attack_speed(), 1.2, 0.001)
	assert_eq(tower.get_upgrade_cost(), 75)
	assert_eq(tower.get_sell_value(), 70)
	assert_false(tower.is_max_level())

	# Level 2 (tổng đầu tư = 100 + 75 = 175)
	tower.upgrade()
	assert_eq(tower.current_level, 2)
	assert_almost_eq(tower.get_current_damage(), 35.0, 0.001)
	assert_almost_eq(tower.get_current_range(), 175.0, 0.001)
	assert_eq(tower.total_invested_gold, 175)
	assert_eq(tower.get_sell_value(), 122)  # int(175 * 0.7) = 122
	assert_eq(tower.get_sell_refund(), 122) # int(175 * 0.7) = 122

	# Level 3 (tổng đầu tư = 175 + 120 = 295)
	tower.upgrade()
	assert_eq(tower.current_level, 3)
	assert_almost_eq(tower.get_current_damage(), 55.0, 0.001)
	assert_true(tower.is_max_level())
	assert_eq(tower.get_upgrade_cost(), 0)
	assert_eq(tower.get_sell_value(), 206)  # int(295 * 0.7) = 206

	# Gọi upgrade khi đã max không tăng vượt cấp
	tower.upgrade()
	assert_eq(tower.current_level, 3)


func test_tower_acquire_target_first_and_strongest() -> void:
	var tower := _create_tower(_create_tower_data())
	var e1 := _create_enemy(_create_enemy_data(300, 5))
	var e2 := _create_enemy(_create_enemy_data(100, 2))
	var e3 := _create_enemy(_create_enemy_data(300, 15)) # Cùng 300 HP với e1 nhưng giáp dày hơn

	e1.progress = 100.0
	e2.progress = 250.0
	e3.progress = 50.0
	tower.targets_in_range = [e1, e2, e3]

	# FIRST: chọn con có progress lớn nhất (e2)
	tower.target_mode = Tower.TargetMode.FIRST
	assert_eq(tower.acquire_target(), e2, "FIRST phải chọn quái đi xa nhất (progress lớn nhất)")

	# STRONGEST: chọn con máu cao nhất, nếu bằng máu chọn giáp cao hơn (e3)
	tower.target_mode = Tower.TargetMode.STRONGEST
	assert_eq(tower.acquire_target(), e3, "STRONGEST phải chọn e3 (300 HP, 15 giáp > 5 giáp)")

	# Bỏ qua quái đã chết
	e3.die()
	assert_eq(tower.acquire_target(), e1, "acquire_target phải loại bỏ quái đã chết")


func test_tower_acquire_target_armored_priority_for_archer_lv3() -> void:
	var tower := _create_tower(_create_tower_data("tower_archer"))
	tower.current_level = 3
	tower.target_mode = Tower.TargetMode.ARMORED

	var e_low_armor := _create_enemy(_create_enemy_data(200, 5))
	var e_high_armor := _create_enemy(_create_enemy_data(200, 30))
	var e_hit_armor := _create_enemy(_create_enemy_data(200, 10))
	var e_shield := _create_enemy(_create_enemy_data(200, 10))

	e_hit_armor.hit_armor = 3
	e_shield.hit_shield = 2

	# Ưu tiên 1: Có hit_shield > 0
	tower.targets_in_range = [e_low_armor, e_high_armor, e_hit_armor, e_shield]
	assert_eq(tower.acquire_target(), e_shield, "ARMORED ưu tiên 1: quái đang có hit_shield")

	# Ưu tiên 2: Không có khiên -> chọn quái có hit_armor > 0
	tower.targets_in_range = [e_low_armor, e_high_armor, e_hit_armor]
	assert_eq(tower.acquire_target(), e_hit_armor, "ARMORED ưu tiên 2: quái đang có hit_armor")

	# Ưu tiên 3 (Cung Lv3): Không có khiên/hit_armor -> chọn quái có giáp gốc cao nhất
	tower.targets_in_range = [e_low_armor, e_high_armor]
	assert_eq(tower.acquire_target(), e_high_armor, "Cung Lv3 ARMORED ưu tiên 3: giáp gốc cao nhất")


func test_tower_secondary_target_picks_nearest_other_or_primary() -> void:
	var tower := _create_tower(_create_tower_data("tower_archer"))
	var e_primary := _create_enemy(_create_enemy_data(100, 0), Vector2(0, 0))
	var e_far := _create_enemy(_create_enemy_data(100, 0), Vector2(200, 0))
	var e_near := _create_enemy(_create_enemy_data(100, 0), Vector2(40, 0))

	tower.targets_in_range = [e_primary]
	assert_eq(tower._get_secondary_target(e_primary), e_primary, "Chỉ có 1 quái thì bắn bồi vào chính nó")

	tower.targets_in_range = [e_primary, e_far, e_near]
	assert_eq(tower._get_secondary_target(e_primary), e_near, "Phải chọn quái phụ gần mục tiêu chính nhất")


func test_wizard_tower_shoot_sets_orb_stats_per_level() -> void:
	var wiz_data := _create_tower_data("tower_wizard", [30.0, 50.0, 80.0], [180.0, 200.0, 220.0], [1.0, 1.0, 1.0])
	var tower := _create_tower(wiz_data)
	var enemy := _create_enemy(_create_enemy_data(1000, 20), Vector2(100, 0))
	tower.current_target = enemy

	# Level 1: xuyên 50% giáp, không nổ lan, không đốt
	tower.shoot()
	var orb1 := _get_newest_spawned_projectile()
	assert_not_null(orb1)
	orb1.set_physics_process(false)
	assert_almost_eq(orb1.damage, 30.0, 0.001)
	assert_almost_eq(orb1.armor_penetration, 0.5, 0.001)
	assert_almost_eq(orb1.magic_splash_radius, 0.0, 0.001)
	assert_false(orb1.applies_nebula_burn)
	assert_almost_eq(tower.attack_cooldown, 1.0, 0.001)
	orb1.free()

	# Level 2: xuyên 100%, nổ lan 75px (50%), +6% max HP cap = dmg * 3
	tower.upgrade()
	tower.shoot()
	var orb2 := _get_newest_spawned_projectile()
	assert_not_null(orb2)
	orb2.set_physics_process(false)
	assert_almost_eq(orb2.damage, 50.0, 0.001)
	assert_almost_eq(orb2.armor_penetration, 1.0, 0.001)
	assert_almost_eq(orb2.magic_splash_radius, 75.0, 0.001)
	assert_almost_eq(orb2.magic_splash_ratio, 0.5, 0.001)
	assert_almost_eq(orb2.percent_hp_dmg_bonus, 0.06, 0.001)
	assert_almost_eq(orb2.cap_percent_hp_dmg_bonus, 150.0, 0.001)
	assert_false(orb2.applies_nebula_burn)
	orb2.free()

	# Level 3: xuyên 100%, nổ lan 95px (65%), đốt Tinh Vân, +8% max HP cap = dmg * 4
	tower.upgrade()
	tower.shoot()
	var orb3 := _get_newest_spawned_projectile()
	assert_not_null(orb3)
	orb3.set_physics_process(false)
	assert_almost_eq(orb3.damage, 80.0, 0.001)
	assert_almost_eq(orb3.armor_penetration, 1.0, 0.001)
	assert_almost_eq(orb3.magic_splash_radius, 95.0, 0.001)
	assert_almost_eq(orb3.magic_splash_ratio, 0.65, 0.001)
	assert_almost_eq(orb3.percent_hp_dmg_bonus, 0.08, 0.001)
	assert_almost_eq(orb3.cap_percent_hp_dmg_bonus, 320.0, 0.001)
	assert_true(orb3.applies_nebula_burn)
	orb3.free()


# ==============================================================================
# NHÓM 4: LOGIC ĐẠN & KỸ NĂNG — CUNG THỦ, PHÁP SƯ, DOANH TRẠI (KIẾM KHÍ)
# ==============================================================================

func test_archer_projectile_normal_and_crit_damage() -> void:
	var enemy := _create_enemy(_create_enemy_data(200, 10))

	# Đạn thường: 30 - 10 = 20 dmg
	var arrow_normal := _create_projectile(30.0)
	arrow_normal.is_crit = false
	arrow_normal.hit_target(enemy)
	assert_eq(enemy.current_hp, 180, "Đạn cung thường phải gây 30 - 10 = 20 dmg")

	# Đạn chí mạng (x2 trước khi trừ giáp): (30 * 2) - 10 = 50 dmg
	var arrow_crit := _create_projectile(30.0)
	arrow_crit.is_crit = true
	arrow_crit.hit_target(enemy)
	assert_eq(enemy.current_hp, 130, "Đạn chí mạng phải nhân đôi sát thương trước khi trừ giáp: 60 - 10 = 50 dmg")


func test_archer_lv3_projectile_applies_and_breaks_hit_armor() -> void:
	var enemy := _create_enemy(_create_enemy_data(1000, 25))

	# 24 mũi tên đầu: mũi 1 tạo hit_armor=25 rồi giảm còn 24; mỗi mũi gây 40 - 25 = 15 dmg
	for i in range(24):
		var arrow := _create_projectile(40.0)
		arrow.apply_hit_armor = true
		arrow.hit_target(enemy)
	assert_eq(enemy.hit_armor, 1, "Sau 24 mũi tên Cung Lv3, hit_armor còn 1")
	assert_eq(enemy.current_hp, 640, "Máu sau 24 mũi tên phải là 1000 - 360 = 640")

	# Mũi tên thứ 25 phá điểm yếu giáp -> 0 giáp & +25% vuln -> 40 * 1.25 = 50 dmg
	var break_arrow := _create_projectile(40.0)
	break_arrow.apply_hit_armor = true
	break_arrow.hit_target(enemy)
	assert_eq(enemy.current_hp, 590, "Mũi tên phá vỡ điểm yếu giáp phải gây 50 dmg")
	assert_true(enemy.is_armor_break_immunity, "Quái phải nhận miễn phá giáp sau khi vỡ giáp")


func test_wizard_lv1_orb_penetrates_50_percent_armor_without_splash() -> void:
	var main_enemy := _create_enemy(_create_enemy_data(300, 40), Vector2(0, 0))
	var nearby_enemy := _create_enemy(_create_enemy_data(300, 40), Vector2(30, 0))

	var orb := _create_projectile(60.0)
	orb.is_wizard_magic = true
	orb.wizard_level = 1
	orb.armor_penetration = 0.5
	orb.magic_splash_radius = 0.0
	orb.hit_target(main_enemy)

	# Giáp hiệu dụng = 40 * 0.5 = 20 -> dmg = 60 - 20 = 40
	assert_eq(main_enemy.current_hp, 260, "Pháp Sư Lv1 xuyên 50% giáp -> gây 40 dmg")
	assert_eq(nearby_enemy.current_hp, 300, "Pháp Sư Lv1 không được gây sát thương lan")


func test_wizard_lv2_orb_true_damage_percent_hp_cap_and_splash() -> void:
	var boss := _create_enemy(_create_enemy_data(10000, 50), Vector2(0, 0))
	var near_enemy := _create_enemy(_create_enemy_data(1000, 50), Vector2(50, 0))  # Trong bán kính 75
	var far_enemy := _create_enemy(_create_enemy_data(1000, 50), Vector2(100, 0))  # Ngoài bán kính 75

	var orb := _create_projectile(50.0)
	orb.is_wizard_magic = true
	orb.wizard_level = 2
	orb.armor_penetration = 1.0
	orb.magic_splash_radius = 75.0
	orb.magic_splash_ratio = 0.5
	orb.percent_hp_dmg_bonus = 0.06
	orb.cap_percent_hp_dmg_bonus = 150.0
	orb.hit_target(boss)

	# Boss: 10000 * 0.06 = 600 -> kẹp cap 150 -> tổng 50 + 150 = 200 true dmg
	assert_eq(boss.current_hp, 9800, "Sát thương % Max HP lên Boss phải bị giới hạn bởi cap (150)")
	# Near: 1000 * 0.06 = 60 -> (50 + 60) * 0.5 = 55 true dmg
	assert_eq(near_enemy.current_hp, 945, "Quái trong vùng nổ lan 75px nhận 50% tổng dmg = 55")
	# Far: không dính
	assert_eq(far_enemy.current_hp, 1000, "Quái ngoài bán kính 75px không bị dính nổ lan")


func test_wizard_lv3_orb_nebula_burn_and_max_3_chain_targets() -> void:
	var main_enemy := _create_enemy(_create_enemy_data(1000, 30), Vector2(0, 0))
	var secondaries: Array[Enemy] = [
		_create_enemy(_create_enemy_data(1000, 30), Vector2(20, 0)),
		_create_enemy(_create_enemy_data(1000, 30), Vector2(30, 0)),
		_create_enemy(_create_enemy_data(1000, 30), Vector2(40, 0)),
		_create_enemy(_create_enemy_data(1000, 30), Vector2(50, 0))
	]

	var orb := _create_projectile(80.0)
	orb.is_wizard_magic = true
	orb.wizard_level = 3
	orb.armor_penetration = 1.0
	orb.magic_splash_radius = 95.0
	orb.magic_splash_ratio = 0.65
	orb.applies_nebula_burn = true
	orb.percent_hp_dmg_bonus = 0.08
	orb.cap_percent_hp_dmg_bonus = 320.0
	orb.hit_target(main_enemy)

	# Mục tiêu chính: 80 + (1000 * 0.08) = 160 true dmg + đốt 6%/s trong 3.5s
	assert_eq(main_enemy.current_hp, 840, "Mục tiêu chính nhận 80 + 80 = 160 sát thương chuẩn")
	assert_almost_eq(main_enemy.burn_percent_per_sec, 0.06, 0.001, "Mục tiêu chính dính đốt 6%/s")
	assert_almost_eq(main_enemy.burn_timer, 3.5, 0.001, "Mục tiêu chính bị đốt trong 3.5s")

	# Cả 4 quái phụ đều dính nổ lan: (80 + 80) * 0.65 = 104 true dmg
	# Nhưng chỉ tối đa 3 quái phụ bị giật sét và dính đốt 3%/s trong 2.5s
	var burned_secondary_count: int = 0
	for other in secondaries:
		assert_eq(other.current_hp, 896, "Quái phụ trong bán kính 95px nhận 104 sát thương nổ lan")
		if other.burn_timer > 0.0:
			burned_secondary_count += 1
			assert_almost_eq(other.burn_percent_per_sec, 0.03, 0.001)
			assert_almost_eq(other.burn_timer, 2.5, 0.001)
	assert_eq(burned_secondary_count, 3, "Pháp Sư Lv3 chỉ giật sét đốt máu tối đa 3 mục tiêu phụ")


func test_barrack_sword_slash_lv1_aoe_target_cap_and_slow() -> void:
	var main_target := _create_enemy(_create_enemy_data(200, 5), Vector2(0, 0))
	var others: Array[Enemy] = [
		_create_enemy(_create_enemy_data(200, 5), Vector2(30, 0)),
		_create_enemy(_create_enemy_data(200, 5), Vector2(40, 0)),
		_create_enemy(_create_enemy_data(200, 5), Vector2(50, 0))
	]
	var far_enemy := _create_enemy(_create_enemy_data(200, 5), Vector2(200, 0))

	# Kiếm khí tự chạy _execute_sword_slash_aoe() ngay khi add_child vào SceneTree
	var slash := Projectile.new()
	slash.is_sword_slash = true
	slash.slash_level = 1
	slash.damage = 25.0 # 25 - 5 giáp = 20 dmg
	slash.target = main_target
	slash.max_slash_targets = 3
	slash.slash_radius = 115.0
	slash.global_position = Vector2.ZERO
	add_child_autofree(slash)

	# Mục tiêu chính chắc chắn trúng chém & làm chậm 75% trong 1.2s
	assert_eq(main_target.current_hp, 180)
	assert_almost_eq(main_target.speed_multiplier, 0.75, 0.001)
	assert_almost_eq(main_target.freeze_timer, 1.2, 0.001)

	# Tổng số quái trúng chém bị giới hạn ở max_slash_targets = 3 (1 chính + 2 phụ)
	var hit_other_count: int = 0
	for e in others:
		if e.current_hp == 180:
			hit_other_count += 1
	assert_eq(hit_other_count, 2, "Kiếm khí Lv1 chém tối đa 3 mục tiêu (1 chính + 2 phụ)")
	assert_eq(far_enemy.current_hp, 200, "Quái ngoài bán kính 115px không bị dính kiếm khí")


func test_barrack_sword_slash_lv3_applies_heal_reduction_and_stun() -> void:
	var enemy := _create_enemy(_create_enemy_data(3100, 10), Vector2(0, 0))

	var slash := Projectile.new()
	slash.is_sword_slash = true
	slash.slash_level = 3
	slash.damage = 60.0 # 60 - 10 = 50 dmg
	slash.target = enemy
	slash.max_slash_targets = 6
	slash.slash_radius = 130.0
	slash.global_position = Vector2.ZERO
	add_child_autofree(slash)

	assert_eq(enemy.current_hp, 3050, "Kiếm khí Lv3 gây 60 - 10 = 50 sát thương")
	assert_almost_eq(enemy.heal_reduction, 0.8, 0.001, "Kiếm khí Lv3 phải áp dụng giảm 80% hồi máu")
	assert_almost_eq(enemy.heal_reduction_timer, 2.0, 0.001, "Giảm hồi máu duy trì 2s")
	assert_almost_eq(enemy.speed_multiplier, 0.01, 0.001, "Kiếm khí Lv3 phải làm choáng mục tiêu")
	assert_almost_eq(enemy.freeze_timer, 0.6, 0.001, "Thời gian choáng quái 3100 HP phải là 0.6s")
	assert_true(enemy.is_stun_immunity, "Choáng phải kích hoạt miễn choáng sau đó")
