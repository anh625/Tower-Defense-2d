extends GutTest

## Phần 2A: Unit Test bao phủ logic trong res://scripts/autoload/object_pool.gd
## Sử dụng instance ObjectPool độc lập để không làm ảnh hưởng Autoload ObjectPool toàn cục.

const OBJECT_POOL_SCRIPT := preload("res://scripts/autoload/object_pool.gd")
const MOCK_PROJ_A_PATH: String = "user://__gut_mock_proj_a.tscn"
const MOCK_PROJ_B_PATH: String = "user://__gut_mock_proj_b.tscn"

var _pool: Node
var _mock_enemy_scene: PackedScene
var _mock_invalid_scene: PackedScene
var _mock_proj_a_scene: PackedScene
var _mock_proj_b_scene: PackedScene


func before_all() -> void:
	_mock_enemy_scene = _pack_node_to_scene(Enemy.new())
	_mock_invalid_scene = _pack_node_to_scene(Node2D.new())
	_mock_proj_a_scene = _save_and_load_mock_projectile_scene(MOCK_PROJ_A_PATH)
	_mock_proj_b_scene = _save_and_load_mock_projectile_scene(MOCK_PROJ_B_PATH)


func after_all() -> void:
	if FileAccess.file_exists(MOCK_PROJ_A_PATH):
		DirAccess.remove_absolute(MOCK_PROJ_A_PATH)
	if FileAccess.file_exists(MOCK_PROJ_B_PATH):
		DirAccess.remove_absolute(MOCK_PROJ_B_PATH)


func before_each() -> void:
	_pool = OBJECT_POOL_SCRIPT.new()
	add_child_autofree(_pool)


func after_each() -> void:
	if is_instance_valid(_pool):
		_pool.clear_all()


func _pack_node_to_scene(node: Node) -> PackedScene:
	var scene := PackedScene.new()
	var err: Error = scene.pack(node)
	node.free()
	assert_eq(err, OK, "Không thể đóng gói node mẫu thành PackedScene")
	return scene


func _save_and_load_mock_projectile_scene(path: String) -> PackedScene:
	var scene := _pack_node_to_scene(Projectile.new())
	var save_err: Error = ResourceSaver.save(scene, path)
	assert_eq(save_err, OK, "Không thể lưu mock Projectile scene tại: " + path)
	var loaded := load(path) as PackedScene
	assert_not_null(loaded, "Không thể load lại mock Projectile scene tại: " + path)
	return loaded


# ==============================================================================
# NHÓM 1: KHỞI TẠO & PRE-WARM
# ==============================================================================

func test_ready_creates_containers_and_prewarms_vfx() -> void:
	assert_not_null(_pool._enemy_container)
	assert_eq(_pool._enemy_container.name, "PooledEnemies")
	assert_not_null(_pool._projectile_container)
	assert_eq(_pool._projectile_container.name, "PooledProjectiles")
	assert_not_null(_pool._vfx_container)
	assert_eq(_pool._vfx_container.name, "PooledVFX")
	assert_eq(_pool._vfx_container.z_index, 10)
	assert_eq(_pool._explosion_pool.size(), 16, "Mặc định phải prewarm 16 hiệu ứng nổ")
	assert_eq(_pool._lightning_pool.size(), 12, "Mặc định phải prewarm 12 tia sét")


func test_prewarm_enemies_null_guard_and_normal() -> void:
	_pool.prewarm_enemies(null, 5)
	assert_eq(_pool._enemy_pool.size(), 0)

	_pool.prewarm_enemies(_mock_enemy_scene, 3)
	assert_eq(_pool._enemy_pool.size(), 3)
	assert_eq(_pool._enemy_container.get_child_count(), 3)
	for e in _pool._enemy_pool:
		assert_false(e.visible, "Enemy trong pool phải bị ẩn sau deactivate()")


