extends RefCounted
# Retargets the bundled Mixamo clips to the selected ready-made citizen rig.
# Arm poses are applied after clip evaluation so arm tracks cannot leave a T-pose.

const AnimationLibraryScene: PackedScene = preload("res://assets/models/people/mixamo_animation_library.glb")
const ANIMATED_BONES := [
	"mixamorigLeftUpLeg", "mixamorigRightUpLeg",
	"mixamorigLeftLeg", "mixamorigRightLeg",
	"mixamorigLeftFoot", "mixamorigRightFoot",
	"mixamorigSpine", "mixamorigSpine1", "mixamorigNeck", "mixamorigHead",
	"mixamorigLeftArm", "mixamorigRightArm",
	"mixamorigLeftForeArm", "mixamorigRightForeArm"
]

var _animation_player: AnimationPlayer
var _current_animation := ""
var _skeleton: Skeleton3D
var _base_poses: Dictionary = {}
var _phase := 0.0
var _has_imported_clips := false
static var _source_clips: Dictionary = {}

func bind(character_root: Node) -> void:
	_animation_player = null
	_skeleton = null
	_base_poses.clear()
	var skeletons := character_root.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		push_warning("HumanoidAnimator: selected character has no Skeleton3D.")
		return
	_skeleton = skeletons[0] as Skeleton3D
	for bone_name in ANIMATED_BONES:
		var index := _find_bone(_skeleton, bone_name)
		if index >= 0:
			_base_poses[bone_name] = {
				"index": index,
				"rotation": _skeleton.get_bone_pose_rotation(index)
			}
	if _base_poses.is_empty():
		push_warning("HumanoidAnimator: no compatible Mixamo bones were found.")
		return
	_load_and_retarget_clips(character_root)

func _normalize_bone_name(value: String) -> String:
	var result := value.to_lower()
	result = result.replace("mixamorig", "")
	result = result.replace(":", "")
	result = result.replace("_", "")
	result = result.replace("-", "")
	result = result.replace(" ", "")
	return result

func _find_bone(skeleton: Skeleton3D, wanted: String) -> int:
	var normalized := _normalize_bone_name(wanted)
	for index in range(skeleton.get_bone_count()):
		if _normalize_bone_name(skeleton.get_bone_name(index)) == normalized:
			return index
	return -1

func _load_and_retarget_clips(character_root: Node) -> void:
	if _source_clips.is_empty():
		var source := AnimationLibraryScene.instantiate()
		var players := source.find_children("*", "AnimationPlayer", true, false)
		var skeletons := source.find_children("*", "Skeleton3D", true, false)
		if players.is_empty() or skeletons.is_empty():
			push_warning("HumanoidAnimator: Mixamo source has no AnimationPlayer or Skeleton3D.")
			source.free()
			return
		var source_player := players[0] as AnimationPlayer
		var source_skeleton := skeletons[0] as Skeleton3D
		var source_root := source_player.get_node_or_null(source_player.root_node)
		if source_root == null:
			source_root = source
		var source_path := source_root.get_path_to(source_skeleton)
		for full_name in source_player.get_animation_list():
			var clip_name := String(full_name)
			if clip_name.contains("/"):
				clip_name = clip_name.get_slice("/", 1)
			var key := clip_name.to_lower()
			var destination := ""
			if key.contains("idle"):
				destination = "idle"
			elif key.contains("walk"):
				destination = "walk"
			elif key.contains("run"):
				destination = "run"
			if destination.is_empty() or _source_clips.has(destination):
				continue
			var original := source_player.get_animation(full_name)
			if original == null:
				continue
			var copied := original.duplicate(true) as Animation
			copied.loop_mode = Animation.LOOP_LINEAR
			_source_clips[destination] = {
				"animation": copied,
				"source_path": String(source_path),
				"source_name": String(source_skeleton.name)
			}
		source.free()

	var target_path := character_root.get_path_to(_skeleton)
	var library := AnimationLibrary.new()
	for destination in ["idle", "walk", "run"]:
		if not _source_clips.has(destination):
			continue
		var clip_data: Dictionary = _source_clips[destination]
		var copied := (clip_data["animation"] as Animation).duplicate(true) as Animation
		var source_path: String = clip_data["source_path"]
		var source_name: String = clip_data["source_name"]
		for track_index in range(copied.get_track_count()):
			var track_path := String(copied.track_get_path(track_index))
			if track_path.contains(source_path):
				track_path = track_path.replace(source_path, String(target_path))
			elif track_path.contains(source_name):
				var separator := track_path.find(":")
				if separator >= 0:
					track_path = String(target_path) + track_path.substr(separator)
			copied.track_set_path(track_index, NodePath(track_path))
		library.add_animation(destination, copied)

	if not library.has_animation("idle") or not library.has_animation("run"):
		push_warning("HumanoidAnimator: required idle/run clips are unavailable; procedural gait will be used.")
		return
	_animation_player = AnimationPlayer.new()
	_animation_player.name = "RetargetedMixamoPlayer"
	_animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_animation_player.root_node = NodePath("..")
	_animation_player.add_animation_library("", library)
	character_root.add_child(_animation_player)
	_animation_player.play("idle")
	_current_animation = "idle"
	_has_imported_clips = true

