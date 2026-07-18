extends Node3D

# ============================================
# SPRINTAIL — Fast Platformer
# 3D visuals, 2D gameplay (like New Super Mario Bros).
# 10 procedurally generated levels, increasing difficulty.
# Stomp flying birds Mario-style, reach the flag to finish each level.
# Godot 4.7 — everything built via code.
# ============================================

# ===== MOVEMENT TUNING =====
@export var max_speed := 12.0
@export var acceleration := 45.0
@export var friction := 35.0
@export var air_control := 22.0
@export var gravity := 26.0
@export var jump_velocity := 16.0
@export var double_jump_velocity := 13.5
@export var max_jumps := 2
@export var jump_cut_multiplier := 0.45
@export var max_fall_speed := 24.0

# ===== LEVEL CONFIG =====
const LEVEL_COUNT := 10
var current_level := 0
var level_root: Node3D
var goal_x := 0.0
var best_level_reached := 1

# ===== SUPABASE CONFIG =====
const SUPABASE_URL := "https://eszuovnuogfceexcwkih.supabase.co"
const SUPABASE_KEY := "sb_publishable_wzmadwBRtP3z06L-siFg3w_4eg9m2fq"
var goal_node: Node3D
var checkpoint_node: Node3D
var checkpoint_flag_mesh: MeshInstance3D
var checkpoint_activated := false
var player_start_pos := Vector3(2, 2, 0)
var enemies: Array = []
var coins: Array = []
var score := 0

# ===== POWER-UPS =====
var powerups: Array = []
var invincible_timer := 0.0
var speed_boost_timer := 0.0
const INVINCIBLE_DURATION := 6.0
const SPEED_BOOST_DURATION := 5.0
const SPEED_BOOST_MULTIPLIER := 1.6
var powerup_status_label: Label

# Online leaderboard
var http_submit: HTTPRequest
var http_leaderboard: HTTPRequest
var end_game_layer: CanvasLayer
var end_game_panel: PanelContainer
var end_title_label: Label
var end_stats_label: Label
var name_input: LineEdit
var submit_button: Button
var leaderboard_button: Button
var restart_button: Button
var submit_status_label: Label
var score_submitted := false
var leaderboard_layer: CanvasLayer
var leaderboard_panel: PanelContainer
var leaderboard_list_vbox: VBoxContainer
var leaderboard_status_label: Label
var game_state := "menu"   # "menu" | "playing" | "transition" | "finished" | "gameover"
var menu_layer: CanvasLayer
var menu_title_label: Label
var menu_prompt_label: Label
var menu_title_base_pos := Vector2.ZERO
var menu_time := 0.0
var level_time := 0.0

# ===== LIVES =====
var lives := 3
var max_lives := 5
const EXTRA_LIFE_CHANCE := 0.35   # chance per stomp, starting from Level 3, to gain a life

# ===== STATE =====
var player: CharacterBody3D
var camera: Camera3D
var camera_offset := Vector3(0, 3, 14)
var camera_snap := true
var camera_shake_strength := 0.0
var camera_shake_decay := 4.0
var dust_timer := 0.0
const DUST_INTERVAL := 0.12
var dust_pool: Array = []
var dust_pool_index := 0
const DUST_POOL_SIZE := 6
var _jump_pressed_this_frame := false
var _jump_released_this_frame := false
var jumps_left := 2
var leg_pivots: Array = []

# UI
var level_label: Label
var lives_label: Label
var score_label: Label
var message_label: Label

# Audio
var sfx_jump: AudioStreamPlayer
var sfx_stomp: AudioStreamPlayer
var sfx_coin: AudioStreamPlayer
var sfx_hurt: AudioStreamPlayer
var sfx_level_complete: AudioStreamPlayer
var sfx_gameover: AudioStreamPlayer

func _ready():
	_setup_world()
	_setup_player()
	_setup_camera()
	_setup_ui()
	_setup_audio()
	_setup_network()
	_setup_end_game_ui()
	_setup_leaderboard_ui()
	_setup_dust_pool()
	level_root = Node3D.new()
	add_child(level_root)
	player.visible = false
	_setup_main_menu()

func _input(event):
	if event is InputEventKey and not event.echo:
		var is_space = event.keycode == KEY_SPACE or event.physical_keycode == KEY_SPACE
		if is_space:
			if event.pressed:
				if game_state == "menu":
					_start_game()
				_jump_pressed_this_frame = true
			else:
				_jump_released_this_frame = true

# ---------- WORLD (forest lighting/sky) ----------
func _setup_world():
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.35, 0.6, 0.9)
	sky_mat.sky_horizon_color = Color(0.75, 0.85, 0.95)
	sky_mat.ground_bottom_color = Color(0.55, 0.68, 0.78)
	sky_mat.ground_horizon_color = Color(0.75, 0.85, 0.95)
	sky_mat.ground_curve = 0.05
	var sky = Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.6, 0.7, 0.8)
	env.fog_density = 0.01

	var world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.2
	sun.light_color = Color(1.0, 0.95, 0.8)
	sun.shadow_enabled = true
	add_child(sun)

	_spawn_mountains()
	_setup_forest_background()
	_spawn_clouds()

# ---------- DISTANT MOUNTAINS (hazy silhouettes, spans the whole run) ----------
func _spawn_mountains():
	for i in range(20):
		var x = i * 16.0 - 20.0
		var height = 6.0 + randf() * 5.0
		var width = 10.0 + randf() * 6.0
		var haze = randf() * 0.15   # farther-looking peaks are lighter/hazier
		_make_mountain(Vector3(x, -1.0, -14.0 - randf() * 4.0), height, width, haze)

func _make_mountain(pos: Vector3, height: float, width: float, haze: float):
	var mountain = MeshInstance3D.new()
	var mesh = CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = width
	mesh.height = height
	mesh.radial_segments = 4   # low-poly, angular peak look
	mountain.mesh = mesh
	mountain.position = pos
	mountain.rotation_degrees.y = randf() * 90.0

	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.58, 0.72).lerp(Color(0.75, 0.82, 0.9), haze)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mountain.material_override = mat
	add_child(mountain)

# ---------- FOREST BACKGROUND (procedural trees, static, spans the whole run) ----------
func _setup_forest_background():
	for i in range(40):
		var x = i * 8.0 - 5.0
		_make_tree(Vector3(x, -0.5, -6.0 - randf() * 2.0), 3.5 + randf() * 1.5, Color(0.08, 0.22, 0.12))
	for i in range(30):
		var x = i * 11.0
		_make_tree(Vector3(x, -0.5, -3.5), 2.8 + randf() * 1.0, Color(0.12, 0.32, 0.16))

func _make_tree(pos: Vector3, height: float, foliage_color: Color):
	var tree = Node3D.new()
	tree.position = pos
	add_child(tree)

	var trunk = MeshInstance3D.new()
	var trunk_mesh = CylinderMesh.new()
	trunk_mesh.top_radius = 0.25
	trunk_mesh.bottom_radius = 0.35
	trunk_mesh.height = height * 0.5
	trunk.mesh = trunk_mesh
	trunk.position.y = height * 0.25
	var trunk_mat = StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.25, 0.15, 0.1)
	trunk.material_override = trunk_mat
	tree.add_child(trunk)

	var foliage = MeshInstance3D.new()
	var foliage_mesh = SphereMesh.new()
	foliage_mesh.radius = height * 0.45
	foliage_mesh.height = height * 0.9
	foliage.mesh = foliage_mesh
	foliage.position.y = height * 0.65
	var foliage_mat = StandardMaterial3D.new()
	foliage_mat.albedo_color = foliage_color
	foliage.material_override = foliage_mat
	tree.add_child(foliage)