func test_prewarm_projectiles_null_guard_and_normal() -> void:
	_pool.prewarm_projectiles(null, 5)
	assert_eq(_pool._projectile_pools.size(), 0)

	_pool.prewarm_projectiles(_mock_proj_a_scene, 4)
	var key: String = _mock_proj_a_scene.resource_path
	assert_has(_pool._projectile_pools, key)
	assert_eq(_pool._projectile_pools[key].size(), 4)
	assert_eq(_pool._projectile_container.get_child_count(), 4)
	for p in _pool._projectile_pools[key]:
		assert_eq(p.source_scene, _mock_proj_a_scene)
		assert_false(p.visible, "Projectile trong pool phải bị ẩn sau deactivate()")


func test_prewarm_vfx_tops_up_without_shrinking_or_overallocating() -> void:
	# Sau _ready() đang có 16 nổ, 12 sét
	_pool.prewarm_vfx(20, 15)
	assert_eq(_pool._explosion_pool.size(), 20)
	assert_eq(_pool._lightning_pool.size(), 15)

	# Gọi nhỏ hơn số hiện có -> không thay đổi
	_pool.prewarm_vfx(5, 5)
	assert_eq(_pool._explosion_pool.size(), 20)
	assert_eq(_pool._lightning_pool.size(), 15)


# ==============================================================================
# NHÓM 2: POOL QUÁI VẬT (ENEMIES)
# ==============================================================================

func test_get_enemy_null_and_invalid_scene_guards() -> void:
	var path := Path2D.new()
	add_child_autofree(path)

	assert_null(_pool.get_enemy(null, path))
	assert_null(_pool.get_enemy(_mock_enemy_scene, null))
	assert_null(_pool.get_enemy(_mock_invalid_scene, path))


func test_get_enemy_skips_invalid_reuses_pooled_and_instantiates_when_empty() -> void:
	var path := Path2D.new()
	add_child_autofree(path)

	_pool.prewarm_enemies(_mock_enemy_scene, 1)
	var pooled_enemy: Enemy = _pool._enemy_pool[0]

	# Chèn thêm 1 node Enemy đã free() vào cuối mảng để pop_back() gặp trước
	var freed_enemy := Enemy.new()
	_pool._enemy_pool.append(freed_enemy) # Thêm vào pool lúc node còn hợp lệ
	freed_enemy.free() # Sau đó mới hủy để mô phỏng phần tử hỏng nằm sẵn trong pool

	var reused: Enemy = _pool.get_enemy(_mock_enemy_scene, path)
	assert_same(reused, pooled_enemy, "Phải bỏ qua instance hỏng và tái sử dụng Enemy hợp lệ")
	assert_eq(reused.get_parent(), path)
	assert_eq(_pool._enemy_pool.size(), 0)

	# Lấy tiếp khi pool đã rỗng -> tự tạo instance mới
	var extra: Enemy = _pool.get_enemy(_mock_enemy_scene, path)
	assert_not_null(extra)
	assert_ne(extra, pooled_enemy)
	assert_eq(extra.get_parent(), path)


func test_return_enemy_deferred_lifecycle_dedup_and_freed_guard() -> void:
	var path := Path2D.new()
	add_child_autofree(path)

	# Guard null & đã free()
	_pool.return_enemy(null)
	var doomed_enemy: Enemy = _pool.get_enemy(_mock_enemy_scene, path) # Tạo Enemy hợp lệ để gọi return_enemy()
	_pool.return_enemy(doomed_enemy) # Xếp lịch call_deferred("_finalize_return_enemy", doomed_enemy)
	doomed_enemy.free() # Hủy ngay trước khi deferred chạy để kiểm thử guard is_instance_valid()
	await wait_process_frames(2) # Chờ deferred chạy xong và xác nhận không bị thêm vào pool
	assert_eq(_pool._enemy_pool.size(), 0)

	# Trả hợp lệ 2 lần liên tiếp -> không bị lặp trong pool
	var enemy: Enemy = _pool.get_enemy(_mock_enemy_scene, path)
	_pool.return_enemy(enemy)
	_pool.return_enemy(enemy)
	assert_false(enemy.visible, "return_enemy() phải deactivate ngay trong cùng frame")

	await wait_process_frames(2)

	assert_eq(enemy.get_parent(), _pool._enemy_container)
	assert_eq(_pool._enemy_pool.size(), 1, "Không được chèn trùng Enemy vào pool")
	assert_same(_pool._enemy_pool[0], enemy)


