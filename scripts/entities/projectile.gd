class_name Projectile
extends Area2D

const EXPLOSION_FX_PATH: String = "res://scenes/effects/explosion_fx.tscn"

@export var speed: float = 650.0
var damage: float = 10.0
var target: Enemy = null

## 1. Thuộc tính của Tháp Cung Thủ (Archer)
var is_crit: bool = false
var apply_hit_armor: bool = false

## 2. Thuộc tính của Tháp Kiếm / Doanh Trại (Barrack Sword Slash)
var is_sword_slash: bool = false
var slash_level: int = 1
var slash_radius: float = 65.0
var max_slash_targets: int = 3

## 3. Thuộc tính của Tháp Pháp Sư (Wizard Orb)
var is_wizard_magic: bool = false
var wizard_level: int = 1
var armor_penetration: float = 0.0      # Lv1: 0.5 (50%), Lv2 & Lv3: 1.0 (100% True Damage)
var magic_splash_radius: float = 0.0    # Lv2: 75px, Lv3: 95px
var magic_splash_ratio: float = 0.5     # Tỷ lệ sát thương nổ lan vùng phụ
var applies_nebula_burn: bool = false   # Lv3: Đốt 3% Max HP/s trong 3 giây & giật sét 3 mục tiêu
var percent_hp_dmg_bonus: float = 0.0   # dmg tăng theo % max hp
var cap_percent_hp_dmg_bonus: float = 0.0 

@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")
@onready var trail_particles: CPUParticles2D = get_node_or_null("TrailParticles")

## Biến phục vụ Object Pooling
var source_scene: PackedScene = null
var target_spawn_id: int = -1
var is_active: bool = false

var _base_speed: float = 650.0
var _base_sprite_scale: Vector2 = Vector2.ONE
var _base_sprite_modulate: Color = Color.WHITE
var _slash_tween: Tween = null

func _ready() -> void:
	_base_speed = speed
	if sprite:
		_base_sprite_scale = sprite.scale
		_base_sprite_modulate = sprite.modulate

	if not area_entered.is_connected(_on_area_entered):
		area_entered.connect(_on_area_entered)

	# Chờ tower.gd gán xong chỉ số rồi gọi activate()
	set_physics_process(false)

## Kích hoạt đạn sau khi lấy từ ObjectPool và đã gán đủ thuộc tính từ tower.gd
func activate() -> void:
	is_active = true
	visible = true

	# 1. Luôn khôi phục ngoại hình gốc trước khi áp hiệu ứng mới
	if sprite:
		sprite.scale = _base_sprite_scale
		sprite.modulate = _base_sprite_modulate

	# 2. Nhánh KIẾM KHÍ (Tháp Kiếm / Doanh Trại): Bung AoE tại chỗ, không bay
	if is_sword_slash:
		set_physics_process(false)
		set_deferred("monitoring", false)
		if trail_particles:
			trail_particles.emitting = false
		_execute_sword_slash_aoe()
		return

	# 3. Nhánh ĐẠN BAY (Tháp Cung & Tháp Pháp Sư): Áp ngoại hình theo Crit / Level
	if is_crit and sprite:
		sprite.scale = _base_sprite_scale * 1.35
		sprite.modulate = Color(1.0, 0.85, 0.2, 1.0)
	elif is_wizard_magic and sprite:
		if wizard_level == 2:
			sprite.scale = _base_sprite_scale * 1.2
			sprite.modulate = Color(0.5, 0.85, 1.0, 1.0)
		elif wizard_level >= 3:
			sprite.scale = _base_sprite_scale * 1.4
			sprite.modulate = Color(0.9, 0.35, 1.0, 1.0)

	# Xoay mũi đạn hướng ngay về mục tiêu từ frame đầu tiên
	if is_instance_valid(target):
		rotation = (target.global_position - global_position).angle()

	# Khởi động lại vệt sáng đuôi đạn sau khi đã đặt global_position mới
	if trail_particles:
		trail_particles.restart()
		trail_particles.emitting = true

	set_physics_process(true)
	set_deferred("monitoring", true)


