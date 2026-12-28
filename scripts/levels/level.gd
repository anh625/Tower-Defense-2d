class_name Level
extends Node2D

## Tín hiệu thông báo tiến trình cho UI/HUD 
signal wave_changed(current_wave: int, total_waves: int)
signal alive_enemies_changed(count: int)
signal gold_changed(current_gold: int)
signal base_hp_changed(current_hp: int)
signal game_won
signal game_lost

## Dữ liệu cấu hình của màn chơi (.tres)
@export var level_data: LevelData
## Scene quái vật cơ bản dùng để instantiate (enemy_base.tscn đã làm ở Bước 1)
@export var enemy_base_scene: PackedScene

## Các biến trạng thái của màn chơi theo Class Diagram
var current_wave: int = 0
var alive_enemies_count: int = 0
var current_hp: int = 20
var current_golds: int = 250
var is_fisrt_start_wave_countdown_in_wave: bool = true

##Quản lý nơi quái xuất hiện
var enemy_paths: Array[Path2D] = []
var spawn_timers: Array[Timer] = []

## Quản lý quá trình spawn nội bộ theo SubWaveData
var current_wave_data: WaveData = null #Data wave hiện tại
var sub_waves_paths = []
var current_sub_waves_index_paths: Array[int] = [] #Chỉ số sub_wave hiện tại của mỗi đường
var current_sub_wave_paths: Array[SubWaveData] = [] #Data sub_wave hiện tại của mỗi đường
#var current_sub_wave: SubWaveData = null
#var enemies_remaining_to_spawn: int = 0
var enemies_remaining_to_spawn_paths: Array[int] = []
#var is_wave_in_progress: bool = false
var paths_spawned_count: int = INT8_MAX


#Thời gian còn lại trước khi bắt đầu wave mới
#var time_left_next_wave: float = 0

# Thêm biến cờ để tránh kích hoạt Thắng/Thua 2 lần cùng lúc
var is_game_over: bool = false

## Tham chiếu Node con
@onready var enemy_path: Path2D = find_child("EnemyPath", true, false) as Path2D
#@onready var spawn_timer: Timer = find_child("SpawnTimer", true, false) as Timer
@onready var wave_countdown_timer: Timer = find_child("WaveCountdownTimer", true, false) as Timer
@onready var hp_label: Label = find_child("HpLabel", true, false) as Label
@onready var gold_label: Label = find_child("GoldLabel", true, false) as Label
@onready var wave_label: Label = find_child("WaveLabel", true, false) as Label
@onready var enemy_label: Label = find_child("EnemyLabel", true, false) as Label
@onready var early_wave_btn: Button = find_child("EarlyWaveBtn", true, false) as Button

@onready var result_popup: Control = find_child("ResultPopup", true, false) as Control
@onready var title_label: Label = find_child("TitleLabel", true, false) as Label
@onready var stars_label: Label = find_child("StarsLabel", true, false) as Label
@onready var restart_btn: Button = find_child("RestartBtn", true, false) as Button
@onready var next_level_btn: Button = find_child("NextLevelBtn", true, false) as Button
@onready var menu_btn: Button = find_child("MenuBtn", true, false) as Button

# Nút icon trên màn hình
@onready var pause_btn: BaseButton = find_child("Pause", true, false) as BaseButton
@onready var setting_btn: BaseButton = find_child("Setting", true, false) as BaseButton

# Các node thuộc PausePopup (SCRUM-67)
@onready var pause_popup: Control = find_child("PausePopup", true, false) as Control
@onready var resume_btn: Button = find_child("ResumeBtn", true, false) as Button
@onready var pause_restart_btn: Button = find_child("PauseRestartBtn", true, false) as Button
@onready var pause_menu_btn: Button = find_child("PauseMenuBtn", true, false) as Button