func update(delta: float, moving: bool, running: bool) -> void:
	if _skeleton == null or not is_instance_valid(_skeleton):
		return
	if moving:
		_phase = fposmod(_phase + delta * (10.2 if running else 7.0), TAU)
	if _has_imported_clips and _animation_player != null:
		var desired := "idle"
		if moving:
			desired = "run" if running or not _animation_player.has_animation("walk") else "walk"
		if desired != _current_animation:
			_animation_player.play(desired, 0.18)
			_current_animation = desired
		_animation_player.speed_scale = 1.0 if running or desired == "walk" else 0.72
		_animation_player.advance(delta)
	else:
		_apply_procedural_legs(moving, running)
	_apply_arm_motion(moving, running)

func _apply_procedural_legs(moving: bool, running: bool) -> void:
	var swing := sin(_phase) * (0.78 if running else 0.48) if moving else 0.0
	var left_knee := maxf(0.0, -sin(_phase)) * (0.92 if running else 0.58) if moving else 0.0
	var right_knee := maxf(0.0, sin(_phase)) * (0.92 if running else 0.58) if moving else 0.0
	_set_bone("mixamorigLeftUpLeg", swing, Vector3.RIGHT)
	_set_bone("mixamorigRightUpLeg", -swing, Vector3.RIGHT)
	_set_bone("mixamorigLeftLeg", left_knee, Vector3.RIGHT)
	_set_bone("mixamorigRightLeg", right_knee, Vector3.RIGHT)
	_set_bone("mixamorigLeftFoot", -left_knee * 0.38, Vector3.RIGHT)
	_set_bone("mixamorigRightFoot", -right_knee * 0.38, Vector3.RIGHT)
	var lean := 0.055 if moving and running else (0.025 if moving else 0.0)
	_set_bone("mixamorigSpine", lean, Vector3.RIGHT)
	_set_bone("mixamorigSpine1", swing * 0.05, Vector3.UP)
	_set_bone("mixamorigNeck", -lean * 0.4, Vector3.RIGHT)
	_set_bone("mixamorigHead", -lean * 0.25, Vector3.RIGHT)

func _apply_arm_motion(moving: bool, running: bool) -> void:
	var amplitude := 0.70 if running else 0.50
	var swing := sin(_phase) * amplitude if moving else 0.0
	var left_elbow := 0.16 + maxf(0.0, -sin(_phase)) * 0.22 if moving else 0.12
	var right_elbow := 0.16 + maxf(0.0, sin(_phase)) * 0.22 if moving else 0.12
	# Reset to the bind pose every frame, then apply a controlled gait.
	# This avoids cumulative quaternion drift and overrides broken imported arm tracks.
	_set_bone("mixamorigLeftArm", swing, Vector3.FORWARD)
	_set_bone("mixamorigRightArm", -swing, Vector3.FORWARD)
	_set_bone("mixamorigLeftForeArm", left_elbow, Vector3.RIGHT)
	_set_bone("mixamorigRightForeArm", right_elbow, Vector3.RIGHT)

func _set_bone(name: String, angle: float, axis: Vector3) -> void:
	if not _base_poses.has(name):
		return
	var info: Dictionary = _base_poses[name]
	var index: int = info["index"]
	var base: Quaternion = info["rotation"]
	_skeleton.set_bone_pose_rotation(index, base * Quaternion(axis.normalized(), angle))