## Đưa đạn về trạng thái ngủ và reset sạch toàn bộ thuộc tính trước khi cất vào Pool
func deactivate() -> void:
	is_active = false
	visible = false
	set_physics_process(false)
	set_deferred("monitoring", false)

	if _slash_tween and _slash_tween.is_valid():
		_slash_tween.kill()
	_slash_tween = null

	if trail_particles:
		trail_particles.emitting = false

	# Reset toàn bộ chỉ số của cả 3 loại tháp về mặc định
	speed = _base_speed
	damage = 10.0
	target = null
	target_spawn_id = -1

	is_crit = false
	apply_hit_armor = false

	is_sword_slash = false
	slash_level = 1
	slash_radius = 65.0
	max_slash_targets = 3

	is_wizard_magic = false
	wizard_level = 1
	armor_penetration = 0.0
	magic_splash_radius = 0.0
	magic_splash_ratio = 0.5
	applies_nebula_burn = false
	percent_hp_dmg_bonus = 0.0
	cap_percent_hp_dmg_bonus = 0.0
	
func _physics_process(delta: float) -> void:
	if not is_active or is_sword_slash:
		return

	if not is_instance_valid(target) or target.is_dead or target.spawn_id != target_spawn_id:
		ObjectPool.return_projectile(self)
		return

	var target_pos: Vector2 = target.global_position
	var direction: Vector2 = (target_pos - global_position).normalized()

	global_position += direction * speed * delta
	rotation = direction.angle()


func set_target(enemy: Enemy) -> void:
	target = enemy
	target_spawn_id = enemy.spawn_id if is_instance_valid(enemy) else -1


func _on_area_entered(area: Area2D) -> void:
	if not is_active or is_sword_slash:
		return
	var enemy: Enemy = area.get_owner() as Enemy
	if not enemy:
		enemy = area.get_parent() as Enemy

	if enemy and enemy == target and not enemy.is_dead and enemy.spawn_id == target_spawn_id:
		hit_target(enemy)


## Xử lý khi đạn chạm mục tiêu chính (Cung Thủ & Pháp Sư)
func hit_target(enemy: Enemy) -> void:
	if not is_active:
		return
	is_active = false
	
	AudioManager.play_sfx("projectile_hit")
	var final_damage: float = damage
	if apply_hit_armor:
		enemy.apply_hit_armor()
	if is_crit:
		final_damage *= 2.0
		
	# Nếu là đạn của Tháp Pháp Sư -> Kích hoạt hiệu ứng phép thuật theo Level
	if is_wizard_magic:
		_handle_wizard_magic_impact(enemy, final_damage)
	else:
		enemy.take_damage(final_damage, armor_penetration)
		_spawn_hit_vfx(global_position, Vector2(0.7, 0.7), Color(1.0, 0.6, 0.1, 1.0))
		
	ObjectPool.return_projectile(self)


## Xử lý Nổ lan (Lv2) và Hủy Diệt Tinh Vân + Giật năng lượng (Lv3) của Tháp Pháp Sư
func _handle_wizard_magic_impact(main_enemy: Enemy, main_damage: float) -> void:
	var m_dmg = main_damage + clampf(main_enemy.data.max_hp*percent_hp_dmg_bonus, 0, cap_percent_hp_dmg_bonus)
	main_enemy.take_damage(m_dmg, armor_penetration)
	var impact_pos: Vector2 = main_enemy.global_position
	var vfx_color := Color(0.6, 0.4, 1.0, 1.0) if wizard_level < 3 else Color(0.95, 0.25, 1.0, 1.0)
	var vfx_scale := Vector2(0.85, 0.85) if wizard_level == 1 else Vector2(1.25, 1.25)
	_spawn_hit_vfx(impact_pos, vfx_scale, vfx_color)
	
	# Level 3: Đốt máu mục tiêu chính theo % Max HP (6% mỗi giây trong 3.5 giây)
	if applies_nebula_burn and is_instance_valid(main_enemy) and not main_enemy.is_dead:
		main_enemy.apply_nebula_burn(0.06, 3.5)
		
	# Level 2 & Level 3: Nổ lan sát thương chuẩn ra xung quanh
	if magic_splash_radius > 0.0:
		var all_enemies = get_tree().get_nodes_in_group("enemies")
		var radius_sq: float = magic_splash_radius * magic_splash_radius
		var chain_count: int = 0
		var max_chains: int = 3 # Level 3 giật tia năng lượng Tinh Vân sang tối đa 3 mục tiêu phụ
		
		for node in all_enemies:
			var other: Enemy = node as Enemy
			if is_instance_valid(other) and not other.is_dead and other != main_enemy:
				if impact_pos.distance_squared_to(other.global_position) <= radius_sq:
					# Gây sát thương nổ lan xuyên 100% giáp
					var o_dmg = main_damage + clampf(other.data.max_hp*percent_hp_dmg_bonus, 0, cap_percent_hp_dmg_bonus)
					other.take_damage(o_dmg * magic_splash_ratio, armor_penetration)
					
					# Nếu là Level 3: Giật sét Tinh Vân và đốt máu luôn các mục tiêu phụ
					if applies_nebula_burn and chain_count < max_chains:
						chain_count += 1
						_spawn_nebula_lightning_line(impact_pos, other.global_position)
						_spawn_hit_vfx(other.global_position, Vector2(0.75, 0.75), vfx_color)
						if not other.is_dead:
							other.apply_nebula_burn(0.03, 2.5)


