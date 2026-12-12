class_name Enemy
extends PathFollow2D

## Tín hiệu thông báo khi kết thúc vòng đời
signal died(gold: int)
signal reached_base(damage: int)

## Dữ liệu cấu hình quái (nạp từ file .tres)
@export var data: EnemyData
var current_hp: int = 0
var is_dead: bool = false
var speed_multiplier: float = 1.0
var freeze_timer: float = 0.0

## Hiệu ứng Phá Giáp từ Tháp Cung Level 3
var armor_debuff: int = 0
var armor_debuff_timer: float = 0.0
var armor_break_vuln: float = 0.0
var armor_break_timer: float = 0.0
var is_armor_break_immunity: bool = false
var armor_break_immunity_timer: float = 0.0

## Hiệu ứng Đốt máu Tinh Vân (% Max HP) từ Tháp Pháp Sư Level 3
var burn_timer: float = 0.0
var burn_tick_timer: float = 0.0
var burn_percent_per_sec: float = 0.0

## Hiệu ứng bất tử
var is_immortal: bool = false
var hit_armor: int = 0
var hit_armor_timer: float = 0.0

##Hiệu ứng tự hồi phục
var regen_tick_timer: float = 1.0
var regen_bonus: float = 0.0
var ultra_regeneration_timer: float = 0.0
var heal_reduction: float = 0.0
var heal_reduction_timer: float = 0.0

##Hiệu ứng tăng tốc
var speed_up_timer: float = 0


## Hiệu ứng miễn choáng
var is_stun_immunity: bool = false
var stun_immunity_timer: float = 0.0

## Hiệu ứng miễn chậm
var is_slow_immunity: bool = false
var slow_immunity_timer: float = 0.0

##Skill bất tử:
var immortal_timer: float = 0.0
var immortal_cd: float = 0.0
var is_immortal_ready: bool = false

##Skill nghỉ ngơi:
var rest_cd: float = 0.0
var is_rest_ready: bool = false

##Skill khiên miễn thương
var hit_shield: int = 0
var hit_shield_cd: float = 0.0
var is_hit_shield_ready: bool = false

##Hiệu ứng phá khiên
var shield_break_vuln: float = 0.0
var shield_break_timer: float = 0.0

var total_dmg_taken: float = 0

# Thêm hằng số đường dẫn VFX ở đầu file enemy.gd:
const EXPLOSION_FX_PATH: String = "res://scenes/effects/explosion_fx.tscn"

@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")
@onready var hp_label: Label = find_child("HpEnemy", true, false) as Label
@onready var hit_armor_label: Label = find_child("HitArmorLabel", true, false) as Label
@onready var hit_shield_label: Label = find_child("HitShieldLabel", true, false) as Label
@onready var hp_progress_bar: ProgressBar = find_child("HpProgressBar", true, false) as ProgressBar
@onready var hit_shield_badge: TextureRect = find_child("HitShieldBadge", true, false) as TextureRect
@onready var hit_armor_badge: TextureRect = find_child("HitArmorBadge", true, false) as TextureRect


var min_hp: int
var fill_style := StyleBoxFlat.new()
var bg_style := StyleBoxFlat.new()

func _ready() -> void:
	add_to_group("enemies")
	# Nếu chưa gắn file .tres, tạo EnemyData mặc định để tránh lỗi null ở cả _ready() lẫn các hàm khác
	if data == null:
		push_warning("Enemy: data bị null, tự động khởi tạo EnemyData mặc định.")
		data = EnemyData.new()
	#if data:
		#current_hp = data.max_hp
		##current_hp = 100
		## Tự động nạp hình dạng quái từ EnemyData.tres
		#if data.sprite_texture != null and sprite != null:
			#sprite.texture = data.sprite_texture
			##print("Đã nạp sprite cho enemy")
	#else:
		#current_hp = 100
	if data.sprite_texture != null and sprite != null:
		sprite.texture = data.sprite_texture
	current_hp = data.max_hp
	hp_progress_bar.max_value = data.max_hp
	#print("current_hp: ", current_hp)
	hit_armor_badge.modulate.a = 0.0
	hit_shield_badge.modulate.a = 0.0
	
	fill_style.set_corner_radius_all(100)
	bg_style.set_corner_radius_all(100)
	bg_style.bg_color = Color(0,0,0,0.5)
	hp_progress_bar.add_theme_stylebox_override("fill", fill_style)
	hp_progress_bar.add_theme_stylebox_override("background", bg_style)
	_update_hp_ui()
	
	min_hp = current_hp
	hp_label.text = str(current_hp)
	#hit_armor_label.visible = false
	#hit_shield_label.visible = false
	#hp_label.modulate = Color()
	
	#Kiểm tra xem có skill miễn thương không?
	if data.has_hit_shield_skill:
		is_hit_shield_ready = true
		
	#Kiểm tra xem có skill bất tử không?
	if data.has_immortal_skill:
		immortal_cd = data.immortal_skill_cd
		
	#Kiểm tra xem có skill nghỉ ngơi không?
	if data.has_rest_skill:
		rest_cd = data.rest_skill_cd
	