# ---------- CLOUDS (scattered high in the sky, spans the whole run) ----------
func _spawn_clouds():
	for i in range(24):
		var x = i * 13.0 - 10.0
		var y = 9.0 + randf() * 6.0
		var z = -10.0 - randf() * 6.0
		_make_cloud(Vector3(x, y, z), 1.0 + randf() * 0.8)

func _make_cloud(pos: Vector3, scale_mult: float):
	var cloud = Node3D.new()
	cloud.position = pos
	add_child(cloud)

	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1, 0.95)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	# A handful of overlapping spheres = simple puffy cartoon cloud
	var puffs = [
		Vector3(0, 0, 0), Vector3(0.5, 0.05, 0), Vector3(-0.5, 0.02, 0),
		Vector3(0.2, 0.25, 0), Vector3(-0.25, 0.2, 0),
	]
	for offset in puffs:
		var puff = MeshInstance3D.new()
		var puff_mesh = SphereMesh.new()
		puff_mesh.radius = (0.45 + randf() * 0.15) * scale_mult
		puff_mesh.height = puff_mesh.radius * 2.0
		puff.mesh = puff_mesh
		puff.position = offset * scale_mult
		puff.material_override = mat
		cloud.add_child(puff)

# ---------- LEVEL GENERATION ----------
func _clear_level():
	for child in level_root.get_children():
		child.queue_free()
	enemies.clear()
	coins.clear()
	powerups.clear()

func _load_level(idx: int):
	_clear_level()
	game_state = "playing"
	level_time = 0.0
	checkpoint_activated = false
	invincible_timer = 0.0
	speed_boost_timer = 0.0
	player.visible = true
	best_level_reached = max(best_level_reached, idx + 1)
	_generate_level(idx)

	player.position = player_start_pos
	player.velocity = Vector3.ZERO
	jumps_left = max_jumps
	camera_snap = true

	level_label.text = "Level %d / %d" % [idx + 1, LEVEL_COUNT]
	message_label.visible = false

func _generate_level(idx: int):
	var rng = RandomNumberGenerator.new()
	rng.seed = idx * 1000 + 42   # deterministic layout per level

	var t = float(idx) / float(LEVEL_COUNT - 1)   # 0.0 (easy) -> 1.0 (hard)
	var num_segments = 5 + idx
	var min_gap = lerp(1.0, 3.0, t)
	var max_gap = lerp(1.8, 6.5, t)
	var min_plat_len = lerp(7.5, 2.2, t)
	var max_plat_len = min_plat_len + lerp(2.5, 1.0, t)
	var bird_chance = lerp(0.1, 0.9, t)
	var extra_bird_chance = lerp(0.0, 0.5, t)   # chance of a SECOND bird in the same gap
	var bird_speed = lerp(1.0, 4.5, t)
	var height_variance = lerp(0.2, 2.4, t)
	var ground_enemy_chance = lerp(0.15, 0.7, t)
	var ground_enemy_speed = lerp(1.0, 3.0, t)

	var cursor_x = 0.0
	var cursor_y = 0.0

	# Safe starting platform
	var start_len = 8.0
	_spawn_platform(Vector3(start_len, 1, 4), Vector3(cursor_x + start_len / 2.0, cursor_y, 0), Color(0.35, 0.65, 0.35))
	cursor_x += start_len
	player_start_pos = Vector3(2, cursor_y + 1.5, 0)

	for i in range(num_segments):
		var gap = rng.randf_range(min_gap, max_gap)
		var gap_start_x = cursor_x
		cursor_x += gap

		var height_change = rng.randf_range(-1.0, 1.0) * height_variance
		cursor_y = clamp(cursor_y + height_change, 0.0, 8.0)

		var plat_len = rng.randf_range(min_plat_len, max_plat_len)
		var obstacle_colors = [Color(0.85, 0.2, 0.2), Color(0.35, 0.22, 0.12), Color(0.2, 0.45, 0.85)]
		var plat_color = obstacle_colors[i % obstacle_colors.size()]
		_spawn_platform(Vector3(plat_len, 1, 4), Vector3(cursor_x + plat_len / 2.0, cursor_y, 0), plat_color)

		# Coins scattered along the top of this platform
		var num_coins = clampi(int(plat_len / 4.5), 1, 2)
		for c in range(num_coins):
			var coin_x = cursor_x + (c + 0.5) * (plat_len / float(num_coins))
			_spawn_coin(Vector3(coin_x, cursor_y + 1.0, 0))

		# Occasional risky bonus coin floating above the gap
		if rng.randf() < 0.2:
			var bonus_x = gap_start_x + gap / 2.0
			var bonus_y = cursor_y + rng.randf_range(2.0, 3.5)
			_spawn_coin(Vector3(bonus_x, bonus_y, 0))

		# Ground enemy patrolling this platform (only if it's wide enough to walk on)
		if plat_len > 3.5 and rng.randf() < ground_enemy_chance:
			var margin = 0.6
			var enemy_min_x = cursor_x + margin
			var enemy_max_x = cursor_x + plat_len - margin
			_spawn_ground_enemy(enemy_min_x, enemy_max_x, cursor_y + 0.65, ground_enemy_speed)

		# Checkpoint at roughly the midpoint of the level
		if i == num_segments / 2:
			_spawn_checkpoint(Vector3(cursor_x + plat_len / 2.0, cursor_y + 1.0, 0))

		# Occasional power-up (invincibility star or speed boost)
		if plat_len > 3.0 and rng.randf() < 0.18:
			var powerup_type = "invincible" if rng.randf() < 0.5 else "speed"
			var pu_x = cursor_x + plat_len / 2.0
			_spawn_powerup(Vector3(pu_x, cursor_y + 1.2, 0), powerup_type)

		if rng.randf() < bird_chance:
			var bird_x = gap_start_x + gap / 2.0
			var bird_y = cursor_y + rng.randf_range(1.8, 3.2)
			var patrol_range = clamp(gap * 0.35, 0.4, 1.8)
			_spawn_bird(Vector3(bird_x, bird_y, 0), patrol_range, bird_speed)

			if rng.randf() < extra_bird_chance:
				var bird_y2 = cursor_y + rng.randf_range(3.5, 5.0)
				_spawn_bird(Vector3(bird_x, bird_y2, 0), patrol_range * 0.8, bird_speed * 1.1)

		cursor_x += plat_len

	goal_x = cursor_x - 1.2
	_spawn_goal(Vector3(goal_x, cursor_y + 1.8, 0))

func _spawn_platform(size: Vector3, pos: Vector3, color: Color) -> StaticBody3D:
	var body = StaticBody3D.new()
	body.position = pos

	var mesh_instance = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	var mat = StandardMaterial3D.new()
	mat.albedo_color = color
	mesh_instance.material_override = mat
	body.add_child(mesh_instance)

	var collision = CollisionShape3D.new()
	var shape = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)

	level_root.add_child(body)
	return body

# ---------- ENEMIES (flying birds) ----------
func _spawn_bird(pos: Vector3, patrol_range: float, speed: float):
	var bird = Node3D.new()
	bird.position = pos
	level_root.add_child(bird)

	var body = MeshInstance3D.new()
	var body_mesh = SphereMesh.new()
	body_mesh.radius = 0.22
	body_mesh.height = 0.4
	body.mesh = body_mesh
	body.rotation_degrees.z = 90
	var body_mat = StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.05, 0.05, 0.05)
	body.material_override = body_mat
	bird.add_child(body)

	var beak = MeshInstance3D.new()
	var beak_mesh = CylinderMesh.new()
	beak_mesh.top_radius = 0.0
	beak_mesh.bottom_radius = 0.06
	beak_mesh.height = 0.15
	beak.mesh = beak_mesh
	beak.rotation_degrees.z = -90
	beak.position = Vector3(0.24, 0, 0)
	var beak_mat = StandardMaterial3D.new()
	beak_mat.albedo_color = Color(0.9, 0.6, 0.1)
	beak.material_override = beak_mat
	bird.add_child(beak)

	for side in [-1, 1]:
		var wing = MeshInstance3D.new()
		var wing_mesh = PlaneMesh.new()
		wing_mesh.size = Vector2(0.3, 0.15)
		wing.mesh = wing_mesh
		wing.position = Vector3(-0.05, 0, 0.1 * side)
		wing.rotation_degrees = Vector3(0, 0, 25 * side)
		var wing_mat = StandardMaterial3D.new()
		wing_mat.albedo_color = Color(0.1, 0.1, 0.1)
		wing_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		wing.material_override = wing_mat
		bird.add_child(wing)

	enemies.append({
		"node": bird,
		"type": "bird",
		"base_x": pos.x,
		"base_y": pos.y,
		"range": patrol_range,
		"speed": speed,
		"phase": randf() * TAU,
		"alive": true,
	})

