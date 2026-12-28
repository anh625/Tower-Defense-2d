extends Node

## Đường dẫn các bản nhạc nền (BGM) - Bạn đổi đuôi .ogg hoặc .mp3 tùy file thực tế
const BGM_TRACKS: Dictionary = {
	"menu": "res://assets/audio/bgm/menu_bgm.mp3",
	"battle": "res://assets/audio/bgm/battle_bgm.mp3",
	"battle_1": "res://assets/audio/bgm/greenrocketaudio-sprint-616467.mp3",
	"battle_2": "res://assets/audio/bgm/tokyorifft-the-sand-surfers-of-dune-450481.mp3",
	"battle_3": "res://assets/audio/bgm/atlasaudio-christmas-winter-625694.mp3"
}

## Đường dẫn các hiệu ứng âm thanh (SFX) - Chuẩn bị sẵn cho Bước 2 (SCRUM-71)
const SFX_SOUNDS: Dictionary = {
	"ui_click": "res://assets/audio/sfx/ui_click.mp3",
	"tower_place": "res://assets/audio/sfx/tower_place.mp3",
	"tower_shoot": "res://assets/audio/sfx/tower_shoot.mp3",
	"projectile_hit": "res://assets/audio/sfx/projectile_hit.mp3",
	"enemy_die": "res://assets/audio/sfx/enemy_die.mp3",
	"wave_start": "res://assets/audio/sfx/wave_start.mp3",
	"victory": "res://assets/audio/sfx/victory.mp3",
	"defeat": "res://assets/audio/sfx/defeat.mp3"
}

const SFX_POOL_SIZE: int = 8

var bgm_player: AudioStreamPlayer
var sfx_pool: Array[AudioStreamPlayer] = []
var current_bgm_name: String = ""


func _ready() -> void:
	# Luôn hoạt động kể cả khi get_tree().paused = true (mở bảng Pause / Settings)
	process_mode = Node.PROCESS_MODE_ALWAYS
	
	# Khởi tạo trình phát nhạc nền (BGM) gắn vào kênh "BGM"
	bgm_player = AudioStreamPlayer.new()
	bgm_player.name = "BGMPlayer"
	bgm_player.bus = &"BGM" if AudioServer.get_bus_index("BGM") != -1 else &"Master"
	add_child(bgm_player)
	
	# Khởi tạo Pool trình phát hiệu ứng âm thanh (SFX) gắn vào kênh "SFX"
	var sfx_bus: StringName = &"SFX" if AudioServer.get_bus_index("SFX") != -1 else &"Master"
	for i in range(SFX_POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SFXPlayer_%d" % i
		player.bus = sfx_bus
		add_child(player)
		sfx_pool.append(player)
		
	# Tự động gắn âm thanh click cho tất cả các nút hiện có và sinh ra sau này
	get_tree().node_added.connect(_on_tree_node_added)
	_connect_buttons_recursive(get_tree().root)


# ==========================================
# QUẢN LÝ NHẠC NỀN - BGM (SCRUM-72)
# ==========================================

## Phát nhạc nền theo tên track ("menu" hoặc "battle") theo Class Diagram
func play_bgm(track_name: String) -> void:
	# Nếu bản nhạc này đang phát rồi thì giữ nguyên, không phát lại từ đầu
	if current_bgm_name == track_name and bgm_player.playing:
		bgm_player.stream_paused = false
		return
		
	var path: String = BGM_TRACKS.get(track_name, track_name)
	if not ResourceLoader.exists(path):
		push_warning("[AudioManager] Chưa có file BGM tại: " + path)
		return
		
	var stream: AudioStream = load(path) as AudioStream
	if stream:
		current_bgm_name = track_name
		bgm_player.stream = stream
		bgm_player.stream_paused = false
		bgm_player.play()


## Dừng phát nhạc nền
func stop_bgm() -> void:
	bgm_player.stop()
	bgm_player.stream_paused = false
	current_bgm_name = ""


# ==========================================
# QUẢN LÝ HIỆU ỨNG ÂM THANH - SFX (SCRUM-71)
# ==========================================

## Phát hiệu ứng âm thanh; bật pause_bgm = true nếu muốn tạm dừng nhạc nền cho đến khi SFX chạy xong
func play_sfx(sfx_name: String, pause_bgm: bool = false) -> void:
	var path: String = SFX_SOUNDS.get(sfx_name, sfx_name)
	if not ResourceLoader.exists(path):
		return
		
	var stream: AudioStream = load(path) as AudioStream
	if not stream:
		return
	
	# Tìm player rảnh trong pool (hoặc dùng kênh đầu tiên nếu đầy)
	var target_player: AudioStreamPlayer = sfx_pool[0]
	for player in sfx_pool:
		if not player.playing:
			target_player = player
			break
			
	target_player.stream = stream
	target_player.play()
	
	# Nếu cần tạm dừng BGM trong lúc SFX này phát
	if pause_bgm and bgm_player.playing:
		bgm_player.stream_paused = true
		# Chờ SFX chạy xong (hoặc bị dừng) rồi mới tiếp tục BGM
		if not target_player.finished.is_connected(_on_jingle_finished): # Kiểm tra chống nối trùng tín hiệu finished
			target_player.finished.connect(_on_jingle_finished, CONNECT_ONE_SHOT) # Chỉ nối một lần an toàn


func _on_jingle_finished() -> void:
	if bgm_player and bgm_player.stream != null:
		bgm_player.stream_paused = false

func _on_tree_node_added(node: Node) -> void:
	if node is BaseButton:
		_connect_button_sfx(node as BaseButton)


func _connect_buttons_recursive(root_node: Node) -> void:
	for child in root_node.get_children():
		if child is BaseButton:
			_connect_button_sfx(child as BaseButton)
		_connect_buttons_recursive(child)


func _connect_button_sfx(btn: BaseButton) -> void:
	if not btn.pressed.is_connected(_on_ui_button_pressed): # Kiểm tra bằng hàm có tên để chống nối trùng thực sự
		btn.pressed.connect(_on_ui_button_pressed) # Tự động ngắt kết nối an toàn khi AudioManager bị giải phóng

func _on_ui_button_pressed() -> void: # Hàm callback có tên dùng chung cho mọi nút bấm UI
	play_sfx("ui_click") # Phát hiệu ứng click nút bấm như cũ
# ==========================================
# ĐIỀU CHỈNH ÂM LƯỢNG KÊNH AUDIO BUS (SCRUM-70)
# ==========================================

## Cập nhật âm lượng kênh âm thanh từ giá trị tuyến tính (0.0 -> 1.0) sang dB
func set_volume(bus_name: String, value: float) -> void:
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	if bus_idx == -1:
		return
	if value <= 0.001:
		AudioServer.set_bus_mute(bus_idx, true)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(value))


## Lấy giá trị âm lượng tuyến tính hiện tại (0.0 -> 1.0) của kênh âm thanh
func get_volume(bus_name: String) -> float:
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	if bus_idx == -1:
		return 1.0
	if AudioServer.is_bus_mute(bus_idx):
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(bus_idx))
