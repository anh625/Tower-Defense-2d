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

## Hiệu ứng tự hồi phục
var regen_tick_timer: float = 1.0
var regen_bonus: float = 0.0
var ultra_regeneration_timer: float = 0.0
var heal_reduction: float = 0.0
var heal_reduction_timer: float = 0.0

## Hiệu ứng tăng tốc
var speed_up_timer: float = 0.0

## Hiệu ứng miễn choáng & miễn chậm
var is_stun_immunity: bool = false
var stun_immunity_timer: float = 0.0
var is_slow_immunity: bool = false
var slow_immunity_timer: float = 0.0

## Skill bất tử
var immortal_timer: float = 0.0
var immortal_cd: float = 0.0
var is_immortal_ready: bool = false

## Skill nghỉ ngơi
var rest_cd: float = 0.0
var is_rest_ready: bool = false

## Skill khiên miễn thương
var hit_shield: int = 0
var hit_shield_cd: float = 0.0
var is_hit_shield_ready: bool = false

## Hiệu ứng phá khiên
var shield_break_vuln: float = 0.0
var shield_break_timer: float = 0.0

var total_dmg_taken: float = 0.0

## Định danh tăng dần mỗi lần tái sinh từ Pool để đạn cũ không đuổi nhầm
var spawn_id: int = 0

@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")
@onready var hp_label: Label = find_child("HpEnemy", true, false) as Label
@onready var hit_armor_label: Label = find_child("HitArmorLabel", true, false) as Label
@onready var hit_shield_label: Label = find_child("HitShieldLabel", true, false) as Label
@onready var hp_progress_bar: ProgressBar = find_child("HpProgressBar", true, false) as ProgressBar
@onready var hit_shield_badge: TextureRect = find_child("HitShieldBadge", true, false) as TextureRect
@onready var hit_armor_badge: TextureRect = find_child("HitArmorBadge", true, false) as TextureRect
@onready var hurt_box: Area2D = find_child("HurtBox", true, false) as Area2D
@onready var debuff_row: GridContainer = find_child("DebuffRow", true, false) as GridContainer
@onready var buff_row: GridContainer = find_child("BuffRow", true, false) as GridContainer

var _rest_tween: Tween = null
var min_hp: int = 0
var tier: int = -1

## Tối ưu: Dùng chung StyleBoxFlat & AtlasTexture cho toàn bộ quái trong game
const HP_TIERS := [
	[Color.CHARTREUSE, 1, Color.BLACK],       # Tier 0 (<= 100)
	[Color.CYAN, 2, Color.BLACK],             # Tier 1 (<= 1000)
	[Color.GOLD, 2, Color.BLACK],             # Tier 2 (<= 5000)
	[Color.CRIMSON, 4, Color.BLACK],          # Tier 3 (<= 10000)
	[Color.DARK_MAGENTA, 4, Color.AQUAMARINE] # Tier 4 (> 10000)
]

static var _shared_bg_style: StyleBoxFlat = null
static var _shared_fill_styles: Array[StyleBoxFlat] = []

const STATUS_SHEET: Texture2D = preload("res://assets/sprites/ui/status_icons_sheet.png")
const GRID_COLS: int = 4
const GRID_ROWS: int = 4
const STATUS_SYNC_INTERVAL: float = 0.1

const ICON_INDEX: Dictionary = {
	"slow": 0,
	"stun": 1,
	"hit_armor": 2,
	"armor_break": 3,
	"shield_break": 4,
	"burn": 5,
	"heal_reduction": 6,
	"hit_shield": 7,
	"immortal": 8,
	"ultra_regen": 9,
	"speed_up": 10,
	"cc_immune": 11,
	"armor_immune": 12,
	"slow_immune": 13,
	"stun_immune": 14
}

static var _status_icon_cache: Dictionary = {}

## Slot TextureRect tái sử dụng (không tạo mới / queue_free liên tục)
var _debuff_slots: Array[TextureRect] = []
var _buff_slots: Array[TextureRect] = []
var _tmp_debuffs: Array[String] = []
var _tmp_buffs: Array[String] = []
var _status_sync_timer: float = 0.0


