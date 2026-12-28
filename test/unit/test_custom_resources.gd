extends GutTest

## Phần 1A: Unit Test bao phủ 6 file Custom Resources
## - enemy_data.gd (EnemyData)
## - tower_data.gd (TowerData)
## - sub_wave_data.gd (SubWaveData)
## - wave_data.gd (WaveData)
## - level_data.gd (LevelData)
## - process_data.gd (ProcessData)


# ==============================================================================
# NHÓM 1: ENEMY DATA (enemy_data.gd)
# ==============================================================================

func test_enemy_data_default_base_stats() -> void:
	var ed := EnemyData.new()

	assert_eq(ed.enemy_id, "", "enemy_id mặc định phải là chuỗi rỗng")
	assert_eq(ed.enemy_name, "", "enemy_name mặc định phải là chuỗi rỗng")
	assert_null(ed.sprite_texture, "sprite_texture mặc định phải là null")
	assert_eq(ed.max_hp, 100, "max_hp mặc định phải là 100")
	assert_eq(ed.armor, 0, "armor mặc định phải là 0")
	assert_almost_eq(ed.move_speed, 50.0, 0.0001, "move_speed mặc định phải là 50.0")
	assert_eq(ed.reward_gold, 10, "reward_gold mặc định phải là 10")
	assert_eq(ed.base_damage, 1, "base_damage mặc định phải là 1")
	assert_almost_eq(ed.base_regen_percent, 0.01, 0.0001, "base_regen_percent mặc định phải là 0.01")
	assert_false(ed.stun_immunity, "stun_immunity mặc định phải là false")
	assert_false(ed.slow_immunity, "slow_immunity mặc định phải là false")


func test_enemy_data_default_skill_configs() -> void:
	var ed := EnemyData.new()

	# Skill khiên miễn thương theo đòn đánh
	assert_false(ed.has_hit_shield_skill, "has_hit_shield_skill mặc định phải là false")
	assert_eq(ed.hit_shield, 10, "hit_shield mặc định phải là 10")
	assert_almost_eq(ed.break_shield_duration, 5.0, 0.0001, "break_shield_duration mặc định phải là 5.0")
	assert_almost_eq(ed.hit_shield_skill_cd, 20.0, 0.0001, "hit_shield_skill_cd mặc định phải là 20.0")

	# Skill bất tử
	assert_false(ed.has_immortal_skill, "has_immortal_skill mặc định phải là false")
	assert_almost_eq(ed.immortal_skill_duration, 2.0, 0.0001, "immortal_skill_duration mặc định phải là 2.0")
	assert_almost_eq(ed.immortal_skill_cd, 10.0, 0.0001, "immortal_skill_cd mặc định phải là 10.0")

	# Skill nghỉ ngơi
	assert_false(ed.has_rest_skill, "has_rest_skill mặc định phải là false")
	assert_almost_eq(ed.rest_skill_duration, 5.0, 0.0001, "rest_skill_duration mặc định phải là 5.0")
	assert_almost_eq(ed.rest_skill_cd, 30.0, 0.0001, "rest_skill_cd mặc định phải là 30.0")


func test_enemy_data_custom_assignment() -> void:
	var ed := EnemyData.new()
	ed.enemy_id = "boss_titan"
	ed.enemy_name = "Titan Hộ Vệ"
	ed.max_hp = 2000
	ed.armor = 25
	ed.move_speed = 35.5
	ed.reward_gold = 150
	ed.base_damage = 5
	ed.base_regen_percent = 0.05
	ed.stun_immunity = true
	ed.slow_immunity = true
	ed.has_hit_shield_skill = true
	ed.hit_shield = 15
	ed.break_shield_duration = 4.0
	ed.hit_shield_skill_cd = 18.0
	ed.has_immortal_skill = true
	ed.immortal_skill_duration = 3.0
	ed.immortal_skill_cd = 25.0
	ed.has_rest_skill = true
	ed.rest_skill_duration = 6.0
	ed.rest_skill_cd = 40.0

	assert_eq(ed.enemy_id, "boss_titan")
	assert_eq(ed.enemy_name, "Titan Hộ Vệ")
	assert_eq(ed.max_hp, 2000)
	assert_eq(ed.armor, 25)
	assert_almost_eq(ed.move_speed, 35.5, 0.0001)
	assert_eq(ed.reward_gold, 150)
	assert_eq(ed.base_damage, 5)
	assert_almost_eq(ed.base_regen_percent, 0.05, 0.0001)
	assert_true(ed.stun_immunity)
	assert_true(ed.slow_immunity)
	assert_true(ed.has_hit_shield_skill)
	assert_eq(ed.hit_shield, 15)
	assert_true(ed.has_immortal_skill)
	assert_almost_eq(ed.immortal_skill_duration, 3.0, 0.0001)
	assert_true(ed.has_rest_skill)
	assert_almost_eq(ed.rest_skill_cd, 40.0, 0.0001)


