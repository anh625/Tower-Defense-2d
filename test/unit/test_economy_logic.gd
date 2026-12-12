extends GutTest

## Unit Test độc lập kiểm thử trực tiếp:
## - Kinh tế (Vàng, mua/nâng cấp/bán tháp hoàn 70%, thưởng diệt quái, gọi wave sớm)
## - Điều kiện Thắng / Thua
## - Công thức tính Sao
## Không sửa đổi code gốc của Level, Tower, LevelData, TowerData.

var _level: Level
var _level_data: LevelData
var _spawn_timer: Timer

var _tower: Tower
var _tower_data: TowerData

var _backup_save: Dictionary = {}


func before_each() -> void:
	# 1. Sao lưu tiến trình SaveManager để các case test Chiến thắng không ghi đè file save thật
	if SaveManager.current_process:
		_backup_save = SaveManager.current_process.to_dict().duplicate(true)

	# 2. Tạo LevelData thật (dùng level_id = 1 để khớp AudioManager.play_bgm("battle_1"))
	_level_data = LevelData.new()
	_level_data.level_id = 1
	_level_data.level_name = "Test Level 1"
	_level_data.starting_gold = 250
	_level_data.starting_base_hp = 20

	var wave_1 := WaveData.new()
	var wave_2 := WaveData.new()
	_level_data.wave_configuration = [wave_1, wave_2]

	# 3. Khởi tạo Level thật kèm 4 node con tối thiểu mà _ready() & initialize_level() yêu cầu
	_level = Level.new()
	_level.level_data = _level_data

	var enemy_path := Path2D.new()
	enemy_path.name = "EnemyPath"
	_level.add_child(enemy_path)

	_spawn_timer = Timer.new()
	_spawn_timer.name = "SpawnTimer"
	_spawn_timer.one_shot = true
	_spawn_timer.add_to_group("spawn_timers")
	_level.add_child(_spawn_timer)

	var wave_countdown_timer := Timer.new()
	wave_countdown_timer.name = "WaveCountdownTimer"
	wave_countdown_timer.one_shot = true
	_level.add_child(wave_countdown_timer)

	var early_wave_btn := Button.new()
	early_wave_btn.name = "EarlyWaveBtn"
	_level.add_child(early_wave_btn)

	add_child_autofree(_level)

	# 4. Tạo TowerData & Tower thật kèm 4 node con tối thiểu để _ready() chạy trọn vẹn
	_tower_data = TowerData.new()
	_tower_data.tower_id = "tower_archer"
	_tower_data.tower_name = "Tháp Cung"
	_tower_data.max_level = 3
	_tower_data.cost = 100
	_tower_data.upgrade_cost = [75, 120]
	_tower_data.base_damage = [20.0, 35.0, 55.0]
	_tower_data.attack_range = [150.0, 175.0, 200.0]
	_tower_data.attack_speed = [1.2, 1.4, 1.6]

	_tower = Tower.new()
	_tower.data = _tower_data

	var range_area := Area2D.new()
	range_area.name = "RangeArea"
	var range_collision := CollisionShape2D.new()
	range_collision.name = "CollisionShape2D"
	range_collision.shape = CircleShape2D.new()
	range_area.add_child(range_collision)
	_tower.add_child(range_area)

	var sprite := Sprite2D.new()
	sprite.name = "Sprite2D"
	_tower.add_child(sprite)

	var muzzle := Marker2D.new()
	muzzle.name = "MuzzleMarker"
	_tower.add_child(muzzle)

	add_child_autofree(_tower)


func after_each() -> void:
	# Dọn group & timer ngay để không ảnh hưởng bài test kế tiếp
	if is_instance_valid(_spawn_timer):
		_spawn_timer.stop()
		_spawn_timer.remove_from_group("spawn_timers")

	if is_instance_valid(_level) and is_instance_valid(_level.wave_countdown_timer):
		_level.wave_countdown_timer.stop()

	get_tree().paused = false

	# Khôi phục dữ liệu SaveManager về trạng thái ban đầu
	if not _backup_save.is_empty() and SaveManager.current_process:
		SaveManager.current_process.from_dict(_backup_save)
		SaveManager.save_to_local()


# ==============================================================================
# NHÓM 1: KHỞI TẠO & KINH TẾ VÀNG TRONG LEVEL
# ==============================================================================