# Các node thuộc SettingsPopup (SCRUM-68)
@onready var settings_popup: Control = find_child("SettingsPopup", true, false) as Control
@onready var master_slider: HSlider = find_child("MasterSlider", true, false) as HSlider
@onready var bgm_slider: HSlider = find_child("BgmSlider", true, false) as HSlider
@onready var sfx_slider: HSlider = find_child("SfxSlider", true, false) as HSlider
@onready var close_settings_btn: Button = find_child("CloseSettingsBtn", true, false) as Button

@export var star_filled_tex: Texture2D = preload("res://assets/ui/star_filled.png")
@export var star_empty_tex: Texture2D = preload("res://assets/ui/star_empty.png")

@onready var stars_box: HBoxContainer = find_child("StarsBox", true, false) as HBoxContainer
func _ready() -> void:
	#Lấy danh sách đường đi của quái
	enemy_paths.clear()
	for child in get_children():
		if child is Path2D:
			enemy_paths.append(child)
	if enemy_paths.is_empty() and enemy_path:
		enemy_paths.append(enemy_path)
	
	#Lấy danh sách bộ đếm thời gian quái xuất hiện
	spawn_timers.clear()
	for node in get_tree().get_nodes_in_group("spawn_timers"):
		if node is Timer:
			#node.process_mode = Node.PROCESS_MODE_PAUSABLE
			spawn_timers.append(node as Timer)
	
	if enemy_paths.size() != spawn_timers.size():
		push_error("enemy_paths.size() != spawn_timers.size() in group('spawn_timers')")
	
	# Kết nối sự kiện của các Timer
	for i in range(spawn_timers.size()):
		spawn_timers[i].timeout.connect(_on_spawn_timer_timeout.bind(i))
	
	#wave_countdown_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	wave_countdown_timer.timeout.connect(_on_wave_countdown_timeout)
	
	# Kết nối nút Gọi Wave Sớm (nếu có)
	if early_wave_btn:
		early_wave_btn.pressed.connect(call_wave_early)
		
	# Tự động cập nhật chữ trên HUD mỗi khi phát tín hiệu
	gold_changed.connect(_on_gold_changed_ui)
	base_hp_changed.connect(_on_base_hp_changed_ui)
	wave_changed.connect(_on_wave_changed_ui)
	alive_enemies_changed.connect(_on_enemy_changed_ui)
	
	if level_data:
		initialize_level(level_data)
	
	if result_popup:
		result_popup.visible = false
		restart_btn.pressed.connect(_on_restart_pressed)
		next_level_btn.pressed.connect(_on_next_level_pressed)
		menu_btn.pressed.connect(_on_menu_pressed)
		
	# Kết nối nút mở bảng Pause và Settings
	if pause_btn:
		pause_btn.process_mode = Node.PROCESS_MODE_ALWAYS
		pause_btn.pressed.connect(_on_pause_btn_pressed)
	if setting_btn:
		setting_btn.process_mode = Node.PROCESS_MODE_ALWAYS
		setting_btn.pressed.connect(_on_setting_btn_pressed)
		
	# Thiết lập PausePopup
	if pause_popup:
		pause_popup.visible = false
		if resume_btn:
			resume_btn.pressed.connect(_on_resume_pressed)
		if pause_restart_btn:
			pause_restart_btn.pressed.connect(_on_restart_pressed)
		if pause_menu_btn:
			pause_menu_btn.pressed.connect(_on_menu_pressed)
			
	# Thiết lập SettingsPopup và đồng bộ thanh trượt âm lượng
	if settings_popup:
		settings_popup.visible = false
		_init_audio_sliders()
		if close_settings_btn:
			close_settings_btn.pressed.connect(_on_close_settings_pressed)
	
	if level_data: # Kiểm tra level_data != null trước khi đọc level_id
		AudioManager.play_bgm("battle_%d" % level_data.level_id) # Phát nhạc nền an toàn theo màn