func _spawn_ground_enemy(min_x: float, max_x: float, y: float, speed: float):
	var enemy = Node3D.new()
	var start_x = (min_x + max_x) / 2.0
	enemy.position = Vector3(start_x, y, 0)
	level_root.add_child(enemy)

	var body_color = Color(0.45, 0.2, 0.5)   # purple critter, distinct from birds

	var body = MeshInstance3D.new()
	var body_mesh = SphereMesh.new()
	body_mesh.radius = 0.32
	body_mesh.height = 0.55
	body.mesh = body_mesh
	body.position.y = 0.15
	var body_mat = StandardMaterial3D.new()
	body_mat.albedo_color = body_color
	body.material_override = body_mat
	enemy.add_child(body)

	for side in [-1, 1]:
		var eye = MeshInstance3D.new()
		var eye_mesh = SphereMesh.new()
		eye_mesh.radius = 0.06
		eye_mesh.height = 0.12
		eye.mesh = eye_mesh
		var eye_mat = StandardMaterial3D.new()
		eye_mat.albedo_color = Color(0.05, 0.05, 0.05)
		eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		eye.material_override = eye_mat
		eye.position = Vector3(0.1 * side, 0.28, 0.26)
		enemy.add_child(eye)

	for x_offset in [-0.15, 0.15]:
		var foot = MeshInstance3D.new()
		var foot_mesh = SphereMesh.new()
		foot_mesh.radius = 0.1
		foot_mesh.height = 0.18
		foot.mesh = foot_mesh
		foot.position = Vector3(x_offset, -0.18, 0)
		var foot_mat = StandardMaterial3D.new()
		foot_mat.albedo_color = body_color.darkened(0.3)
		foot.material_override = foot_mat
		enemy.add_child(foot)

	enemies.append({
		"node": enemy,
		"type": "ground",
		"min_x": min_x,
		"max_x": max_x,
		"speed": speed,
		"direction": 1,
		"alive": true,
	})

func _update_enemies(delta):
	for e in enemies:
		if not e["alive"]:
			continue
		var node: Node3D = e["node"]
		if e["type"] == "bird":
			node.position.x = e["base_x"] + sin(level_time * e["speed"] + e["phase"]) * e["range"]
			node.position.y = e["base_y"] + sin(level_time * e["speed"] * 1.7 + e["phase"]) * 0.25
		else:   # "ground" — walks back and forth, turns around at platform edges
			node.position.x += e["direction"] * e["speed"] * delta
			if node.position.x >= e["max_x"]:
				node.position.x = e["max_x"]
				e["direction"] = -1
				node.rotation.y = PI
			elif node.position.x <= e["min_x"]:
				node.position.x = e["min_x"]
				e["direction"] = 1
				node.rotation.y = 0

# ---------- COINS ----------
func _spawn_coin(pos: Vector3):
	var coin = Node3D.new()
	coin.position = pos
	level_root.add_child(coin)

	var disc = MeshInstance3D.new()
	var disc_mesh = CylinderMesh.new()
	disc_mesh.top_radius = 0.22
	disc_mesh.bottom_radius = 0.22
	disc_mesh.height = 0.06
	disc.mesh = disc_mesh
	disc.rotation_degrees.x = 90
	var disc_mat = StandardMaterial3D.new()
	disc_mat.albedo_color = Color(1.0, 0.85, 0.2)
	disc_mat.metallic = 0.6
	disc_mat.roughness = 0.25
	disc.material_override = disc_mat
	coin.add_child(disc)

	coins.append({
		"node": coin,
		"base_y": pos.y,
		"phase": randf() * TAU,
		"alive": true,
	})

func _update_coins(delta):
	for c in coins:
		if not c["alive"]:
			continue
		var node: Node3D = c["node"]
		node.rotation.y += delta * 3.0   # spin
		node.position.y = c["base_y"] + sin(level_time * 2.0 + c["phase"]) * 0.12   # gentle bob

func _check_coin_collisions():
	var pickup_radius = 0.6
	for c in coins:
		if not c["alive"]:
			continue
		var node: Node3D = c["node"]
		var dist = player.position.distance_to(node.position)
		if dist < pickup_radius:
			c["alive"] = false
			node.queue_free()
			score += 1
			score_label.text = "Coins: %d" % score
			_play_sfx(sfx_coin)

# ---------- GOAL FLAG ----------
func _spawn_goal(pos: Vector3):
	goal_node = Node3D.new()
	goal_node.position = pos
	level_root.add_child(goal_node)

	var pole = MeshInstance3D.new()
	var pole_mesh = CylinderMesh.new()
	pole_mesh.top_radius = 0.05
	pole_mesh.bottom_radius = 0.05
	pole_mesh.height = 3.0
	pole.mesh = pole_mesh
	pole.position.y = 1.0
	var pole_mat = StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.6, 0.6, 0.6)
	pole.material_override = pole_mat
	goal_node.add_child(pole)

	var flag = MeshInstance3D.new()
	var flag_mesh = PlaneMesh.new()
	flag_mesh.size = Vector2(0.7, 0.5)
	flag.mesh = flag_mesh
	flag.position = Vector3(0.35, 2.2, 0)
	flag.rotation_degrees.y = 90
	var flag_mat = StandardMaterial3D.new()
	flag_mat.albedo_color = Color(0.9, 0.8, 0.1)
	flag_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flag.material_override = flag_mat
	goal_node.add_child(flag)

# ---------- CHECKPOINT ----------
func _spawn_checkpoint(pos: Vector3):
	checkpoint_node = Node3D.new()
	checkpoint_node.position = pos
	level_root.add_child(checkpoint_node)

	var pole = MeshInstance3D.new()
	var pole_mesh = CylinderMesh.new()
	pole_mesh.top_radius = 0.04
	pole_mesh.bottom_radius = 0.04
	pole_mesh.height = 2.2
	pole.mesh = pole_mesh
	pole.position.y = 0.8
	var pole_mat = StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.5, 0.5, 0.5)
	pole.material_override = pole_mat
	checkpoint_node.add_child(pole)

	checkpoint_flag_mesh = MeshInstance3D.new()
	var flag_mesh = PlaneMesh.new()
	flag_mesh.size = Vector2(0.5, 0.35)
	checkpoint_flag_mesh.mesh = flag_mesh
	checkpoint_flag_mesh.position = Vector3(0.27, 1.65, 0)
	checkpoint_flag_mesh.rotation_degrees.y = 90
	var flag_mat = StandardMaterial3D.new()
	flag_mat.albedo_color = Color(0.7, 0.7, 0.75)   # inactive = grey
	flag_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	checkpoint_flag_mesh.material_override = flag_mat
	checkpoint_node.add_child(checkpoint_flag_mesh)