# ==============================================================================
# NHÓM 3: POOL ĐẠN (PROJECTILES)
# ==============================================================================

func test_get_projectile_guards_separation_skip_invalid_and_expand() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)

	assert_null(_pool.get_projectile(null, holder))
	assert_null(_pool.get_projectile(_mock_proj_a_scene, null))
	assert_null(_pool.get_projectile(_mock_invalid_scene, holder))

	_pool.prewarm_projectiles(_mock_proj_a_scene, 1)
	_pool.prewarm_projectiles(_mock_proj_b_scene, 1)
	var proj_a_orig: Projectile = _pool._projectile_pools[_mock_proj_a_scene.resource_path][0]
	var proj_b_orig: Projectile = _pool._projectile_pools[_mock_proj_b_scene.resource_path][0]

	var freed_proj := Projectile.new()
	freed_proj.free()
	_pool._projectile_pools[_mock_proj_a_scene.resource_path].append(freed_proj)

	var got_a: Projectile = _pool.get_projectile(_mock_proj_a_scene, holder)
	var got_b: Projectile = _pool.get_projectile(_mock_proj_b_scene, holder)
	assert_same(got_a, proj_a_orig, "Phải lấy đúng đạn loại A và bỏ qua ref hỏng")
	assert_same(got_b, proj_b_orig, "Phải tách riêng ngăn pool cho đạn loại B")
	assert_eq(got_a.get_parent(), holder)

	# Lấy thêm khi ngăn A rỗng -> tạo mới và gán source_scene
	var extra_a: Projectile = _pool.get_projectile(_mock_proj_a_scene, holder)
	assert_not_null(extra_a)
	assert_ne(extra_a, proj_a_orig)
	assert_eq(extra_a.source_scene, _mock_proj_a_scene)


func test_return_projectile_dedup_and_null_source_scene_frees() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)

	_pool.return_projectile(null)

	# Đạn hợp lệ trả trùng 2 lần -> chỉ vào pool 1 lần
	var proj: Projectile = _pool.get_projectile(_mock_proj_a_scene, holder)
	_pool.return_projectile(proj)
	_pool.return_projectile(proj)
	assert_false(proj.visible)

	# Đạn không có source_scene -> bị queue_free() thay vì đưa lại vào pool
	var orphan_proj := Projectile.new()
	orphan_proj.source_scene = null
	holder.add_child(orphan_proj)
	_pool.return_projectile(orphan_proj)

	await wait_process_frames(2)

	var key: String = _mock_proj_a_scene.resource_path
	assert_eq(proj.get_parent(), _pool._projectile_container)
	assert_eq(_pool._projectile_pools[key].size(), 1)
	assert_false(is_instance_valid(orphan_proj), "Đạn thiếu source_scene phải bị queue_free()")


# ==============================================================================
# NHÓM 4: POOL VFX (EXPLOSIONS & LIGHTNINGS) & _process()
# ==============================================================================

