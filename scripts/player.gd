extends CharacterBody3D

const PLAYER_MODELS: Array[PackedScene] = [preload("res://assets/models/people/citizen_bryce.glb"), preload("res://assets/models/people/citizen_remy.glb"), preload("res://assets/models/people/citizen_shannon.glb"), preload("res://assets/models/people/citizen_sophie.glb")]
const FootstepSounds: Array[AudioStream] = [
	preload("res://assets/audio/footsteps/01-footstep.ogg"),
	preload("res://assets/audio/footsteps/02-footstep.ogg"),
	preload("res://assets/audio/footsteps/03-footstep.ogg"),
	preload("res://assets/audio/footsteps/04-footstep.ogg"),
	preload("res://assets/audio/footsteps/05-footstep.ogg"),
	preload("res://assets/audio/footsteps/06-footstep.ogg")
]

@export var walk_speed: float = 4.2
@export var run_speed: float = 7.0
@export var jump_velocity: float = 6.8
@export var gravity: float = 22.0

var camera_pivot: Node3D
var camera: Camera3D
var active_vehicle: Node3D = null
var saved_collision_layer: int = 1
var saved_collision_mask: int = 1
var visual_root: Node3D
var character_index := 0
var humanoid_animator
var in_water := false
const WATER_SURFACE_Y := 0.025
var mobile_input_vector := Vector2.ZERO
var mobile_run := false
var mobile_jump_requested := false
var camera_distance := 4.2
var camera_yaw := 0.0
var footstep_player: AudioStreamPlayer3D
var footstep_timer := 0.0
var camera_collision_timer := 0.0
var cached_camera_offset := Vector3(0, 0.58, 1.85)
var scan_cooldown := 0.0
var scan_audio: AudioStreamPlayer

func _ready() -> void:
	name = "Player"
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.82
	collision.shape = capsule
	collision.position.y = 0.91
	add_child(collision)
	saved_collision_layer = collision_layer
	saved_collision_mask = collision_mask

	visual_root = Node3D.new()
	visual_root.name = "CharacterVisual"
	visual_root.rotation.y = PI
	add_child(visual_root)
	_create_selected_character()
	footstep_player = AudioStreamPlayer3D.new()
	footstep_player.name = "FootstepAudio"
	footstep_player.position = Vector3(0, 0.12, 0)
	footstep_player.volume_db = -10.0
	footstep_player.unit_size = 3.5
	footstep_player.max_distance = 20.0
	add_child(footstep_player)
	scan_audio = AudioStreamPlayer.new()
	scan_audio.name = "ScannerPulseSound"
	scan_audio.stream = _make_scan_sound()
	scan_audio.volume_db = -8.0
	add_child(scan_audio)

	camera_pivot = Node3D.new()
	camera_pivot.name = "IndependentCameraPivot"
	camera_pivot.top_level = true
	add_child(camera_pivot)
	camera_pivot.global_position = global_position + Vector3(0, 1.55, 0)
	camera = Camera3D.new()
	camera.position = Vector3(0, 0.72, camera_distance)
	camera.rotation_degrees.x = -8.0
	camera.fov = 70.0
	camera.current = true
	camera_pivot.add_child(camera)

func cycle_character() -> int:
	character_index = (character_index + 1) % PLAYER_MODELS.size()
	_create_selected_character()
	return character_index

func _create_selected_character() -> void:
	if visual_root == null:
		return
	for child in visual_root.get_children():
		child.queue_free()
	var character := PLAYER_MODELS[character_index].instantiate() as Node3D
	if character == null:
		push_error("Selected character model could not be instantiated.")
		return
	_strip_empty_mesh_instances(character)
	visual_root.add_child(character)
	call_deferred("_bind_character_animator", character)

func _strip_empty_mesh_instances(root: Node) -> void:
	for child in root.get_children():
		if child is MeshInstance3D:
			var mesh_node := child as MeshInstance3D
			if mesh_node.mesh == null or mesh_node.mesh.get_surface_count() == 0:
				mesh_node.free()
				continue
		_strip_empty_mesh_instances(child)
func _bind_character_animator(character: Node3D) -> void:
	if not is_instance_valid(character) or not character.is_inside_tree():
		return
	humanoid_animator = preload("res://scripts/humanoid_animator.gd").new()
	humanoid_animator.bind(character)

func set_mobile_input(value: Vector2) -> void:
	mobile_input_vector = value.limit_length(1.0)

func set_camera_distance(value: float) -> void:
	camera_distance = clampf(value, 2.5, 7.5)
	cached_camera_offset = Vector3(0.0, 0.72, camera_distance)