func _check_checkpoint():
	if checkpoint_activated or checkpoint_node == null:
		return
	var dist = player.position.distance_to(checkpoint_node.position)
	if dist < 0.8:
		checkpoint_activated = true
		player_start_pos = checkpoint_node.position + Vector3(0, 0.5, 0)

		var flag_mat = StandardMaterial3D.new()
		flag_mat.albedo_color = Color(0.3, 0.9, 0.4)   # active = green
		flag_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flag_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		checkpoint_flag_mesh.material_override = flag_mat

		_spawn_poof(checkpoint_node.global_position, Color(0.4, 1.0, 0.5))
		_play_sfx(sfx_coin, false)
		_flash_message("Checkpoint!", Color(0.4, 1.0, 0.5), 1.0)

# ---------- POWER-UPS ----------
func _spawn_powerup(pos: Vector3, type: String):
	var pu = Node3D.new()
	pu.position = pos
	level_root.add_child(pu)

	if type == "invincible":
		# Gold 8-pointed star: two overlapping thin diamonds
		for angle in [0, 45]:
			var star_part = MeshInstance3D.new()
			var star_mesh = BoxMesh.new()
			star_mesh.size = Vector3(0.42, 0.42, 0.06)
			star_part.mesh = star_mesh
			star_part.rotation_degrees.z = 45 + angle
			var mat = StandardMaterial3D.new()
			mat.albedo_color = Color(1.0, 0.85, 0.15)
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			star_part.material_override = mat
			pu.add_child(star_part)
	else:
		# Cyan boost arrow (cone pointing in the direction of travel)
		var cone = MeshInstance3D.new()
		var cone_mesh = CylinderMesh.new()
		cone_mesh.top_radius = 0.0
		cone_mesh.bottom_radius = 0.24
		cone_mesh.height = 0.45
		cone.mesh = cone_mesh
		cone.rotation_degrees.z = -90
		var mat = StandardMaterial3D.new()
		mat.albedo_color = Color(0.2, 0.85, 1.0)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cone.material_override = mat
		pu.add_child(cone)

	powerups.append({
		"node": pu,
		"type": type,
		"base_y": pos.y,
		"phase": randf() * TAU,
		"alive": true,
	})

func _update_powerups(delta):
	for p in powerups:
		if not p["alive"]:
			continue
		var node: Node3D = p["node"]
		node.rotation.y += delta * 2.5
		node.position.y = p["base_y"] + sin(level_time * 2.0 + p["phase"]) * 0.15

func _check_powerup_collisions():
	var pickup_radius = 0.65
	for p in powerups:
		if not p["alive"]:
			continue
		var node: Node3D = p["node"]
		if player.position.distance_to(node.position) < pickup_radius:
			p["alive"] = false
			_spawn_poof(node.global_position, Color(1.0, 0.85, 0.15) if p["type"] == "invincible" else Color(0.2, 0.85, 1.0))
			node.queue_free()
			_play_sfx(sfx_coin, false)
			if p["type"] == "invincible":
				invincible_timer = INVINCIBLE_DURATION
				_flash_message("INVINCIBLE!", Color(1.0, 0.85, 0.15), 1.2)
			else:
				speed_boost_timer = SPEED_BOOST_DURATION
				_flash_message("SPEED BOOST!", Color(0.2, 0.85, 1.0), 1.2)

func _update_status_effects(delta):
	if invincible_timer > 0.0:
		invincible_timer -= delta
		# Flash the character while invincible
		player.visible = int(level_time * 12.0) % 2 == 0
		if invincible_timer <= 0.0:
			invincible_timer = 0.0
			player.visible = true

	if speed_boost_timer > 0.0:
		speed_boost_timer -= delta
		if speed_boost_timer < 0.0:
			speed_boost_timer = 0.0

	if powerup_status_label:
		if invincible_timer > 0.0:
			powerup_status_label.text = "Invincible: %.1fs" % invincible_timer
			powerup_status_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.15))
			powerup_status_label.visible = true
		elif speed_boost_timer > 0.0:
			powerup_status_label.text = "Speed Boost: %.1fs" % speed_boost_timer
			powerup_status_label.add_theme_color_override("font_color", Color(0.2, 0.85, 1.0))
			powerup_status_label.visible = true
		else:
			powerup_status_label.visible = false

# ---------- UI ----------
func _setup_ui():
	var canvas = CanvasLayer.new()
	add_child(canvas)

	var level_panel = PanelContainer.new()
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.4)
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.corner_radius_bottom_left = 12
	style.corner_radius_bottom_right = 12
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	level_panel.add_theme_stylebox_override("panel", style)
	level_panel.position = Vector2(20, 20)
	canvas.add_child(level_panel)

	var info_vbox = VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", 2)
	level_panel.add_child(info_vbox)

	level_label = Label.new()
	level_label.text = "Level 1 / %d" % LEVEL_COUNT
	level_label.add_theme_font_size_override("font_size", 26)
	level_label.add_theme_color_override("font_color", Color(1, 1, 1))
	info_vbox.add_child(level_label)

	lives_label = Label.new()
	lives_label.text = "Lives: %d" % lives
	lives_label.add_theme_font_size_override("font_size", 20)
	lives_label.add_theme_color_override("font_color", Color(1, 0.4, 0.4))
	info_vbox.add_child(lives_label)

	score_label = Label.new()
	score_label.text = "Coins: %d" % score
	score_label.add_theme_font_size_override("font_size", 20)
	score_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	info_vbox.add_child(score_label)

	powerup_status_label = Label.new()
	powerup_status_label.text = ""
	powerup_status_label.add_theme_font_size_override("font_size", 18)
	powerup_status_label.visible = false
	info_vbox.add_child(powerup_status_label)

	message_label = Label.new()
	message_label.text = ""
	message_label.add_theme_font_size_override("font_size", 40)
	message_label.add_theme_color_override("font_color", Color(1, 0.9, 0.3))
	message_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	message_label.add_theme_constant_override("outline_size", 8)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.visible = false
	canvas.add_child(message_label)

	call_deferred("_position_message_label", canvas)

func _position_message_label(canvas: CanvasLayer):
	var vp_size = get_viewport().get_visible_rect().size
	message_label.position = Vector2(vp_size.x / 2.0 - 250, vp_size.y / 2.0 - 40)
	message_label.custom_minimum_size = Vector2(500, 0)

# ---------- MAIN MENU / TITLE SCREEN ----------
func _setup_main_menu():
	menu_layer = CanvasLayer.new()
	add_child(menu_layer)

	var bg_path = "res://branding/Goat_wearing_superhero_clothes_2K_202607130326.jpeg"
	var has_custom_bg = ResourceLoader.exists(bg_path)

	if has_custom_bg:
		var bg_rect = TextureRect.new()
		bg_rect.texture = load(bg_path)
		bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		menu_layer.add_child(bg_rect)
	else:
		print("No menu background found at ", bg_path, " — using default forest background.")

	var dim = ColorRect.new()
	dim.color = Color(0.05, 0.08, 0.05, 0.55 if not has_custom_bg else 0.15)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(dim)

	menu_title_label = Label.new()
	menu_title_label.text = "SPRINTAIL"
	menu_title_label.add_theme_font_size_override("font_size", 72)
	menu_title_label.add_theme_color_override("font_color", Color(1, 1, 1))
	menu_title_label.add_theme_color_override("font_outline_color", Color(0.15, 0.35, 0.75))
	menu_title_label.add_theme_constant_override("outline_size", 12)
	menu_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# The artwork already has the "SPRINTAIL" logo baked in, so hide the
	# programmatic text title when it's being used, to avoid duplication.
	menu_title_label.visible = not has_custom_bg
	menu_layer.add_child(menu_title_label)

	var subtitle = Label.new()
	subtitle.text = "A Fast Forest Platformer"
	subtitle.add_theme_font_size_override("font_size", 20)
	subtitle.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_layer.add_child(subtitle)

	menu_prompt_label = Label.new()
	menu_prompt_label.text = "Press SPACE to Start"
	menu_prompt_label.add_theme_font_size_override("font_size", 24)
	menu_prompt_label.add_theme_color_override("font_color", Color(1, 0.9, 0.4))
	menu_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_layer.add_child(menu_prompt_label)

	call_deferred("_position_menu_labels", subtitle)

