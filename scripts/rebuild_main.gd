extends Node3D

class TouchStick extends Control:
	signal changed(value: Vector2)
	var finger := -1
	var value := Vector2.ZERO
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		queue_redraw()
	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and finger == -1:
				finger = event.index
				_update_value(event.position)
				accept_event()
			elif not event.pressed and event.index == finger:
				finger = -1
				value = Vector2.ZERO
				changed.emit(value)
				queue_redraw()
				accept_event()
		elif event is InputEventScreenDrag and event.index == finger:
			_update_value(event.position)
			accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			finger = 0 if event.pressed else -1
			_update_value(event.position if event.pressed else size * 0.5)
		elif event is InputEventMouseMotion and finger == 0:
			_update_value(event.position)
	func _update_value(point: Vector2) -> void:
		var radius := minf(size.x, size.y) * 0.34
		value = ((point - size * 0.5) / maxf(radius, 1.0)).limit_length(1.0)
		changed.emit(value)
		queue_redraw()
	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.34
		draw_circle(center, radius + 7.0, Color(0.015, 0.02, 0.025, 0.42))
		draw_circle(center, radius, Color(0.10, 0.12, 0.14, 0.62))
		draw_arc(center, radius, 0.0, TAU, 64, Color(0.76, 0.81, 0.84, 0.5), 2.0, true)
		draw_circle(center + value * radius, radius * 0.42, Color(0.88, 0.91, 0.93, 0.84))

class SpeedGauge extends Control:
	var speed := 0.0
	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.43
		draw_arc(center, radius, deg_to_rad(135.0), deg_to_rad(405.0), 72, Color(0.82, 0.87, 0.88, 0.24), 5.0, true)
		var progress := clampf(speed / 180.0, 0.0, 1.0)
		if progress > 0.0:
			draw_arc(center, radius, deg_to_rad(135.0), deg_to_rad(135.0 + 270.0 * progress), 72, Color(0.91, 0.94, 0.88, 0.96), 5.0, true)
		draw_string(ThemeDB.fallback_font, Vector2(0.0, center.y + 8.0), str(int(speed)), HORIZONTAL_ALIGNMENT_CENTER, size.x, 27, Color(0.98, 0.98, 0.94))
		draw_string(ThemeDB.fallback_font, Vector2(0.0, center.y + 29.0), "KM/H", HORIZONTAL_ALIGNMENT_CENTER, size.x, 10, Color(0.72, 0.78, 0.78, 0.88))
	func set_speed(value: float) -> void:
		speed = maxf(value, 0.0)
		queue_redraw()

const PLAYER_SCRIPT = preload("res://scripts/player.gd")
const CAR_SCRIPT = preload("res://scripts/traffic_car.gd")
const BUILDING_PATHS: Array[String] = [
	"res://assets/models/city/suburban/building_a.glb",
	"res://assets/models/city/suburban/building_b.glb",
	"res://assets/models/city/suburban/building_c.glb",
	"res://assets/models/city/suburban/building_d.glb",
	"res://assets/models/city/suburban/building_e.glb",
	"res://assets/models/city/suburban/building_f.glb",
	"res://assets/models/city/suburban/building_g.glb",
	"res://assets/models/city/suburban/building_h.glb",
	"res://assets/models/city/suburban/building_i.glb",
	"res://assets/models/city/suburban/building_j.glb",
	"res://assets/models/city/suburban/building_k.glb",
	"res://assets/models/city/suburban/building_l.glb",
	"res://assets/models/city/suburban/building_m.glb",
	"res://assets/models/city/suburban/building_n.glb",
	"res://assets/models/city/suburban/building_o.glb",
	"res://assets/models/city/suburban/building_p.glb",
	"res://assets/models/city/suburban/building_q.glb",
	"res://assets/models/city/suburban/building_r.glb",
	"res://assets/models/city/suburban/building_s.glb",
	"res://assets/models/city/suburban/building_t.glb",
	"res://assets/models/city/suburban/building_u.glb"
]
const GRASS_PROP = preload("res://assets/models/nature/grass.glb")
const BUSH_PROP = preload("res://assets/models/nature/bush.glb")
const TREE_PROP = preload("res://assets/models/ipe_amarelo.glb")
var ROAD_TEXTURE: Texture2D
var GRASS_TEXTURE: Texture2D
var DIRT_TEXTURE: Texture2D
var SIDEWALK_TEXTURE: Texture2D
var DESERT_TEXTURE: Texture2D

var player: CharacterBody3D
var personal_car: CharacterBody3D
var stick: TouchStick
var hud_layer: CanvasLayer
var speed_label: SpeedGauge
var interaction_button: Button
var drive_buttons: Array[Button] = []
var car_model: Node3D
var camera_zoom_slider: HSlider
var hud_root: Control
var on_foot_buttons: Array[Control] = []
var settings_panel: PanelContainer
var chat_panel: PanelContainer
var chat_log: RichTextLabel
var chat_input: LineEdit
var settings_button: Button
var chat_button: Button
var _chat_feed_timer := 18.0
var _chat_feed_index := 0
var _screen_mode_4_3 := false
var _last_driving_state := false
var ambient_aircraft: Node3D
var ambient_aircraft_audio: AudioStreamPlayer3D
var _aircraft_sound_started := false
var _aircraft_timer := 32.0
var _aircraft_direction := 1.0

func _ready() -> void:
	_load_game_textures()
	_setup_sky_and_sun()
	_setup_ground_and_roads()
	_build_settlement()
	_build_wasteland()
	_spawn_player()
	_spawn_personal_car()
	_spawn_traffic_cars()
	_setup_mobile_hud()
	_setup_game_overlays()
	_update_interaction_state()

func _process(_delta: float) -> void:
	_update_ambient_aircraft(_delta)
	if player == null:
		return
	var driving := player.get("active_vehicle") != null
	_chat_feed_timer -= _delta
	if _chat_feed_timer <= 0.0:
		_publish_world_bulletin()
		_chat_feed_timer = 24.0
	if speed_label != null:
		speed_label.visible = driving
		if driving:
			speed_label.set_speed(float(personal_car.get("speed_kmh")) if personal_car != null else 0.0)
	if interaction_button != null and personal_car != null:
		interaction_button.visible = driving or player.global_position.distance_to(personal_car.global_position) < 5.2
	if driving != _last_driving_state:
		_last_driving_state = driving
		_update_drive_ui()

func _load_game_textures() -> void:
	# Runtime builds download the original CC0 texture files and reduce them to
	# mobile-friendly 1024px diffuse maps before Godot imports them.
	ROAD_TEXTURE = _load_texture_with_fallback("res://assets/textures/imported/road_asphalt_better.jpg", "res://assets/textures/imported/road_asphalt.jpg")
	if ROAD_TEXTURE == null:
		ROAD_TEXTURE = load("res://assets/textures/asphalt.svg") as Texture2D
	GRASS_TEXTURE = _load_texture_with_fallback("res://assets/textures/imported/grass_patchy.jpg", "res://assets/textures/game/grass_tile.svg")
	DIRT_TEXTURE = _load_texture_with_fallback("res://assets/textures/imported/dirt_ground.jpg", "res://assets/textures/game/dirt_tile.svg")
	SIDEWALK_TEXTURE = _load_texture_with_fallback("res://assets/textures/imported/sidewalk_cobble.jpg", "res://assets/textures/concrete.svg")
	DESERT_TEXTURE = _load_texture_with_fallback("res://assets/textures/imported/desert_sand.jpg", "res://assets/textures/imported/dirt_ground.jpg")

func _load_texture_with_fallback(primary_path: String, fallback_path: String) -> Texture2D:
	if ResourceLoader.exists(primary_path):
		var primary := load(primary_path) as Texture2D
		if primary != null:
			return primary
	return load(fallback_path) as Texture2D