## Vẽ tia sét năng lượng Tinh Vân nối từ mục tiêu chính sang mục tiêu phụ ở Level 3 (qua ObjectPool)
func _spawn_nebula_lightning_line(from_pos: Vector2, to_pos: Vector2) -> void:
	ObjectPool.spawn_lightning_vfx(from_pos, to_pos, Color(0.95, 0.4, 1.0, 0.95), 0.22)


## Xử lý nhát chém Kiếm Khí AoE của Hiệp sĩ theo 3 Level
func _execute_sword_slash_aoe() -> void:
	AudioManager.play_sfx("projectile_hit")
	
	if _slash_tween and _slash_tween.is_valid():
		_slash_tween.kill()

	if sprite:
		var start_scale: Vector2 = _base_sprite_scale
		if slash_level == 2:
			sprite.modulate = Color(0.4, 0.9, 1.0, 1.0)
			start_scale *= 1.25
		elif slash_level >= 3:
			sprite.modulate = Color(1.0, 0.55, 0.15, 1.0)
			start_scale *= 1.5

		sprite.scale = start_scale * 0.5
		_slash_tween = create_tween()
		_slash_tween.set_parallel(true)
		_slash_tween.tween_property(sprite, "scale", start_scale * 1.35, 0.2)
		_slash_tween.tween_property(sprite, "modulate:a", 0.0, 0.22)
		_slash_tween.chain().tween_callback(func(): ObjectPool.return_projectile(self))
	else:
		_slash_tween = create_tween()
		_slash_tween.tween_interval(0.1)
		_slash_tween.tween_callback(func(): ObjectPool.return_projectile(self))

	var hit_enemies: Array[Enemy] = []
	if is_instance_valid(target) and not target.is_dead:
		hit_enemies.append(target)
		
	var all_enemies = get_tree().get_nodes_in_group("enemies")
	var radius_sq: float = slash_radius * slash_radius
	
	for node in all_enemies:
		if hit_enemies.size() >= max_slash_targets:
			break
		var e: Enemy = node as Enemy
		if is_instance_valid(e) and not e.is_dead and e != target:
			if global_position.distance_squared_to(e.global_position) <= radius_sq:
				hit_enemies.append(e)

	for e in hit_enemies:
		if not is_instance_valid(e) or e.is_dead:
			continue
			
		if slash_level >= 3:
			pass
			e.apply_heal_reduction(0.8,2)
			
		# Gây sát thương và hiện VFX trước
		e.take_damage(damage)
		_spawn_hit_vfx(e.global_position, Vector2(0.85, 0.85), Color(1.0, 0.85, 0.4, 1.0))
		
		# Nếu sau nhát chém mà quái đã chết thì bỏ qua hiệu ứng khống chế
		if not is_instance_valid(e) or e.is_dead:
			continue
			
		if slash_level >= 3:
			e.apply_freeze(0.01, 0.8)
			var enemy_ref: WeakRef = weakref(e)
			var enemy_spawn_id: int = e.spawn_id
			get_tree().create_timer(0.8).timeout.connect(func():
				var valid_e: Enemy = enemy_ref.get_ref() as Enemy
				if is_instance_valid(valid_e) and not valid_e.is_dead and valid_e.spawn_id == enemy_spawn_id:
					valid_e.apply_freeze(0.55, 2.0)
			)
		elif slash_level == 2:
			e.apply_freeze(0.65, 2.0)
		else:
			e.apply_freeze(0.75, 1.2)

func _spawn_hit_vfx(pos: Vector2, fx_scale: Vector2, fx_color: Color) -> void:
	if is_crit:
		ObjectPool.spawn_explosion_vfx(pos, Vector2(1.1, 1.1), Color(1.0, 0.8, 0.1, 1.0))
	else:
		ObjectPool.spawn_explosion_vfx(pos, fx_scale, fx_color)
