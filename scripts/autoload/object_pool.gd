extends Node

const EXPLOSION_FX_SCENE: PackedScene = preload("res://scenes/effects/explosion_fx.tscn")
const MAX_ACTIVE_EXPLOSIONS: int = 24
const MAX_ACTIVE_LIGHTNINGS: int = 16

## Kho chứa quái vật đang rảnh (dùng chung 1 template enemy_base.tscn)
var _enemy_pool: Array[Enemy] = []

## Kho chứa đạn phân loại theo đường dẫn PackedScene
var _projectile_pools: Dictionary = {}

## Kho chứa hiệu ứng nổ (CPUParticles2D) & tia sét (Line2D)
var _explosion_pool: Array[CPUParticles2D] = []
var _active_explosions: int = 0

var _lightning_pool: Array[Line2D] = []
var _active_lightnings: Array[Dictionary] = []

## Node chứa các thực thể
var _enemy_container: Node
var _projectile_container: Node
var _vfx_container: Node2D


func _ready() -> void:
	_enemy_container = Node.new()
	_enemy_container.name = "PooledEnemies"
	add_child(_enemy_container)

	_projectile_container = Node.new()
	_projectile_container.name = "PooledProjectiles"
	add_child(_projectile_container)

	_vfx_container = Node2D.new()
	_vfx_container.name = "PooledVFX"
	_vfx_container.z_index = 10
	add_child(_vfx_container)

	prewarm_vfx(16, 12)


func _process(delta: float) -> void:
	if _active_lightnings.is_empty():
		return

	# Cập nhật độ mờ tia sét thay vì cấp phát create_tween() cho từng tia
	for i in range(_active_lightnings.size() - 1, -1, -1):
		var item: Dictionary = _active_lightnings[i]
		var line: Variant = item["line"]
		if not is_instance_valid(line):
			_active_lightnings.remove_at(i)
			continue

		var time_left: float = item["time_left"] - delta
		if time_left <= 0.0:
			line.visible = false
			_active_lightnings.remove_at(i)
			_lightning_pool.append(line)
		else:
			item["time_left"] = time_left
			line.modulate.a = time_left / item["duration"]


# ==============================================================================
# 1. KHỞI TẠO SẴN (PRE-WARM)
# ==============================================================================

func prewarm_enemies(enemy_scene: PackedScene, count: int) -> void:
	if not enemy_scene:
		return
	for i in range(count):
		var enemy := enemy_scene.instantiate() as Enemy
		if enemy:
			_enemy_container.add_child(enemy)
			enemy.deactivate()
			_enemy_pool.append(enemy)


func prewarm_projectiles(proj_scene: PackedScene, count: int) -> void:
	if not proj_scene:
		return
	var key: String = proj_scene.resource_path
	if not _projectile_pools.has(key):
		_projectile_pools[key] = []

	var pool: Array = _projectile_pools[key]
	for i in range(count):
		var proj := proj_scene.instantiate() as Projectile
		if proj:
			proj.source_scene = proj_scene
			_projectile_container.add_child(proj)
			proj.deactivate()
			pool.append(proj)


func prewarm_vfx(explosion_count: int = 16, lightning_count: int = 12) -> void:
	while _explosion_pool.size() < explosion_count:
		var fx := _create_pooled_explosion()
		if fx:
			_explosion_pool.append(fx)
		else:
			break

	while _lightning_pool.size() < lightning_count:
		_lightning_pool.append(_create_pooled_lightning())


func _create_pooled_explosion() -> CPUParticles2D:
	if not EXPLOSION_FX_SCENE:
		return null
	var fx := EXPLOSION_FX_SCENE.instantiate() as CPUParticles2D
	if not fx:
		return null
	if "is_pooled" in fx:
		fx.is_pooled = true
	fx.visible = false
	fx.emitting = false
	fx.z_index = 0
	_vfx_container.add_child(fx)
	return fx


func _create_pooled_lightning() -> Line2D:
	var line := Line2D.new()
	line.width = 4.0
	line.z_index = 1
	line.visible = false
	line.points = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	_vfx_container.add_child(line)
	return line


# ==============================================================================
# 2. QUẢN LÝ POOL QUÁI VẬT (ENEMIES)
# ==============================================================================

func get_enemy(enemy_scene: PackedScene, target_path: Path2D) -> Enemy:
	if not enemy_scene or not target_path:
		return null

	var enemy: Enemy = null
	while not _enemy_pool.is_empty():
		var candidate: Variant = _enemy_pool.pop_back()
		if is_instance_valid(candidate):
			enemy = candidate
			break

	if enemy == null:
		var inst: Node = enemy_scene.instantiate() # Giữ tham chiếu node vừa tạo để dọn ngay nếu sai kiểu
		enemy = inst as Enemy # Ép kiểu sang Enemy
		if not enemy:
			if inst: inst.free()
			return null
	else:
		if enemy.get_parent():
			enemy.get_parent().remove_child(enemy)

	target_path.add_child(enemy)
	return enemy


func return_enemy(enemy: Enemy) -> void:
	if not is_instance_valid(enemy):
		return
	enemy.deactivate()
	call_deferred("_finalize_return_enemy", enemy)