func _setup_sky_and_sun() -> void:
	# Night environment: deep blue-black sky, moonlight and restrained ambient fill.
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.008, 0.014, 0.035)
	sky_material.sky_horizon_color = Color(0.055, 0.075, 0.12)
	sky_material.ground_bottom_color = Color(0.012, 0.016, 0.024)
	sky_material.ground_horizon_color = Color(0.035, 0.043, 0.060)
	sky_material.sun_angle_max = 0.0
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.19, 0.23, 0.34)
	environment.ambient_light_energy = 0.28
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 0.82
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.055, 0.067, 0.095)
	environment.fog_density = 0.00055
	environment.fog_sky_affect = 0.55
	world.environment = environment
	add_child(world)

	# Cool moonlight preserves readable silhouettes without washing out the night.
	var moon := DirectionalLight3D.new()
	moon.name = "MoonLight"
	moon.rotation_degrees = Vector3(-34.0, -42.0, 0.0)
	moon.light_color = Color(0.48, 0.57, 0.82)
	moon.light_energy = 0.34
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 70.0
	add_child(moon)

	# Low-cost warm road lights along the settlement streets.
	for x in [-52.0, -28.0, -4.0, 20.0, 44.0, 68.0]:
		for side in [-1.0, 1.0]:
			var pole := MeshInstance3D.new()
			var pole_mesh := CylinderMesh.new()
			pole_mesh.top_radius = 0.055
			pole_mesh.bottom_radius = 0.075
			pole_mesh.height = 5.2
			pole.mesh = pole_mesh
			pole.position = Vector3(x, 2.6, side * 8.5)
			var pole_mat := StandardMaterial3D.new()
			pole_mat.albedo_color = Color(0.12, 0.13, 0.15)
			pole.material_override = pole_mat
			pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(pole)

			# Short cantilever arm and a visible warm lamp head make the light source readable.
			var arm := MeshInstance3D.new()
			arm.name = "StreetLampArm"
			var arm_mesh := BoxMesh.new()
			arm_mesh.size = Vector3(0.13, 0.13, 1.85)
			arm.mesh = arm_mesh
			arm.position = Vector3(x, 5.02, side * 7.65)
			var arm_material := StandardMaterial3D.new()
			arm_material.albedo_color = Color(0.12, 0.13, 0.15)
			arm.material_override = arm_material
			arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(arm)

			var bulb := MeshInstance3D.new()
			bulb.name = "StreetLampBulb"
			var bulb_mesh := SphereMesh.new()
			bulb_mesh.radius = 0.17
			bulb_mesh.height = 0.34
			bulb.mesh = bulb_mesh
			bulb.position = Vector3(x, 4.91, side * 6.82)
			var bulb_material := StandardMaterial3D.new()
			bulb_material.albedo_color = Color(1.0, 0.77, 0.48)
			bulb_material.emission_enabled = true
			bulb_material.emission = Color(1.0, 0.58, 0.25)
			bulb_material.emission_energy_multiplier = 1.8
			bulb.material_override = bulb_material
			bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(bulb)

			var lamp := OmniLight3D.new()
			lamp.name = "StreetLamp"
			lamp.position = Vector3(x, 4.9, side * 6.82)
			lamp.light_color = Color(1.0, 0.72, 0.42)
			lamp.light_energy = 0.65
			lamp.omni_range = 10.0
			lamp.omni_attenuation = 1.5
			lamp.shadow_enabled = false
			add_child(lamp)

func _setup_ground_and_roads() -> void:
	_add_static_plane("WorldGround", Vector3(180.0, -0.22, 0.0), Vector2(1000.0, 300.0), Color(0.78, 0.68, 0.50), DESERT_TEXTURE)
	_add_static_plane("MainRoad", Vector3(180.0, -0.035, 0.0), Vector2(900.0, 10.0), Color.WHITE, ROAD_TEXTURE)
	_add_static_plane("TownCrossRoad", Vector3(-4.0, -0.025, 0.0), Vector2(10.0, 82.0), Color.WHITE, ROAD_TEXTURE)
	_add_static_plane("HomeDriveway", Vector3(-12.0, -0.015, -11.0), Vector2(18.0, 6.0), Color.WHITE, ROAD_TEXTURE)
	for side in [-1.0, 1.0]:
		_add_static_plane("TownSidewalk", Vector3(-4.0, 0.015, side * 7.1), Vector2(82.0, 2.4), Color.WHITE, SIDEWALK_TEXTURE)
		_add_static_plane("DustyRoadShoulder", Vector3(180.0, -0.018, side * 7.0), Vector2(900.0, 1.6), Color(1.0, 0.95, 0.84), DESERT_TEXTURE)
		_add_static_plane("OuterRoadVerge", Vector3(180.0, -0.205, side * 10.4), Vector2(900.0, 4.8), Color(0.98, 0.91, 0.76), DESERT_TEXTURE)
	# Faded lane markings and long worn edge lines keep the road readable at speed.
	_add_box_visual("RoadEdgeLine", Vector3(180.0, -0.012, -4.62), Vector3(900.0, 0.018, 0.075), Color(0.72, 0.70, 0.61), false)
	_add_box_visual("RoadEdgeLine", Vector3(180.0, -0.012, 4.62), Vector3(900.0, 0.018, 0.075), Color(0.72, 0.70, 0.61), false)
	for x in range(-36, 620, 12):
		_add_box_visual("RoadDash", Vector3(float(x), 0.018, 0.0), Vector3(5.2, 0.025, 0.12), Color(0.83, 0.76, 0.53), false)

func _build_settlement() -> void:
	# Compact residential grid: two complete rows of homes with a clear street network.
	var slots: Array[Vector3] = [
		Vector3(-15, 0, -28), Vector3(-48, 0, -28), Vector3(-32, 0, -28), Vector3(-16, 0, -28), Vector3(0, 0, -28), Vector3(16, 0, -28), Vector3(32, 0, -28), Vector3(48, 0, -28),
		Vector3(-48, 0, 28), Vector3(-32, 0, 28), Vector3(-16, 0, 28), Vector3(0, 0, 28), Vector3(16, 0, 28), Vector3(32, 0, 28), Vector3(48, 0, 28),
		Vector3(-58, 0, -5), Vector3(58, 0, 5), Vector3(58, 0, -18)
	]
	for i in range(slots.size()):
		var path := BUILDING_PATHS[i % BUILDING_PATHS.size()]
		_spawn_building(path, slots[i], 1.0, i == 0)
	# Residential streets form a connected grid instead of leaving houses stranded on grass.
	for street_z_value in [-19.0, 19.0]:
		var street_z: float = float(street_z_value)
		_add_static_plane("ResidentialStreet", Vector3(-4.0, -0.028, street_z), Vector2(132.0, 7.0), Color.WHITE, ROAD_TEXTURE)
		for sidewalk_side_value in [-1.0, 1.0]:
			var sidewalk_side: float = float(sidewalk_side_value)
			_add_static_plane("ResidentialSidewalk", Vector3(-4.0, 0.012, street_z + sidewalk_side * 4.65), Vector2(132.0, 1.8), Color.WHITE, SIDEWALK_TEXTURE)
	for street_x_value in [-60.0, 60.0]:
		var street_x: float = float(street_x_value)
		_add_static_plane("ResidentialConnector", Vector3(street_x, -0.026, 0.0), Vector2(7.0, 46.0), Color.WHITE, ROAD_TEXTURE)
		for sidewalk_side_value in [-1.0, 1.0]:
			var sidewalk_side: float = float(sidewalk_side_value)
			_add_static_plane("ResidentialConnectorWalk", Vector3(street_x + sidewalk_side * 4.65, 0.012, 0.0), Vector2(1.8, 46.0), Color.WHITE, SIDEWALK_TEXTURE)
	# Driveways and front-yard dirt strips connect each lot to its street.
	for lot_x_value in [-48.0, -32.0, -16.0, 0.0, 16.0, 32.0, 48.0]:
		var lot_x: float = float(lot_x_value)
		for lot_side_value in [-1.0, 1.0]:
			var lot_side: float = float(lot_side_value)
			var lot_z: float = lot_side * 28.0
			var drive_z := lot_side * 22.8
			_add_decorative_plane("HouseDriveway", Vector3(lot_x, -0.012, drive_z), Vector2(6.2, 7.2), ROAD_TEXTURE, Color(0.82, 0.80, 0.73))
			_add_box_visual("DrivewayParkingStop", Vector3(lot_x, 0.035, lot_z - lot_side * 5.8), Vector3(5.8, 0.035, 0.12), Color(0.73, 0.70, 0.62), false)
			_add_decorative_plane("FrontYardDirt", Vector3(lot_x + 4.6, -0.198, lot_z - lot_side * 1.5), Vector2(4.2, 6.5), DIRT_TEXTURE, Color(0.91, 0.84, 0.70))
	# Faded crosswalks at the two residential junctions.
	for cross_x in [-60.0, 52.0]:
		for stripe in range(5):
			_add_box_visual("ResidentialCrosswalkStripe", Vector3(cross_x + float(stripe) * 0.75, 0.012, 0.0), Vector3(0.34, 0.018, 5.2), Color(0.76, 0.74, 0.66), false)
	# Trees, shrubs and roadside grass are instanced sparingly to cap draw calls.
	for x in [-38.0, -22.0, -2.0, 18.0, 38.0]:
		_spawn_prop(TREE_PROP, Vector3(x, 0.0, -35.0), 1.0)
		_spawn_prop(TREE_PROP, Vector3(x, 0.0, 35.0), 1.0)
	for x in range(-42, 51, 9):
		_spawn_prop(BUSH_PROP, Vector3(float(x), 0.0, -10.0), 0.75)
		_spawn_prop(GRASS_PROP, Vector3(float(x) + 2.0, 0.0, 10.0), 0.8)
	# Repeated street lamps and small waste bins make the residential blocks feel occupied.
	for lamp_x_value in [-52.0, -36.0, -20.0, -4.0, 12.0, 28.0, 44.0]:
		var lamp_x: float = float(lamp_x_value)
		for lamp_side_value in [-1.0, 1.0]:
			var lamp_side: float = float(lamp_side_value)
			_spawn_optional_prop("res://assets/models/vinish_city/street-light.glb", Vector3(lamp_x, 0.0, lamp_side * 14.7), 0.82)
		_add_box_visual("ResidentialWasteBin", Vector3(lamp_x + 4.0, 0.48, -14.4), Vector3(0.65, 0.96, 0.62), Color(0.22, 0.27, 0.24), false)
	# Street furniture from the compact city kit adds scale and recognizable town details.
	for x in [-34.0, -14.0, 10.0, 30.0, 46.0]:
		_spawn_optional_prop("res://assets/models/vinish_city/street-light.glb", Vector3(x, 0.0, -8.8), 1.0)
		_spawn_optional_prop("res://assets/models/vinish_city/street-light.glb", Vector3(x, 0.0, 8.8), 1.0)
	_spawn_optional_prop("res://assets/models/vinish_city/traffic-signal.glb", Vector3(-4.0, 0.0, -9.0), 1.0)
	_spawn_optional_prop("res://assets/models/vinish_city/fire-hydrant.glb", Vector3(-23.0, 0.0, -8.5), 1.0)
	_spawn_optional_prop("res://assets/models/vinish_city/fire-hydrant.glb", Vector3(22.0, 0.0, 8.5), 1.0)

