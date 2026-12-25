extends SceneTree
## Real Spike Rides Along extension and the actual group selector. The carrier
## and the audibility boundary are controlled. There is no model or playback.
const SCRIPT := "res://world/characters/spike/spike.gd"
const MOUNT := "purple_smart"
const VISITOR := "lyra_heartstrings"
const RIDER := "spike"
var failures := 0
var checks := 0

class SettingsStub extends RefCounted:
	var groups := true
	func get_value(key: String, fallback: Variant = null) -> Variant:
		if key == "group_conversations/enabled": return groups
		return fallback

class Hearing extends RefCounted:
	var shared := true
	var quiet: Node3D
	func point(who: Node3D) -> Vector3: return who.global_position
	func can_hear(a: Node3D, b: Node3D, radius: float) -> bool:
		return a != quiet and b != quiet and point(a).distance_to(point(b)) <= radius
	func implicit_listener(_first: String, _id: String) -> bool: return shared

class Carrier extends Node3D:
	var _held := false
	func is_held() -> bool: return _held
	func seat() -> Transform3D: return global_transform.translated(Vector3.UP * .9)

class Host extends Node:
	var config := SettingsStub.new()
	var awareness := Hearing.new()
	var player_head: Node3D
	var characters := {}
	var social: Node
	var _released := {}
	var _address := {}
	var _player_text := "How is your day?"
	func _now() -> float: return 201.
	func add(id: String, node: Node3D) -> void:
		characters[id] = {"node":node,"profile":{"name":id.replace("_", " ").capitalize()}}
		add_child(node)
	func address(id: String) -> void:
		_address = {"id":id,"addressed":[id],"everyone":false}

func check(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("RIDING_TALK ", "PASS " if value else "FAIL ", label)

func _initialize() -> void:
	run.call_deferred()

func _mount_source() -> bool:
	# In an unbundled checkout load the same two unmodified files through
	# the game's script-extension linker. A bundled boot already mounted them.
	if FileAccess.file_exists("res://mods/spike_ride/spike_ext.gd"): return true
	var candidate := ProjectSettings.globalize_path("user://ride_fixture.pck")
	var writer := PCKPacker.new()
	if writer.pck_start(candidate) != OK: return false
	for name: String in ["ride_tail.gd","spike_ext.gd"]:
		var src := ProjectSettings.globalize_path("res://builtins/modules/spike_ride/mods/spike_ride/" + name)
		if writer.add_file("res://mods/spike_ride/" + name,src) != OK: return false
	if writer.flush() != OK or not ProjectSettings.load_resource_pack(candidate): return false
	var entry := {"id":"spike_ride","extends":["res://mods/spike_ride/spike_ext.gd"],"errors":[]}
	load("res://world/modding/mod_loader.gd").apply_extensions([entry])
	return entry.errors.is_empty()

func run() -> void:
	if "--no-ai" not in OS.get_cmdline_user_args() or not OS.get_user_data_dir().begins_with("/tmp/"):
		printerr("RIDING_TALK requires an isolated fixture with --no-ai")
		quit(2); return
	check(_mount_source(), "original ride extension mounted")
	var host := Host.new()
	root.add_child(host)
	host.player_head = Node3D.new()
	host.add_child(host.player_head)
	var group: RefCounted = load("res://world/ai/director_group.gd").new(host)
	var steed := Carrier.new()
	host.add(MOUNT,steed)
	steed.position = Vector3(0,0,-1.1)
	var visitor := Carrier.new()
	host.add(VISITOR,visitor)
	visitor.position = Vector3(1.25,0,0)
	var rider: Node3D = load(SCRIPT).new()
	host.add(RIDER,rider)
	rider.set_physics_process(false)
	rider.set_process(false)
	rider.global_transform = steed.seat()
	if not rider.has_method("sr_start"):
		check(false,"the active game class has the ride extension")
		host.free()
		quit(1); return
	host.address(MOUNT)
	rider.sr_start(steed,steed.seat,false)
	check(rider.sr_seated() and rider.action_interruption_reason() != "", "a rider stays unavailable for walking")
	seed(917142)
	var joined := 0
	var wrong := 0
	for i in 1024:
		var members: Array = group._group_candidates(MOUNT)
		if RIDER in members: joined += 1
		if members.is_empty() or members[0]!=MOUNT or VISITOR in members: wrong += 1
	check(joined >= 725 and joined <= 811 and wrong == 0, "eligible opportunities %d/1024 around three quarters, wrong groups %d" % [joined,wrong])
	host.address(RIDER)
	for i in 16:
		check(group._group_candidates(RIDER) == [RIDER], "direct rider address %d reaches the rider" % i)
	host.address(VISITOR)
	host.characters[RIDER].chat_last = 200.
	check(group._group_candidates(VISITOR) == [VISITOR], "riding does not take over another pony's private turn")
	host.address(MOUNT)
	host._address.addressed.append(RIDER)
	check(group._group_candidates(MOUNT) == [MOUNT,RIDER], "explicit joint address admits both")
	host.awareness.quiet = rider
	check(group._group_candidates(MOUNT) == [MOUNT], "the explicit invitation still needs hearing")
	host.awareness.quiet = null
	host.address(MOUNT)
	host.awareness.shared = false
	for i in 10: check(group._group_candidates(MOUNT) == [MOUNT], "a private room across the threshold excludes bystanders")
	host.awareness.shared = true
	host._address.everyone = true
	check(group._group_candidates(MOUNT).size() == 3, "whole-room invitation retains normal behaviour")
	rider.hide()
	check(RIDER not in group._group_candidates(MOUNT), "hidden rider cannot answer")
	rider.show()
	rider.set_meta("affection_active",true)
	check(RIDER not in group._group_candidates(MOUNT), "active contact remains unavailable")
	rider.remove_meta("affection_active")
	steed._held = true
	check(RIDER not in group._group_candidates(MOUNT), "a lifted carrier cannot host the ride")
	steed._held = false
	rider.sr_stop(steed.position,true)
	check(RIDER not in group._group_candidates(MOUNT), "hopping down cannot start a group turn")
	rider.sr_start(steed,steed.seat,true)
	check(RIDER not in group._group_candidates(MOUNT), "jumping up cannot start a group turn")
	rider.sr_stop(steed.position,false)
	host.address(MOUNT)
	host.characters[RIDER].erase("chat_last")
	check(group._group_candidates(MOUNT) == [MOUNT], "after dismount ordinary passers-by stay quiet")
	host.address(RIDER)
	check(group._group_candidates(RIDER) == [RIDER], "direct rider speech still works on foot")
	host.config.groups = false
	check(group._group_candidates(RIDER).is_empty(), "group setting remains authoritative")
	# A headless run never draws, so his meshes are still waiting for the renderer here. Hand
	# them over before his materials go, or it looks those up after they are freed.
	RenderingServer.force_draw(false)
	host.queue_free()
	await process_frame
	print("RIDING_TALK_DONE checks=", checks, " failures=", failures)
	quit(int(failures>0))