func _finalize_return_enemy(enemy: Variant) -> void:
	if not is_instance_valid(enemy):
		return
	if enemy.get_parent() != _enemy_container:
		if enemy.get_parent():
			enemy.get_parent().remove_child(enemy)
		_enemy_container.add_child(enemy)
	if not _enemy_pool.has(enemy):
		_enemy_pool.append(enemy)


# ==============================================================================
# 3. QUẢN LÝ POOL ĐẠN (PROJECTILES)
# ==============================================================================

func get_projectile(proj_scene: PackedScene, parent_node: Node) -> Projectile:
	if not proj_scene or not parent_node:
		return null

	var key: String = proj_scene.resource_path
	if not _projectile_pools.has(key):
		_projectile_pools[key] = []

	var pool: Array = _projectile_pools[key]
	var proj: Projectile = null

	while not pool.is_empty():
		var candidate: Variant = pool.pop_back()
		if is_instance_valid(candidate):
			proj = candidate
			break

	if proj == null:
		var inst: Node = proj_scene.instantiate() # Giữ tham chiếu node vừa tạo để dọn ngay nếu sai kiểu
		proj = inst as Projectile # Ép kiểu sang Projectile
		if not proj:
			if inst: inst.free()
			return null
		proj.source_scene = proj_scene
	else:
		if proj.get_parent():
			proj.get_parent().remove_child(proj)

	parent_node.add_child(proj)
	return proj


func return_projectile(proj: Projectile) -> void:
	if not is_instance_valid(proj):
		return
	proj.deactivate()
	call_deferred("_finalize_return_projectile", proj)


func _finalize_return_projectile(proj: Variant) -> void:
	if not is_instance_valid(proj):
		return
	if proj.source_scene == null:
		proj.queue_free()
		return

	var key: String = proj.source_scene.resource_path
	if not _projectile_pools.has(key):
		_projectile_pools[key] = []

	if proj.get_parent() != _projectile_container:
		if proj.get_parent():
			proj.get_parent().remove_child(proj)
		_projectile_container.add_child(proj)

	var pool: Array = _projectile_pools[key]
	if not pool.has(proj):
		pool.append(proj)


# ==============================================================================
# 4. QUẢN LÝ POOL VFX (NỔ HẠT & TIA SÉT PHÁP SƯ)
# ==============================================================================

func spawn_explosion_vfx(pos: Vector2, fx_scale: Vector2, fx_color: Color) -> void:
	if _active_explosions >= MAX_ACTIVE_EXPLOSIONS:
		return

	var fx: CPUParticles2D = null
	while not _explosion_pool.is_empty():
		var candidate: Variant = _explosion_pool.pop_back()
		if is_instance_valid(candidate):
			fx = candidate
			break

	if fx == null:
		fx = _create_pooled_explosion()
		if not fx:
			return

	_active_explosions += 1
	if fx.has_method("play_at"):
		fx.play_at(pos, fx_scale, fx_color)
	else:
		fx.global_position = pos
		fx.scale = fx_scale
		fx.color = fx_color
		fx.visible = true
		fx.restart()
		fx.emitting = true


func return_explosion_vfx(fx: CPUParticles2D) -> void:
	if not is_instance_valid(fx):
		return
	fx.emitting = false
	fx.visible = false
	_active_explosions = max(0, _active_explosions - 1)
	if not _explosion_pool.has(fx):
		_explosion_pool.append(fx)


func spawn_lightning_vfx(
	from_pos: Vector2,
	to_pos: Vector2,
	line_color: Color = Color(0.95, 0.4, 1.0, 0.95),
	duration: float = 0.22
) -> void:
	if _active_lightnings.size() >= MAX_ACTIVE_LIGHTNINGS:
		return

	var line: Line2D = null
	while not _lightning_pool.is_empty():
		var candidate: Variant = _lightning_pool.pop_back()
		if is_instance_valid(candidate):
			line = candidate
			break

	if line == null:
		line = _create_pooled_lightning()

	var mid_pos: Vector2 = (from_pos + to_pos) * 0.5 + Vector2(randf_range(-14.0, 14.0), randf_range(-14.0, 14.0))
	line.set_point_position(0, from_pos)
	line.set_point_position(1, mid_pos)
	line.set_point_position(2, to_pos)
	line.default_color = line_color
	line.modulate.a = 1.0
	line.visible = true

	_active_lightnings.append({
		"line": line,
		"time_left": duration,
		"duration": maxf(0.01, duration)
	})


# ==============================================================================
# 5. DỌN DẸP KHI RỜI MÀN CHƠI / CHƠI LẠI
# ==============================================================================

func clear_all() -> void:
	for enemy in _enemy_pool:
		if is_instance_valid(enemy):
			enemy.queue_free()
	_enemy_pool.clear()

	for key in _projectile_pools.keys():
		for proj in _projectile_pools[key]:
			if is_instance_valid(proj):
				proj.queue_free()
	_projectile_pools.clear()

	# Thu hồi sạch toàn bộ VFX đang hiển thị về trạng thái ẩn (không phát sinh Orphan Node)
	for child in _vfx_container.get_children():
		if child is CPUParticles2D:
			var fx := child as CPUParticles2D
			fx.emitting = false
			fx.visible = false
			if not _explosion_pool.has(fx):
				_explosion_pool.append(fx)
		elif child is Line2D:
			var line := child as Line2D
			line.visible = false
			if not _lightning_pool.has(line):
				_lightning_pool.append(line)

	_active_explosions = 0
	_active_lightnings.clear()