func _build_wasteland() -> void:
	# A broad dusty belt breaks up the green ground and makes the road feel outside town.
	for x in range(62, 642, 58):
		for side_value in [-1.0, 1.0]:
			var side: float = float(side_value)
			var center_x: float = float(x) + sin(float(x) * 0.071 + side) * 9.0
			var center_z: float = side * (22.0 + fposmod(float(x) * 0.17, 13.0))
			var patch_size := Vector2(34.0 + fposmod(float(x) * 0.31, 18.0), 13.0 + fposmod(float(x) * 0.13, 8.0))
			_add_decorative_plane("DustyWastelandPatch", Vector3(center_x, -0.205, center_z), patch_size, DESERT_TEXTURE, Color(0.76, 0.64, 0.45))
			# Desert route stays mostly open: only occasional stone outcrops, no green lawn props.
			if x % 174 == 62:
				_add_rock_cluster(Vector3(center_x + 9.0, -0.04, center_z + side * 5.0), 0.72)
	# Layered, smooth ridgelines create a long horizon rather than a flat green plane.
	# Separated ridges and mesas with gaps and different silhouettes.
	for i in range(9):
		var x := 92.0 + float(i) * 63.0
		var north_size := Vector3(38.0 + float(i % 3) * 11.0, 24.0 + float(i % 4) * 8.0, 31.0 + float(i % 2) * 12.0)
		var south_size := Vector3(44.0 + float(i % 4) * 9.0, 27.0 + float(i % 3) * 9.0, 35.0 + float(i % 2) * 13.0)
		_make_hill(Vector3(x, -1.0, -88.0 - float(i % 3) * 7.0), north_size, Color(0.42, 0.35, 0.25))
		_make_hill(Vector3(x + 24.0, -1.0, 88.0 + float(i % 4) * 6.0), south_size, Color(0.46, 0.38, 0.27))
	for i in range(5):
		_make_hill(Vector3(126.0 + i * 112.0, -4.0, -150.0), Vector3(58.0 + float(i % 2) * 20.0, 39.0 + float(i % 3) * 10.0, 37.0), Color(0.37, 0.34, 0.28))
		_make_hill(Vector3(164.0 + i * 101.0, -4.0, 151.0), Vector3(66.0, 42.0 + float(i % 2) * 12.0, 42.0 + float(i % 3) * 9.0), Color(0.40, 0.35, 0.27))
	# A highway sign is a recognizable landmark at the transition out of town.
	_spawn_optional_prop("res://assets/models/city/roads/sign-highway.glb", Vector3(61.0, 0.0, -8.0), 0.85)
	_build_roadside_landmarks()
	_build_roadside_service_stop()

func _build_roadside_landmarks() -> void:
	# Utility poles and sagging cable runs give the long road a lived-in scale.
	for x in range(92, 610, 64):
		var pole_x := float(x)
		var pole_z := -19.0
		_add_cylinder_visual("UtilityPole", Vector3(pole_x, 5.2, pole_z), 0.20, 10.4, Color(0.30, 0.24, 0.17))
		_add_box_visual("PoleCrossarm", Vector3(pole_x, 9.5, pole_z), Vector3(2.4, 0.16, 0.18), Color(0.26, 0.22, 0.17), false)
		_add_box_visual("PoleInsulator", Vector3(pole_x - 0.78, 9.72, pole_z), Vector3(0.12, 0.35, 0.12), Color(0.60, 0.57, 0.48), false)
		_add_box_visual("PoleInsulator", Vector3(pole_x + 0.78, 9.72, pole_z), Vector3(0.12, 0.35, 0.12), Color(0.60, 0.57, 0.48), false)
		if x < 610:
			_add_cylinder_between("PowerCable", Vector3(pole_x + 1.0, 9.5, pole_z), Vector3(pole_x + 65.0, 9.5, pole_z), 0.035, Color(0.12, 0.12, 0.11))
	# A distant water tower acts as a strong navigation landmark without heavy assets.
	_add_cylinder_visual("WaterTowerLeg", Vector3(505.0, 5.0, 49.0), 0.24, 10.0, Color(0.34, 0.31, 0.25))
	_add_cylinder_visual("WaterTowerLeg", Vector3(515.0, 5.0, 49.0), 0.24, 10.0, Color(0.34, 0.31, 0.25))
	_add_cylinder_visual("WaterTowerLeg", Vector3(505.0, 5.0, 59.0), 0.24, 10.0, Color(0.34, 0.31, 0.25))
	_add_cylinder_visual("WaterTowerLeg", Vector3(515.0, 5.0, 59.0), 0.24, 10.0, Color(0.34, 0.31, 0.25))
	_add_cylinder_visual("WaterTowerTank", Vector3(510.0, 11.0, 54.0), 4.8, 4.0, Color(0.48, 0.51, 0.45))
	_add_cylinder_visual("WaterTowerCap", Vector3(510.0, 13.2, 54.0), 4.9, 0.35, Color(0.34, 0.38, 0.34))
	_add_box_visual("WaterTowerBrace", Vector3(510.0, 3.2, 54.0), Vector3(10.0, 0.16, 0.16), Color(0.28, 0.27, 0.23), false)
	# Roadside rock groups break up the repeating dirt patches and flat horizon.
	for i in range(18):
		var x := 88.0 + float(i) * 29.0
		var side := -1.0 if i % 2 == 0 else 1.0
		var z := side * (28.0 + float(i % 4) * 5.0)
		_add_rock_cluster(Vector3(x, -0.05, z), 1.0 + float(i % 3) * 0.28)
	# Sparse roadside markers and discarded infrastructure break up the repeating terrain.
	for i in range(5):
		var marker_x := 118.0 + float(i) * 104.0
		var marker_side := -1.0 if i % 2 == 0 else 1.0
		var marker_z := marker_side * 11.8
		_add_box_visual("RoadDistancePost", Vector3(marker_x, 0.62, marker_z), Vector3(0.24, 1.24, 0.20), Color(0.73, 0.69, 0.56), false)
		_add_box_visual("RoadDistanceReflector", Vector3(marker_x, 0.86, marker_z - marker_side * 0.12), Vector3(0.06, 0.22, 0.10), Color(0.78, 0.34, 0.18), false)
	# A few low roadside barriers near the service stop define the edge of the lot.
	for i in range(4):
		_add_box_visual("WastelandGuardPost", Vector3(224.0 + float(i) * 3.0, 0.42, 14.2), Vector3(0.22, 0.84, 0.22), Color(0.39, 0.37, 0.31), false)
	_add_box_visual("WastelandGuardRail", Vector3(228.5, 0.64, 14.2), Vector3(12.8, 0.16, 0.18), Color(0.49, 0.45, 0.36), false)
	# A small abandoned bus stop on the shoulder gives the route a human scale.
	_add_box_visual("BusStopRoof", Vector3(168.0, 2.65, 16.0), Vector3(5.2, 0.22, 2.4), Color(0.35, 0.34, 0.29), false)
	_add_box_visual("BusStopBack", Vector3(168.0, 1.45, 17.0), Vector3(5.0, 2.2, 0.12), Color(0.43, 0.42, 0.36), false)
	_add_box_visual("BusStopBench", Vector3(168.0, 0.62, 16.0), Vector3(3.2, 0.18, 0.55), Color(0.25, 0.22, 0.18), false)
	for x in [166.0, 170.0]:
		_add_box_visual("BusStopPost", Vector3(x, 1.3, 15.0), Vector3(0.12, 2.6, 0.12), Color(0.22, 0.23, 0.21), false)