static func _ensure_shared_hp_styles() -> void:
	if _shared_bg_style != null:
		return
	_shared_bg_style = StyleBoxFlat.new()
	_shared_bg_style.set_corner_radius_all(20)
	_shared_bg_style.bg_color = Color(0.0, 0.0, 0.0, 0.5)

	_shared_fill_styles.clear()
	for style_data in HP_TIERS:
		var st := StyleBoxFlat.new()
		st.set_corner_radius_all(20)
		st.bg_color = style_data[0]
		st.set_border_width_all(style_data[1])
		st.border_color = style_data[2]
		_shared_fill_styles.append(st)


static func _get_status_icon(icon_name: String) -> AtlasTexture:
	if _status_icon_cache.is_empty():
		var cell_w: float = float(STATUS_SHEET.get_width()) / GRID_COLS
		var cell_h: float = float(STATUS_SHEET.get_height()) / GRID_ROWS
		var margin: float = maxf(1.0, cell_w * 0.02)
		for key in ICON_INDEX.keys():
			var idx: int = ICON_INDEX[key]
			var col: int = idx % GRID_COLS
			var row: int = int(float(idx) / GRID_COLS)
			var atlas := AtlasTexture.new()
			atlas.atlas = STATUS_SHEET
			atlas.region = Rect2(
				col * cell_w + margin,
				row * cell_h + margin,
				cell_w - margin * 2.0,
				cell_h - margin * 2.0
			)
			_status_icon_cache[key] = atlas
	return _status_icon_cache.get(icon_name, null)


func _ready() -> void:
	loop = false
	_ensure_shared_hp_styles()

	if hp_progress_bar:
		hp_progress_bar.add_theme_stylebox_override("background", _shared_bg_style)

	if hit_armor_badge:
		hit_armor_badge.modulate.a = 1.0
		hit_armor_badge.visible = false
	if hit_shield_badge:
		hit_shield_badge.modulate.a = 1.0
		hit_shield_badge.visible = false

	if data != null:
		activate(data)
	else:
		data = EnemyData.new()
		current_hp = data.max_hp


## Kích hoạt lại quái khi rút từ ObjectPool (Gọi SAU khi đã add_child vào Path2D)
func activate(new_data: EnemyData) -> void:
	if new_data == null:
		push_error("[Enemy] new_data truyền vào activate() bị null!")
		return

	spawn_id += 1
	data = new_data
	is_dead = false

	progress = 0.0
	progress_ratio = 0.0

	_reset_all_states()

	current_hp = data.max_hp
	min_hp = current_hp
	tier = -1

	if sprite:
		sprite.modulate = Color.WHITE
		if data.sprite_texture != null:
			sprite.texture = data.sprite_texture

	if hp_progress_bar:
		hp_progress_bar.max_value = data.max_hp
		_update_hp_ui()
	if hp_label:
		hp_label.text = str(current_hp)

	if not is_in_group("enemies"):
		add_to_group("enemies")
	visible = true
	set_physics_process(true)
	if hurt_box:
		hurt_box.set_deferred("monitorable", true)
		hurt_box.set_deferred("monitoring", true)

	_status_sync_timer = 0.0
	_sync_status_icons()


## Đưa quái vào trạng thái ngủ trước khi cất về ObjectPool
func deactivate() -> void:
	is_dead = true

	if _rest_tween and _rest_tween.is_valid():
		_rest_tween.kill()
	_rest_tween = null

	if is_in_group("enemies"):
		remove_from_group("enemies")

	visible = false
	set_physics_process(false)
	if hurt_box:
		hurt_box.set_deferred("monitorable", false)
		hurt_box.set_deferred("monitoring", false)

	_clear_status_icons()