func _position_menu_labels(subtitle: Label):
	var vp_size = get_viewport().get_visible_rect().size
	var center_x = vp_size.x / 2.0

	menu_title_label.custom_minimum_size = Vector2(600, 0)
	menu_title_label.position = Vector2(center_x - 300, vp_size.y * 0.32)
	menu_title_base_pos = menu_title_label.position

	subtitle.custom_minimum_size = Vector2(600, 0)
	subtitle.position = Vector2(center_x - 300, vp_size.y * 0.32 + 90)

	menu_prompt_label.custom_minimum_size = Vector2(600, 0)
	menu_prompt_label.position = Vector2(center_x - 300, vp_size.y * 0.6)

func _start_game():
	game_state = "playing"
	menu_layer.visible = false
	player.visible = true
	_load_level(0)

# ---------- END-GAME OVERLAY (Game Over / All Levels Complete) ----------
func _setup_end_game_ui():
	end_game_layer = CanvasLayer.new()
	end_game_layer.visible = false
	add_child(end_game_layer)

	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_game_layer.add_child(dim)

	end_game_panel = PanelContainer.new()
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.16, 0.12, 0.97)
	style.corner_radius_top_left = 20
	style.corner_radius_top_right = 20
	style.corner_radius_bottom_left = 20
	style.corner_radius_bottom_right = 20
	style.content_margin_left = 44
	style.content_margin_right = 44
	style.content_margin_top = 30
	style.content_margin_bottom = 30
	end_game_panel.add_theme_stylebox_override("panel", style)
	end_game_panel.custom_minimum_size = Vector2(360, 0)
	end_game_layer.add_child(end_game_panel)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	end_game_panel.add_child(vbox)

	end_title_label = Label.new()
	end_title_label.text = "GAME OVER"
	end_title_label.add_theme_font_size_override("font_size", 32)
	end_title_label.add_theme_color_override("font_color", Color(1, 0.45, 0.4))
	end_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(end_title_label)

	end_stats_label = Label.new()
	end_stats_label.text = "Level Reached: 1/10   Coins: 0"
	end_stats_label.add_theme_font_size_override("font_size", 18)
	end_stats_label.add_theme_color_override("font_color", Color(1, 1, 1))
	end_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(end_stats_label)

	var spacer = Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	name_input = LineEdit.new()
	name_input.placeholder_text = "Enter your name"
	name_input.text = "Player"
	name_input.custom_minimum_size = Vector2(220, 0)
	name_input.max_length = 20
	vbox.add_child(name_input)

	var button_row = HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", 10)
	vbox.add_child(button_row)

	submit_button = Button.new()
	submit_button.text = "Submit Score"
	submit_button.pressed.connect(_submit_score)
	button_row.add_child(submit_button)

	leaderboard_button = Button.new()
	leaderboard_button.text = "Leaderboard"
	leaderboard_button.pressed.connect(_show_leaderboard)
	button_row.add_child(leaderboard_button)

	submit_status_label = Label.new()
	submit_status_label.text = ""
	submit_status_label.add_theme_font_size_override("font_size", 14)
	submit_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(submit_status_label)

	restart_button = Button.new()
	restart_button.text = "Play Again"
	restart_button.pressed.connect(_restart_from_end_screen)
	vbox.add_child(restart_button)

	call_deferred("_position_end_game_panel")

func _position_end_game_panel():
	var vp_size = get_viewport().get_visible_rect().size
	end_game_panel.position = Vector2(
		vp_size.x / 2.0 - end_game_panel.size.x / 2.0,
		vp_size.y / 2.0 - end_game_panel.size.y / 2.0
	)

func _show_end_game_screen(title: String):
	game_state = "gameover"
	end_title_label.text = title
	end_stats_label.text = "Level Reached: %d/%d   Coins: %d" % [best_level_reached, LEVEL_COUNT, score]
	score_submitted = false
	submit_button.disabled = false
	submit_status_label.text = ""
	end_game_layer.visible = true
	call_deferred("_position_end_game_panel")

func _restart_from_end_screen():
	end_game_layer.visible = false
	lives = 3
	score = 0
	current_level = 0
	best_level_reached = 1
	lives_label.text = "Lives: %d" % lives
	score_label.text = "Coins: %d" % score
	_load_level(0)

# ---------- LEADERBOARD OVERLAY ----------
func _setup_leaderboard_ui():
	leaderboard_layer = CanvasLayer.new()
	leaderboard_layer.visible = false
	add_child(leaderboard_layer)

	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	leaderboard_layer.add_child(dim)

	leaderboard_panel = PanelContainer.new()
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.16, 0.12, 0.97)
	style.corner_radius_top_left = 20
	style.corner_radius_top_right = 20
	style.corner_radius_bottom_left = 20
	style.corner_radius_bottom_right = 20
	style.content_margin_left = 40
	style.content_margin_right = 40
	style.content_margin_top = 28
	style.content_margin_bottom = 28
	leaderboard_panel.add_theme_stylebox_override("panel", style)
	leaderboard_panel.custom_minimum_size = Vector2(320, 0)
	leaderboard_layer.add_child(leaderboard_panel)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	leaderboard_panel.add_child(vbox)

	var title = Label.new()
	title.text = "TOP 10 WORLDWIDE"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1, 0.8, 0.3))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	leaderboard_status_label = Label.new()
	leaderboard_status_label.text = "Loading..."
	leaderboard_status_label.add_theme_font_size_override("font_size", 14)
	leaderboard_status_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	leaderboard_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	leaderboard_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	leaderboard_status_label.custom_minimum_size = Vector2(260, 0)
	vbox.add_child(leaderboard_status_label)

	leaderboard_list_vbox = VBoxContainer.new()
	leaderboard_list_vbox.add_theme_constant_override("separation", 6)
	vbox.add_child(leaderboard_list_vbox)

	var close_button = Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(_hide_leaderboard)
	vbox.add_child(close_button)

func _position_leaderboard_panel():
	var vp_size = get_viewport().get_visible_rect().size
	leaderboard_panel.position = Vector2(
		vp_size.x / 2.0 - leaderboard_panel.size.x / 2.0,
		vp_size.y / 2.0 - leaderboard_panel.size.y / 2.0
	)