func test_initialize_level_sets_starting_resources() -> void:
	assert_eq(_level.current_golds, 250, "Vàng khởi đầu phải khớp starting_gold = 250")
	assert_eq(_level.current_hp, 20, "Máu nhà chính phải khớp starting_base_hp = 20")
	assert_eq(_level.current_wave, 0, "Wave ban đầu phải là 0")
	assert_eq(_level.alive_enemies_count, 0, "Số quái sống ban đầu phải là 0")
	assert_false(_level.is_game_over, "Trạng thái ban đầu không được là Game Over")
	assert_eq(_level.early_wave_btn.text, "Bắt đầu", "Nút gọi wave ban đầu phải hiển thị 'Bắt đầu'")


func test_can_afford_boundary_values() -> void:
	assert_true(_level.can_afford(100), "250G phải đủ mua vật phẩm giá 100G")
	assert_true(_level.can_afford(250), "250G phải đủ mua vật phẩm đúng giá 250G")
	assert_false(_level.can_afford(251), "250G không đủ mua vật phẩm giá 251G")


func test_spend_gold_success_deducts_and_emits_signal() -> void:
	watch_signals(_level)

	assert_true(_level.spend_gold(100), "spend_gold(100) phải thành công khi có 250G")
	assert_eq(_level.current_golds, 150, "Số vàng sau khi trừ 100G phải còn 150G")
	assert_signal_emitted_with_parameters(_level, "gold_changed", [150])

	assert_true(_level.spend_gold(150), "spend_gold(150) phải thành công khi còn đúng 150G")
	assert_eq(_level.current_golds, 0, "Số vàng sau khi chi hết phải về 0")
	assert_signal_emitted_with_parameters(_level, "gold_changed", [0])
	assert_signal_emit_count(_level, "gold_changed", 2)


func test_spend_gold_rejected_when_insufficient() -> void:
	watch_signals(_level)

	var ok: bool = _level.spend_gold(300)

	assert_false(ok, "spend_gold(300) phải trả về false khi chỉ có 250G")
	assert_eq(_level.current_golds, 250, "Số vàng phải giữ nguyên 250G khi giao dịch thất bại")
	assert_signal_not_emitted(_level, "gold_changed")


func test_add_gold_increases_balance_and_emits_signal() -> void:
	watch_signals(_level)

	_level.add_gold(65)

	assert_eq(_level.current_golds, 315, "Cộng 65G vào 250G phải ra 315G")
	assert_signal_emitted_with_parameters(_level, "gold_changed", [315])


func test_on_enemy_died_adds_gold_and_decreases_alive_count() -> void:
	# Giả lập đang ở Wave 1 và vẫn đang spawn quái (paths_spawned_count = 0 < 1)
	_level.current_wave = 1
	_level.paths_spawned_count = 0
	_level.alive_enemies_count = 3
	watch_signals(_level)

	_level._on_enemy_died(35)

	assert_eq(_level.current_golds, 285, "Diệt quái thưởng 35G -> vàng tăng từ 250 lên 285")
	assert_eq(_level.alive_enemies_count, 2, "Số quái sống phải giảm từ 3 xuống 2")
	assert_signal_emitted_with_parameters(_level, "gold_changed", [285])
	assert_signal_emitted_with_parameters(_level, "alive_enemies_changed", [2])
	assert_false(_level.is_game_over, "Chưa thể kết thúc trận khi vẫn còn quái sống")


func test_call_wave_early_grants_bonus_from_param_and_stops_countdown() -> void:
	_level.current_wave = 1
	_level.paths_spawned_count = 1
	_level.alive_enemies_count = 1 # Giữ > 0 để start_wave(2) không kích hoạt thắng ngay
	_level.early_wave_btn.visible = true
	_level.wave_countdown_timer.start(10.0)
	watch_signals(_level)

	# time_left = max(20.0, 10.0) = 20.0 -> early_bonus = int(20.0 / 2) = 10G
	_level.call_wave_early(0.01, 20.0)

	assert_eq(_level.current_golds, 260, "Gọi wave sớm với 20s dư phải cộng +10G (250 -> 260)")
	assert_false(_level.early_wave_btn.visible, "Nút gọi wave sớm phải ẩn sau khi bấm")
	assert_true(_level.wave_countdown_timer.is_stopped(), "WaveCountdownTimer phải dừng lại")
	assert_signal_emitted_with_parameters(_level, "gold_changed", [260])

	# Chờ timer 0.01s nội bộ trong call_wave_early hoàn tất sạch trước khi after_each() giải phóng node
	await wait_seconds(0.05)
	assert_eq(_level.current_wave, 2, "Sau time_delay, màn chơi phải chuyển sang Wave 2")