func _add_rock_cluster(center: Vector3, scale_factor: float) -> void:
	var shapes := [Vector3(2.8, 1.4, 2.1), Vector3(1.9, 1.8, 1.7), Vector3(2.2, 1.1, 2.6)]
	for i in range(shapes.size()):
		var rock := MeshInstance3D.new()
		rock.name = "WastelandRock"
		var mesh := SphereMesh.new()
		mesh.radial_segments = 10
		mesh.rings = 6
		mesh.height = 1.55
		rock.mesh = mesh
		rock.scale = shapes[i] * scale_factor
		rock.position = center + Vector3(float(i - 1) * 1.5, shapes[i].y * 0.34 * scale_factor, float((i % 2) * 1.4))
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.albedo_color = [Color(0.43, 0.38, 0.29), Color(0.50, 0.44, 0.33), Color(0.36, 0.34, 0.29)][i]
		mat.roughness = 1.0
		rock.material_override = mat
		add_child(rock)

func _add_cylinder_visual(label: String, at: Vector3, radius: float, height: float, tint: Color) -> void:
	var node := MeshInstance3D.new()
	node.name = label
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	node.mesh = mesh
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 1.0
	node.material_override = material
	add_child(node)

func _add_cylinder_between(label: String, from: Vector3, to: Vector3, radius: float, tint: Color) -> void:
	var delta := to - from
	var node := MeshInstance3D.new()
	node.name = label
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = delta.length()
	mesh.radial_segments = 6
	node.mesh = mesh
	node.position = (from + to) * 0.5
	var cable_direction := delta.normalized()
	if cable_direction.length_squared() > 0.0001:
		node.quaternion = Quaternion(Vector3.UP, cable_direction)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 1.0
	node.material_override = material
	add_child(node)

func _spawn_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.set_script(PLAYER_SCRIPT)
	player.position = Vector3(-15.0, 0.08, -17.8)
	add_child(player)

func _spawn_personal_car() -> void:
	var vehicle_path := "res://assets/models/vehicles/realistic_sedan.glb"
	if not ResourceLoader.exists(vehicle_path):
		push_warning("Spawn car asset is not present yet. The validation workflow must download realistic_sedan.glb before the scene test.")
		return
	personal_car = CharacterBody3D.new()
	personal_car.name = "PlayerCar"
	personal_car.set_script(CAR_SCRIPT)
	personal_car.position.y = -0.035
	personal_car.speed = 0.0
	personal_car.max_drive_speed = 38.0
	personal_car.start_x = -15.0
	personal_car.end_x = 700.0
	personal_car.lane_z = -22.8
	personal_car.direction = 1.0
	personal_car.rotation.y = -PI * 0.5
	personal_car.steering_speed = 1.15
	personal_car.acceleration = 11.0
	personal_car.braking = 17.0
	personal_car.max_drive_speed = 30.0
	add_child(personal_car)
	var scene := load(vehicle_path) as PackedScene
	if scene == null:
		push_error("The personal vehicle GLB could not be loaded.")
		return
	car_model = scene.instantiate() as Node3D
	if car_model == null:
		push_error("The personal vehicle GLB has no Node3D root.")
		return
	_strip_empty_mesh_instances(car_model)
	_disable_mesh_shadows(car_model)
	personal_car.add_child(car_model)
	var fitted_size := _fit_vehicle_visual(car_model, 4.65)
	personal_car.call("configure_vehicle_bounds", fitted_size)
	personal_car.call("register_vehicle_visual", car_model, 0.38)
	_add_personal_car_headlights(personal_car)


func _spawn_traffic_cars() -> void:
	var vehicle_path := "res://assets/models/vehicles/realistic_sedan.glb"
	if not ResourceLoader.exists(vehicle_path):
		return
	var vehicle_scene := load(vehicle_path) as PackedScene
	if vehicle_scene == null:
		return
	# Two light AI traffic cars use opposite lanes and the same optimized model.
	_spawn_traffic_car(vehicle_scene, 82.0, -2.25, 1.0, 9.0)
	_spawn_traffic_car(vehicle_scene, 350.0, 2.25, -1.0, 9.5)

func _spawn_traffic_car(vehicle_scene: PackedScene, start_x: float, lane_z: float, travel_direction: float, traffic_speed: float) -> void:
	var traffic_car := CharacterBody3D.new()
	traffic_car.name = "AmbientTrafficCar"
	traffic_car.set_script(CAR_SCRIPT)
	traffic_car.position.y = -0.035
	traffic_car.speed = traffic_speed
	traffic_car.max_drive_speed = 14.0
	traffic_car.start_x = start_x
	traffic_car.end_x = -70.0 if travel_direction < 0.0 else 620.0
	traffic_car.lane_z = lane_z
	traffic_car.direction = travel_direction
	add_child(traffic_car)
	var visual := vehicle_scene.instantiate() as Node3D
	if visual == null:
		traffic_car.queue_free()
		return
	_strip_empty_mesh_instances(visual)
	_disable_mesh_shadows(visual)
	traffic_car.add_child(visual)
	var fitted_size := _fit_vehicle_visual(visual, 4.65)
	traffic_car.call("configure_vehicle_bounds", fitted_size)
	traffic_car.call("register_vehicle_visual", visual, 0.38)

func _update_ambient_aircraft(delta: float) -> void:
	if ambient_aircraft == null or not is_instance_valid(ambient_aircraft):
		ambient_aircraft = null
		_aircraft_timer -= delta
		if _aircraft_timer <= 0.0:
			_spawn_ambient_aircraft()
		return
	ambient_aircraft.position.x += _aircraft_direction * 31.0 * delta
	# Start the one-shot flyby when the civilian jet approaches, so the sound
	# peaks naturally as it crosses the player's area instead of playing too early.
	if not _aircraft_sound_started and absf(ambient_aircraft.position.x) <= 220.0:
		_aircraft_sound_started = true
		if ambient_aircraft_audio != null and ambient_aircraft_audio.stream != null:
			ambient_aircraft_audio.play()
	if (_aircraft_direction > 0.0 and ambient_aircraft.position.x > 360.0) or (_aircraft_direction < 0.0 and ambient_aircraft.position.x < -360.0):
		ambient_aircraft.queue_free()
		ambient_aircraft = null
		ambient_aircraft_audio = null
		_aircraft_sound_started = false
		_aircraft_timer = randf_range(72.0, 112.0)

func _spawn_ambient_aircraft() -> void:
	var aircraft_path := "res://assets/models/aircraft/regional_jet.glb"
	if not ResourceLoader.exists(aircraft_path):
		_aircraft_timer = 24.0
		return
	var packed := load(aircraft_path) as PackedScene
	if packed == null:
		_aircraft_timer = 24.0
		return
	_aircraft_direction = 1.0 if randi() % 2 == 0 else -1.0
	var aircraft := packed.instantiate() as Node3D
	if aircraft == null:
		_aircraft_timer = 24.0
		return
	aircraft.name = "DistantRegionalJet"
	aircraft.scale = Vector3.ONE
	aircraft.position = Vector3(-360.0 if _aircraft_direction > 0.0 else 360.0, 112.0, -118.0)
	aircraft.rotation.y = -PI * 0.5 if _aircraft_direction > 0.0 else PI * 0.5
	_disable_mesh_shadows(aircraft)
	add_child(aircraft)
	ambient_aircraft = aircraft
	_aircraft_sound_started = false
	var flyby_sound_path := "res://assets/audio/civilian_jet_flyby.mp3"
	ambient_aircraft_audio = AudioStreamPlayer3D.new()
	ambient_aircraft_audio.name = "CivilianJetFlybyAudio"
	if ResourceLoader.exists(flyby_sound_path):
		ambient_aircraft_audio.stream = load(flyby_sound_path)
	ambient_aircraft_audio.volume_db = -3.0
	ambient_aircraft_audio.unit_size = 42.0
	ambient_aircraft_audio.max_distance = 320.0
	ambient_aircraft_audio.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	aircraft.add_child(ambient_aircraft_audio)

