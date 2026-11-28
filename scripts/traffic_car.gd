extends CharacterBody3D

@export var speed: float = 5.0
@export var lane_z: float = 0.0
@export var start_x: float = -65.0
@export var end_x: float = 65.0
@export var acceleration: float = 18.0
@export var braking: float = 24.0
@export var max_drive_speed: float = 15.0
@export var steering_speed: float = 1.8

var direction: float = 1.0
var is_player_driven: bool = false
var drive_speed: float = 0.0
var gravity: float = 24.0
var vehicle_wheels: Array[Dictionary] = []
var vehicle_wheel_radius: float = 0.45
var vehicle_visual: Node3D
var vehicle_visual_base_position := Vector3.ZERO
var vehicle_visual_base_rotation := Vector3.ZERO
var _previous_drive_speed := 0.0
var _suspension_clock := 0.0
var _collision_shape: CollisionShape3D
var engine_audio: AudioStreamPlayer3D
var passby_audio: AudioStreamPlayer3D
var _last_listener_distance := INF
var _passby_played := false
var mobile_input_vector := Vector2.ZERO
var mobile_steer := 0.0
var mobile_throttle := 0.0
var mobile_brake := false
var mobile_drive_controls_active := false
var fuel_capacity := 60.0
var fuel_liters := 60.0
var speed_kmh := 0.0
var traffic_current_speed := 0.0
var _traffic_turn_active := false
var _traffic_turn_elapsed := 0.0
var _traffic_turn_duration := 1.35
var _traffic_turn_start := Vector3.ZERO
var _traffic_turn_control_a := Vector3.ZERO
var _traffic_turn_control_b := Vector3.ZERO
var _traffic_turn_end := Vector3.ZERO
var _traffic_turn_exit_direction := Vector3.ZERO
var _traffic_decision_timer := 0.0
var _audio_update_timer := 0.0
var _cached_safe_speed := 0.0

func set_mobile_input(value: Vector2) -> void:
	mobile_input_vector = value.limit_length(1.0)

func set_mobile_steer(value: float) -> void:
	mobile_steer = clampf(value, -1.0, 1.0)
	_update_mobile_control_state()

func set_mobile_throttle(value: float) -> void:
	mobile_throttle = clampf(value, -1.0, 1.0)
	_update_mobile_control_state()

func set_mobile_brake(value: bool) -> void:
	mobile_brake = value
	_update_mobile_control_state()

func _update_mobile_control_state() -> void:
	mobile_drive_controls_active = absf(mobile_steer) > 0.01 or absf(mobile_throttle) > 0.01 or mobile_brake

func register_vehicle_visual(model: Node3D, wheel_radius: float = 0.45) -> void:
	vehicle_visual = model
	vehicle_visual_base_position = model.position
	vehicle_visual_base_rotation = model.rotation
	vehicle_wheels.clear()
	vehicle_wheel_radius = maxf(wheel_radius, 0.1)
	for node in model.find_children("*", "Node3D", true, false):
		var node_name := String(node.name).to_lower()
		if node_name.contains("wheel") or node_name.contains("tire") or node_name.contains("tyre"):
			vehicle_wheels.append({
				"node": node,
				"base_rotation": node.rotation,
				"front": node_name.contains("front") or node_name.contains("_fl") or node_name.contains("_fr"),
				"spin": 0.0
			})

func configure_vehicle_bounds(size: Vector3) -> void:
	if _collision_shape == null:
		return
	var shape := _collision_shape.shape as BoxShape3D
	if shape == null:
		shape = BoxShape3D.new()
		_collision_shape.shape = shape
	shape.size = Vector3(
		clampf(size.x * 0.90, 1.55, 2.25),
		clampf(size.y * 0.78, 1.05, 1.65),
		clampf(size.z * 0.90, 3.65, 5.05)
	)
	_collision_shape.position = Vector3(0.0, shape.size.y * 0.5, 0.0)

func _spin_wheels(delta: float, signed_speed: float) -> void:
	if vehicle_wheels.is_empty():
		return
	var angle := signed_speed * delta / vehicle_wheel_radius
	for index in range(vehicle_wheels.size()):
		var wheel_info: Dictionary = vehicle_wheels[index]
		var wheel := wheel_info["node"] as Node3D
		if not is_instance_valid(wheel):
			continue
		wheel_info["spin"] = float(wheel_info["spin"]) + angle
		vehicle_wheels[index] = wheel_info
		wheel.rotation = wheel_info["base_rotation"]
		if bool(wheel_info["front"]):
			wheel.rotate_object_local(Vector3.UP, -mobile_steer * 0.30 if is_player_driven else 0.0)
		wheel.rotate_object_local(Vector3.RIGHT, float(wheel_info["spin"]))