func _make_scan_sound() -> AudioStreamWAV:
	# A short synthetic sci-fi scanner chirp; no damage or combat behavior.
	var sample_rate := 22050
	var sample_count := 3307
	var bytes := PackedByteArray()
	bytes.resize(sample_count * 2)
	for i in range(sample_count):
		var t := float(i) / float(sample_rate)
		var envelope := exp(-t * 34.0)
		var frequency := 760.0 - 390.0 * (t / 0.15)
		var sample := sin(TAU * frequency * t) * envelope * 0.42
		var value := int(clampf(sample, -1.0, 1.0) * 32767.0)
		bytes[i * 2] = value & 0xff
		bytes[i * 2 + 1] = (value >> 8) & 0xff
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = bytes
	return stream


func scan_pulse() -> void:
	if active_vehicle != null or scan_cooldown > 0.0 or camera == null:
		return
	scan_cooldown = 0.24
	if scan_audio != null:
		scan_audio.stop()
		scan_audio.play()
	var origin := camera.global_position
	var direction := -camera.global_basis.z
	var end_point := origin + direction * 48.0
	var query := PhysicsRayQueryParameters3D.create(origin, end_point)
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		end_point = hit.position
	_spawn_pulse_beam(origin + direction * 0.45, end_point)


func _spawn_pulse_beam(start_point: Vector3, end_point: Vector3) -> void:
	var beam_mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.20, 0.88, 1.0, 0.95)
	material.emission_enabled = true
	material.emission = Color(0.08, 0.72, 1.0)
	material.emission_energy_multiplier = 2.4
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	beam_mesh.surface_add_vertex(start_point)
	beam_mesh.surface_add_vertex(end_point)
	beam_mesh.surface_end()
	var beam := MeshInstance3D.new()
	beam.mesh = beam_mesh
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(beam)
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = 0.075
	beam.add_child(timer)
	timer.timeout.connect(beam.queue_free)
	timer.start()

func _play_footstep() -> void:
	if footstep_player == null or FootstepSounds.is_empty():
		return
	footstep_player.stream = FootstepSounds[randi() % FootstepSounds.size()]
	footstep_player.pitch_scale = randf_range(0.94, 1.06)
	footstep_player.play()

func _input(event: InputEvent) -> void:
	# Vehicle camera stays locked behind the car; touch-drag look is on foot only.
	if active_vehicle != null:
		return
	if event is InputEventScreenDrag:
		var visible_size := get_viewport().get_visible_rect().size
		# Reserve the lower-right touch cluster for action buttons; only the open
		# right-side area above it controls the camera orbit.
		if event.position.x > visible_size.x * 0.42 and event.position.y < visible_size.y * 0.66:
			camera_pivot.rotate_y(-event.relative.x * 0.004)
			camera_pivot.rotation.x = clamp(camera_pivot.rotation.x - event.relative.y * 0.003, deg_to_rad(-28.0), deg_to_rad(20.0))
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		camera_pivot.rotate_y(-event.relative.x * 0.004)
		camera_pivot.rotation.x = clamp(camera_pivot.rotation.x - event.relative.y * 0.003, deg_to_rad(-28.0), deg_to_rad(20.0))

func _physics_process(delta: float) -> void:
	scan_cooldown = maxf(0.0, scan_cooldown - delta)
	if camera_pivot.top_level:
		var camera_target := global_position + Vector3(0, 1.55, 0)
		# Smooth follow removes small movement jitter without changing the close camera distance.
		var follow_weight := 1.0 - exp(-delta * 14.0)
		camera_pivot.global_position = camera_pivot.global_position.lerp(camera_target, follow_weight)

		# Keep the close third-person camera in front of walls and buildings.
		# Exclude the player body so the ray does not pull the camera into the character.
		var desired_camera_offset := Vector3(0, 0.72, camera_distance)
		var desired_camera_position := camera_pivot.to_global(desired_camera_offset)
		camera_collision_timer -= delta
		if camera_collision_timer <= 0.0:
			var camera_query := PhysicsRayQueryParameters3D.create(camera_pivot.global_position, desired_camera_position)
			camera_query.exclude = [get_rid()]
			camera_query.collide_with_areas = false
			var camera_hit := get_world_3d().direct_space_state.intersect_ray(camera_query)
			cached_camera_offset = desired_camera_offset
			if not camera_hit.is_empty():
				cached_camera_offset = camera_pivot.to_local(camera_hit.position + camera_hit.normal * 0.18)
			camera_collision_timer = 0.10
		var camera_weight := 1.0 - exp(-delta * 12.0)
		camera.position = camera.position.lerp(cached_camera_offset, camera_weight)

	var input_dir := mobile_input_vector
	if input_dir.length() < 0.05:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var yaw := camera_pivot.global_rotation.y
	var direction := Vector3(input_dir.x, 0.0, input_dir.y).rotated(Vector3.UP, yaw)
	direction.y = 0.0
	var moving := direction.length() > 0.05
	var running := Input.is_action_pressed("run") or mobile_run
	set_in_water(absf(global_position.x) > 6.0 and absf(global_position.z) < 8.5 and global_position.y < 3.0)
	if moving:
		direction = direction.normalized()
		var current_speed := (run_speed if running else walk_speed) * (0.58 if in_water else 1.0)
		velocity.x = direction.x * current_speed
		velocity.z = direction.z * current_speed
		rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), delta * 8.0)
	else:
		velocity.x = move_toward(velocity.x, 0.0, walk_speed * 7.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, walk_speed * 7.0 * delta)

	if humanoid_animator != null:
		humanoid_animator.update(delta, moving and not in_water, running)

	if (Input.is_action_just_pressed("jump") or mobile_jump_requested) and is_on_floor():
		velocity.y = jump_velocity
	mobile_jump_requested = false
	if in_water:
		var buoyancy_target := clampf((WATER_SURFACE_Y - global_position.y) * 2.8, -1.5, 1.5)
		velocity.y = move_toward(velocity.y, buoyancy_target, 3.5 * delta)
	elif not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = maxf(velocity.y, 0.0)
	move_and_slide()

	# Trigger footsteps from actual post-collision movement, not joystick intent.
	# This prevents footstep sounds while pushing into a wall or standing still.
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	if horizontal_speed > 0.8 and is_on_floor() and active_vehicle == null and not in_water:
		footstep_timer -= delta
		if footstep_timer <= 0.0:
			_play_footstep()
			footstep_timer = (0.34 if running else 0.49) * clampf(4.2 / horizontal_speed, 0.72, 1.35)
	else:
		footstep_timer = 0.08