# ---------- PLAYER (Sprintail — superhero goat, side profile) ----------
func _setup_player():
	player = CharacterBody3D.new()
	player.position = Vector3(0, 2, 0)
	add_child(player)

	var fur_color = Color(0.92, 0.87, 0.75)
	var horn_color = Color(0.4, 0.32, 0.22)
	var suit_blue = Color(0.15, 0.35, 0.75)
	var hero_red = Color(0.8, 0.15, 0.15)
	var pink = Color(0.85, 0.6, 0.6)

	var body = MeshInstance3D.new()
	var body_mesh = CapsuleMesh.new()
	body_mesh.radius = 0.32
	body_mesh.height = 0.95
	body.mesh = body_mesh
	body.rotation_degrees.z = 90
	body.position = Vector3(0, 0.1, 0)
	var body_mat = StandardMaterial3D.new()
	body_mat.albedo_color = suit_blue
	body_mat.roughness = 0.5
	body.material_override = body_mat
	player.add_child(body)

	var badge = MeshInstance3D.new()
	var badge_mesh = BoxMesh.new()
	badge_mesh.size = Vector3(0.22, 0.22, 0.02)
	badge.mesh = badge_mesh
	badge.rotation_degrees.z = 45
	badge.position = Vector3(0.05, 0.12, 0.3)
	var badge_mat = StandardMaterial3D.new()
	badge_mat.albedo_color = Color(0.95, 0.8, 0.1)
	badge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	badge.material_override = badge_mat
	player.add_child(badge)

	var badge_letter = Label3D.new()
	badge_letter.text = "G"
	badge_letter.font_size = 40
	badge_letter.pixel_size = 0.007
	badge_letter.modulate = hero_red
	badge_letter.position = Vector3(0.05, 0.12, 0.32)
	badge_letter.no_depth_test = false
	player.add_child(badge_letter)

	var head = MeshInstance3D.new()
	var head_mesh = SphereMesh.new()
	head_mesh.radius = 0.28
	head_mesh.height = 0.5
	head.mesh = head_mesh
	head.position = Vector3(0.62, 0.42, 0)
	var head_mat = StandardMaterial3D.new()
	head_mat.albedo_color = fur_color
	head.material_override = head_mat
	player.add_child(head)

	var snout = MeshInstance3D.new()
	var snout_mesh = SphereMesh.new()
	snout_mesh.radius = 0.14
	snout_mesh.height = 0.26
	snout.mesh = snout_mesh
	snout.rotation_degrees.z = -90
	snout.position = Vector3(0.9, 0.36, 0)
	var snout_mat = StandardMaterial3D.new()
	snout_mat.albedo_color = pink
	snout.material_override = snout_mat
	player.add_child(snout)

	for i in [0, 1]:
		var horn = MeshInstance3D.new()
		var horn_mesh = CylinderMesh.new()
		horn_mesh.top_radius = 0.015
		horn_mesh.bottom_radius = 0.055
		horn_mesh.height = 0.32
		horn.mesh = horn_mesh
		horn.position = Vector3(0.5 - i * 0.06, 0.68, 0.06 * (1 if i == 0 else -1))
		horn.rotation_degrees = Vector3(0, 0, 55)
		var horn_mat = StandardMaterial3D.new()
		horn_mat.albedo_color = horn_color
		horn.material_override = horn_mat
		player.add_child(horn)

	var ear = MeshInstance3D.new()
	var ear_mesh = CapsuleMesh.new()
	ear_mesh.radius = 0.07
	ear_mesh.height = 0.26
	ear.mesh = ear_mesh
	ear.position = Vector3(0.55, 0.38, 0.2)
	ear.rotation_degrees = Vector3(60, 0, 30)
	var ear_mat = StandardMaterial3D.new()
	ear_mat.albedo_color = fur_color
	ear.material_override = ear_mat
	player.add_child(ear)

	var mask = MeshInstance3D.new()
	var mask_mesh = BoxMesh.new()
	mask_mesh.size = Vector3(0.3, 0.12, 0.05)
	mask.mesh = mask_mesh
	mask.position = Vector3(0.62, 0.46, 0.2)
	mask.rotation_degrees.y = 15
	var mask_mat = StandardMaterial3D.new()
	mask_mat.albedo_color = hero_red
	mask.material_override = mask_mat
	player.add_child(mask)

	var eye = MeshInstance3D.new()
	var eye_mesh = SphereMesh.new()
	eye_mesh.radius = 0.06
	eye_mesh.height = 0.12
	eye.mesh = eye_mesh
	var eye_mat = StandardMaterial3D.new()
	eye_mat.albedo_color = Color(0.05, 0.05, 0.05)
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye.material_override = eye_mat
	eye.position = Vector3(0.68, 0.46, 0.24)
	player.add_child(eye)

	var tail = MeshInstance3D.new()
	var tail_mesh = SphereMesh.new()
	tail_mesh.radius = 0.1
	tail_mesh.height = 0.2
	tail.mesh = tail_mesh
	tail.position = Vector3(-0.62, 0.15, 0)
	var tail_mat = StandardMaterial3D.new()
	tail_mat.albedo_color = fur_color
	tail.material_override = tail_mat
	player.add_child(tail)

	leg_pivots.clear()
	for x_offset in [0.38, -0.38]:
		var hip = Node3D.new()
		hip.position = Vector3(x_offset, -0.05, 0)
		player.add_child(hip)
		leg_pivots.append(hip)

		var leg = MeshInstance3D.new()
		var leg_mesh = CapsuleMesh.new()
		leg_mesh.radius = 0.09
		leg_mesh.height = 0.5
		leg.mesh = leg_mesh
		leg.position = Vector3(0, -0.3, 0)   # relative to the hip pivot
		var leg_mat = StandardMaterial3D.new()
		leg_mat.albedo_color = fur_color
		leg.material_override = leg_mat
		hip.add_child(leg)

		var boot = MeshInstance3D.new()
		var boot_mesh = SphereMesh.new()
		boot_mesh.radius = 0.13
		boot_mesh.height = 0.22
		boot.mesh = boot_mesh
		boot.position = Vector3(0, -0.57, 0)   # relative to the hip pivot
		var boot_mat = StandardMaterial3D.new()
		boot_mat.albedo_color = hero_red
		boot.material_override = boot_mat
		hip.add_child(boot)

	var collision = CollisionShape3D.new()
	var shape = CapsuleShape3D.new()
	shape.radius = 0.45
	shape.height = 1.5
	collision.position.y = 0.05
	collision.shape = shape
	player.add_child(collision)

# ---------- CAMERA ----------
func _setup_camera():
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 10.0
	camera.position = player.position + camera_offset
	add_child(camera)
	camera.look_at(player.position, Vector3.UP)

# ---------- AUDIO ----------
# Drop your own files into res://audio/ using these exact names. If a file
# is missing, that sound is simply skipped — nothing will crash.
func _setup_audio():
	sfx_jump = AudioStreamPlayer.new()
	add_child(sfx_jump)
	_load_sfx(sfx_jump, "res://audio/jump.ogg")

	sfx_stomp = AudioStreamPlayer.new()
	add_child(sfx_stomp)
	_load_sfx(sfx_stomp, "res://audio/stomp.ogg")

	sfx_coin = AudioStreamPlayer.new()
	sfx_coin.volume_db = -12.0
	add_child(sfx_coin)
	_load_sfx(sfx_coin, "res://audio/coin.ogg")

	sfx_hurt = AudioStreamPlayer.new()
	add_child(sfx_hurt)
	_load_sfx(sfx_hurt, "res://audio/hurt.ogg")

	sfx_level_complete = AudioStreamPlayer.new()
	add_child(sfx_level_complete)
	_load_sfx(sfx_level_complete, "res://audio/level_complete.ogg")

	sfx_gameover = AudioStreamPlayer.new()
	add_child(sfx_gameover)
	_load_sfx(sfx_gameover, "res://audio/gameover.ogg")

func _load_sfx(player_node: AudioStreamPlayer, path: String):
	if ResourceLoader.exists(path):
		player_node.stream = load(path)
	else:
		print("No SFX found at ", path, " — skipping.")

func _play_sfx(player_node: AudioStreamPlayer, pitch_variation := true):
	if player_node.stream == null:
		return
	if pitch_variation:
		player_node.pitch_scale = randf_range(0.95, 1.1)
	player_node.play()

# ---------- ONLINE LEADERBOARD (Supabase) ----------
func _setup_network():
	http_submit = HTTPRequest.new()
	add_child(http_submit)
	http_submit.request_completed.connect(_on_submit_completed)

	http_leaderboard = HTTPRequest.new()
	add_child(http_leaderboard)
	http_leaderboard.request_completed.connect(_on_leaderboard_completed)