func _physics_process(delta: float) -> void:
	if is_dead:
		return
		
	
	#========================================
	#Debuff quái
	#========================================
	#Đếm ngược thời gian làm chậm / đóng băng
	if freeze_timer > 0.0:
		freeze_timer -= delta
		if freeze_timer <= 0.0:
			reset_default_speed()
			
	#Đếm ngược thời gian bị Trừ giáp
	if armor_debuff_timer > 0.0:
		armor_debuff_timer -= delta
		if armor_debuff_timer <= 0.0:
			armor_debuff = 0
			armor_debuff_timer = 0.0
			#print("armor_debuff_timer end")
			_update_status_color()
			
	#Đếm ngược và gây sát thương Đốt máu % Max HP
	if burn_timer > 0.0:
		burn_timer -= delta
		burn_tick_timer -= delta
		if burn_tick_timer <= 0.0:
			burn_tick_timer = 0.5
			_process_nebula_burn_tick()
		if burn_timer <= 0.0:
			burn_timer = 0.0
			burn_percent_per_sec = 0.0
			#print("burn_timer end")
			_update_status_color()
	
	if hit_armor_timer > 0:
		hit_armor_timer -= delta
		if hit_armor_timer <= 0:
			hit_armor_timer = 0
			cancel_hit_armor()
 	
	if armor_break_timer > 0:
		armor_break_timer -= delta
		if armor_break_timer <= 0:
			armor_break_timer = 0
			armor_break_vuln = 0
			
	if heal_reduction_timer > 0:
		heal_reduction_timer -= delta
		if heal_reduction_timer <= 0:
			heal_reduction_timer = 0
			heal_reduction = 0
			
	#========================================
	#Trạng thái miễn nhiễm
	#========================================
	#Đếm ngược thời gian miễn choáng
	if stun_immunity_timer > 0.0:
		stun_immunity_timer -= delta
		if stun_immunity_timer <= 0.0:
			is_stun_immunity = data.stun_immunity
			stun_immunity_timer = 0
			#print("stun_immunity_timer end")
			_update_status_color()
	
	if slow_immunity_timer > 0.0:
		slow_immunity_timer -= delta
		if slow_immunity_timer <= 0.0:
			is_slow_immunity = data.slow_immunity
			slow_immunity_timer = 0
			#print("slow_immunity_timer end")
			_update_status_color()
	
	if armor_break_immunity_timer > 0:
		armor_break_immunity_timer -= delta
		if armor_break_immunity_timer <= 0:
			armor_break_immunity_timer = 0
			is_armor_break_immunity = false
			#print("armor_break_immunity_timer end")
			_update_status_color()
			
	#========================================
	#Skill quái
	#========================================
	#Tự hồi phục:
	if regen_tick_timer > 0:
		regen_tick_timer -= delta
		if regen_tick_timer <= 0:
			self_recovery()
			regen_tick_timer = 1
	
	#Tự thi triển skill immortal
	if is_immortal_ready:
		activate_immortal()
	
	if immortal_timer > 0:
		immortal_timer -= delta
		if immortal_timer <= 0:
			cancel_immortal()
			immortal_timer = 0
	
	if immortal_cd > 0:
		immortal_cd -= delta
		if immortal_cd <= 0:
			immortal_cd = 0
			is_immortal_ready = true
			
	#Tự thi triển skill hit shield
	if is_hit_shield_ready:
		activate_shield()
	
	if shield_break_timer > 0:
		shield_break_timer -= delta
		if shield_break_timer <= 0:
			shield_break_timer = 0
			cancel_break_shield()
			#print("shield_break_timer end")
	
	if hit_shield_cd > 0:
		hit_shield_cd -= delta
		if hit_shield_cd <= 0:
			is_hit_shield_ready = true
			hit_shield_cd = 0
			#print("hit_shield_cd end")
	
	#Tự thi triển skill rest
	if is_rest_ready:
		activate_rest()
	
	#Skill siêu hồi phục:
	if ultra_regeneration_timer > 0:
		ultra_regeneration_timer -= delta
		if ultra_regeneration_timer <= 0:
			ultra_regeneration_timer = 0
			regen_bonus = 0
	
	#Skill nghỉ ngơi:
	if rest_cd > 0:
		rest_cd -= delta
		if rest_cd <= 0:
			is_rest_ready = true
			rest_cd = 0
			
	#Skill tăng tốc:
	if speed_up_timer > 0:
		speed_up_timer -= delta
		if speed_up_timer <= 0:
			speed_up_timer = 0
			reset_default_speed()
	
	# Di chuyển theo Path2D
	var move_speed: float = data.move_speed if data else 100.0
	progress += move_speed * speed_multiplier * delta
	#hp_label.text = str(current_hp)
	
	_sync_status_icons()
	
	if progress_ratio >= 1.0:
		reach_base()