func _update_vehicle_visual(delta: float) -> void:
	if vehicle_visual == null or not is_instance_valid(vehicle_visual):
		return
	_suspension_clock += delta * (2.0 + absf(speed_kmh) * 0.08)
	var speed_change := drive_speed - _previous_drive_speed
	_previous_drive_speed = drive_speed
	var pitch := clampf(-speed_change * 0.0035, -0.055, 0.055) if is_player_driven else 0.0
	var roll := -mobile_steer * 0.025 if is_player_driven else 0.0
	var suspension := sin(_suspension_clock) * 0.010 if speed_kmh > 2.0 else 0.0
	vehicle_visual.position = vehicle_visual_base_position + Vector3(0.0, suspension, 0.0)
	vehicle_visual.rotation = vehicle_visual_base_rotation + Vector3(pitch, 0.0, roll)

var vertical_traffic := false
var lane_x := 0.0
var start_z := 99.0
var end_z := 219.0

func _ready() -> void:
	traffic_current_speed = speed
	add_to_group("traffic_vehicles")
	if vertical_traffic:
		position.x = lane_x
		position.z = start_z
	else:
		position.x = start_x
		position.z = lane_z
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.35, 1.65, 4.7)
	collision.shape = shape
	collision.position.y = 0.82
	_collision_shape = collision
	add_child(collision)

	var engine_path := "res://assets/audio/car_engine_loop.wav"
	engine_audio = AudioStreamPlayer3D.new()
	engine_audio.name = "EngineAudio"
	engine_audio.stream = load(engine_path) if ResourceLoader.exists(engine_path) else _make_engine_sound()
	engine_audio.volume_db = -7.0
	engine_audio.unit_size = 3.5
	engine_audio.max_distance = 120.0
	engine_audio.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	add_child(engine_audio)
	if engine_audio.stream is AudioStreamWAV:
		(engine_audio.stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	engine_audio.play()

	var passby_path := "res://assets/audio/car_passby.wav"
	if ResourceLoader.exists(passby_path):
		passby_audio = AudioStreamPlayer3D.new()
		passby_audio.name = "PassByAudio"
		passby_audio.stream = load(passby_path)
		passby_audio.volume_db = -1.0
		passby_audio.unit_size = 4.0
		passby_audio.max_distance = 48.0
		passby_audio.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
		add_child(passby_audio)

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0

	if is_player_driven:
		_drive_player(delta)
	else:
		_traffic_decision_timer -= delta
		if _traffic_decision_timer <= 0.0:
			_cached_safe_speed = _get_safe_traffic_speed()
			_traffic_decision_timer = 0.18
		var target_traffic_speed := _cached_safe_speed
		# Keep a steady, low speed for the full duration of a junction turn.
		if _traffic_turn_active:
			target_traffic_speed = minf(target_traffic_speed, 3.2)
		var traffic_rate := braking if target_traffic_speed < traffic_current_speed else acceleration
		traffic_current_speed = move_toward(traffic_current_speed, target_traffic_speed, traffic_rate * delta)
		var traffic_speed := traffic_current_speed
		speed_kmh = absf(traffic_speed) * 3.6
		if _traffic_turn_active:
			_process_traffic_turn(delta, traffic_speed)
		elif target_traffic_speed > speed * 0.65 and _traffic_decision_timer > 0.12:
			_try_begin_traffic_turn()
		if _traffic_turn_active:
			pass
		elif vertical_traffic:
			velocity.x = 0.0
			velocity.z = traffic_speed * direction
			rotation.y = PI if direction > 0.0 else 0.0
			move_and_slide()
			_spin_wheels(delta, traffic_speed * direction)
			if direction > 0.0 and position.z > end_z:
				position.z = start_z
			elif direction < 0.0 and position.z < end_z:
				position.z = start_z
		else:
			velocity.x = traffic_speed * direction
			velocity.z = 0.0
			rotation.y = -PI * 0.5 if direction > 0.0 else PI * 0.5
			move_and_slide()
			_spin_wheels(delta, traffic_speed * direction)
			if direction > 0.0 and position.x > end_x:
				position.x = start_x
			elif direction < 0.0 and position.x < end_x:
				position.x = start_x

	_audio_update_timer -= delta
	if _audio_update_timer <= 0.0:
		_update_engine_audio()
		_update_passby_audio()
		_audio_update_timer = 0.12
	_update_vehicle_camera_collision(delta)
	_update_vehicle_visual(delta)


func _try_begin_traffic_turn() -> void:
	# A subset of AI vehicles takes a smooth quarter-turn at city grid junctions.
	# This keeps traffic circulating without sending every car down the same route.
	if position.x < -70.0 or position.x > 70.0 or position.z < 86.0 or position.z > 224.0:
		return
	var intersection_x_values := [-64.0, -32.0, 0.0, 32.0, 64.0]
	var intersection_z_values := [91.0, 123.0, 155.0, 187.0, 219.0]
	for ix in intersection_x_values:
		for iz in intersection_z_values:
			# A turn is valid only at the junction aligned with this vehicle's lane.
			# Without this cross-axis check, a car could turn toward a distant street.
			var lane_alignment := absf(global_position.x - ix) if vertical_traffic else absf(global_position.z - iz)
			if lane_alignment > 5.0:
				continue
			var distance_to_line: float = (float(iz) - global_position.z) * direction if vertical_traffic else (float(ix) - global_position.x) * direction
			if distance_to_line < 4.5 or distance_to_line > 6.5:
				continue
			# Pick turns deterministically per vehicle and junction. Do not
			# roll a new choice every physics frame while approaching the line.
			var turn_key := int(get_instance_id()) + int(ix * 17.0) + int(iz * 13.0)
			if posmod(turn_key, 5) != 0:
				continue
			var junction := Vector3(ix, global_position.y, iz)
			if not _is_intersection_clear(junction):
				return
			var incoming := Vector3(0.0, 0.0, direction) if vertical_traffic else Vector3(direction, 0.0, 0.0)
			var turn_left := posmod(int(get_instance_id()) + int(ix * 7.0) - int(iz * 3.0), 2) == 0
			var outgoing := Vector3(-incoming.z, 0.0, incoming.x) if turn_left else Vector3(incoming.z, 0.0, -incoming.x)
			var lane_offset := Vector3(-2.0 if outgoing.z > 0.0 else 2.0, 0.0, 0.0) if absf(outgoing.z) > 0.5 else Vector3(0.0, 0.0, 2.0 if outgoing.x > 0.0 else -2.0)
			_traffic_turn_start = global_position
			_traffic_turn_control_a = global_position + incoming * 3.0
			_traffic_turn_end = junction + outgoing * 5.5 + lane_offset
			_traffic_turn_control_b = _traffic_turn_end - outgoing * 3.0
			_traffic_turn_exit_direction = outgoing
			_traffic_turn_duration = maxf(1.5, _traffic_turn_start.distance_to(_traffic_turn_end) / maxf(speed, 2.5) * 1.3)
			_traffic_turn_elapsed = 0.0
			_traffic_turn_active = true
			traffic_current_speed = minf(traffic_current_speed, 3.2)
			return


func _is_intersection_clear(junction: Vector3) -> bool:
	# Do not begin a curved path while another vehicle occupies the junction.
	for other in get_tree().get_nodes_in_group("traffic_vehicles"):
		if other == self or not is_instance_valid(other):
			continue
		var other_position: Vector3 = other.global_position
		var flat_distance := Vector2(other_position.x - junction.x, other_position.z - junction.z).length()
		if flat_distance < 7.2:
			return false
	return true


func _process_traffic_turn(delta: float, traffic_speed: float) -> void:
	var turn_speed_factor := clampf(traffic_speed / maxf(speed, 0.1), 0.15, 1.1)
	var next_elapsed := minf(_traffic_turn_elapsed + delta * turn_speed_factor, _traffic_turn_duration)
	var t := next_elapsed / _traffic_turn_duration
	var one_minus_t := 1.0 - t
	var next_position := one_minus_t * one_minus_t * one_minus_t * _traffic_turn_start
	next_position += 3.0 * one_minus_t * one_minus_t * t * _traffic_turn_control_a
	next_position += 3.0 * one_minus_t * t * t * _traffic_turn_control_b
	next_position += t * t * t * _traffic_turn_end
	var movement := next_position - global_position
	# Keep the vehicle collision active while following the curved path.
	if test_move(global_transform, movement):
		traffic_current_speed = move_toward(traffic_current_speed, 0.0, braking * delta)
		velocity = Vector3.ZERO
		return

	_traffic_turn_elapsed = next_elapsed
	var tangent := (_traffic_turn_end - _traffic_turn_control_b) * (3.0 * t * t)
	tangent += (_traffic_turn_control_b - _traffic_turn_control_a) * (6.0 * one_minus_t * t)
	tangent += (_traffic_turn_control_a - _traffic_turn_start) * (3.0 * one_minus_t * one_minus_t)
	global_position = next_position
	if tangent.length_squared() > 0.001:
		var forward := tangent.normalized()
		rotation.y = atan2(-forward.x, -forward.z)
	velocity = tangent.normalized() * traffic_speed
	_spin_wheels(delta, traffic_speed)
	if _traffic_turn_elapsed >= _traffic_turn_duration:
		_traffic_turn_active = false
		if absf(_traffic_turn_exit_direction.x) > 0.5:
			vertical_traffic = false
			direction = signf(_traffic_turn_exit_direction.x)
			lane_z = global_position.z
			start_x = -64.0 if direction > 0.0 else 64.0
			end_x = 64.0 if direction > 0.0 else -64.0
		else:
			vertical_traffic = true
			direction = signf(_traffic_turn_exit_direction.z)
			lane_x = global_position.x
			start_z = 91.0 if direction > 0.0 else 219.0
			end_z = 219.0 if direction > 0.0 else 91.0


func _update_vehicle_camera_collision(delta: float) -> void:
	# The player camera is reparented to the vehicle while driving.
	# Smoothly pull it forward around obstacles and restore the chase view.
	if not is_player_driven:
		return
	var active_camera := get_viewport().get_camera_3d()
	if active_camera == null:
		return
	var camera_origin := to_global(Vector3(0.0, 1.0, 0.0))
	var desired_camera_position := to_global(Vector3(0.0, 2.15, 6.6))
	var camera_query := PhysicsRayQueryParameters3D.create(camera_origin, desired_camera_position)
	camera_query.exclude = [get_rid()]
	camera_query.collide_with_areas = false
	var camera_hit := get_world_3d().direct_space_state.intersect_ray(camera_query)
	var camera_target_local := Vector3.ZERO
	var camera_pivot := active_camera.get_parent() as Node3D
	if not camera_hit.is_empty() and camera_pivot != null:
		camera_target_local = camera_pivot.to_local(camera_hit.position + camera_hit.normal * 0.22)
	var camera_weight := 1.0 - exp(-delta * (24.0 if not camera_hit.is_empty() else 8.0))
	active_camera.position = active_camera.position.lerp(camera_target_local, camera_weight)

func _drive_player(delta: float) -> void:
	var input_dir := mobile_input_vector
	if input_dir.length() < 0.05:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var throttle := mobile_throttle if mobile_drive_controls_active else -input_dir.y
	var steer := mobile_steer if mobile_drive_controls_active else input_dir.x
	if fuel_liters <= 0.0:
		throttle = 0.0
	if mobile_brake:
		drive_speed = move_toward(drive_speed, 0.0, braking * 1.55 * delta)
	elif absf(throttle) > 0.05:
		drive_speed = move_toward(drive_speed, throttle * max_drive_speed, acceleration * delta)
	else:
		drive_speed = move_toward(drive_speed, 0.0, braking * delta)

	if absf(drive_speed) > 0.15:
		# Steering response scales with speed; reverse steering flips naturally.
		var steering_factor := clampf(absf(drive_speed) / 6.0, 0.18, 1.0)
		rotation.y -= steer * steering_speed * steering_factor * delta * sign(drive_speed)

	fuel_liters = maxf(0.0, fuel_liters - absf(drive_speed) * 0.00008 * delta)
	speed_kmh = absf(drive_speed) * 3.6
	var forward := -global_basis.z
	# A little lateral inertia makes turns feel like a car rather than a rigid
	# character sliding instantly onto its new heading.
	var target_horizontal := Vector3(forward.x * drive_speed, 0.0, forward.z * drive_speed)
	var current_horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var traction := 1.0 - exp(-delta * 7.5)
	var smoothed_horizontal := current_horizontal.lerp(target_horizontal, traction)
	velocity.x = smoothed_horizontal.x
	velocity.z = smoothed_horizontal.z
	move_and_slide()
	_spin_wheels(delta, drive_speed)

func _get_safe_traffic_speed() -> float:
	# Same-lane traffic slows down behind a vehicle instead of driving through it.
	var safe_speed := speed
	for other in get_tree().get_nodes_in_group("traffic_vehicles"):
		if other == self or not is_instance_valid(other):
			continue
		if bool(other.get("vertical_traffic")) != vertical_traffic:
			continue
		if absf(float(other.get("direction")) - direction) > 0.01:
			continue
		var gap := INF
		if vertical_traffic:
			if absf(float(other.global_position.x) - global_position.x) > 1.8:
				continue
			gap = (other.global_position.z - global_position.z) * direction
		else:
			if absf(float(other.global_position.z) - global_position.z) > 1.8:
				continue
			gap = (other.global_position.x - global_position.x) * direction
		if gap > 0.0:
			# Leave a longer buffer behind the player-controlled car.
			var safe_gap := 4.2 if bool(other.get("is_player_driven")) else 3.2
			var following_factor := clampf((gap - safe_gap) / 8.0, 0.0, 1.0)
			safe_speed = minf(safe_speed, speed * following_factor)

	# Downtown intersections use a predictable right-of-way rule: through traffic
	# on the east-west avenue goes first; north-south traffic yields. Every AI car
	# also yields to the player vehicle, regardless of approach direction.
	safe_speed = minf(safe_speed, _get_intersection_speed_limit())
	return safe_speed


func _get_intersection_speed_limit() -> float:
	var safe_speed := speed
	var intersection_x_values := [-64.0, -32.0, 0.0, 32.0, 64.0]
	var intersection_z_values := [91.0, 123.0, 155.0, 187.0, 219.0]
	for intersection_x in intersection_x_values:
		for intersection_z in intersection_z_values:
			var distance_to_line := INF
			if vertical_traffic:
				distance_to_line = (intersection_z - global_position.z) * direction
			else:
				distance_to_line = (intersection_x - global_position.x) * direction
			if distance_to_line < 0.0 or distance_to_line > 13.0:
				continue

			var conflict := false
			for other in get_tree().get_nodes_in_group("traffic_vehicles"):
				if other == self or not is_instance_valid(other):
					continue
				var other_vertical := bool(other.get("vertical_traffic"))
				var other_is_player := bool(other.get("is_player_driven"))
				var other_is_turning := bool(other.get("_traffic_turn_active"))
				if other_vertical == vertical_traffic and not other_is_player and not other_is_turning:
					continue
				# The crossing vehicle must actually be close to this junction.
				var cross_distance := Vector2(other.global_position.x - intersection_x, other.global_position.z - intersection_z).length()
				if cross_distance > 8.5:
					continue
				# Player has priority. Otherwise only north-south AI yields to
				# east-west AI, preventing both directions from deadlocking.
				if other_is_player or other_is_turning or vertical_traffic:
					conflict = true
					break
			if conflict:
				var approach_factor := clampf((distance_to_line - 4.8) / 5.0, 0.0, 1.0)
				safe_speed = minf(safe_speed, speed * approach_factor)
	return safe_speed


func _update_engine_audio() -> void:
	if engine_audio == null:
		return
	var current_speed := absf(drive_speed) if is_player_driven else speed_kmh / 3.6
	engine_audio.pitch_scale = clampf(0.82 + current_speed / max_drive_speed * 0.55, 0.82, 1.38)
	engine_audio.volume_db = -12.0 + clampf(current_speed / max_drive_speed, 0.0, 1.0) * 4.0

func _make_engine_sound() -> AudioStreamWAV:
	# Guaranteed local engine loop when the optional recorded WAV is absent.
	var sample_rate := 22050
	var sample_count := 8820 # 0.4 s; exact 55 Hz cycle for a clean loop.
	var bytes := PackedByteArray()
	bytes.resize(sample_count * 2)
	for i in range(sample_count):
		var t := float(i) / float(sample_rate)
		var modulation := 0.82 + 0.18 * sin(TAU * 7.5 * t)
		var wave := (sin(TAU * 55.0 * t) * 0.52 + sin(TAU * 110.0 * t) * 0.27 + sin(TAU * 165.0 * t) * 0.12) * modulation
		var value := int(clampf(wave * 0.34, -1.0, 1.0) * 32767.0)
		bytes[i * 2] = value & 0xff
		bytes[i * 2 + 1] = (value >> 8) & 0xff
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = bytes
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = sample_count
	return stream


func _update_passby_audio() -> void:
	if passby_audio == null:
		return
	var listener := get_viewport().get_camera_3d()
	if listener == null:
		return
	var distance := global_position.distance_to(listener.global_position)
	if distance > 34.0:
		_passby_played = false
	elif distance < 22.0 and distance < _last_listener_distance and not _passby_played:
		passby_audio.play()
		_passby_played = true
	_last_listener_distance = distance