func _add_personal_car_headlights(vehicle: Node3D) -> void:
	# Two forward-facing low-beam spots, aligned to the sedan's local -Z direction.
	for side in [-1.0, 1.0]:
		var headlight := SpotLight3D.new()
		headlight.name = "LowBeamHeadlight"
		headlight.position = Vector3(side * 0.62, 0.58, -1.82)
		headlight.rotation_degrees.x = -4.0
		headlight.light_color = Color(1.0, 0.88, 0.70)
		headlight.light_energy = 2.8
		headlight.spot_range = 34.0
		headlight.spot_angle = 29.0
		headlight.shadow_enabled = false
		vehicle.add_child(headlight)

func _fit_vehicle_visual(model: Node3D, target_length: float) -> Vector3:
	# Normalize the downloaded GLB using its actual mesh bounds instead of a
	# guessed global scale. The model's underside is aligned to the road plane.
	model.position = Vector3.ZERO
	model.rotation = Vector3.ZERO
	model.scale = Vector3.ONE
	var inverse_root := model.global_transform.affine_inverse()
	var bounds := AABB()
	var has_bounds := false
	for item in model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := item as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var local_transform: Transform3D = inverse_root * mesh_instance.global_transform
		var mesh_bounds: AABB = mesh_instance.get_aabb() * local_transform
		if not has_bounds:
			bounds = mesh_bounds
			has_bounds = true
		else:
			bounds = bounds.merge(mesh_bounds)
	if not has_bounds or bounds.size.z < 0.05:
		push_warning("Vehicle GLB has no measurable mesh bounds; using conservative fallback dimensions.")
		return Vector3(1.9, 1.45, target_length)
	var scale_factor := target_length / bounds.size.z
	model.scale = Vector3.ONE * scale_factor
	var center := bounds.get_center()
	model.position = Vector3(-center.x * scale_factor, -bounds.position.y * scale_factor + 0.025, -center.z * scale_factor)
	return bounds.size * scale_factor

func _spawn_building(path: String, at: Vector3, model_scale: float, is_home: bool) -> void:
	if not ResourceLoader.exists(path):
		push_warning("Missing settlement building asset: " + path)
		return
	var scene := load(path) as PackedScene
	if scene == null:
		return
	var building := StaticBody3D.new()
	building.name = "PlayerHome" if is_home else "SettlementBuilding"
	building.position = at
	var model := scene.instantiate() as Node3D
	if model == null:
		building.queue_free()
		return
	_strip_empty_mesh_instances(model)
	_disable_mesh_shadows(model)
	model.scale = Vector3.ONE * model_scale
	building.add_child(model)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(11.0, 10.0, 10.0)
	collision.shape = shape
	collision.position.y = 5.0
	building.add_child(collision)
	add_child(building)

func _spawn_prop(scene: PackedScene, at: Vector3, model_scale: float) -> void:
	var prop := scene.instantiate() as Node3D
	if prop == null:
		return
	_strip_empty_mesh_instances(prop)
	_disable_mesh_shadows(prop)
	prop.position = at
	prop.scale = Vector3.ONE * model_scale
	add_child(prop)

func _spawn_optional_prop(path: String, at: Vector3, model_scale: float) -> void:
	if not ResourceLoader.exists(path):
		return
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var instance := packed.instantiate() as Node3D
	if instance == null:
		return
	_strip_empty_mesh_instances(instance)
	_disable_mesh_shadows(instance)
	instance.position = at
	instance.scale = Vector3.ONE * model_scale
	add_child(instance)

func _strip_empty_mesh_instances(root: Node) -> void:
	for child in root.get_children():
		if child is MeshInstance3D:
			var mesh_node := child as MeshInstance3D
			if mesh_node.mesh == null or mesh_node.mesh.get_surface_count() == 0:
				mesh_node.free()
				continue
		_strip_empty_mesh_instances(child)

func _disable_mesh_shadows(root: Node) -> void:
	for child in root.get_children():
		if child is GeometryInstance3D:
			(child as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_disable_mesh_shadows(child)

func _texture_tile_size(label: String) -> float:
	if label.contains("Road") or label.contains("Driveway") or label.contains("ServiceAccessLane"):
		return 18.0
	if label.contains("Sidewalk") or label.contains("Walk"):
		return 6.0
	return 28.0

func _add_decorative_plane(label: String, at: Vector3, dimensions: Vector2, texture: Texture2D, tint: Color) -> void:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = label
	var plane := PlaneMesh.new()
	plane.size = dimensions
	mesh_instance.mesh = plane
	mesh_instance.position = at
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.albedo_texture = texture
	material.uv1_scale = Vector3(dimensions.x / _texture_tile_size(label), dimensions.y / _texture_tile_size(label), 1.0)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.roughness = 1.0
	mesh_instance.material_override = material
	add_child(mesh_instance)

func _add_static_plane(label: String, at: Vector3, dimensions: Vector2, tint: Color, texture: Texture2D) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = at
	var mesh_instance := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = dimensions
	mesh_instance.mesh = plane
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	if texture != null:
		material.albedo_texture = texture
		material.uv1_scale = Vector3(dimensions.x / _texture_tile_size(label), dimensions.y / _texture_tile_size(label), 1.0)
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.roughness = 1.0
	mesh_instance.material_override = material
	body.add_child(mesh_instance)
	# Only the base terrain is collidable. Road and sidewalk slabs must not
	# stack thin box colliders over the ground and catch vehicle wheels.
	if label == "WorldGround":
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(dimensions.x, 0.2, dimensions.y)
		collision.shape = shape
		collision.position.y = -0.1
		body.add_child(collision)
	add_child(body)

func _add_box_visual(label: String, at: Vector3, dimensions: Vector3, tint: Color, solid: bool) -> void:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = dimensions
	mesh_instance.mesh = box
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 0.94
	mesh_instance.material_override = material
	mesh_instance.position = at
	add_child(mesh_instance)

func _make_hill(at: Vector3, dimensions: Vector3, tint: Color) -> MeshInstance3D:
	var hill := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const GRID_X := 22
	const GRID_Z := 16
	for z in range(GRID_Z + 1):
		for x in range(GRID_X + 1):
			var u := float(x) / float(GRID_X) * 2.0 - 1.0
			var v := float(z) / float(GRID_Z) * 2.0 - 1.0
			var radial := sqrt(u * u * 0.88 + v * v * 1.12)
			var falloff := pow(maxf(0.0, 1.0 - radial), 0.72)
			var ridges := 0.72 + 0.17 * sin(u * 7.2 + v * 3.1) + 0.11 * cos(v * 8.4 - u * 2.6)
			var peak := maxf(0.0, 1.0 - absf(u * 0.62 + v * 0.38)) * 0.12
			var height := maxf(0.0, falloff * (ridges + peak))
			st.set_uv(Vector2((u + 1.0) * 1.8, (v + 1.0) * 1.8))
			st.add_vertex(Vector3(u * dimensions.x, height * dimensions.y, v * dimensions.z))
	for z in range(GRID_Z):
		for x in range(GRID_X):
			var a := z * (GRID_X + 1) + x
			var b := a + 1
			var c := a + GRID_X + 1
			var d := c + 1
			st.add_index(a)
			st.add_index(c)
			st.add_index(b)
			st.add_index(b)
			st.add_index(c)
			st.add_index(d)
	st.generate_normals()
	hill.mesh = st.commit()
	hill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hill.position = at
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.albedo_texture = DESERT_TEXTURE
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.roughness = 1.0
	hill.material_override = material
	add_child(hill)
	return hill

func _setup_mobile_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 12
	add_child(hud_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_PASS
	hud_layer.add_child(root)
	hud_root = root

	stick = TouchStick.new()
	stick.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	stick.position = Vector2(26.0, -188.0)
	stick.size = Vector2(164.0, 164.0)
	stick.changed.connect(_on_stick_changed)
	root.add_child(stick)

	var jump := _make_round_button(root, "res://assets/ui/icons/jump.svg", Vector2(-104.0, -112.0), Vector2(72.0, 72.0), Control.PRESET_BOTTOM_RIGHT)
	jump.pressed.connect(func(): player.set("mobile_jump_requested", true))
	on_foot_buttons.append(jump)
	var run := _make_round_button(root, "res://assets/ui/icons/run.svg", Vector2(-188.0, -82.0), Vector2(58.0, 58.0), Control.PRESET_BOTTOM_RIGHT)
	run.button_down.connect(func(): player.set("mobile_run", true))
	run.button_up.connect(func(): player.set("mobile_run", false))
	on_foot_buttons.append(run)
	interaction_button = _make_round_button(root, "res://assets/ui/icons/enter-car.svg", Vector2(-28.0, -202.0), Vector2(66.0, 66.0), Control.PRESET_BOTTOM_RIGHT)
	interaction_button.pressed.connect(_on_interact_pressed)
	interaction_button.visible = false

	var character_button := _make_round_button(root, "res://assets/ui/icons/person.svg", Vector2(22.0, 22.0), Vector2(54.0, 54.0), Control.PRESET_TOP_LEFT)
	character_button.pressed.connect(_on_character_pressed)
	on_foot_buttons.append(character_button)

	var gas := _make_round_button(root, "res://assets/ui/icons/accelerate.svg", Vector2(-196.0, -174.0), Vector2(68.0, 68.0), Control.PRESET_BOTTOM_RIGHT)
	var brake := _make_round_button(root, "res://assets/ui/icons/brake.svg", Vector2(-276.0, -92.0), Vector2(58.0, 58.0), Control.PRESET_BOTTOM_RIGHT)
	var left := _make_round_button(root, "res://assets/ui/icons/steer-left.svg", Vector2(-116.0, -94.0), Vector2(58.0, 58.0), Control.PRESET_BOTTOM_RIGHT)
	var right := _make_round_button(root, "res://assets/ui/icons/steer-right.svg", Vector2(-42.0, -94.0), Vector2(58.0, 58.0), Control.PRESET_BOTTOM_RIGHT)
	gas.button_down.connect(func(): _car_throttle(1.0))
	gas.button_up.connect(func(): _car_throttle(0.0))
	brake.button_down.connect(func(): _car_brake(true))
	brake.button_up.connect(func(): _car_brake(false))
	left.button_down.connect(func(): _car_steer(-1.0))
	left.button_up.connect(func(): _car_steer(0.0))
	right.button_down.connect(func(): _car_steer(1.0))
	right.button_up.connect(func(): _car_steer(0.0))
	drive_buttons = [gas, brake, left, right]
	for button in drive_buttons:
		button.visible = false

	speed_label = SpeedGauge.new()
	speed_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	speed_label.position = Vector2(-136.0, 82.0)
	speed_label.size = Vector2(112.0, 112.0)
	root.add_child(speed_label)
	speed_label.visible = false

	camera_zoom_slider = HSlider.new()
	camera_zoom_slider.min_value = 2.5
	camera_zoom_slider.max_value = 7.5
	camera_zoom_slider.step = 0.25
	camera_zoom_slider.value = 4.2
	camera_zoom_slider.set_anchors_preset(Control.PRESET_TOP_LEFT)
	camera_zoom_slider.position = Vector2(88.0, 34.0)
	camera_zoom_slider.size = Vector2(142.0, 28.0)
	camera_zoom_slider.value_changed.connect(func(value: float): player.call("set_camera_distance", value))
	root.add_child(camera_zoom_slider)

func _make_round_button(parent: Control, icon_path: String, offset: Vector2, dimensions: Vector2, preset: int) -> Button:
	var button := Button.new()
	button.text = ""
	button.icon = load(icon_path) as Texture2D
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.set_anchors_preset(preset)
	button.position = offset
	button.size = dimensions
	button.add_theme_font_size_override("font_size", 26)
	button.add_theme_color_override("font_color", Color(0.96, 0.97, 0.98))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.035, 0.045, 0.055, 0.72)
	normal.border_color = Color(0.78, 0.83, 0.86, 0.42)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(36)
	normal.content_margin_left = 4
	normal.content_margin_right = 4
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", normal)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.24, 0.29, 0.31, 0.9)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover", normal)
	parent.add_child(button)
	return button