## Nhận sát thương (Hỗ trợ cả Phá Giáp phẳng của Tháp Kiếm và % Xuyên Giáp của Pháp Sư)
func take_damage(damage: float, armor_penetration: float = 0.0) -> void:
	if hit_shield > 0:
		hit_shield -= 1
		hit_shield_label.text = str(hit_shield)
		if hit_shield <= 0:
			break_shield()
		return
	
	if not is_armor_break_immunity:
		if hit_armor > 0:
			hit_armor -= 1
			hit_armor_label.text = str(hit_armor)
			if hit_armor <= 0:
				apply_armor_break_debuff()
			
	if is_dead or is_immortal:
		return
	var base_armor: int = data.armor if data else 0
	
	# 1. Trừ giáp phẳng từ Tháp Kiếm Level 3
	var reduced_armor: float = float(max(0, base_armor - armor_debuff))
	# 2. Nhân với tỷ lệ xuyên giáp của Tháp Pháp Sư (Lv1: xuyên 50% -> còn 0.5; Lv2-3: xuyên 100% -> còn 0.0)
	var effective_armor: float = reduced_armor * clampf(1.0 - armor_penetration, 0.0, 1.0)
	var final_dmg = (damage - effective_armor)*(1+shield_break_vuln)*(1+armor_break_vuln)
	var actual_damage: int = int(max(1.0, final_dmg))
	
	current_hp -= actual_damage
	_update_hp_ui()
	#if current_hp < min_hp:
		#min_hp = current_hp
		#print("min_hp: ", min_hp)
	#total_dmg_taken += actual_damage
	#print("total_dmg_taken: ", total_dmg_taken)
	if current_hp <= 0:
		die()
		
## Áp dụng hiệu ứng Đốt máu Tinh Vân theo % Máu tối đa (Tháp Pháp Sư Level 3)
func apply_nebula_burn(percent_per_sec: float, duration: float) -> void:
	if is_dead:
		return
	burn_percent_per_sec = maxf(burn_percent_per_sec, percent_per_sec)
	burn_timer = maxf(burn_timer, duration)
	if burn_tick_timer <= 0.0:
		burn_tick_timer = 0.5
	#print("apply_nebula_burn")
	_update_status_color()
	
## Trừ máu theo % Max HP mỗi 0.5 giây (Bỏ qua hoàn toàn giáp)
func _process_nebula_burn_tick() -> void:
	if is_dead or not data or is_immortal:
		return
	# Ví dụ: 6% Max HP/giây -> mỗi 0.5s đốt 3% Max HP (max 25 máu/nhịp)
	var burn_dmg: int = int(clampf(data.max_hp * burn_percent_per_sec * 0.5, 2.0, 25))
	current_hp -= burn_dmg
	_update_hp_ui()
	#if current_hp < min_hp:
		#min_hp = current_hp
		#print("min_hp: ", min_hp)
	#total_dmg_taken += burn_dmg
	#print("total_dmg_taken: ", total_dmg_taken)
	if current_hp <= 0:
		die()