## Khởi tạo trạng thái ban đầu của màn chơi
func initialize_level(data: LevelData) -> void:
	level_data = data
	if enemy_base_scene:
		ObjectPool.prewarm_enemies(enemy_base_scene, 30)
	current_hp = data.starting_base_hp
	#$HpLabel.text = "HP: " + str(current_hp)
	
	current_golds = data.starting_gold
	#$GoldLabel.text = "Gold: " + str(current_golds)
	
	current_wave = 0
	#$WaveLabel.text = "Wave: " + str(current_wave + 1)
	
	gold_changed.emit(current_golds)
	base_hp_changed.emit(current_hp)	
	wave_changed.emit(0, data.wave_configuration.size())
	alive_enemies_changed.emit(0)
	
	# Bắt đầu đếm ngược 3 giây trước đợt quái đầu tiên
	#start_wave_countdown(3.0)
	
	early_wave_btn.text = "Bắt đầu"


## Bắt đầu đếm ngược giữa các Wave
func start_wave_countdown(delay: float = 5.0) -> void:
	wave_countdown_timer.start(delay)
	print("Đang đếm ngược vào Wave tiếp theo: ", delay, "s")


## Hết giờ đếm ngược -> Tự động kích hoạt Wave
func _on_wave_countdown_timeout() -> void:
	start_wave(current_wave + 1)


## Người chơi chủ động gọi đợt quái sớm (Call Wave Early)
func call_wave_early(time_delay: float = 1, time_left_next_wave: float = 0) -> void:
	if not level_data or \
	current_wave >= level_data.wave_configuration.size() or \
	paths_spawned_count < enemy_paths.size():
		return
		
	early_wave_btn.visible = false
	
	# Tính thưởng vàng gọi sớm dựa vào thời gian còn lại của Timer
	var time_left: float = maxf(time_left_next_wave, wave_countdown_timer.time_left)
	var early_bonus: int = int(time_left/2) # Ví dụ: mỗi 2 giây dư được +1 vàng
	current_golds += early_bonus
	
	#$GoldLabel.text = "Gold: " + str(current_golds)
	gold_changed.emit(current_golds)
	wave_countdown_timer.stop()
	
	get_tree().create_timer(time_delay).timeout.connect(func():
		if is_instance_valid(self) and not is_game_over: # Chỉ gọi wave kế tiếp khi Level còn tồn tại và chưa kết thúc trận
			start_wave(current_wave + 1) # Kích hoạt wave kế tiếp an toàn
	)

## Bắt đầu một Wave cụ thể
func start_wave(index: int) -> void:
	if not level_data or level_data.wave_configuration.is_empty():
		push_error("Level: Thiếu wave_configuration trong LevelData!")
		return
		
	if index > level_data.wave_configuration.size():
		return
	
	early_wave_btn.visible = false
	early_wave_btn.text = "Gọi Wave Sớm"
	is_fisrt_start_wave_countdown_in_wave = true
	current_wave = index
	#is_wave_in_progress = true
	current_wave_data = level_data.wave_configuration[current_wave - 1]
	
	wave_changed.emit(current_wave, level_data.wave_configuration.size())
	print("=== BẮT ĐẦU WAVE ", current_wave, " ===")
	AudioManager.play_sfx("wave_start")
	
	# Kích hoạt chu trình sinh quái
	spawn_wave_routine(current_wave_data)


## Khởi động chu trình duyệt qua các SubWaveData trong WaveData
func spawn_wave_routine(wave: WaveData) -> void:
	if not wave or wave.sub_waves.is_empty():
		push_warning("[Level] Wave ", current_wave, " không có SubWaveData nào!")
		paths_spawned_count = enemy_paths.size()
		_check_wave_completion()
		return
	
	
	paths_spawned_count = 0
	sub_waves_paths.clear()
	current_sub_waves_index_paths.clear()
	current_sub_wave_paths.clear()
	enemies_remaining_to_spawn_paths.clear()
	
	for i in range(enemy_paths.size()):
		sub_waves_paths.append([])
		current_sub_waves_index_paths.append(0)
		current_sub_wave_paths.append(null)
		enemies_remaining_to_spawn_paths.append(0)
	
	for sub_wave in wave.sub_waves:
		var i = clampi(sub_wave.path_spawn_index, 0, enemy_paths.size() - 1)
		sub_waves_paths[i].append(sub_wave)
		
	for i in range(enemy_paths.size()):
		if sub_waves_paths[i].is_empty():
			paths_spawned_count += 1
			continue
		_start_sub_wave(i, current_sub_waves_index_paths[i])