# ==============================================================================
# NHÓM 2: TOWER DATA (tower_data.gd)
# ==============================================================================

func test_tower_data_default_values() -> void:
	var td := TowerData.new()

	assert_eq(td.tower_id, "")
	assert_eq(td.tower_name, "")
	assert_eq(td.max_level, 3)
	assert_eq(td.cost, 100)
	assert_eq(td.sprites.size(), 0)
	assert_eq(td.unit_sprites.size(), 0)
	assert_null(td.projectile_scene)

	var expected_dmg: Array[float] = [20.0, 35.0, 55.0]
	var expected_range: Array[float] = [150.0, 175.0, 200.0]
	var expected_speed: Array[float] = [1.2, 1.4, 1.6]
	var expected_upgrade: Array[int] = [75, 120]
	var expected_desc: Array[String] = ["", "", ""]

	assert_eq(td.base_damage, expected_dmg)
	assert_eq(td.attack_range, expected_range)
	assert_eq(td.attack_speed, expected_speed)
	assert_eq(td.upgrade_cost, expected_upgrade)
	assert_eq(td.description, expected_desc)


func test_tower_data_arrays_match_max_level_and_isolated() -> void:
	var td_1 := TowerData.new()
	var td_2 := TowerData.new()

	assert_eq(td_1.base_damage.size(), td_1.max_level, "base_damage phải đủ số phần tử theo max_level")
	assert_eq(td_1.attack_range.size(), td_1.max_level, "attack_range phải đủ số phần tử theo max_level")
	assert_eq(td_1.attack_speed.size(), td_1.max_level, "attack_speed phải đủ số phần tử theo max_level")
	assert_eq(td_1.description.size(), td_1.max_level, "description phải đủ số phần tử theo max_level")
	assert_eq(td_1.upgrade_cost.size(), td_1.max_level - 1, "upgrade_cost phải có max_level - 1 phần tử")

	# Kiểm tra tính độc lập bộ nhớ giữa 2 instance
	td_1.base_damage[0] = 999.0
	td_1.upgrade_cost[0] = 500
	td_1.description[0] = "Tháp nâng cấp thử nghiệm"

	assert_almost_eq(td_2.base_damage[0], 20.0, 0.0001, "Sửa td_1 không được ảnh hưởng tới td_2")
	assert_eq(td_2.upgrade_cost[0], 75, "Sửa upgrade_cost của td_1 không được ảnh hưởng tới td_2")
	assert_eq(td_2.description[0], "", "Sửa description của td_1 không được ảnh hưởng tới td_2")


# ==============================================================================
# NHÓM 3: SUB-WAVE, WAVE & LEVEL DATA (sub_wave_data.gd, wave_data.gd, level_data.gd)
# ==============================================================================

func test_sub_wave_data_default_values() -> void:
	var sw := SubWaveData.new()

	assert_null(sw.enemy_data, "enemy_data mặc định phải là null")
	assert_eq(sw.path_spawn_index, 0, "path_spawn_index mặc định phải là 0")
	assert_eq(sw.enemy_count, 5, "enemy_count mặc định phải là 5")
	assert_almost_eq(sw.delay_spawn_start_wave, 0.0, 0.0001, "delay_spawn_start_wave mặc định phải là 0.0")
	assert_almost_eq(sw.spawn_interval, 1.0, 0.0001, "spawn_interval mặc định phải là 1.0")
	assert_almost_eq(sw.delay_after_subwave, 2.0, 0.0001, "delay_after_subwave mặc định phải là 2.0")