func _reset_all_states() -> void:
	speed_multiplier = 1.0
	freeze_timer = 0.0
	armor_debuff = 0
	armor_debuff_timer = 0.0
	armor_break_vuln = 0.0
	armor_break_timer = 0.0
	is_armor_break_immunity = false
	armor_break_immunity_timer = 0.0

	burn_timer = 0.0
	burn_tick_timer = 0.0
	burn_percent_per_sec = 0.0

	hit_armor = 0
	hit_armor_timer = 0.0
	shield_break_vuln = 0.0
	shield_break_timer = 0.0

	regen_tick_timer = 1.0
	regen_bonus = 0.0
	ultra_regeneration_timer = 0.0
	heal_reduction = 0.0
	heal_reduction_timer = 0.0
	speed_up_timer = 0.0
	total_dmg_taken = 0.0

	is_stun_immunity = data.stun_immunity
	stun_immunity_timer = 0.0
	is_slow_immunity = data.slow_immunity
	slow_immunity_timer = 0.0

	is_immortal = false
	immortal_timer = 0.0
	immortal_cd = data.immortal_skill_cd if data.has_immortal_skill else 0.0
	is_immortal_ready = false

	rest_cd = data.rest_skill_cd if data.has_rest_skill else 0.0
	is_rest_ready = false

	hit_shield = 0
	hit_shield_cd = 0.0
	is_hit_shield_ready = data.has_hit_shield_skill

	if hit_armor_badge:
		hit_armor_badge.visible = false
	if hit_shield_badge:
		hit_shield_badge.visible = false
	_clear_status_icons()


func _clear_status_icons() -> void:
	for slot in _debuff_slots:
		if is_instance_valid(slot):
			slot.visible = false
	for slot in _buff_slots:
		if is_instance_valid(slot):
			slot.visible = false


func _physics_process(delta: float) -> void:
	if is_dead:
		return

	# ========================================
	# Debuff quái
	# ========================================
	if freeze_timer > 0.0:
		freeze_timer -= delta
		if freeze_timer <= 0.0:
			reset_default_speed()

	if armor_debuff_timer > 0.0:
		armor_debuff_timer -= delta
		if armor_debuff_timer <= 0.0:
			armor_debuff = 0
			armor_debuff_timer = 0.0
			_update_status_color()

	if burn_timer > 0.0:
		burn_timer -= delta
		burn_tick_timer -= delta
		if burn_tick_timer <= 0.0:
			burn_tick_timer = 0.5
			_process_nebula_burn_tick()
		if burn_timer <= 0.0:
			burn_timer = 0.0
			burn_percent_per_sec = 0.0
			_update_status_color()

	if hit_armor_timer > 0.0:
		hit_armor_timer -= delta
		if hit_armor_timer <= 0.0:
			hit_armor_timer = 0.0
			cancel_hit_armor()

	if armor_break_timer > 0.0:
		armor_break_timer -= delta
		if armor_break_timer <= 0.0:
			armor_break_timer = 0.0
			armor_break_vuln = 0.0

	if heal_reduction_timer > 0.0:
		heal_reduction_timer -= delta
		if heal_reduction_timer <= 0.0:
			heal_reduction_timer = 0.0
			heal_reduction = 0.0

	# ========================================
	# Trạng thái miễn nhiễm
	# ========================================
	if stun_immunity_timer > 0.0:
		stun_immunity_timer -= delta
		if stun_immunity_timer <= 0.0:
			is_stun_immunity = data.stun_immunity
			stun_immunity_timer = 0.0
			_update_status_color()

	if slow_immunity_timer > 0.0:
		slow_immunity_timer -= delta
		if slow_immunity_timer <= 0.0:
			is_slow_immunity = data.slow_immunity
			slow_immunity_timer = 0.0
			_update_status_color()

	if armor_break_immunity_timer > 0.0:
		armor_break_immunity_timer -= delta
		if armor_break_immunity_timer <= 0.0:
			armor_break_immunity_timer = 0.0
			is_armor_break_immunity = false
			_update_status_color()

	# ========================================
	# Skill quái
	# ========================================
	if regen_tick_timer > 0.0:
		regen_tick_timer -= delta
		if regen_tick_timer <= 0.0:
			self_recovery()
			regen_tick_timer = 1.0

	if is_immortal_ready:
		activate_immortal()

	if immortal_timer > 0.0:
		immortal_timer -= delta
		if immortal_timer <= 0.0:
			cancel_immortal()
			immortal_timer = 0.0

	if immortal_cd > 0.0:
		immortal_cd -= delta
		if immortal_cd <= 0.0:
			immortal_cd = 0.0
			is_immortal_ready = true

	if is_hit_shield_ready:
		activate_shield()

	if shield_break_timer > 0.0:
		shield_break_timer -= delta
		if shield_break_timer <= 0.0:
			shield_break_timer = 0.0
			cancel_break_shield()

	if hit_shield_cd > 0.0:
		hit_shield_cd -= delta
		if hit_shield_cd <= 0.0:
			is_hit_shield_ready = true
			hit_shield_cd = 0.0

	if is_rest_ready:
		activate_rest()

	if ultra_regeneration_timer > 0.0:
		ultra_regeneration_timer -= delta
		if ultra_regeneration_timer <= 0.0:
			ultra_regeneration_timer = 0.0
			regen_bonus = 0.0

	if rest_cd > 0.0:
		rest_cd -= delta
		if rest_cd <= 0.0:
			is_rest_ready = true
			rest_cd = 0.0

	if speed_up_timer > 0.0:
		speed_up_timer -= delta
		if speed_up_timer <= 0.0:
			speed_up_timer = 0.0
			reset_default_speed()

	# Di chuyển theo Path2D
	var move_speed: float = data.move_speed if data else 100.0
	progress += move_speed * speed_multiplier * delta

	# Chỉ cập nhật icon mỗi 0.1 giây thay vì 60 lần/giây
	_status_sync_timer += delta
	if _status_sync_timer >= STATUS_SYNC_INTERVAL:
		_status_sync_timer = 0.0
		_sync_status_icons()

	if progress_ratio >= 1.0:
		reach_base()