func _on_stick_changed(value: Vector2) -> void:
	if player != null:
		player.call("set_mobile_input", value)

func _on_character_pressed() -> void:
	if player != null:
		player.call("cycle_character")

func _on_interact_pressed() -> void:
	if player == null or personal_car == null:
		return
	if player.get("active_vehicle") != null:
		player.call("exit_vehicle")
	elif player.global_position.distance_to(personal_car.global_position) <= 5.2:
		player.call("enter_vehicle", personal_car)
	_update_drive_ui()

func _update_interaction_state() -> void:
	_update_drive_ui()

func _update_drive_ui() -> void:
	var driving := player != null and player.get("active_vehicle") != null
	if interaction_button != null:
		interaction_button.icon = load("res://assets/ui/icons/exit-car.svg" if driving else "res://assets/ui/icons/enter-car.svg") as Texture2D
	for button in drive_buttons:
		button.visible = driving
	for button in on_foot_buttons:
		button.visible = not driving
	if stick != null:
		stick.visible = not driving

func _car_throttle(value: float) -> void:
	if personal_car != null and player.get("active_vehicle") == personal_car:
		personal_car.call("set_mobile_throttle", value)

func _car_brake(value: bool) -> void:
	if personal_car != null and player.get("active_vehicle") == personal_car:
		personal_car.call("set_mobile_brake", value)

func _car_steer(value: float) -> void:
	if personal_car != null and player.get("active_vehicle") == personal_car:
		personal_car.call("set_mobile_steer", value)

func _make_text_round_button(parent: Control, title: String, offset: Vector2, dimensions: Vector2, preset: int) -> Button:
	var button := Button.new()
	button.text = title
	button.focus_mode = Control.FOCUS_NONE
	button.set_anchors_preset(preset)
	button.position = offset
	button.size = dimensions
	button.add_theme_font_size_override("font_size", 19)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.035, 0.045, 0.055, 0.82)
	normal.border_color = Color(0.78, 0.83, 0.86, 0.48)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(18)
	button.add_theme_stylebox_override("normal", normal)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.20, 0.27, 0.31, 0.96)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover", normal)
	parent.add_child(button)
	return button