func test_wave_data_default_values() -> void:
	var wd := WaveData.new()

	assert_eq(wd.wave_index, 1, "wave_index mặc định phải là 1")
	assert_eq(wd.sub_waves.size(), 0, "sub_waves mặc định phải rỗng")


func test_level_data_default_values() -> void:
	var ld := LevelData.new()

	assert_eq(ld.level_id, 1, "level_id mặc định phải là 1")
	assert_eq(ld.level_name, "Rừng Khởi Nguyên", "level_name mặc định phải là 'Rừng Khởi Nguyên'")
	assert_eq(ld.starting_gold, 250, "starting_gold mặc định phải là 250")
	assert_eq(ld.starting_base_hp, 10, "starting_base_hp mặc định phải là 10")
	assert_eq(ld.wave_configuration.size(), 0, "wave_configuration mặc định phải rỗng")


func test_level_wave_subwave_enemy_hierarchy() -> void:
	var scout := EnemyData.new()
	scout.enemy_id = "scout"
	scout.max_hp = 80

	var tank := EnemyData.new()
	tank.enemy_id = "tank"
	tank.max_hp = 400

	var sw_path_0 := SubWaveData.new()
	sw_path_0.enemy_data = scout
	sw_path_0.path_spawn_index = 0
	sw_path_0.enemy_count = 6
	sw_path_0.delay_spawn_start_wave = 0.5
	sw_path_0.spawn_interval = 0.8
	sw_path_0.delay_after_subwave = 1.5

	var sw_path_1 := SubWaveData.new()
	sw_path_1.enemy_data = tank
	sw_path_1.path_spawn_index = 1
	sw_path_1.enemy_count = 2
	sw_path_1.delay_spawn_start_wave = 3.0
	sw_path_1.spawn_interval = 2.0
	sw_path_1.delay_after_subwave = 0.0

	var wave_1 := WaveData.new()
	wave_1.wave_index = 1
	wave_1.sub_waves = [sw_path_0, sw_path_1]

	var level := LevelData.new()
	level.level_id = 2
	level.level_name = "Hẻm Núi Đá"
	level.starting_gold = 350
	level.starting_base_hp = 15
	level.wave_configuration = [wave_1]

	assert_eq(level.wave_configuration.size(), 1)
	assert_eq(level.wave_configuration[0].wave_index, 1)
	assert_eq(level.wave_configuration[0].sub_waves.size(), 2)
	assert_eq(level.wave_configuration[0].sub_waves[0].enemy_data.enemy_id, "scout")
	assert_eq(level.wave_configuration[0].sub_waves[0].path_spawn_index, 0)
	assert_eq(level.wave_configuration[0].sub_waves[1].enemy_data.enemy_id, "tank")
	assert_eq(level.wave_configuration[0].sub_waves[1].path_spawn_index, 1)
	assert_almost_eq(level.wave_configuration[0].sub_waves[1].delay_spawn_start_wave, 3.0, 0.0001)


# ==============================================================================
# NHÓM 4: PROCESS DATA (process_data.gd)
# ==============================================================================

func test_process_data_default_values() -> void:
	var pd := ProcessData.new()
	var expected_levels: Array[int] = [1]

	assert_eq(pd.unlocked_levels, expected_levels, "Mặc định phải mở khóa màn [1]")
	assert_eq(pd.level_stars, {"1": 0}, "Mặc định level_stars phải là {'1': 0}")


func test_process_data_to_dict_structure() -> void:
	var pd := ProcessData.new()
	pd.unlocked_levels = [1, 2]
	pd.level_stars = {"1": 3, "2": 1}

	var result: Dictionary = pd.to_dict()
	var expected_levels: Array[int] = [1, 2]

	assert_has(result, "unlocked_levels")
	assert_has(result, "level_stars")
	assert_eq(result["unlocked_levels"], expected_levels)
	assert_eq(result["level_stars"], {"1": 3, "2": 1})


func test_process_data_from_dict_valid_data() -> void:
	var pd := ProcessData.new()
	pd.from_dict({
		"unlocked_levels": [1, 2, 3],
		"level_stars": {"1": 3, "2": 2, "3": 0}
	})

	var expected_levels: Array[int] = [1, 2, 3]
	assert_eq(pd.unlocked_levels, expected_levels)
	assert_eq(pd.level_stars, {"1": 3, "2": 2, "3": 0})