func test_spawn_explosion_vfx_play_at_and_fallback_branch() -> void:
	var count_before: int = _pool._explosion_pool.size()
	_pool.spawn_explosion_vfx(Vector2(120.0, 80.0), Vector2(1.5, 1.5), Color.YELLOW)
	assert_eq(_pool._explosion_pool.size(), count_before - 1)
	assert_eq(_pool._active_explosions, 1)

	# Nhánh fallback: CPUParticles2D thuần không có phương thức play_at()
	var plain_fx := CPUParticles2D.new()
	_pool._vfx_container.add_child(plain_fx)
	_pool._explosion_pool.append(plain_fx)
	_pool.spawn_explosion_vfx(Vector2(40.0, 60.0), Vector2(2.0, 2.0), Color.CYAN)

	assert_eq(plain_fx.global_position, Vector2(40.0, 60.0))
	assert_eq(plain_fx.scale, Vector2(2.0, 2.0))
	assert_eq(plain_fx.color, Color.CYAN)
	assert_true(plain_fx.visible)
	assert_true(plain_fx.emitting)
	assert_eq(_pool._active_explosions, 2)


func test_spawn_explosion_vfx_empty_pool_and_max_limit() -> void:
	_pool._explosion_pool.clear()
	for i in range(24):
		_pool.spawn_explosion_vfx(Vector2(float(i) * 10.0, 0.0), Vector2.ONE, Color.WHITE)
	assert_eq(_pool._active_explosions, 24)

	# Vượt trần MAX_ACTIVE_EXPLOSIONS (24) -> bỏ qua
	_pool.spawn_explosion_vfx(Vector2(999.0, 999.0), Vector2.ONE, Color.RED)
	assert_eq(_pool._active_explosions, 24)


func test_return_explosion_vfx_clamps_zero_and_deduplicates() -> void:
	_pool.return_explosion_vfx(null)

	var fx: CPUParticles2D = _pool._explosion_pool.pop_back()
	fx.visible = true
	fx.emitting = true
	_pool._active_explosions = 0

	_pool.return_explosion_vfx(fx)
	assert_false(fx.visible)
	assert_false(fx.emitting)
	assert_eq(_pool._active_explosions, 0, "_active_explosions không được giảm xuống số âm")

	var size_after_first: int = _pool._explosion_pool.size()
	_pool._active_explosions = 2
	_pool.return_explosion_vfx(fx)
	assert_eq(_pool._active_explosions, 1)
	assert_eq(_pool._explosion_pool.size(), size_after_first, "Không được chèn trùng fx vào pool")


func test_spawn_lightning_vfx_points_and_max_limit() -> void:
	var from_pos := Vector2(10.0, 20.0)
	var to_pos := Vector2(110.0, 60.0)
	_pool.spawn_lightning_vfx(from_pos, to_pos, Color.MAGENTA, 0.3)

	assert_eq(_pool._active_lightnings.size(), 1)
	var line: Line2D = _pool._active_lightnings[0]["line"]
	assert_eq(line.get_point_position(0), from_pos)
	assert_eq(line.get_point_position(2), to_pos)

	var expected_mid: Vector2 = (from_pos + to_pos) * 0.5
	var actual_mid: Vector2 = line.get_point_position(1)
	assert_true(absf(actual_mid.x - expected_mid.x) <= 14.0001, "Độ lệch X điểm giữa phải trong [-14, 14]")
	assert_true(absf(actual_mid.y - expected_mid.y) <= 14.0001, "Độ lệch Y điểm giữa phải trong [-14, 14]")
	assert_eq(line.default_color, Color.MAGENTA)
	assert_almost_eq(line.modulate.a, 1.0, 0.0001)
	assert_true(line.visible)

	# Lấp đầy vượt MAX_ACTIVE_LIGHTNINGS (16) -> bị chặn đúng ở 16
	for i in range(20):
		_pool.spawn_lightning_vfx(Vector2.ZERO, Vector2(50.0, 50.0))
	assert_eq(_pool._active_lightnings.size(), 16)