func take_damage(damage: float, armor_penetration: float = 0.0) -> void:
	if is_dead:
		return

	if hit_shield > 0:
		hit_shield -= 1
		if hit_shield_label:
			hit_shield_label.text = str(hit_shield)
		if hit_shield <= 0:
			break_shield()
		return

	if not is_armor_break_immunity:
		if hit_armor > 0:
			hit_armor -= 1
			if hit_armor_label:
				hit_armor_label.text = str(hit_armor)
			if hit_armor <= 0:
				apply_armor_break_debuff()

	if is_immortal:
		return

	var base_armor: int = data.armor if data else 0
	var reduced_armor: float = float(max(0, base_armor - armor_debuff))
	var effective_armor: float = reduced_armor * clampf(1.0 - armor_penetration, 0.0, 1.0)
	var final_dmg: float = (damage - effective_armor) * (1.0 + shield_break_vuln) * (1.0 + armor_break_vuln)
	var actual_damage: int = int(max(1.0, final_dmg))

	current_hp -= actual_damage
	_update_hp_ui()
	if current_hp <= 0:
		die()


func apply_nebula_burn(percent_per_sec: float, duration: float) -> void:
	if is_dead:
		return
	burn_percent_per_sec = maxf(burn_percent_per_sec, percent_per_sec)
	burn_timer = maxf(burn_timer, duration)
	if burn_tick_timer <= 0.0:
		burn_tick_timer = 0.5
	_update_status_color()


func _process_nebula_burn_tick() -> void:
	if is_dead or not data or is_immortal:
		return
	var burn_dmg: int = int(clampf(data.max_hp * burn_percent_per_sec * 0.5, 2.0, 25.0))
	current_hp -= burn_dmg
	_update_hp_ui()
	if current_hp <= 0:
		die()


func die() -> void:
	if is_dead:
		return
	is_dead = true
	AudioManager.play_sfx("enemy_die")
	_spawn_death_vfx()
	var reward: int = data.reward_gold if data else 10
	died.emit(reward)
	ObjectPool.return_enemy(self)


func reach_base() -> void:
	if is_dead:
		return
	is_dead = true
	var dmg: int = data.base_damage if data else 1
	reached_base.emit(dmg)
	ObjectPool.return_enemy(self)


func _spawn_death_vfx() -> void:
	ObjectPool.spawn_explosion_vfx(global_position, Vector2(1.5, 1.5), Color(1.0, 0.3, 0.2, 1.0))


func apply_freeze(slow_ratio: float, duration: float) -> void:
	if is_dead:
		return
	if slow_ratio > speed_multiplier:
		return
	if slow_ratio <= 0.05 and is_stun_immunity:
		return
	if slow_ratio > 0.05 and is_slow_immunity:
		return

	var clamped_ratio: float = clampf(slow_ratio, 0.0, 1.0)
	if clamped_ratio <= 0.05:
		var max_hp_val: float = maxf(1.0, float(data.max_hp))
		var ratio_hp: float = max_hp_val / 3100.0
		duration = 0.4 + 0.4 / (1.0 + ratio_hp * ratio_hp)
		stun_immunity_timer = maxf(
			stun_immunity_timer,
			1.0 + 2.0 / (1.0 + (3100.0 * 3100.0) / (0.01 + max_hp_val * max_hp_val))
		)
		is_stun_immunity = true

	if clamped_ratio == speed_multiplier:
		freeze_timer = maxf(freeze_timer, duration)
	else:
		speed_multiplier = clamped_ratio
		freeze_timer = duration
	_update_status_color()