## Bắt đầu một tốp quái con (SubWave) theo chỉ số
func _start_sub_wave(path_inx:int, sub_idx: int) -> void:
	if sub_idx >= sub_waves_paths[path_inx].size():
		paths_spawned_count = paths_spawned_count + 1
		enemies_remaining_to_spawn_paths[path_inx] = 0
		spawn_timers[path_inx].stop()
		_check_wave_completion()
		return
		
	current_sub_wave_paths[path_inx] = sub_waves_paths[path_inx][sub_idx]
	
	# Nếu tốp quái bị rỗng hoặc số lượng <= 0 thì bỏ qua sang tốp kế tiếp
	if not current_sub_wave_paths[path_inx] or current_sub_wave_paths[path_inx].enemy_count <= 0:
		current_sub_waves_index_paths[path_inx] += 1
		_start_sub_wave(path_inx, current_sub_waves_index_paths[path_inx])
		return
		
	enemies_remaining_to_spawn_paths[path_inx] = current_sub_wave_paths[path_inx].enemy_count
	get_tree().create_timer(current_sub_wave_paths[path_inx].delay_spawn_start_wave, false).timeout.connect(func():
			if is_instance_valid(self) and not is_game_over: # Chặn sinh thêm quái khi màn chơi đã Thắng/Thua
				_spawn_next_enemy_in_wave(path_inx)
	)

## Sinh từng con quái trong SubWave hiện tại và hẹn giờ cho nhịp tiếp theo
func _spawn_next_enemy_in_wave(path_inx:int) -> void:
	if enemies_remaining_to_spawn_paths[path_inx] > 0:
		spawn_single_enemy(current_sub_wave_paths[path_inx])
		enemies_remaining_to_spawn_paths[path_inx] -= 1
		
		if enemies_remaining_to_spawn_paths[path_inx] > 0:
			# Còn quái trong cùng tốp -> Chờ theo spawn_interval
			spawn_timers[path_inx].start(max(0.05, current_sub_wave_paths[path_inx].spawn_interval))
		else:
			# Đã sinh xong con cuối cùng của tốp hiện tại
			if current_sub_waves_index_paths[path_inx] + 1 < sub_waves_paths[path_inx].size():
				# Còn tốp tiếp theo -> Chờ theo delay_after_subwave
				var delay: float = max(0.05, current_sub_wave_paths[path_inx].delay_after_subwave)
				spawn_timers[path_inx].start(delay)
			else:
				# Đã sinh hết tốp cuối cùng của Wave
				paths_spawned_count += 1
				spawn_timers[path_inx].stop()
				_check_wave_completion()



## Sự kiện khi SpawnTimer đếm ngược xong
func _on_spawn_timer_timeout(path_inx: int = 0) -> void:
	if enemies_remaining_to_spawn_paths[path_inx] > 0:
		_spawn_next_enemy_in_wave(path_inx)
	else:
		# Hết thời gian nghỉ delay_after_subwave -> Chuyển sang SubWave kế tiếp
		current_sub_waves_index_paths[path_inx] += 1
		_start_sub_wave(path_inx, current_sub_waves_index_paths[path_inx])