func test_call_wave_early_uses_countdown_timer_time_left() -> void:
	_level.current_wave = 1
	_level.paths_spawned_count = 1
	_level.alive_enemies_count = 1
	# Dùng 21.0s để dù trôi vài ms thì int(time_left / 2) vẫn chắc chắn là 10
	_level.wave_countdown_timer.start(21.0)
	watch_signals(_level)

	_level.call_wave_early(0.01, 0.0)

	assert_eq(_level.current_golds, 260, "Gọi sớm khi Timer còn ~21s phải cộng +10G")
	assert_signal_emitted_with_parameters(_level, "gold_changed", [260])

	await wait_seconds(0.05)


func test_call_wave_early_blocked_when_spawning_or_on_final_wave() -> void:
	watch_signals(_level)

	# Trường hợp 1: Wave hiện tại chưa sinh xong quái (paths_spawned_count < enemy_paths.size())
	_level.current_wave = 1
	_level.paths_spawned_count = 0
	_level.call_wave_early(0.01, 20.0)
	assert_eq(_level.current_golds, 250, "Không được cộng vàng khi wave hiện tại chưa sinh xong")

	# Trường hợp 2: Đã ở wave cuối cùng (current_wave >= wave_configuration.size())
	_level.current_wave = 2
	_level.paths_spawned_count = 1
	_level.call_wave_early(0.01, 20.0)
	assert_eq(_level.current_golds, 250, "Không được cộng vàng khi đã ở wave cuối cùng")
	assert_signal_not_emitted(_level, "gold_changed")


# ==============================================================================
# NHÓM 2: KINH TẾ THÁP TRONG TOWER & CHU TRÌNH MUA - NÂNG CẤP - BÁN
# ==============================================================================

func test_tower_initial_economy_and_upgrade_costs() -> void:
	assert_eq(_tower.current_level, 1, "Tháp mới xây phải ở cấp 1")
	assert_eq(_tower.total_invested_gold, 100, "Vốn đầu tư ban đầu phải bằng data.cost = 100")
	assert_false(_tower.is_max_level(), "Tháp Lv.1/3 chưa đạt cấp tối đa")
	assert_eq(_tower.get_upgrade_cost(), 75, "Chi phí nâng cấp Lv.1 -> Lv.2 phải là 75G")
	assert_eq(_tower.get_sell_refund(), 70, "get_sell_refund() ở Lv.1 phải hoàn 70% của 100G = 70G")
	assert_eq(_tower.get_sell_value(), 70, "get_sell_value() ở Lv.1 phải hoàn 70% của 100G = 70G")


func test_tower_upgrade_progression_and_sell_refund_70_percent() -> void:
	# Nâng lên Lv.2: vốn = 100 + 75 = 175 -> hoàn 70% = int(122.5) = 122
	_tower.upgrade()
	assert_eq(_tower.current_level, 2)
	assert_eq(_tower.total_invested_gold, 175)
	assert_false(_tower.is_max_level())
	assert_eq(_tower.get_upgrade_cost(), 120, "Chi phí nâng cấp Lv.2 -> Lv.3 phải là 120G")
	assert_eq(_tower.get_sell_refund(), 122, "Hoàn 70% của 175G phải là 122G")
	assert_eq(_tower.get_sell_value(), 122)

	# Nâng lên Lv.3 (Max): vốn = 175 + 120 = 295 -> hoàn 70% = int(206.5) = 206
	_tower.upgrade()
	assert_eq(_tower.current_level, 3)
	assert_eq(_tower.total_invested_gold, 295)
	assert_true(_tower.is_max_level(), "Tháp Lv.3/3 phải đạt cấp tối đa")
	assert_eq(_tower.get_upgrade_cost(), 0, "Đã max cấp thì get_upgrade_cost() phải trả về 0")
	assert_eq(_tower.get_sell_refund(), 206, "Hoàn 70% của 295G phải là 206G")
	assert_eq(_tower.get_sell_value(), 206)

	# Gọi upgrade() thêm khi đã max cấp -> không được thay đổi trạng thái
	_tower.upgrade()
	assert_eq(_tower.current_level, 3, "Không được vượt quá max_level")
	assert_eq(_tower.total_invested_gold, 295, "Vốn đầu tư không được thay đổi khi đã max cấp")