## Xử lý khi bị hạ gục
func die() -> void:
	if is_dead:
		return
	is_dead = true
	AudioManager.play_sfx("enemy_die")
	_spawn_death_vfx()
	var reward: int = data.reward_gold if data else 10
	died.emit(reward)
	queue_free()

## Xử lý khi lọt vào Nhà chính
func reach_base() -> void:
	if is_dead:
		return
	is_dead = true
	var dmg: int = data.base_damage if data else 1
	reached_base.emit(dmg)
	queue_free()
	
func _spawn_death_vfx() -> void:
	if not ResourceLoader.exists(EXPLOSION_FX_PATH):
		return
	var fx_scene: PackedScene = load(EXPLOSION_FX_PATH) as PackedScene
	if fx_scene:
		var fx: CPUParticles2D = fx_scene.instantiate() as CPUParticles2D
		fx.global_position = global_position
		fx.scale = Vector2(1.5, 1.5) # Nổ to hơn khi quái bị tiêu diệt
		fx.color = Color(1.0, 0.3, 0.2, 1.0) # Đổi sang tông đỏ cam bắt mắt
		get_tree().current_scene.add_child(fx)

## Nhận hiệu ứng Đóng băng / Làm chậm (Chỉ ghi đè nếu mức làm chậm mới mạnh hơn hoặc bằng)
func apply_freeze(slow_ratio: float, duration: float) -> void:
	if is_dead:
		return
	
	#Chỉ giữ lại hiệu ứng làm chậm hơn ở trên quái
	if slow_ratio > speed_multiplier:
		return
	
	#Miễn choáng nếu trong trạng thái miễn choáng
	if slow_ratio <= 0.05 and is_stun_immunity:
		return
	
	#Miễn chậm nếu trong trạng thái miễn chậm
	if slow_ratio > 0.05 and is_slow_immunity:
		return
			
	var clamped_ratio: float = clampf(slow_ratio, 0.0, 1.0)
	
	#Quái máu càng dày thì thời gian choáng càng giảm nhiều
	if clamped_ratio <= 0.05:
		var max_hp = maxf(1,data.max_hp)
		duration = 0.4 + 0.4/(1+(max_hp/3100)*(max_hp/3100))
		
		#thời gian miễn choáng
		stun_immunity_timer = maxf(stun_immunity_timer, \
							1 + 2/(1 + 3100*3100/(0.01+max_hp*max_hp)))
		is_stun_immunity = true
			
	if clamped_ratio == speed_multiplier:
		freeze_timer = maxf(freeze_timer, duration)
	else:
		speed_multiplier = clamped_ratio
		freeze_timer = duration
	#print("apply_freeze")
	_update_status_color()
	
## Nhận hiệu ứng Trừ giáp tạm thời
func apply_armor_debuff(reduction_amount: int, duration: float) -> void:
	if is_dead:
		return
	armor_debuff = max(armor_debuff, reduction_amount)
	armor_debuff_timer = maxf(armor_debuff_timer, duration)
	#print("apply_armor_debuff")
	_update_status_color()

##Nhận hiệu ứng tạo khiên ảo để phá
func apply_hit_armor(duration: float = 1) -> void:
	if is_armor_break_immunity:
		return
	
	if data.armor <= 0:
		return
		
	if hit_armor <= 0:
		hit_armor = data.armor
		hit_armor_badge.modulate.a = 1.0
		hit_armor_label.text = str(hit_armor)
	hit_armor_timer = duration
	#print("apply_hit_armor")
	_update_status_color()

func cancel_hit_armor() -> void:
	hit_armor = 0
	hit_armor_timer = 0
	hit_armor_badge.modulate.a = 0.0
	#print("cancel_hit_armor")
	_update_status_color()

