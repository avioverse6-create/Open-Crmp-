extends RefCounted
# Uses the real Mixamo idle/run clips already included with the project.
# The source library and citizen models share the same Mixamo bone naming.
const AnimationLibraryScene: PackedScene = preload("res://assets/models/people/mixamo_animation_library.glb")

var _animation_player: AnimationPlayer
var _current_animation := ""
var _rigs: Array[Dictionary] = []
var _phase := 0.0
static var _animation_source_unavailable := false

const BONE_NAMES := [
	"mixamorigLeftUpLeg", "mixamorigRightUpLeg",
	"mixamorigLeftLeg", "mixamorigRightLeg",
	"mixamorigLeftFoot", "mixamorigRightFoot",
	"mixamorigSpine", "mixamorigSpine1", "mixamorigNeck", "mixamorigHead",
	"mixamorigLeftArm", "mixamorigRightArm",
	"mixamorigLeftForeArm", "mixamorigRightForeArm"
]

func bind(character_root: Node) -> void:
	_rigs.clear()
	_animation_player = null
	var target_skeletons := character_root.find_children("*", "Skeleton3D", true, false)
	if target_skeletons.is_empty():
		push_warning("HumanoidAnimator: target character has no Skeleton3D.")
		return
	var target_skeleton := target_skeletons[0] as Skeleton3D
	# Keep a procedural arm layer even when imported Mixamo clips are present.
	# This prevents a broken/mismatched arm track from leaving pedestrians in a T-pose.
	var arm_bones: Dictionary = {}
	for bone_name in ["mixamorigLeftArm", "mixamorigRightArm", "mixamorigLeftForeArm", "mixamorigRightForeArm"]:
		var bone_index := target_skeleton.find_bone(bone_name)
		if bone_index >= 0:
			arm_bones[bone_name] = {"index": bone_index, "base": target_skeleton.get_bone_pose_rotation(bone_index)}
	if not arm_bones.is_empty():
		_rigs.append({"skeleton": target_skeleton, "bones": arm_bones})

	# The source GLB is shared by every pedestrian. If it has no imported
	# AnimationPlayer/Skeleton3D, discover that once and use the local rig fallback
	# instead of instantiating the same unusable scene for every NPC.
	if _animation_source_unavailable:
		_bind_procedural_fallback(target_skeleton)
		return
	var source_instance := AnimationLibraryScene.instantiate() as Node
	var source_players := source_instance.find_children("*", "AnimationPlayer", true, false)
	var source_skeletons := source_instance.find_children("*", "Skeleton3D", true, false)
	if source_players.is_empty() or source_skeletons.is_empty():
		push_warning("HumanoidAnimator: Mixamo animation library has no AnimationPlayer/Skeleton3D; using cached procedural fallback.")
		_animation_source_unavailable = true
		source_instance.free()
		_bind_procedural_fallback(target_skeleton)
		return

	var source_player := source_players[0] as AnimationPlayer
	var source_skeleton := source_skeletons[0] as Skeleton3D
	var source_root := source_player.get_node_or_null(source_player.root_node)
	if source_root == null:
		source_root = source_instance
	var source_skeleton_path := source_root.get_path_to(source_skeleton)
	var target_skeleton_path := character_root.get_path_to(target_skeleton)

	var library := AnimationLibrary.new()
	for full_name in source_player.get_animation_list():
		var source_name := String(full_name)
		if source_name.contains("/"):
			source_name = source_name.get_slice("/", 1)
		var normalized_name := source_name.to_lower()
		var animation_name := ""
		if normalized_name.contains("idle"):
			animation_name = "idle"
		elif normalized_name.contains("walk"):
			animation_name = "walk"
		elif normalized_name.contains("run"):
			animation_name = "run"
		if animation_name.is_empty():
			continue
		var source_animation := source_player.get_animation(full_name)
		if source_animation == null:
			continue
		var copied := source_animation.duplicate(true) as Animation
		copied.loop_mode = Animation.LOOP_LINEAR
		for track_index in range(copied.get_track_count()):
			var track_path := String(copied.track_get_path(track_index))
			if track_path.contains(String(source_skeleton_path)):
				track_path = track_path.replace(String(source_skeleton_path), String(target_skeleton_path))
			elif track_path.contains(String(source_skeleton.name)):
				var subname_at := track_path.find(":")
				if subname_at >= 0:
					track_path = String(target_skeleton_path) + track_path.substr(subname_at)
			copied.track_set_path(track_index, NodePath(track_path))
		if library.has_animation(animation_name):
			continue
		library.add_animation(animation_name, copied)

	source_instance.free()
	if not library.has_animation("idle") or not library.has_animation("run"):
		push_warning("HumanoidAnimator: imported idle/run clips could not be copied.")
		_bind_procedural_fallback(target_skeleton)
		return

	_animation_player = AnimationPlayer.new()
	_animation_player.name = "MixamoAnimationPlayer"
	# Advance imported clips explicitly so the procedural arm layer can be applied
	# after each pose update, rather than being overwritten by AnimationPlayer.
	_animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_animation_player.root_node = NodePath("..")
	_animation_player.add_animation_library("", library)
	character_root.add_child(_animation_player)
	_animation_player.play("idle")
	_current_animation = "idle"

func _bind_procedural_fallback(skeleton: Skeleton3D) -> void:
	var bones: Dictionary = {}
	for bone_name in BONE_NAMES:
		var index := skeleton.find_bone(bone_name)
		if index >= 0:
			bones[bone_name] = {"index": index, "base": skeleton.get_bone_pose_rotation(index)}
	if not bones.is_empty():
		if _rigs.is_empty():
			_rigs.append({"skeleton": skeleton, "bones": bones})
		else:
			var merged_bones: Dictionary = _rigs[0]["bones"]
			merged_bones.merge(bones, true)
			_rigs[0]["bones"] = merged_bones