func test_full_tower_economy_cycle_buy_upgrade_sell() -> void:
	# 1. Mua tháp giá 100G: 250 -> 150
	assert_true(_level.spend_gold(_tower_data.cost))
	assert_eq(_level.current_golds, 150)

	# 2. Nâng cấp lên Lv.2 giá 75G: 150 -> 75
	var lv2_cost: int = _tower.get_upgrade_cost()
	assert_true(_level.spend_gold(lv2_cost))
	_tower.upgrade()
	assert_eq(_level.current_golds, 75)

	# 3. Thử nâng lên Lv.3 giá 120G khi chỉ còn 75G -> phải bị từ chối
	var lv3_cost: int = _tower.get_upgrade_cost()
	assert_false(_level.spend_gold(lv3_cost), "Không đủ vàng để lên Lv.3")
	assert_eq(_tower.current_level, 2, "Cấp tháp vẫn giữ nguyên ở Lv.2")
	assert_eq(_level.current_golds, 75)

	# 4. Bán tháp Lv.2 (hoàn 122G): 75 + 122 = 197
	_level.add_gold(_tower.get_sell_refund())
	assert_eq(_level.current_golds, 197, "Số dư sau khi bán tháp Lv.2 phải là 197G")


# ==============================================================================
# NHÓM 3: ĐIỀU KIỆN THẮNG / THUA TRONG LEVEL
# ==============================================================================

func test_enemy_reached_base_reduces_hp_without_defeat_when_hp_positive() -> void:
	_level.current_wave = 1
	_level.paths_spawned_count = 0
	_level.alive_enemies_count = 2
	watch_signals(_level)

	_level._on_enemy_reached_base(5)

	assert_eq(_level.current_hp, 15, "Máu nhà chính giảm từ 20 xuống 15")
	assert_eq(_level.alive_enemies_count, 1, "Số quái sống phải giảm từ 2 xuống 1")
	assert_false(_level.is_game_over, "Còn 15 HP thì chưa Thua")
	assert_signal_emitted_with_parameters(_level, "base_hp_changed", [15])
	assert_signal_not_emitted(_level, "game_lost")


func test_defeat_when_base_hp_reaches_zero_and_clamps_hp() -> void:
	_level.current_wave = 1
	_level.paths_spawned_count = 0
	_level.alive_enemies_count = 2
	_spawn_timer.start(10.0)
	_level.wave_countdown_timer.start(10.0)
	watch_signals(_level)

	# Đòn 1: 20 - 15 = 5 HP (chưa thua)
	_level._on_enemy_reached_base(15)
	assert_eq(_level.current_hp, 5)
	assert_false(_level.is_game_over)

	# Đòn 2: 5 - 10 -> kẹp về 0 HP (không âm) và kích hoạt Thất bại
	_level._on_enemy_reached_base(10)
	assert_eq(_level.current_hp, 0, "Máu nhà chính phải được kẹp ở 0, không được âm")
	assert_true(_level.is_game_over, "Cờ is_game_over phải bật true khi HP <= 0")
	assert_true(_spawn_timer.is_stopped(), "SpawnTimer phải dừng khi Thất bại")
	assert_true(_level.wave_countdown_timer.is_stopped(), "WaveCountdownTimer phải dừng khi Thất bại")
	assert_signal_emitted(_level, "game_lost")
	assert_signal_not_emitted(_level, "game_won")


func test_defeat_cannot_trigger_twice_or_turn_into_victory() -> void:
	_level.current_wave = 2
	_level.paths_spawned_count = 1
	_level.alive_enemies_count = 1
	watch_signals(_level)

	_level._on_enemy_reached_base(20) # Thua lần 1
	_level._on_enemy_reached_base(5)  # Quái khác lọt thêm sau khi đã thua
	_level._on_level_victory()        # Thử gọi thắng sau khi đã thua

	assert_signal_emit_count(_level, "game_lost", 1, "Tín hiệu game_lost chỉ được phát đúng 1 lần")
	assert_signal_not_emitted(_level, "game_won")


func test_victory_not_triggered_while_final_wave_still_spawning() -> void:
	# Wave 2/2 (wave cuối) nhưng paths_spawned_count = 0 (chưa sinh xong)
	_level.current_wave = 2
	_level.paths_spawned_count = 0
	_level.alive_enemies_count = 1
	watch_signals(_level)

	_level._on_enemy_died(15)

	assert_eq(_level.alive_enemies_count, 0)
	assert_false(_level.is_game_over, "Không được thắng khi wave cuối vẫn chưa sinh xong quái")
	assert_signal_not_emitted(_level, "game_won")