## Nhận hiệu ứng Phá giáp Cung Lv3
func apply_armor_break_debuff(duration: float = 5) -> void:
	if is_dead:
		return
	#print("apply_armor_break_debuff")
	#hit_armor_label.visible = false
	hit_armor_badge.modulate.a = 0.0
	var multipliar: float = float(data.armor)/100
	armor_break_vuln = multipliar
	armor_break_timer = duration
	is_armor_break_immunity = true
	armor_break_immunity_timer = duration
	apply_armor_debuff(data.armor, duration)
	apply_freeze(1 - multipliar, duration)
	_update_status_color()

func apply_heal_reduction(multipliar_reduction: float, duration: float) -> void:
	if is_dead:
		return
		
	heal_reduction = multipliar_reduction
	heal_reduction_timer = duration
	#print("apply_heal_reduction")

	_update_status_color()

## Khôi phục tốc độ gốc khi hết thời gian làm chậm
func reset_default_speed() -> void:
	speed_multiplier = 1.0
	freeze_timer = 0.0
	#print("reset_default_speed")
	
	_update_status_color()
	
## Đổi màu hiển thị trạng thái trên người quái (Xanh băng khi chậm, Cam tím khi vỡ giáp)
## Đổi màu hiển thị trạng thái trên người quái
func _update_status_color() -> void:
	if not sprite:
		sprite = find_child("Sprite2D", true, false) as Sprite2D
	if not sprite:
		return
	
	#print("_update_status_color")
	if burn_timer > 0.0:
		sprite.modulate = Color(0.85, 0.35, 1.0, 1.0) # Tím Tinh Vân (Đang bị đốt % máu tối đa)
	elif freeze_timer > 0.0 and armor_debuff_timer > 0.0:
		sprite.modulate = Color(0.75, 0.5, 1.0, 1.0)  # Tím sáng (Chậm + Vỡ giáp)
	elif freeze_timer > 0.0:
		sprite.modulate = Color(0.3, 0.8, 1.0, 1.0)   # Xanh băng (Đang bị làm chậm)
	elif armor_debuff_timer > 0.0:
		sprite.modulate = Color(1.0, 0.65, 0.3, 1.0)  # Cam rực (Đang bị Phá Giáp)
	else:
		sprite.modulate = Color.WHITE

# ==========================================
# Skill
# ==========================================
##Skill tạo khiên
func activate_shield() -> void:
	if is_hit_shield_ready:
		is_hit_shield_ready = false
		hit_shield = max(0, data.hit_shield)
		#hit_shield_label.visible = true
		hit_shield_badge.modulate.a = 1.0
		hit_shield_label.text = str(hit_shield)
		is_immortal = true
		is_slow_immunity = data.slow_immunity
		#print("activate_shield")
		_update_status_color()
		
#Phá khiên
func break_shield(duration: float = data.break_shield_duration) -> void:
	#print("break_shield: ", duration, "s")
	#hit_shield_label.visible = false
	hit_shield_badge.modulate.a = 0.0
	is_immortal = false
	hit_shield_cd = maxf(data.hit_shield_skill_cd, duration*2)
	shield_break_vuln = 0.5
	shield_break_timer = duration
	if data.slow_immunity:
		is_slow_immunity = false
	apply_freeze(0.5, duration)
	apply_armor_debuff(data.armor, duration)
	_update_status_color()

func cancel_break_shield() -> void:
	shield_break_vuln = 0.0
	shield_break_timer = 0.0
	#print("cancel_break_shield")
	_update_status_color()
	
##Skill bất tử
func activate_immortal() -> void:
	if is_immortal_ready:
		is_immortal_ready = false
		is_immortal = true
		immortal_cd = maxf(immortal_cd, data.immortal_skill_cd)
		immortal_timer = clampf(data.immortal_skill_duration, 0, immortal_cd/1.25)
		#print("activate_immortal ")
		#print("immortal_cd: ", immortal_cd)
		#print("immortal_timer: ", immortal_timer)
		
		_update_status_color()
		
##Huỷ skill bất tử
func cancel_immortal() -> void:
	is_immortal = false
	#print("cancel_immortal")
	_update_status_color()