func _submit_score():
	if score_submitted:
		return

	var player_name = name_input.text.strip_edges()
	if player_name == "":
		player_name = "Player"

	submit_button.disabled = true
	submit_status_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	submit_status_label.text = "Submitting..."

	var url = SUPABASE_URL + "/rest/v1/sprintail_scores"
	var headers = [
		"apikey: " + SUPABASE_KEY,
		"Authorization: Bearer " + SUPABASE_KEY,
		"Content-Type: application/json",
		"Prefer: return=minimal"
	]
	var body = JSON.stringify({
		"player_name": player_name,
		"level_reached": best_level_reached,
		"coins": score,
	})
	var err = http_submit.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		submit_status_label.add_theme_color_override("font_color", Color(1, 0.5, 0.5))
		submit_status_label.text = "Network error"
		submit_button.disabled = false

func _on_submit_completed(_result, response_code, _headers, _body):
	if response_code == 201 or response_code == 200:
		score_submitted = true
		submit_status_label.add_theme_color_override("font_color", Color(0.6, 1, 0.6))
		submit_status_label.text = "Score submitted!"
	else:
		submit_status_label.add_theme_color_override("font_color", Color(1, 0.5, 0.5))
		submit_status_label.text = "Failed (code %d)" % response_code
		submit_button.disabled = false

func _show_leaderboard():
	leaderboard_layer.visible = true
	leaderboard_status_label.text = "Loading..."
	leaderboard_status_label.visible = true
	for child in leaderboard_list_vbox.get_children():
		child.queue_free()
	call_deferred("_position_leaderboard_panel")
	_fetch_leaderboard()

func _hide_leaderboard():
	leaderboard_layer.visible = false

func _fetch_leaderboard():
	if OS.has_feature("web"):
		_fetch_leaderboard_web()
	else:
		_fetch_leaderboard_native()

# ---- Native (desktop/editor) path ----
func _fetch_leaderboard_native():
	var url = SUPABASE_URL + "/rest/v1/sprintail_scores?select=player_name,level_reached,coins&order=level_reached.desc,coins.desc&limit=10"
	var headers = [
		"apikey: " + SUPABASE_KEY,
		"Authorization: Bearer " + SUPABASE_KEY
	]
	var err = http_leaderboard.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		leaderboard_status_label.text = "Network error"

func _on_leaderboard_completed(_result, response_code, _headers, body):
	var raw_text = body.get_string_from_utf8()
	if response_code != 200:
		leaderboard_status_label.text = "Server error %d: %s" % [response_code, raw_text.left(120)]
		return
	_render_leaderboard_from_json(raw_text)

# ---- Web export path: HTTPRequest's body-reading is unreliable on Web,
# so use the browser's native fetch() via JavaScriptBridge instead ----
var _js_leaderboard_callback: JavaScriptObject

func _fetch_leaderboard_web():
	var url = SUPABASE_URL + "/rest/v1/sprintail_scores?select=player_name,level_reached,coins&order=level_reached.desc,coins.desc&limit=10"
	_js_leaderboard_callback = JavaScriptBridge.create_callback(_on_js_leaderboard_result)
	JavaScriptBridge.get_interface("window").godotSprintailLeaderboardCallback = _js_leaderboard_callback

	var js_code = """
	(function() {
		fetch("%s", {
			method: "GET",
			headers: {
				"apikey": "%s",
				"Authorization": "Bearer %s"
			}
		})
		.then(function(r) { return r.text(); })
		.then(function(t) { window.godotSprintailLeaderboardCallback(t); })
		.catch(function(e) { window.godotSprintailLeaderboardCallback("__FETCH_ERROR__:" + e); });
	})();
	""" % [url, SUPABASE_KEY, SUPABASE_KEY]

	JavaScriptBridge.eval(js_code, true)

func _on_js_leaderboard_result(args):
	var raw_text = str(args[0])
	if raw_text.begins_with("__FETCH_ERROR__"):
		leaderboard_status_label.text = "Fetch error: " + raw_text
		return
	_render_leaderboard_from_json(raw_text)

func _render_leaderboard_from_json(raw_text: String):
	var json = JSON.new()
	var parse_err = json.parse(raw_text)
	if parse_err != OK:
		leaderboard_status_label.text = "Parse error: %s" % json.get_error_message()
		return

	var entries: Array = json.data
	if entries.is_empty():
		leaderboard_status_label.text = "No scores yet — be the first!"
		call_deferred("_position_leaderboard_panel")
		return

	leaderboard_status_label.visible = false
	var rank = 1
	for entry in entries:
		var row = Label.new()
		var p_name = str(entry.get("player_name", "???"))
		var p_level = str(int(entry.get("level_reached", 1)))
		var p_coins = str(int(entry.get("coins", 0)))
		row.text = "%d. %s — Lv.%s (%s coins)" % [rank, p_name, p_level, p_coins]
		row.add_theme_font_size_override("font_size", 15)
		row.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
		if rank == 1:
			row.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		leaderboard_list_vbox.add_child(row)
		rank += 1

	call_deferred("_position_leaderboard_panel")

# ---------- PARTICLE BURST ("poof" — enemy stomped or hero hurt) ----------
func _spawn_poof(pos: Vector3, color: Color):
	var particles = GPUParticles3D.new()
	particles.position = pos
	particles.emitting = true
	particles.one_shot = true
	particles.amount = 16
	particles.lifetime = 0.45
	particles.explosiveness = 1.0

	var quad = QuadMesh.new()
	quad.size = Vector2(0.14, 0.14)
	particles.draw_pass_1 = quad

	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = color
	quad.material = mat

	var process_mat = ParticleProcessMaterial.new()
	process_mat.direction = Vector3(0, 1, 0)
	process_mat.spread = 180.0
	process_mat.gravity = Vector3(0, -6.0, 0)
	process_mat.initial_velocity_min = 2.5
	process_mat.initial_velocity_max = 5.0
	process_mat.scale_min = 0.5
	process_mat.scale_max = 1.3
	particles.process_material = process_mat

	add_child(particles)

	var timer = Timer.new()
	timer.wait_time = particles.lifetime + 0.3
	timer.one_shot = true
	particles.add_child(timer)
	timer.timeout.connect(func(): particles.queue_free())
	timer.start()

func _setup_dust_pool():
	var quad = QuadMesh.new()
	quad.size = Vector2(0.08, 0.08)

	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(0.75, 0.65, 0.45, 0.6)
	quad.material = mat

	var process_mat = ParticleProcessMaterial.new()
	process_mat.direction = Vector3(0, 1, 0)
	process_mat.spread = 100.0
	process_mat.gravity = Vector3(0, 0.5, 0)
	process_mat.initial_velocity_min = 0.4
	process_mat.initial_velocity_max = 1.0
	process_mat.scale_min = 0.4
	process_mat.scale_max = 0.8

	for i in range(DUST_POOL_SIZE):
		var particles = GPUParticles3D.new()
		particles.emitting = false
		particles.one_shot = true
		particles.amount = 5
		particles.lifetime = 0.35
		particles.explosiveness = 1.0
		particles.draw_pass_1 = quad
		particles.process_material = process_mat
		add_child(particles)
		dust_pool.append(particles)

func _spawn_dust_puff(pos: Vector3):
	if dust_pool.is_empty():
		return
	var particles: GPUParticles3D = dust_pool[dust_pool_index]
	dust_pool_index = (dust_pool_index + 1) % dust_pool.size()
	particles.global_position = pos
	particles.restart()
	particles.emitting = true

# ---------- MAIN LOOP ----------
func _process(delta):
	if game_state != "menu":
		return
	menu_time += delta
	if menu_title_label:
		menu_title_label.position.y = menu_title_base_pos.y + sin(menu_time * 1.1) * 8.0
	if menu_prompt_label:
		var pulse = 0.6 + 0.4 * sin(menu_time * 3.0)
		menu_prompt_label.modulate = Color(1, 1, 1, pulse)