func test_process_fades_recycles_lightning_and_clamps_zero_duration() -> void:
	var pool_before: int = _pool._lightning_pool.size()
	_pool.spawn_lightning_vfx(Vector2.ZERO, Vector2(100.0, 0.0), Color.WHITE, 0.2)
	var line: Line2D = _pool._active_lightnings[0]["line"]

	_pool._process(0.1)
	assert_true(line.visible)
	assert_almost_eq(line.modulate.a, 0.5, 0.001, "Sau 50% duration độ mờ alpha phải còn ~0.5")

	_pool._process(0.15)
	assert_false(line.visible)
	assert_eq(_pool._active_lightnings.size(), 0)
	assert_eq(_pool._lightning_pool.size(), pool_before)

	# duration = 0.0 -> kẹp tối thiểu 0.01 tránh chia cho 0
	_pool.spawn_lightning_vfx(Vector2.ZERO, Vector2(20.0, 0.0), Color.WHITE, 0.0)
	assert_almost_eq(_pool._active_lightnings[0]["duration"], 0.01, 0.0001)
	_pool._process(0.016)
	assert_eq(_pool._active_lightnings.size(), 0)


func test_process_handles_empty_and_freed_lightning_safely() -> void:
	# Rỗng
	_pool._process(0.016)
	assert_eq(_pool._active_lightnings.size(), 0)

	# Line2D bị hủy đột ngột
	var freed_line := Line2D.new()
	freed_line.free()
	_pool._active_lightnings.append({"line": freed_line, "time_left": 0.2, "duration": 0.2})

	_pool._process(0.016)
	assert_eq(_pool._active_lightnings.size(), 0, "Phải tự dọn phần tử Line2D đã bị free()")


# ==============================================================================
# NHÓM 5: DỌN DẸP & TÁI SỬ DỤNG TRỌN VÒNG ĐỜI
# ==============================================================================

func test_clear_all_frees_pooled_entities_and_reclaims_vfx() -> void:
	_pool.prewarm_enemies(_mock_enemy_scene, 2)
	_pool.prewarm_projectiles(_mock_proj_a_scene, 2)
	var enemy_ref: Enemy = _pool._enemy_pool[0]
	var proj_ref: Projectile = _pool._projectile_pools[_mock_proj_a_scene.resource_path][0]

	_pool.spawn_explosion_vfx(Vector2.ZERO, Vector2.ONE, Color.WHITE)
	_pool.spawn_lightning_vfx(Vector2.ZERO, Vector2(80.0, 0.0))

	_pool.clear_all()
	await wait_process_frames(2)

	assert_eq(_pool._enemy_pool.size(), 0)
	assert_eq(_pool._projectile_pools.size(), 0)
	assert_false(is_instance_valid(enemy_ref))
	assert_false(is_instance_valid(proj_ref))
	assert_eq(_pool._active_explosions, 0)
	assert_eq(_pool._active_lightnings.size(), 0)
	assert_true(_pool._explosion_pool.size() >= 16)
	assert_true(_pool._lightning_pool.size() >= 12)
	for child in _pool._vfx_container.get_children():
		if child is CPUParticles2D:
			assert_false(child.visible)
			assert_false(child.emitting)
		elif child is Line2D:
			assert_false(child.visible)


func test_full_reuse_cycle_returns_exact_same_instances() -> void:
	var path := Path2D.new()
	var holder := Node2D.new()
	add_child_autofree(path)
	add_child_autofree(holder)

	_pool.prewarm_enemies(_mock_enemy_scene, 1)
	_pool.prewarm_projectiles(_mock_proj_a_scene, 1)

	var e1: Enemy = _pool.get_enemy(_mock_enemy_scene, path)
	var p1: Projectile = _pool.get_projectile(_mock_proj_a_scene, holder)

	_pool.return_enemy(e1)
	_pool.return_projectile(p1)
	await wait_process_frames(2)

	var e2: Enemy = _pool.get_enemy(_mock_enemy_scene, path)
	var p2: Projectile = _pool.get_projectile(_mock_proj_a_scene, holder)

	assert_same(e2, e1, "Enemy lấy lại phải đúng instance ban đầu")
	assert_same(p2, p1, "Projectile lấy lại phải đúng instance ban đầu")