##Skill nghỉ ngơi
func activate_rest(duration: float = data.rest_skill_duration) -> void:
	if is_rest_ready:
		#print("activate_rest")
		is_rest_ready = false
		dispel_all_debuff()
		apply_freeze(0.01, 0.4)
		var tweet: Tween = create_tween()
		tweet.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		tweet.tween_interval(0.5)
		tweet.tween_callback(func(): speed_up(1.0, duration - 0.6))
		immune_cc(duration)
		activate_ultra_regeneration(0.3, duration)
		rest_cd = maxf(data.rest_skill_cd, duration*2)
		_update_status_color()

##Xoá tất cả hiệu ứng xấu
func dispel_all_debuff() -> void:
	armor_break_vuln = 0.0
	armor_break_timer = 0.0
	
	shield_break_vuln = 0.0
	shield_break_timer = 0.0
	
	armor_debuff = 0
	armor_debuff_timer = 0.0
	reset_default_speed()

#Miễn nhiễm hiệu ứng khống chế
func immune_cc(duration: float) -> void:
	stun_immunity_timer = maxf(stun_immunity_timer, duration)
	slow_immunity_timer = maxf(slow_immunity_timer, duration)
	is_stun_immunity = true
	is_slow_immunity = true
	#print("immune_cc")
	_update_status_color()

#Hồi máu
func self_recovery() -> void:
	var hp_bonus: int = int(data.base_regen_percent*data.max_hp*(1.0+regen_bonus)*(1.0-heal_reduction))
	#if regen_bonus > 0
	current_hp = clampi(current_hp+hp_bonus, 0, data.max_hp)
	_update_hp_ui()
	#print("hp_bonus: ", hp_bonus)

##Skill siêu hồi phục
func activate_ultra_regeneration(multiplier: float, duration: float) -> void:
	#print("active_ultra_heal")
	regen_bonus =  maxf(multiplier, 0)
	ultra_regeneration_timer = maxf(duration, 0)
	
func speed_up(multiplier: float, duration: float) -> void:
	speed_multiplier = 1.0 + multiplier
	speed_up_timer = maxf(speed_up_timer, duration)
	_update_status_color()

var tier: int = -1

const HP_TIERS := [
	# [màu nền, độ dày viền, màu viền]
	[Color.CHARTREUSE, 1, Color.BLACK],      # Tier 0 (<= 100)
	[Color.CYAN, 2, Color.BLACK],            # Tier 1 (<= 1000)
	[Color.GOLD, 2, Color.BLACK],            # Tier 2 (<= 5000)
	[Color.CRIMSON, 4, Color.BLACK],         # Tier 3 (<= 10000)
	[Color.DARK_MAGENTA, 4, Color.AQUAMARINE] # Tier 4 (> 10000)
]

func _update_hp_ui() -> void:
	hp_progress_bar.value = current_hp
	
	var new_tier: int
	if current_hp <= 100: new_tier = 0
	elif current_hp <= 1000: new_tier = 1
	elif current_hp <= 5000: new_tier = 2
	elif current_hp <= 10000: new_tier = 3
	else: new_tier = 4
	
	if new_tier == tier:
		return # Thoát hàm ngay lập tức nếu không đổi mốc
		
	tier = new_tier
	var style_data: Array = HP_TIERS[tier]
	fill_style.bg_color = style_data[0]
	fill_style.set_border_width_all(style_data[1])
	fill_style.border_color = style_data[2]

# Tải sheet gốc
const STATUS_SHEET: Texture2D = preload("res://assets/sprites/ui/status_icons_sheet.png")
const GRID_COLS: int = 4
const GRID_ROWS: int = 4