func _physics_process(delta):
	if game_state != "playing":
		return

	level_time += delta
	_handle_movement(delta)
	_update_enemies(delta)
	_update_coins(delta)
	_update_powerups(delta)
	_update_status_effects(delta)
	_check_enemy_collisions()
	_check_coin_collisions()
	_check_powerup_collisions()
	_check_checkpoint()
	_check_goal()
	_check_fall_death()
	_update_camera(delta)

func _handle_movement(delta):
	if not player.is_on_floor():
		player.velocity.y -= gravity * delta
		player.velocity.y = max(player.velocity.y, -max_fall_speed)
	else:
		if player.velocity.y < 0:
			player.velocity.y = -0.5
		jumps_left = max_jumps

	var input_dir = Input.get_axis("ui_left", "ui_right")
	var speed_mult = SPEED_BOOST_MULTIPLIER if speed_boost_timer > 0.0 else 1.0
	var effective_max_speed = max_speed * speed_mult

	if input_dir != 0:
		var accel = (acceleration if player.is_on_floor() else air_control) * speed_mult
		player.velocity.x = move_toward(player.velocity.x, input_dir * effective_max_speed, accel * delta)
	else:
		var decel = friction if player.is_on_floor() else air_control * 0.5
		player.velocity.x = move_toward(player.velocity.x, 0.0, decel * delta)

	if _jump_pressed_this_frame and jumps_left > 0:
		var is_first_jump = jumps_left == max_jumps
		player.velocity.y = jump_velocity if is_first_jump else double_jump_velocity
		jumps_left -= 1
		_play_sfx(sfx_jump)

	if _jump_released_this_frame and player.velocity.y > 0:
		player.velocity.y *= jump_cut_multiplier

	_jump_pressed_this_frame = false
	_jump_released_this_frame = false

	player.velocity.z = 0

	if input_dir != 0:
		player.rotation.y = 0 if input_dir > 0 else PI

	_animate_legs(delta)

	player.move_and_slide()

# ---------- LEG ANIMATION (run cycle) ----------
func _animate_legs(delta):
	if leg_pivots.size() < 2:
		return

	var front_hip: Node3D = leg_pivots[0]
	var back_hip: Node3D = leg_pivots[1]

	var speed_ratio = clamp(abs(player.velocity.x) / max_speed, 0.0, 1.0)

	if player.is_on_floor() and speed_ratio > 0.5:
		dust_timer -= delta
		if dust_timer <= 0.0:
			dust_timer = DUST_INTERVAL
			_spawn_dust_puff(player.global_position + Vector3(0, -0.6, 0))

	if player.is_on_floor() and speed_ratio > 0.05:
		# Stride frequency scales with speed — faster running = faster leg swing
		var anim_speed = 10.0 + speed_ratio * 8.0
		var swing_amount = deg_to_rad(40) * speed_ratio
		var swing = sin(level_time * anim_speed) * swing_amount
		front_hip.rotation.z = swing
		back_hip.rotation.z = -swing
	elif not player.is_on_floor():
		# Airborne: tuck legs into a neutral jump pose
		front_hip.rotation.z = lerp_angle(front_hip.rotation.z, deg_to_rad(15), delta * 6.0)
		back_hip.rotation.z = lerp_angle(back_hip.rotation.z, deg_to_rad(-15), delta * 6.0)
	else:
		# Standing still: ease back to neutral
		front_hip.rotation.z = lerp_angle(front_hip.rotation.z, 0.0, delta * 8.0)
		back_hip.rotation.z = lerp_angle(back_hip.rotation.z, 0.0, delta * 8.0)

# ---------- ENEMY COLLISION (stomp or hit) ----------
func _check_enemy_collisions():
	var stomp_radius_x = 0.55
	var stomp_radius_y = 0.85
	for e in enemies:
		if not e["alive"]:
			continue
		var node: Node3D = e["node"]
		var dx = abs(player.position.x - node.position.x)
		var dy = player.position.y - node.position.y

		if dx < stomp_radius_x and abs(dy) < stomp_radius_y:
			if invincible_timer > 0.0:
				# Invincible: plow through any enemy, no damage taken.
				e["alive"] = false
				_spawn_poof(node.global_position, Color(0.7, 0.5, 0.3))
				node.queue_free()
				_play_sfx(sfx_stomp)
				_shake_camera(0.08)
				_maybe_grant_extra_life()
				continue

			# A stomp only counts if the player is genuinely airborne and
			# falling onto the enemy from above — NOT just standing on the
			# ground (which also has a small negative velocity.y to stay
			# stuck to the floor, and would otherwise be misread as a stomp).
			var is_genuine_stomp = not player.is_on_floor() and player.velocity.y < 0 and dy > 0.2
			if is_genuine_stomp:
				# Stomp! Kill the enemy, bounce the player up a bit.
				e["alive"] = false
				_spawn_poof(node.global_position, Color(0.7, 0.5, 0.3))
				node.queue_free()
				player.velocity.y = jump_velocity * 0.55
				_play_sfx(sfx_stomp)
				_shake_camera(0.1)
				_maybe_grant_extra_life()
			else:
				_player_hit()
				return

# Starting Level 3 (index 2), stomping a bird has a chance to grant an extra life.
func _maybe_grant_extra_life():
	if current_level < 2:
		return
	if lives >= max_lives:
		return
	if randf() < EXTRA_LIFE_CHANCE:
		lives += 1
		lives_label.text = "Lives: %d" % lives
		_flash_message("+1 Life!", Color(1, 0.5, 0.5), 1.0)

func _player_hit():
	lives -= 1
	lives_label.text = "Lives: %d" % lives
	_play_sfx(sfx_hurt, false)
	_spawn_poof(player.global_position, Color(0.9, 0.2, 0.2))
	_shake_camera(0.25)

	if lives <= 0:
		_game_over()
		return

	player.position = player_start_pos
	player.velocity = Vector3.ZERO
	jumps_left = max_jumps
	camera_snap = true

func _game_over():
	_play_sfx(sfx_gameover, false)
	_show_end_game_screen("GAME OVER")

func _flash_message(text: String, color: Color, duration: float):
	message_label.text = text
	message_label.add_theme_color_override("font_color", color)
	message_label.visible = true
	await get_tree().create_timer(duration).timeout
	if game_state == "playing":
		message_label.visible = false
		message_label.add_theme_color_override("font_color", Color(1, 0.9, 0.3))

func _check_fall_death():
	if player.position.y < -12.0:
		_player_hit()

# ---------- GOAL / LEVEL PROGRESSION ----------
func _check_goal():
	if player.position.x >= goal_x:
		_level_complete()

func _level_complete():
	_play_sfx(sfx_level_complete, false)
	if current_level >= LEVEL_COUNT - 1:
		_show_end_game_screen("ALL LEVELS COMPLETE!")
	else:
		game_state = "transition"
		message_label.text = "Level %d Complete!" % (current_level + 1)
		message_label.visible = true
		await get_tree().create_timer(1.5).timeout
		current_level += 1
		_load_level(current_level)

# ---------- CAMERA FOLLOW ----------
func _update_camera(delta):
	var target_pos = player.position + camera_offset
	if camera_snap:
		camera.position = target_pos
		camera_snap = false
	else:
		camera.position = camera.position.lerp(target_pos, delta * 5.0)

	# Screen shake: small random offset that decays over time
	if camera_shake_strength > 0.0:
		var shake_offset = Vector3(
			randf_range(-1, 1) * camera_shake_strength,
			randf_range(-1, 1) * camera_shake_strength,
			0
		)
		camera.position += shake_offset
		camera_shake_strength = max(0.0, camera_shake_strength - camera_shake_decay * delta)

	camera.look_at(Vector3(camera.position.x - camera_offset.x, camera.position.y - camera_offset.y * 0.3, 0), Vector3.UP)

func _shake_camera(strength: float):
	camera_shake_strength = strength