#### Khởi tạo 1 thực thể quái vật từ SubWaveData và đưa vào Path2D
func spawn_single_enemy(sub_wave: SubWaveData) -> void:
	if not enemy_base_scene:
		push_error("[Level] Chưa gán enemy_base_scene vào Node Level trên Inspector!")
		return
	if enemy_paths.is_empty():
		push_error("[Level] Không tìm thấy Path2D nào trong màn chơi!")
		return
	if not sub_wave or not sub_wave.enemy_data:
		push_error("[Level] SubWaveData chưa được gán EnemyData (.tres)!")
		return

	var path_idx: int = clampi(sub_wave.path_spawn_index, 0, enemy_paths.size() - 1)
	var target_path: Path2D = enemy_paths[path_idx]

	# Kiểm tra Curve2D TRƯỚC khi rút quái khỏi Pool để tránh lỗi C++ curve.cpp:973
	if not target_path.curve or target_path.curve.point_count < 2 or target_path.curve.get_baked_length() <= 0.0:
		push_error("[Level] Lỗi đường đi tại node '%s' (path_spawn_index = %d): Curve rỗng hoặc dưới 2 điểm!" % [target_path.name, path_idx])
		return

	if target_path.curve.get_point_position(0).is_equal_approx(target_path.curve.get_point_position(1)):
		push_error("[Level] Node '%s' (path_spawn_index = %d) bị trùng 2 điểm đầu tiên tại tọa độ %s!" % [target_path.name, path_idx, target_path.curve.get_point_position(0)])
		return

	# Lấy quái từ ObjectPool (hàm đã tự add_child vào target_path)
	var enemy_instance: Enemy = ObjectPool.get_enemy(enemy_base_scene, target_path)
	if not enemy_instance:
		return

	# Kích hoạt, nạp EnemyData mới và reset sạch mọi trạng thái cũ
	enemy_instance.activate(sub_wave.enemy_data)

	# BẮT BUỘC kiểm tra is_connected để không bị cộng vàng / trừ bộ đếm 2 lần ở wave sau
	if not enemy_instance.died.is_connected(_on_enemy_died):
		enemy_instance.died.connect(_on_enemy_died)
	if not enemy_instance.reached_base.is_connected(_on_enemy_reached_base):
		enemy_instance.reached_base.connect(_on_enemy_reached_base)

	alive_enemies_count += 1
	alive_enemies_changed.emit(alive_enemies_count)


## Xử lý khi quái bị Tháp/Đạn tiêu diệt
func _on_enemy_died(gold: int) -> void:
	add_gold(gold)
	_check_enemy_cleared()


## Xử lý khi quái đi hết đường lọt vào Nhà chính
func _on_enemy_reached_base(damage: int) -> void:
	current_hp = max(0, current_hp - damage)
	base_hp_changed.emit(current_hp)
	print("Nhà chính bị tấn công! HP còn lại: ", current_hp)
	
	if current_hp <= 0:
		_on_base_hp_depleted()
	else:
		_check_enemy_cleared()


## Giảm biến đếm quái sống khi quái chết hoặc vào nhà chính
func _check_enemy_cleared() -> void:
	alive_enemies_count -= 1
	alive_enemies_changed.emit(alive_enemies_count)
	_check_wave_completion()

## Kiểm tra điều kiện hoàn thành toàn bộ Wave
func _check_wave_completion() -> void:
	if paths_spawned_count >= enemy_paths.size():
		#print("wave_countdown_timer: " + str(wave_countdown_timer.time_left))
		
		if current_wave < level_data.wave_configuration.size():
			if wave_countdown_timer.time_left<=0 and is_fisrt_start_wave_countdown_in_wave:
				start_wave_countdown(60.0)
				#print("wave_countdown_timer:" + str(wave_countdown_timer.time_left))
				early_wave_btn.visible = true
				is_fisrt_start_wave_countdown_in_wave = false
			
			if alive_enemies_count <= 0:
				print("Đã dọn sạch Wave ", current_wave)
				early_wave_btn.visible = false
				is_fisrt_start_wave_countdown_in_wave = true
				
				var time_countdown  = minf(wave_countdown_timer.time_left, 1)
				call_wave_early(time_countdown, wave_countdown_timer.time_left)
				
		elif alive_enemies_count <= 0:
				_on_level_victory()
		
