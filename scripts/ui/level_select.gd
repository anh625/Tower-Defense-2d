class_name SelectLevel
extends Control

# Nạp sẵn các tài nguyên icon
const STAR_FILLED = preload("res://assets/ui/star_filled.png")
const STAR_EMPTY = preload("res://assets/ui/star_empty.png")
const LOCK_ICON = preload("res://assets/ui/lock_icon.png")

@onready var back_btn: BaseButton = find_child("BackBtn", true, false) as BaseButton
@onready var level_1_btn: Button = find_child("Level1Btn", true, false) as Button
@onready var level_2_btn: Button = find_child("Level2Btn", true, false) as Button
@onready var level_3_btn: Button = find_child("Level3Btn", true, false) as Button

@onready var stars_1_container: HBoxContainer = find_child("Stars1Container", true, false) as HBoxContainer
@onready var stars_2_container: HBoxContainer = find_child("Stars2Container", true, false) as HBoxContainer
@onready var stars_3_container: HBoxContainer = find_child("Stars3Container", true, false) as HBoxContainer

func _ready() -> void:
	get_tree().paused = false
	
	if back_btn:
		back_btn.pressed.connect(go_to_main_menu)
		
	if level_1_btn:
		level_1_btn.pressed.connect(func(): go_to_level(1))
	if level_2_btn:
		level_2_btn.pressed.connect(func(): go_to_level(2))
	if level_3_btn:
		level_3_btn.pressed.connect(func(): go_to_level(3))
	
	if not SaveManager.save_imported_success.is_connected(refresh_level_buttons):
		SaveManager.save_imported_success.connect(refresh_level_buttons)
		
	refresh_level_buttons()

func refresh_level_buttons() -> void:
	SaveManager.get_process_data()
	_update_single_level_ui(1, level_1_btn, stars_1_container)
	_update_single_level_ui(2, level_2_btn, stars_2_container)
	_update_single_level_ui(3, level_3_btn, stars_3_container)

var l_icon: Array[String] = ['LockIcon1','LockIcon2','LockIcon3']
func _update_single_level_ui(level_id: int, btn: Button, stars_box: HBoxContainer) -> void:
	var is_unlocked: bool = SaveManager.is_level_unlocked(level_id)
	var stars: int = SaveManager.get_level_stars(level_id)
	print("stars: ", stars)
	print("is_unlocked: ", is_unlocked)
	
	if btn:
		btn.disabled = not is_unlocked
		btn.text = "LEVEL %d" % level_id
		btn.icon = null
		var lock_icon: Node = btn.get_node_or_null(l_icon[level_id - 1]) if level_id >= 1 and level_id <= l_icon.size() else null # Kiểm tra biên chỉ số và dùng get_node_or_null() an toàn
		if lock_icon:
			lock_icon.visible = not is_unlocked
			
	if stars_box:
		print("true")
		var star_nodes = stars_box.get_children()
		for i in range(star_nodes.size()):
			var star_rect = star_nodes[i] as TextureRect
			if star_rect:
				if is_unlocked and i < stars:
					star_rect.texture = STAR_FILLED
				else:
					star_rect.texture = STAR_EMPTY
		
		# Làm mờ hàng sao nếu màn chơi chưa được mở khóa
		stars_box.modulate.a = 1.0 if is_unlocked else 0.4

func go_to_main_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")

func go_to_level(level_id: int) -> void:
	if not SaveManager.is_level_unlocked(level_id):
		print("[SelectLevel] Màn chơi %d chưa được mở khóa!" % level_id)
		return
		
	var level_path: String = "res://scenes/levels/level_%d.tscn" % level_id
	if ResourceLoader.exists(level_path):
		get_tree().change_scene_to_file(level_path)
	else:
		print("[SelectLevel] Màn chơi đã mở khóa nhưng chưa tạo file scene: ", level_path)

func on_upload_save_pressed() -> void:
	SaveManager.trigger_web_file_upload()

func _exit_tree() -> void: # Ngắt kết nối tín hiệu Autoload SaveManager khi rời màn chọn Level
	if SaveManager.save_imported_success.is_connected(refresh_level_buttons): # Tránh giữ callback thừa trên Autoload
		SaveManager.save_imported_success.disconnect(refresh_level_buttons) # Hủy đăng ký an toàn