func test_process_data_from_dict_deduplicates_and_casts_floats() -> void:
	var pd := ProcessData.new()
	# Mô phỏng dữ liệu parse từ JSON (JSON trong Godot parse số thành float) có trùng lặp
	pd.from_dict({
		"unlocked_levels": [1.0, 2.0, 2.0, 3.0, 1.0],
		"level_stars": {"1": 2.0, "2": 3.0}
	})

	var expected_levels: Array[int] = [1, 2, 3]
	assert_eq(pd.unlocked_levels, expected_levels, "Phải loại trùng lặp và ép kiểu về int")
	assert_eq(typeof(pd.level_stars["1"]), TYPE_INT, "Số sao phải được ép về kiểu int")
	assert_eq(pd.level_stars["1"], 2)
	assert_eq(pd.level_stars["2"], 3)


func test_process_data_from_dict_empty_unlocked_levels_fallback() -> void:
	var pd := ProcessData.new()
	pd.unlocked_levels = [1, 2]

	pd.from_dict({"unlocked_levels": []})

	var expected_levels: Array[int] = [1]
	assert_eq(pd.unlocked_levels, expected_levels, "Khi unlocked_levels rỗng phải tự khôi phục [1]")


func test_process_data_from_dict_clamps_stars_between_0_and_3() -> void:
	var pd := ProcessData.new()
	pd.from_dict({
		"unlocked_levels": [1, 2, 3, 4],
		"level_stars": {"1": -5, "2": 0, "3": 2, "4": 99}
	})

	assert_eq(pd.level_stars["1"], 0, "Số sao âm phải được kẹp về 0")
	assert_eq(pd.level_stars["2"], 0)
	assert_eq(pd.level_stars["3"], 2)
	assert_eq(pd.level_stars["4"], 3, "Số sao lớn hơn 3 phải được kẹp về 3")


func test_process_data_from_dict_converts_non_string_star_keys() -> void:
	var pd := ProcessData.new()
	pd.from_dict({
		"level_stars": {1: 3, 2: 1}
	})

	assert_has(pd.level_stars, "1", "Key số nguyên 1 phải được đổi thành chuỗi '1'")
	assert_has(pd.level_stars, "2", "Key số nguyên 2 phải được đổi thành chuỗi '2'")
	assert_eq(pd.level_stars["1"], 3)
	assert_eq(pd.level_stars["2"], 1)


func test_process_data_from_dict_ignores_invalid_types() -> void:
	var pd := ProcessData.new()
	pd.unlocked_levels = [1, 2]
	pd.level_stars = {"1": 3}

	pd.from_dict({
		"unlocked_levels": "sai_kieu_du_lieu",
		"level_stars": [1, 2, 3]
	})

	var expected_levels: Array[int] = [1, 2]
	assert_eq(pd.unlocked_levels, expected_levels, "Phải giữ nguyên unlocked_levels cũ khi dữ liệu sai kiểu")
	assert_eq(pd.level_stars, {"1": 3}, "Phải giữ nguyên level_stars cũ khi dữ liệu sai kiểu")


func test_process_data_from_dict_empty_dict_and_empty_state_guard() -> void:
	var pd := ProcessData.new()
	pd.unlocked_levels.clear()

	pd.from_dict({})

	var expected_levels: Array[int] = [1]
	assert_eq(pd.unlocked_levels, expected_levels, "Dù data rỗng nhưng unlocked_levels đang trống vẫn phải tự thêm màn 1")
	assert_eq(pd.level_stars, {"1": 0}, "level_stars phải giữ nguyên khi data không có khóa level_stars")


func test_process_data_json_round_trip() -> void:
	var original := ProcessData.new()
	original.unlocked_levels = [1, 2, 3]
	original.level_stars = {"1": 3, "2": 2, "3": 1}

	var json_str: String = JSON.stringify(original.to_dict())
	var parsed: Variant = JSON.parse_string(json_str)
	assert_true(parsed is Dictionary, "JSON.parse_string phải trả về Dictionary hợp lệ")

	var restored := ProcessData.new()
	restored.from_dict(parsed)

	assert_eq(restored.unlocked_levels, original.unlocked_levels)
	assert_eq(restored.level_stars, original.level_stars)