func apply_armor_debuff(reduction_amount: int, duration: float) -> void:
	if is_dead:
		return
	armor_debuff = max(armor_debuff, reduction_amount)
	armor_debuff_timer = maxf(armor_debuff_timer, duration)
	_update_status_color()


func apply_hit_armor(duration: float = 1.0) -> void:
	if is_armor_break_immunity or not data or data.armor <= 0:
		return

	if hit_armor <= 0:
		hit_armor = data.armor
		if hit_armor_badge:
			hit_armor_badge.visible = true
		if hit_armor_label:
			hit_armor_label.text = str(hit_armor)
	hit_armor_timer = duration
	_update_status_color()


func cancel_hit_armor() -> void:
	hit_armor = 0
	hit_armor_timer = 0.0
	if hit_armor_badge:
		hit_armor_badge.visible = false
	_update_status_color()


func apply_armor_break_debuff(duration: float = 5.0) -> void:
	if is_dead or not data:
		return
	if hit_armor_badge:
		hit_armor_badge.visible = false
	var multipliar: float = float(data.armor) / 100.0
	armor_break_vuln = multipliar
	armor_break_timer = duration
	is_armor_break_immunity = true
	armor_break_immunity_timer = duration
	apply_armor_debuff(data.armor, duration)
	apply_freeze(1.0 - multipliar, duration)
	_update_status_color()


func apply_heal_reduction(multipliar_reduction: float, duration: float) -> void:
	if is_dead:
		return
	heal_reduction = multipliar_reduction
	heal_reduction_timer = duration
	_update_status_color()


func reset_default_speed() -> void:
	speed_multiplier = 1.0
	freeze_timer = 0.0
	_update_status_color()


func _update_status_color() -> void:
	if not sprite:
		return

	if burn_timer > 0.0:
		sprite.modulate = Color(0.85, 0.35, 1.0, 1.0)
	elif freeze_timer > 0.0 and armor_debuff_timer > 0.0:
		sprite.modulate = Color(0.75, 0.5, 1.0, 1.0)
	elif freeze_timer > 0.0:
		sprite.modulate = Color(0.3, 0.8, 1.0, 1.0)
	elif armor_debuff_timer > 0.0:
		sprite.modulate = Color(1.0, 0.65, 0.3, 1.0)
	else:
		sprite.modulate = Color.WHITE


# ==========================================
# Skill
# ==========================================
func activate_shield() -> void:
	if is_hit_shield_ready:
		is_hit_shield_ready = false
		hit_shield = max(0, data.hit_shield)
		if hit_shield_badge:
			hit_shield_badge.visible = true
		if hit_shield_label:
			hit_shield_label.text = str(hit_shield)
		is_immortal = true
		is_slow_immunity = data.slow_immunity
		_update_status_color()


func break_shield(duration: float = data.break_shield_duration) -> void:
	if hit_shield_badge:
		hit_shield_badge.visible = false
	is_immortal = false
	hit_shield_cd = maxf(data.hit_shield_skill_cd, duration * 2.0)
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
	_update_status_color()


func activate_immortal() -> void:
	if is_immortal_ready:
		is_immortal_ready = false
		is_immortal = true
		immortal_cd = maxf(immortal_cd, data.immortal_skill_cd)
		immortal_timer = clampf(data.immortal_skill_duration, 0.0, immortal_cd / 1.25)
		_update_status_color()


func cancel_immortal() -> void:
	is_immortal = false
	_update_status_color()


func activate_rest(duration: float = data.rest_skill_duration) -> void:
	if is_rest_ready:
		is_rest_ready = false
		dispel_all_debuff()
		apply_freeze(0.01, 0.4)

		if _rest_tween and _rest_tween.is_valid():
			_rest_tween.kill()
		var current_id: int = spawn_id
		_rest_tween = create_tween()
		_rest_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		_rest_tween.tween_interval(0.5)
		_rest_tween.tween_callback(func():
			if not is_dead and spawn_id == current_id:
				speed_up(1.0, duration - 0.6)
		)

		immune_cc(duration)
		activate_ultra_regeneration(0.3, duration)
		rest_cd = maxf(data.rest_skill_cd, duration * 2.0)
		_update_status_color()