# Ánh xạ tên hiệu ứng -> vị trí ô trên lưới 4x4 (tính từ trái sang phải, trên xuống dưới)
const ICON_INDEX: Dictionary = {
	"slow": 0,              # Hàng 1 - Cột 1: Làm chậm
	"stun": 1,              # Hàng 1 - Cột 2: Choáng
	"hit_armor": 2,         # Hàng 1 - Cột 3: Điểm yếu giáp
	"armor_break": 3,       # Hàng 1 - Cột 4: Vỡ giáp
	"shield_break": 4,      # Hàng 2 - Cột 1: Vỡ khiên
	"burn": 5,              # Hàng 2 - Cột 2: Đốt máu Tinh Vân
	"heal_reduction": 6,    # Hàng 2 - Cột 3: Giảm hồi máu
	"hit_shield": 7,        # Hàng 2 - Cột 4: Khiên chặn đòn
	"immortal": 8,          # Hàng 3 - Cột 1: Bất tử
	"ultra_regen": 9,       # Hàng 3 - Cột 2: Siêu hồi phục
	"speed_up": 10,         # Hàng 3 - Cột 3: Tăng tốc
	"cc_immune": 11,        # Hàng 3 - Cột 4: Miễn khống chế (tổng hợp)
	"armor_immune": 12,     # Hàng 4 - Cột 1: Miễn phá giáp
	"slow_immune": 13,      # Hàng 4 - Cột 2: Miễn chậm
	"stun_immune": 14       # Hàng 4 - Cột 3: Miễn choáng
}

func get_status_icon(icon_name: String) -> AtlasTexture:
	if not ICON_INDEX.has(icon_name):
		return null
	
	var idx: int = ICON_INDEX[icon_name]
	var col: int = idx % GRID_COLS
	var row: int = int(float(idx) / GRID_COLS)
	var cell_w: float = float(STATUS_SHEET.get_width()) / GRID_COLS
	var cell_h: float = float(STATUS_SHEET.get_height()) / GRID_ROWS
	
	var atlas := AtlasTexture.new()
	atlas.atlas = STATUS_SHEET
	# Thu hẹp vùng cắt vào trong 2px mỗi cạnh (margin) để tránh lem viền ô bên cạnh
	atlas.region = Rect2(col * cell_w + 2, row * cell_h + 2, cell_w - 4, cell_h - 4)
	return atlas

@onready var debuff_row: GridContainer = find_child("DebuffRow", true, false)
@onready var buff_row: GridContainer = find_child("BuffRow", true, false)

#var _active_icons: Dictionary = {} # Lưu { "tên_hiệu_ứng": TextureRect }

func _sync_status_icons() -> void:
	# 1. Xác định danh sách Debuff đang hoạt động
	var current_debuffs: Array[String] = []
	if freeze_timer > 0.0:
		if speed_multiplier <= 0.05:
			current_debuffs.append("stun")
		else:
			current_debuffs.append("slow")
	if armor_break_timer > 0.0:
		current_debuffs.append("armor_break")
	if shield_break_timer > 0.0:
		current_debuffs.append("shield_break")
	if burn_timer > 0.0:
		current_debuffs.append("burn")
	if heal_reduction_timer > 0.0:
		current_debuffs.append("heal_reduction")

	# 2. Xác định danh sách Buff đang hoạt động
	var current_buffs: Array[String] = []
	if is_immortal and hit_shield <= 0:
		current_buffs.append("immortal")
	if ultra_regeneration_timer > 0.0:
		current_buffs.append("ultra_regen")
	if speed_up_timer > 0.0:
		current_buffs.append("speed_up")
	if is_armor_break_immunity:
		current_buffs.append("armor_immune")
	
	# Gộp hiển thị miễn nhiễm thông minh
	if is_stun_immunity and is_slow_immunity:
		current_buffs.append("cc_immune")
	else:
		if is_slow_immunity:
			current_buffs.append("slow_immune")
		if is_stun_immunity:
			current_buffs.append("stun_immune")

	_update_icon_container(debuff_row, current_debuffs)
	_update_icon_container(buff_row, current_buffs)

func _update_icon_container(container: GridContainer, target_list: Array[String]) -> void:
	if not container:
		return
	# Xóa icon đã hết hạn
	for child in container.get_children():
		if not target_list.has(child.name):
			child.queue_free()
	# Thêm icon mới xuất hiện kèm hiệu ứng Pop-in
	for effect_name in target_list:
		if not container.has_node(effect_name):
			var icon := TextureRect.new()
			icon.name = effect_name
			icon.texture = get_status_icon(effect_name)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.custom_minimum_size = Vector2(25, 25)
			icon.pivot_offset = Vector2(7.5, 7.5)
			container.add_child(icon)
			
			icon.scale = Vector2(1.5, 1.5)
			var tw := create_tween()
			tw.tween_property(icon, "scale", Vector2.ONE, 0.15)