func set_in_water(value: bool) -> void:
	if in_water == value:
		return
	in_water = value
	if value:
		var splash_path := "res://assets/audio/water_splash.wav"
		if ResourceLoader.exists(splash_path):
			var splash := AudioStreamPlayer3D.new()
			splash.stream = load(splash_path)
			splash.volume_db = -3.0
			splash.unit_size = 4.0
			splash.max_distance = 28.0
			splash.global_position = global_position
			get_tree().current_scene.add_child(splash)
			splash.finished.connect(splash.queue_free)
			splash.play()

func enter_vehicle(vehicle: Node3D) -> void:
	mobile_input_vector = Vector2.ZERO
	mobile_run = false
	mobile_jump_requested = false
	active_vehicle = vehicle
	var start_path := "res://assets/audio/car_start.wav"
	if ResourceLoader.exists(start_path):
		var start_audio := AudioStreamPlayer.new()
		start_audio.stream = load(start_path)
		start_audio.volume_db = -5.0
		add_child(start_audio)
		start_audio.finished.connect(start_audio.queue_free)
		start_audio.play()
	vehicle.set("is_player_driven", true)
	visible = false
	collision_layer = 0
	collision_mask = 0
	set_physics_process(false)
	# Rebuild a deterministic chase-camera transform behind the vehicle.
	# Reset the old free-look angles before parenting so the camera cannot
	# retain the on-foot orbit direction.
	camera_pivot.reparent(vehicle)
	camera_pivot.top_level = false
	camera_pivot.transform = Transform3D.IDENTITY
	camera_pivot.position = Vector3(0.0, 2.15, 6.6)
	camera_pivot.rotation = Vector3.ZERO
	camera.position = Vector3.ZERO
	camera.rotation_degrees = Vector3(-17.0, 0.0, 0.0)
	camera.current = true
	camera_collision_timer = 0.0
	cached_camera_offset = Vector3.ZERO

func exit_vehicle() -> void:
	if active_vehicle == null:
		return
	mobile_input_vector = Vector2.ZERO
	mobile_run = false
	var vehicle := active_vehicle
	vehicle.set("is_player_driven", false)
	if vehicle.has_method("set_mobile_steer"):
		vehicle.set_mobile_steer(0.0)
		vehicle.set_mobile_throttle(0.0)
		vehicle.set_mobile_brake(false)
	global_position = vehicle.global_position + vehicle.global_basis.x * 2.25 + Vector3(0.0, 0.12, 0.0)
	camera_pivot.reparent(self)
	camera_pivot.top_level = true
	camera_pivot.global_position = global_position + Vector3(0, 1.55, 0)
	camera_pivot.global_rotation = Vector3.ZERO
	camera_pivot.rotation = Vector3.ZERO
	camera.position = Vector3(0, 0.72, camera_distance)
	camera.rotation_degrees = Vector3(-8.0, 0.0, 0.0)
	camera.current = true
	camera_collision_timer = 0.0
	cached_camera_offset = Vector3(0, 0.72, camera_distance)
	active_vehicle = null
	visible = true
	collision_layer = saved_collision_layer
	collision_mask = saved_collision_mask
	set_physics_process(true)