func dispel_all_debuff() -> void:
	armor_break_vuln = 0.0
	armor_break_timer = 0.0
	shield_break_vuln = 0.0
	shield_break_timer = 0.0
	armor_debuff = 0
	armor_debuff_timer = 0.0
	reset_default_speed()


func immune_cc(duration: float) -> void:
	stun_immunity_timer = maxf(stun_immunity_timer, duration)
	slow_immunity_timer = maxf(slow_immunity_timer, duration)
	is_stun_immunity = true
	is_slow_immunity = true
	_update_status_color()


func self_recovery() -> void:
	if not data:
		return
	var hp_bonus: int = int(data.base_regen_percent * data.max_hp * (1.0 + regen_bonus) * (1.0 - heal_reduction))
	if hp_bonus <= 0:
		return
	current_hp = clampi(current_hp + hp_bonus, 0, data.max_hp)
	_update_hp_ui()


func activate_ultra_regeneration(multiplier: float, duration: float) -> void:
	regen_bonus = maxf(multiplier, 0.0)
	ultra_regeneration_timer = maxf(duration, 0.0)


func speed_up(multiplier: float, duration: float) -> void:
	speed_multiplier = 1.0 + multiplier
	speed_up_timer = maxf(speed_up_timer, duration)
	_update_status_color()


func _update_hp_ui() -> void:
	if not hp_progress_bar:
		return
	hp_progress_bar.value = current_hp

	var new_tier: int
	if current_hp <= 100: new_tier = 0
	elif current_hp <= 1000: new_tier = 1
	elif current_hp <= 5000: new_tier = 2
	elif current_hp <= 10000: new_tier = 3
	else: new_tier = 4

	if new_tier == tier:
		return

	tier = new_tier
	hp_progress_bar.add_theme_stylebox_override("fill", _shared_fill_styles[tier])


func _sync_status_icons() -> void:
	_tmp_debuffs.clear()
	if freeze_timer > 0.0:
		if speed_multiplier <= 0.05:
			_tmp_debuffs.append("stun")
		else:
			_tmp_debuffs.append("slow")
	if armor_break_timer > 0.0:
		_tmp_debuffs.append("armor_break")
	if shield_break_timer > 0.0:
		_tmp_debuffs.append("shield_break")
	if burn_timer > 0.0:
		_tmp_debuffs.append("burn")
	if heal_reduction_timer > 0.0:
		_tmp_debuffs.append("heal_reduction")

	_tmp_buffs.clear()
	if is_immortal and hit_shield <= 0:
		_tmp_buffs.append("immortal")
	if ultra_regeneration_timer > 0.0:
		_tmp_buffs.append("ultra_regen")
	if speed_up_timer > 0.0:
		_tmp_buffs.append("speed_up")
	if is_armor_break_immunity:
		_tmp_buffs.append("armor_immune")

	if is_stun_immunity and is_slow_immunity:
		_tmp_buffs.append("cc_immune")
	else:
		if is_slow_immunity:
			_tmp_buffs.append("slow_immune")
		if is_stun_immunity:
			_tmp_buffs.append("stun_immune")

	_update_icon_row(debuff_row, _debuff_slots, _tmp_debuffs)
	_update_icon_row(buff_row, _buff_slots, _tmp_buffs)


func _update_icon_row(container: GridContainer, slots: Array[TextureRect], target_list: Array[String]) -> void:
	if not container:
		return

	var needed: int = target_list.size()
	while slots.size() < needed:
		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.custom_minimum_size = Vector2(25, 25)
		icon.visible = false
		container.add_child(icon)
		slots.append(icon)

	for i in range(slots.size()):
		var slot: TextureRect = slots[i]
		if i < needed:
			var tex: AtlasTexture = _get_status_icon(target_list[i])
			if slot.texture != tex:
				slot.texture = tex
			if not slot.visible:
				slot.visible = true
		else:
			if slot.visible:
				slot.visible = false