func update(delta: float, moving: bool, running: bool) -> void:
	if _animation_player != null:
		var desired := ("run" if running or not _animation_player.has_animation("walk") else "walk") if moving else "idle"
		if _current_animation != desired:
			_animation_player.play(desired, 0.22)
			_current_animation = desired
		# Prefer a dedicated walk cycle when the library contains one; otherwise
		# slow the run cycle for walking. Idle keeps its authored speed.
		_animation_player.speed_scale = (1.0 if running or desired == "walk" else 0.72) if moving else 1.0
		_animation_player.advance(delta)
		_apply_arm_swing(delta, moving, running)
		return

	# Fallback only for a model whose imported skeleton does not match Mixamo.
	if moving:
		_phase = fposmod(_phase + delta * (10.4 if running else 7.2), TAU)
	var swing := sin(_phase) * (0.78 if running else 0.48) if moving else 0.0
	var left_knee := maxf(0.0, -sin(_phase)) * (0.95 if running else 0.62) if moving else 0.0
	var right_knee := maxf(0.0, sin(_phase)) * (0.95 if running else 0.62) if moving else 0.0
	for rig in _rigs:
		var skeleton := rig["skeleton"] as Skeleton3D
		if not is_instance_valid(skeleton):
			continue
		var bones: Dictionary = rig["bones"]
		_set_pose(skeleton, bones, "mixamorigLeftUpLeg", swing, Vector3.RIGHT)
		_set_pose(skeleton, bones, "mixamorigRightUpLeg", -swing, Vector3.RIGHT)
		_set_pose(skeleton, bones, "mixamorigLeftLeg", left_knee, Vector3.RIGHT)
		_set_pose(skeleton, bones, "mixamorigRightLeg", right_knee, Vector3.RIGHT)
		# Feet counter-rotate during each step so the shoes do not point sharply down.
		_set_pose(skeleton, bones, "mixamorigLeftFoot", -left_knee * 0.42, Vector3.RIGHT)
		_set_pose(skeleton, bones, "mixamorigRightFoot", -right_knee * 0.42, Vector3.RIGHT)
		# Small torso and head compensation gives the fallback a complete gait silhouette.
		var torso_lean := 0.055 if running else 0.025
		_set_pose(skeleton, bones, "mixamorigSpine", torso_lean if moving else 0.0, Vector3.RIGHT)
		_set_pose(skeleton, bones, "mixamorigSpine1", swing * 0.045, Vector3.UP)
		_set_pose(skeleton, bones, "mixamorigNeck", -torso_lean * 0.45 if moving else 0.0, Vector3.RIGHT)
		_set_pose(skeleton, bones, "mixamorigHead", -torso_lean * 0.3 if moving else 0.0, Vector3.RIGHT)
		_set_pose(skeleton, bones, "mixamorigLeftArm", swing * 0.68, Vector3.UP)
		_set_pose(skeleton, bones, "mixamorigRightArm", -swing * 0.68, Vector3.UP)
		_set_pose(skeleton, bones, "mixamorigLeftForeArm", -0.16 - left_knee * 0.20, Vector3.FORWARD)
		_set_pose(skeleton, bones, "mixamorigRightForeArm", -0.16 - right_knee * 0.20, Vector3.FORWARD)


func _apply_arm_swing(delta: float, moving: bool, running: bool) -> void:
	if moving:
		_phase = fposmod(_phase + delta * (10.4 if running else 7.2), TAU)
	var swing := sin(_phase) * (0.72 if running else 0.52) if moving else 0.0
	var left_elbow := 0.18 + maxf(0.0, -sin(_phase)) * 0.22 if moving else 0.12
	var right_elbow := 0.18 + maxf(0.0, sin(_phase)) * 0.22 if moving else 0.12
	for rig in _rigs:
		var skeleton := rig["skeleton"] as Skeleton3D
		if not is_instance_valid(skeleton):
			continue
		var bones: Dictionary = rig["bones"]
		# Apply the gait as an additive layer on top of the imported Mixamo pose.
		# The old code reset both arms to their bind pose every frame, erasing the
		# authored arm tracks and leaving the character's hands frozen.
		_add_pose_rotation(skeleton, bones, "mixamorigLeftArm", swing, Vector3.FORWARD)
		_add_pose_rotation(skeleton, bones, "mixamorigRightArm", -swing, Vector3.FORWARD)
		_add_pose_rotation(skeleton, bones, "mixamorigLeftForeArm", left_elbow, Vector3.RIGHT)
		_add_pose_rotation(skeleton, bones, "mixamorigRightForeArm", right_elbow, Vector3.RIGHT)

func _add_pose_rotation(skeleton: Skeleton3D, bones: Dictionary, bone_name: String, angle: float, axis: Vector3) -> void:
	if not bones.has(bone_name):
		return
	var info: Dictionary = bones[bone_name]
	var index: int = info["index"]
	var current := skeleton.get_bone_pose_rotation(index)
	skeleton.set_bone_pose_rotation(index, current * Quaternion(axis.normalized(), angle))

func _set_pose(skeleton: Skeleton3D, bones: Dictionary, bone_name: String, angle: float, axis: Vector3 = Vector3.RIGHT) -> void:
	if not bones.has(bone_name):
		return
	var info: Dictionary = bones[bone_name]
	var index: int = info["index"]
	var base: Quaternion = info["base"]
	skeleton.set_bone_pose_rotation(index, base * Quaternion(axis.normalized(), angle))