## Hoàn thành một đợt quái
func _completed_wave() -> void:
	print("Đã dọn sạch Wave ", current_wave)
	
	if current_wave < level_data.wave_configuration.size():
		# Chưa phải wave cuối -> Đếm ngược sang wave kế
		start_wave_countdown(5.0)
	else:
		# Đã vượt qua Wave cuối cùng
		_on_level_victory()


## Xử lý khi Thắng màn
func _on_level_victory() -> void:
	if is_game_over:
		return
	is_game_over = true
	
	for spawn_timer in spawn_timers:
		spawn_timer.stop()
	
	wave_countdown_timer.stop()
	
	var stars: int = calculate_stars()
	print(">>> CHIẾN THẮNG! Số sao đạt được: ", stars, " <<<")
	AudioManager.play_sfx("victory", true)
	# Lưu số sao đạt được và mở khóa màn chơi tiếp theo
	if level_data:
		SaveManager.save_progress(level_data.level_id, stars)
	
	game_won.emit()
	show_result_popup(true, stars)


## Xử lý khi Thua cuộc
func _on_base_hp_depleted() -> void:
	if is_game_over:
		return
	is_game_over = true
	AudioManager.play_sfx("defeat", true)
	
	print(">>> THẤT BẠI - NHÀ CHÍNH SỤP ĐỔ! <<<")
	for spawn_timer in spawn_timers:
		spawn_timer.stop()
		
	wave_countdown_timer.stop()
	
	game_lost.emit()
	show_result_popup(false, 0)
	
## Kiểm tra người chơi có đủ vàng không
func can_afford(cost: int) -> bool:
	return current_golds >= cost
	
## Trừ vàng khi mua hoặc nâng cấp tháp (trả về true nếu giao dịch thành công)
func spend_gold(cost: int) -> bool:
	if not can_afford(cost):
		return false
	current_golds -= cost
	gold_changed.emit(current_golds)
	return true
	
## Cộng vàng khi diệt quái, gọi wave sớm hoặc bán tháp
func add_gold(amount: int) -> void:
	current_golds += amount
	gold_changed.emit(current_golds)
	
func _on_gold_changed_ui(new_gold: int) -> void:
	if gold_label:
		gold_label.text = "Vàng: " + str(new_gold)

func _on_base_hp_changed_ui(new_hp: int) -> void:
	if hp_label:
		hp_label.text = "Máu: " + str(new_hp)

func _on_wave_changed_ui(wave_idx: int, total_waves: int) -> void:
	if wave_label:
		wave_label.text = "Đợt: %d/%d" % [wave_idx, total_waves]

func _on_enemy_changed_ui(count: int) -> void:
	if enemy_label:
		enemy_label.text = "UFO: %d" %(count)
		
## Tính số sao dựa trên % máu Nhà chính còn lại
func calculate_stars() -> int:
	if not level_data or level_data.starting_base_hp <= 0:
		return 1
	var hp_ratio: float = float(current_hp) / float(level_data.starting_base_hp)
	if hp_ratio >= 1.0:
		return 3
	elif hp_ratio >= 0.5:
		return 2
	else:
		return 1
		