func test_victory_not_triggered_when_final_wave_still_has_alive_enemies() -> void:
	# Wave 2/2 đã sinh xong nhưng vẫn còn 2 quái sống
	_level.current_wave = 2
	_level.paths_spawned_count = 1
	_level.alive_enemies_count = 2
	watch_signals(_level)

	_level._on_enemy_died(15)

	assert_eq(_level.alive_enemies_count, 1)
	assert_false(_level.is_game_over, "Không được thắng khi vẫn còn 1 quái sống trên bản đồ")
	assert_signal_not_emitted(_level, "game_won")


func test_victory_triggered_when_final_wave_cleared_by_killing_last_enemy() -> void:
	_level.current_wave = 2
	_level.paths_spawned_count = 1
	_level.alive_enemies_count = 1
	_spawn_timer.start(10.0)
	_level.wave_countdown_timer.start(10.0)
	watch_signals(_level)

	_level._on_enemy_died(25)

	assert_eq(_level.current_golds, 275, "Phải cộng vàng thưởng của con quái cuối cùng")
	assert_eq(_level.alive_enemies_count, 0)
	assert_true(_level.is_game_over, "Dọn sạch quái wave cuối phải bật is_game_over = true")
	assert_true(_spawn_timer.is_stopped(), "SpawnTimer phải dừng khi Chiến thắng")
	assert_true(_level.wave_countdown_timer.is_stopped(), "WaveCountdownTimer phải dừng khi Chiến thắng")
	assert_signal_emit_count(_level, "game_won", 1)
	assert_signal_not_emitted(_level, "game_lost")


func test_victory_triggered_when_last_enemy_reaches_base_but_base_survives() -> void:
	_level.current_wave = 2
	_level.paths_spawned_count = 1
	_level.alive_enemies_count = 1
	_level.current_hp = 10
	watch_signals(_level)

	# Quái cuối chạm nhà gây 3 sát thương -> nhà vẫn còn 7 HP > 0 và hết sạch quái -> Thắng
	_level._on_enemy_reached_base(3)

	assert_eq(_level.current_hp, 7)
	assert_eq(_level.alive_enemies_count, 0)
	assert_true(_level.is_game_over)
	assert_signal_emit_count(_level, "game_won", 1)
	assert_signal_not_emitted(_level, "game_lost")


func test_defeat_takes_priority_when_last_enemy_destroys_base() -> void:
	_level.current_wave = 2
	_level.paths_spawned_count = 1
	_level.alive_enemies_count = 1
	_level.current_hp = 2
	watch_signals(_level)

	# Quái cuối đánh sập nhà chính (2 - 5 -> 0 HP) -> phải Thua, không được Thắng
	_level._on_enemy_reached_base(5)

	assert_eq(_level.current_hp, 0)
	assert_true(_level.is_game_over)
	assert_signal_emit_count(_level, "game_lost", 1)
	assert_signal_not_emitted(_level, "game_won")


func test_victory_cannot_trigger_twice() -> void:
	watch_signals(_level)

	_level._on_level_victory()
	_level._on_level_victory()

	assert_signal_emit_count(_level, "game_won", 1, "Tín hiệu game_won chỉ được phát đúng 1 lần")


# ==============================================================================
# NHÓM 4: CÔNG THỨC TÍNH SAO TRONG LEVEL
# ==============================================================================

func test_calculate_stars_all_hp_thresholds() -> void:
	# starting_base_hp = 20
	_level.current_hp = 20
	assert_eq(_level.calculate_stars(), 3, "100% HP (20/20) phải đạt 3 sao")

	_level.current_hp = 19
	assert_eq(_level.calculate_stars(), 2, "95% HP (19/20) phải đạt 2 sao")

	_level.current_hp = 10
	assert_eq(_level.calculate_stars(), 2, "Đúng 50% HP (10/20) phải đạt 2 sao")

	_level.current_hp = 9
	assert_eq(_level.calculate_stars(), 1, "45% HP (9/20 < 50%) phải đạt 1 sao")

	_level.current_hp = 1
	assert_eq(_level.calculate_stars(), 1, "5% HP (1/20) phải đạt 1 sao")


func test_calculate_stars_fallback_when_level_data_invalid() -> void:
	_level_data.starting_base_hp = 0
	assert_eq(_level.calculate_stars(), 1, "Khi starting_base_hp <= 0 phải trả về mặc định 1 sao")

	_level.level_data = null
	assert_eq(_level.calculate_stars(), 1, "Khi level_data == null phải trả về mặc định 1 sao")