func _make_overlay_panel(parent: Control, panel_size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -panel_size.x * 0.5
	panel.offset_right = panel_size.x * 0.5
	panel.offset_top = -panel_size.y * 0.5
	panel.offset_bottom = panel_size.y * 0.5
	panel.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.055, 0.062, 0.97)
	style.border_color = Color(0.72, 0.78, 0.78, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(18)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel

func _setup_game_overlays() -> void:
	settings_button = _make_text_round_button(hud_root, "⚙", Vector2(-68.0, 18.0), Vector2(52.0, 52.0), Control.PRESET_TOP_RIGHT)
	settings_button.pressed.connect(_toggle_settings_panel)
	chat_button = _make_text_round_button(hud_root, "ЧАТ", Vector2(-132.0, 18.0), Vector2(58.0, 52.0), Control.PRESET_TOP_RIGHT)
	chat_button.add_theme_font_size_override("font_size", 13)
	chat_button.pressed.connect(_toggle_chat_panel)
	chat_button.visible = false

	settings_panel = _make_overlay_panel(hud_root, Vector2(320.0, 260.0))
	var settings_box := VBoxContainer.new()
	settings_box.add_theme_constant_override("separation", 12)
	settings_panel.add_child(settings_box)
	var settings_title := Label.new()
	settings_title.text = "НАСТРОЙКИ"
	settings_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_title.add_theme_font_size_override("font_size", 20)
	settings_box.add_child(settings_title)
	var settings_hint := Label.new()
	settings_hint.text = "Экран и формат изображения"
	settings_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_hint.add_theme_font_size_override("font_size", 13)
	settings_box.add_child(settings_hint)
	var aspect_button := Button.new()
	aspect_button.text = "4:3 — растянуть на весь экран"
	aspect_button.custom_minimum_size.y = 48
	aspect_button.pressed.connect(_toggle_4_3_mode)
	settings_box.add_child(aspect_button)
	var close_settings := Button.new()
	close_settings.text = "Закрыть"
	close_settings.custom_minimum_size.y = 44
	close_settings.pressed.connect(func(): settings_panel.visible = false)
	settings_box.add_child(close_settings)

	chat_panel = _make_overlay_panel(hud_root, Vector2(390.0, 310.0))
	chat_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	chat_panel.offset_left = 14.0
	chat_panel.offset_top = 82.0
	chat_panel.offset_right = 404.0
	chat_panel.offset_bottom = 392.0
	chat_panel.visible = true
	var chat_box := VBoxContainer.new()
	chat_box.add_theme_constant_override("separation", 10)
	chat_panel.add_child(chat_box)
	var chat_header := HBoxContainer.new()
	chat_box.add_child(chat_header)
	var chat_title := Label.new()
	chat_title.text = "ГОРОДСКОЙ ЭФИР"
	chat_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_title.add_theme_font_size_override("font_size", 18)
	chat_header.add_child(chat_title)
	var close_chat := Button.new()
	close_chat.text = "✕"
	close_chat.pressed.connect(func(): chat_panel.visible = false)
	chat_header.add_child(close_chat)
	var chat_scroll := ScrollContainer.new()
	chat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_scroll.custom_minimum_size = Vector2(0.0, 270.0)
	chat_box.add_child(chat_scroll)
	chat_log = RichTextLabel.new()
	chat_log.bbcode_enabled = true
	chat_log.scroll_following = true
	chat_log.fit_content = false
	chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_log.custom_minimum_size = Vector2(300.0, 260.0)
	chat_log.add_theme_font_size_override("normal_font_size", 14)
	chat_scroll.add_child(chat_log)
	var chat_row := HBoxContainer.new()
	chat_box.add_child(chat_row)
	chat_input = LineEdit.new()
	chat_input.placeholder_text = "Сообщение..."
	chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_input.text_submitted.connect(_send_chat_message)
	chat_row.add_child(chat_input)
	var send_button := Button.new()
	send_button.text = "Отправить"
	send_button.pressed.connect(_send_chat_message)
	chat_row.add_child(send_button)

	_append_chat_message("СМИ", "Новости региона: на выезде из посёлка открыта обновлённая трасса.", Color(0.92, 0.76, 0.43))
	_append_chat_message("ДИСПЕТЧЕР", "Водителям: на пустынном участке возможен боковой ветер.", Color(0.64, 0.82, 0.92))
	_append_chat_message("ФСБ", "Информационное сообщение: соблюдайте правила проезда контрольных пунктов.", Color(0.82, 0.76, 0.96))
	_append_chat_message("МВД", "Сводка города: движение в жилом районе свободное.", Color(0.72, 0.86, 0.72))

func _toggle_settings_panel() -> void:
	settings_panel.visible = not settings_panel.visible
	chat_panel.visible = false

func _toggle_chat_panel() -> void:
	chat_panel.visible = not chat_panel.visible
	chat_button.visible = not chat_panel.visible
	settings_panel.visible = false
	if chat_panel.visible and chat_input != null:
		chat_input.grab_focus()

func _toggle_4_3_mode() -> void:
	_screen_mode_4_3 = not _screen_mode_4_3
	# Render in 4:3 internally, then stretch the full frame across the display.
	# This is actual image stretching, not camera zoom or a wider FOV.
	var window := get_window()
	if _screen_mode_4_3:
		window.content_scale_size = Vector2i(1440, 1080)
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	else:
		window.content_scale_size = Vector2i(1280, 720)
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	for child in settings_panel.get_children():
		if child is VBoxContainer:
			for item in child.get_children():
				if item is Button and (item.text.begins_with("4:3") or item.text.begins_with("Вернуть")):
					item.text = "Вернуть 16:9" if _screen_mode_4_3 else "4:3 — растянуть на весь экран"

func _append_chat_message(sender: String, message: String, tint: Color) -> void:
	if chat_log == null:
		return
	var safe_sender := sender.replace("[", "[lb]").replace("]", "[rb]")
	var safe_message := message.replace("[", "[lb]").replace("]", "[rb]")
	var color_hex := tint.to_html(false)
	chat_log.append_text("[color=#" + color_hex + "][b]" + safe_sender + "[/b][/color]  " + safe_message + "\n")

func _send_chat_message(_submitted: String = "") -> void:
	if chat_input == null:
		return
	var message := chat_input.text.strip_edges()
	if message.is_empty():
		return
	chat_input.clear()
	if message.to_lower() == "!chat":
		chat_panel.visible = false
		chat_button.visible = true
		return
	_append_chat_message("ВЫ", message, Color(0.91, 0.93, 0.94))

func _publish_world_bulletin() -> void:
	var senders := ["СМИ", "ДИСПЕТЧЕР", "ФСБ", "МВД"]
	var messages := [
		"Погода ясная. На открытом участке трассы хорошая видимость.",
		"Напоминание: заправка у шоссе работает круглосуточно.",
		"Информационный канал: сохраняйте документы при поездках по региону.",
		"Городская сводка: в посёлке спокойная дорожная обстановка."
	]
	var index := posmod(_chat_feed_index, messages.size())
	_append_chat_message(senders[index], messages[index], Color(0.78, 0.82, 0.87))
	_chat_feed_index += 1


func _build_roadside_service_stop() -> void:
	# Compact rural service stop: shop, canopy, pumps and a tall sign.
	var base := Vector3(278.0, 0.0, 22.0)
	_add_decorative_plane("ServiceAccessLane", Vector3(base.x, -0.19, 13.0), Vector2(16.0, 13.0), ROAD_TEXTURE, Color(0.86, 0.84, 0.77))
	_add_decorative_plane("ServiceStopApron", Vector3(base.x, -0.185, base.z), Vector2(30.0, 23.0), SIDEWALK_TEXTURE, Color(0.76, 0.72, 0.62))
	# Small roadside shop volume and contrasting roof fascia.
	_add_box_visual("ServiceShop", base + Vector3(7.0, 2.0, 8.0), Vector3(10.0, 4.0, 7.0), Color(0.62, 0.56, 0.43), false)
	_add_static_box_collision("ServiceShopCollision", base + Vector3(7.0, 2.0, 8.0), Vector3(10.0, 4.0, 7.0))
	_add_box_visual("ServiceShopRoof", base + Vector3(7.0, 4.15, 8.0), Vector3(10.8, 0.38, 7.8), Color(0.22, 0.25, 0.24), false)
	_add_box_visual("ServiceShopFront", base + Vector3(1.88, 2.0, 8.0), Vector3(0.12, 2.15, 4.6), Color(0.13, 0.19, 0.20), false)
	_add_box_visual("ServiceShopWindowLeft", base + Vector3(1.78, 2.1, 6.85), Vector3(0.08, 1.55, 1.45), Color(0.28, 0.39, 0.40), false)
	_add_box_visual("ServiceShopWindowRight", base + Vector3(1.78, 2.1, 9.15), Vector3(0.08, 1.55, 1.45), Color(0.28, 0.39, 0.40), false)
	_add_box_visual("ServiceShopDoor", base + Vector3(1.74, 1.75, 8.0), Vector3(0.10, 2.0, 0.78), Color(0.20, 0.24, 0.23), false)
	_add_box_visual("ServiceShopDoorHandle", base + Vector3(1.64, 1.72, 7.72), Vector3(0.06, 0.12, 0.045), Color(0.76, 0.70, 0.53), false)
	_add_box_visual("ServiceShopWindowMullion", base + Vector3(1.70, 2.1, 6.85), Vector3(0.08, 1.58, 0.07), Color(0.16, 0.20, 0.20), false)
	_add_box_visual("ServiceShopWindowMullion", base + Vector3(1.70, 2.1, 9.15), Vector3(0.08, 1.58, 0.07), Color(0.16, 0.20, 0.20), false)
	_add_box_visual("ServiceShopSign", base + Vector3(1.78, 3.65, 8.0), Vector3(0.18, 0.65, 4.2), Color(0.70, 0.28, 0.16), false)
	_add_box_visual("ServiceShopSignInset", base + Vector3(1.66, 3.65, 8.0), Vector3(0.06, 0.43, 3.75), Color(0.83, 0.77, 0.65), false)
	_add_world_sign_text("GAS  •  MARKET", base + Vector3(1.60, 3.59, 8.0), 52, Color(0.16, 0.18, 0.17))
	_add_world_sign_text("OPEN 24H", base + Vector3(1.60, 3.22, 8.0), 22, Color(0.76, 0.25, 0.15))
	# Broad canopy with four slim supports; no dynamic lights or physics bodies.
	_add_box_visual("FuelCanopy", base + Vector3(-5.0, 4.3, -1.0), Vector3(15.0, 0.38, 11.0), Color(0.68, 0.65, 0.55), false)
	_add_static_box_collision("FuelCanopyCollision", base + Vector3(-5.0, 4.3, -1.0), Vector3(15.0, 0.38, 11.0))
	_add_box_visual("FuelCanopyTrim", base + Vector3(-5.0, 4.05, -1.0), Vector3(15.2, 0.18, 0.34), Color(0.70, 0.25, 0.16), false)
	for dx in [-11.2, 1.2]:
		for dz in [-5.0, 3.0]:
			_add_box_visual("FuelCanopyColumn", base + Vector3(dx, 2.0, dz), Vector3(0.32, 4.0, 0.32), Color(0.40, 0.40, 0.36), false)
			_add_static_box_collision("FuelCanopyColumnCollision", base + Vector3(dx, 2.0, dz), Vector3(0.32, 4.0, 0.32))
	# Three simple pump silhouettes with a dark screen and red lower housing.
	for i in range(3):
		var pump_x := base.x - 10.0 + float(i) * 4.8
		_add_box_visual("FuelPumpIsland", Vector3(pump_x, 0.16, base.z - 1.0), Vector3(1.75, 0.28, 1.45), Color(0.62, 0.59, 0.51), false)
		_add_box_visual("FuelPumpBase", Vector3(pump_x, 0.82, base.z - 1.0), Vector3(1.0, 1.55, 0.78), Color(0.68, 0.25, 0.17), false)
		_add_box_visual("FuelPumpSafetyStripe", Vector3(pump_x, 0.34, base.z - 1.0), Vector3(1.78, 0.06, 0.08), Color(0.88, 0.72, 0.31), false)
		_add_cylinder_visual("PumpBollard", Vector3(pump_x - 0.78, 0.55, base.z - 1.0), 0.09, 1.1, Color(0.72, 0.63, 0.39))
		_add_cylinder_visual("PumpBollard", Vector3(pump_x + 0.78, 0.55, base.z - 1.0), 0.09, 1.1, Color(0.72, 0.63, 0.39))
		_add_box_visual("FuelPumpDisplay", Vector3(pump_x, 1.45, base.z - 1.42), Vector3(0.62, 0.38, 0.08), Color(0.10, 0.13, 0.13), false)
		_add_box_visual("FuelPumpTop", Vector3(pump_x, 1.78, base.z - 1.0), Vector3(0.76, 0.28, 0.62), Color(0.80, 0.78, 0.69), false)
		_add_cylinder_between("FuelPumpHose", Vector3(pump_x + 0.36, 1.62, base.z - 1.0), Vector3(pump_x + 0.72, 0.92, base.z - 0.86), 0.045, Color(0.075, 0.08, 0.075))
		_add_box_visual("FuelPumpNozzle", Vector3(pump_x + 0.75, 0.88, base.z - 0.84), Vector3(0.13, 0.28, 0.10), Color(0.12, 0.13, 0.12), false)
	# Tall sign visible from the highway, built from a few inexpensive meshes.
	_add_box_visual("ServiceSignPost", base + Vector3(-15.0, 3.2, 8.0), Vector3(0.28, 6.4, 0.28), Color(0.30, 0.29, 0.25), false)
	_add_box_visual("ServiceSignBoard", base + Vector3(-15.0, 6.4, 8.0), Vector3(0.42, 3.0, 5.2), Color(0.66, 0.26, 0.15), false)
	_add_box_visual("ServiceSignInset", base + Vector3(-14.76, 6.4, 8.0), Vector3(0.08, 2.35, 4.45), Color(0.82, 0.75, 0.59), false)
	_add_world_sign_text("GAS", base + Vector3(-14.68, 6.85, 8.0), 82, Color(0.18, 0.19, 0.17))
	_add_world_sign_text("24H", base + Vector3(-14.68, 5.85, 8.0), 42, Color(0.72, 0.20, 0.12))
	# Storefront depth: a shallow canopy, lit interior silhouettes, counter and cold-drink fridges.
	_add_box_visual("ShopEntranceStep", base + Vector3(1.95, 0.12, 8.0), Vector3(0.55, 0.24, 1.65), Color(0.49, 0.48, 0.42), false)
	_add_box_visual("ShopAwning", base + Vector3(1.48, 3.02, 8.0), Vector3(1.25, 0.16, 5.2), Color(0.68, 0.25, 0.16), false)
	_add_box_visual("ShopAwningUnderside", base + Vector3(1.43, 2.91, 8.0), Vector3(1.18, 0.08, 5.0), Color(0.25, 0.27, 0.25), false)
	_add_box_visual("ShopFacadeTopTrim", base + Vector3(1.86, 4.02, 8.0), Vector3(0.18, 0.16, 7.0), Color(0.76, 0.70, 0.57), false)
	_add_box_visual("ShopFacadeBottomTrim", base + Vector3(1.86, 0.34, 8.0), Vector3(0.18, 0.14, 7.0), Color(0.35, 0.32, 0.27), false)
	# Visible interior forms sit behind the glazing; these are static meshes, not physics objects.
	_add_box_visual("ShopInteriorFloor", base + Vector3(1.45, 0.22, 8.0), Vector3(0.7, 0.08, 5.8), Color(0.36, 0.35, 0.31), false)
	for shelf_z in [5.45, 6.05, 9.95, 10.55]:
		_add_box_visual("ShopInteriorShelf", base + Vector3(0.95, 1.12, shelf_z), Vector3(0.55, 0.10, 0.48), Color(0.43, 0.39, 0.31), false)
		_add_box_visual("ShopShelfProducts", base + Vector3(0.94, 1.34, shelf_z), Vector3(0.40, 0.30, 0.34), Color(0.63, 0.38, 0.18), false)
	_add_box_visual("ShopCounter", base + Vector3(0.88, 0.72, 8.0), Vector3(0.72, 0.92, 1.85), Color(0.32, 0.29, 0.24), false)
	_add_box_visual("ShopCounterTop", base + Vector3(0.82, 1.22, 8.0), Vector3(0.82, 0.12, 1.95), Color(0.70, 0.65, 0.53), false)
	_add_box_visual("ShopDrinksFridge", base + Vector3(0.88, 1.42, 10.55), Vector3(0.62, 2.35, 0.78), Color(0.20, 0.30, 0.31), false)
	_add_box_visual("ShopFridgeGlass", base + Vector3(0.53, 1.45, 10.55), Vector3(0.035, 1.78, 0.62), Color(0.34, 0.50, 0.51), false)
	_add_box_visual("ShopACUnit", base + Vector3(0.2, 4.35, 10.2), Vector3(1.45, 0.62, 1.05), Color(0.48, 0.48, 0.43), false)
	_add_box_visual("ShopACVent", base + Vector3(-0.55, 4.35, 10.2), Vector3(0.05, 0.42, 0.72), Color(0.20, 0.21, 0.19), false)
	# Pump fascia labels and forecourt guidance make the station legible at a glance.
	for i in range(3):
		var pump_label_x := base.x - 10.0 + float(i) * 4.8
		_add_world_sign_text("FUEL", Vector3(pump_label_x, 1.48, base.z - 1.48), 20, Color(0.90, 0.86, 0.72))
		_add_box_visual("PumpGradeStripe", Vector3(pump_label_x, 1.94, base.z - 1.0), Vector3(0.82, 0.07, 0.66), Color(0.82, 0.73, 0.53), false)
	# Forecourt parking bays and a marked pedestrian route.
	for bay in range(3):
		var bay_z := base.z + 7.0 + float(bay) * 4.0
		_add_box_visual("ForecourtParkingLine", Vector3(base.x - 7.0, -0.07, bay_z), Vector3(0.09, 0.025, 3.2), Color(0.76, 0.72, 0.61), false)
		_add_box_visual("ForecourtParkingLine", Vector3(base.x - 1.5, -0.07, bay_z), Vector3(0.09, 0.025, 3.2), Color(0.76, 0.72, 0.61), false)
	_add_box_visual("ForecourtWalkway", Vector3(base.x + 1.2, -0.065, base.z + 8.0), Vector3(0.12, 0.025, 7.2), Color(0.84, 0.80, 0.68), false)
	# Small service-yard objects add scale without expensive imported meshes.
	_add_box_visual("ServiceTrashBin", base + Vector3(12.4, 0.62, 10.8), Vector3(0.9, 1.24, 0.9), Color(0.22, 0.27, 0.24), false)
	_add_box_visual("ServiceTrashLid", base + Vector3(12.4, 1.27, 10.8), Vector3(1.0, 0.12, 1.0), Color(0.14, 0.17, 0.16), false)
	_add_cylinder_visual("ServiceAirTank", base + Vector3(12.1, 0.72, 5.0), 0.38, 1.44, Color(0.48, 0.49, 0.43))
	_add_box_visual("ServiceAirGauge", base + Vector3(11.68, 1.08, 5.0), Vector3(0.12, 0.28, 0.28), Color(0.82, 0.78, 0.66), false)
	_add_box_visual("ServiceAirHose", base + Vector3(11.55, 0.62, 5.0), Vector3(0.08, 0.75, 0.08), Color(0.12, 0.13, 0.12), false)
	# Low perimeter fence defines the lot without blocking the road view.
	for x in range(0, 7):
		var fence_x := base.x - 15.0 + float(x) * 5.0
		_add_box_visual("ServiceFencePost", Vector3(fence_x, 0.72, base.z + 13.0), Vector3(0.18, 1.44, 0.18), Color(0.34, 0.31, 0.25), false)
	_add_box_visual("ServiceFenceRail", Vector3(base.x, 0.95, base.z + 13.0), Vector3(30.0, 0.12, 0.12), Color(0.34, 0.31, 0.25), false)


func _add_static_box_collision(label: String, at: Vector3, dimensions: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = at
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = dimensions
	collision.shape = shape
	body.add_child(collision)
	add_child(body)

func _add_world_sign_text(value: String, at: Vector3, size_px: int, tint: Color) -> void:
	var label := Label3D.new()
	label.name = "WorldSignText"
	label.text = value
	label.font_size = size_px
	label.pixel_size = 0.0045
	label.modulate = tint
	label.outline_size = 5
	label.outline_modulate = Color(0.08, 0.08, 0.07, 0.9)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.rotation_degrees.y = 90.0
	label.position = at
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(label)