## Hiển thị bảng kết quả Thắng / Thua và tạm dừng trận đấu
func show_result_popup(is_victory: bool, stars: int) -> void:
	if not result_popup:
		return
	var tower_panel := find_child("TowerPanel", true, false)
	if tower_panel and tower_panel.has_method("deselect_tower"):
		tower_panel.deselect_tower()
	result_popup.visible = true
	get_tree().paused = true
	
	if is_victory:
		title_label.text = "CHIẾN THẮNG!"
		title_label.add_theme_color_override("font_color", Color("#ffd166"))
		if stars_box:
			stars_box.visible = true
			var star_nodes := stars_box.get_children()
			for i in range(star_nodes.size()):
				var star_rect := star_nodes[i] as TextureRect
				if star_rect:
					star_rect.texture = star_filled_tex if i < stars else star_empty_tex
		next_level_btn.visible = (level_data != null and level_data.level_id < 3)
	else:
		title_label.text = "THẤT BẠI!"
		title_label.add_theme_color_override("font_color", Color("#ff6b6b"))
		if stars_box:
			stars_box.visible = false
		next_level_btn.visible = false


func _on_restart_pressed() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_next_level_pressed() -> void:
	get_tree().paused = false
	# Tạm thời nếu chưa có Level 2 thì chuyển về màn chọn Level hoặc reload
	var next_level_path: String = "res://scenes/levels/level_%d.tscn" % (level_data.level_id + 1)
	if ResourceLoader.exists(next_level_path):
		get_tree().change_scene_to_file(next_level_path)
	elif ResourceLoader.exists("res://scenes/ui/level_select.tscn"):
		get_tree().change_scene_to_file("res://scenes/ui/level_select.tscn")
	else:
		print("Chưa có scene màn tiếp theo, tải lại màn hiện tại!")
		get_tree().reload_current_scene()


func _on_menu_pressed() -> void:
	get_tree().paused = false
	if ResourceLoader.exists("res://scenes/ui/main_menu.tscn"):
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
	else:
		print("Chưa tạo scene main_menu.tscn (sẽ làm ở Bước 4)!")

# ==========================================
# XỬ LÝ TẠM DỪNG TRẬN ĐẤU (SCRUM-67)
# ==========================================

func _on_pause_btn_pressed() -> void:
	if is_game_over:
		return
	if settings_popup and settings_popup.visible:
		settings_popup.visible = false
	if pause_popup:
		pause_popup.visible = not pause_popup.visible
		get_tree().paused = pause_popup.visible


func _on_resume_pressed() -> void:
	if pause_popup:
		pause_popup.visible = false
	get_tree().paused = false


# ==========================================
# XỬ LÝ CÀI ĐẶT ÂM THANH (SCRUM-68)
# ==========================================

func _on_setting_btn_pressed() -> void:
	if is_game_over:
		return
	if pause_popup and pause_popup.visible:
		pause_popup.visible = false
	if settings_popup:
		settings_popup.visible = not settings_popup.visible
		get_tree().paused = settings_popup.visible


func _on_close_settings_pressed() -> void:
	if settings_popup:
		settings_popup.visible = false
	get_tree().paused = false


func _init_audio_sliders() -> void:
	if master_slider:
		master_slider.value = _get_bus_volume_linear("Master")
		master_slider.value_changed.connect(func(val: float): _set_bus_volume_linear("Master", val))
	if bgm_slider:
		bgm_slider.value = _get_bus_volume_linear("BGM")
		bgm_slider.value_changed.connect(func(val: float): _set_bus_volume_linear("BGM", val))
	if sfx_slider:
		sfx_slider.value = _get_bus_volume_linear("SFX")
		sfx_slider.value_changed.connect(func(val: float): _set_bus_volume_linear("SFX", val))


func _get_bus_volume_linear(bus_name: String) -> float:
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	if bus_idx == -1:
		return 1.0
	if AudioServer.is_bus_mute(bus_idx):
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(bus_idx))


func _set_bus_volume_linear(bus_name: String, linear_val: float) -> void:
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	if bus_idx == -1:
		return
	# Nếu kéo về 0 thì Mute kênh âm thanh, ngược lại đổi sang Decibel (dB)
	if linear_val <= 0.001:
		AudioServer.set_bus_mute(bus_idx, true)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(linear_val))

func _exit_tree() -> void:
	ObjectPool.clear_all()
