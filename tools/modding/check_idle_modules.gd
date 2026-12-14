extends SceneTree
## Focused headless checks. Run with a fresh test profile.
var errors := 0
var seen: Array[String] = []
var mods: Node

class Pony extends Node3D:
	var magic: Node
	var excitement: Node
	var sleeping := false
	var touch_body: Node
	var identity: Resource
	var flight: Node
	var skeleton: Skeleton3D
	var sim_tier := 0

class Seen extends Node:
	var hits := 0
	func count_rod(_node: Node) -> void: hits += 1

class Host extends Node:
	var _hooked := {}

func _initialize() -> void:
	run.call_deferred()

func expect(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		print("IDLE_FAIL ", label)
	else: print("IDLE_PASS ", label)

func run() -> void:
	mods = root.get_node("Mods")
	if not OS.get_user_data_dir().begins_with("/tmp/") or not "--no-ai" in OS.get_cmdline_user_args():
		quit(2)
		return
	if not mods.call("is_active", "fishing") or not mods.call("is_active","kissing"):
		push_error("Use an isolated profile with the default bundled modules.")
		quit(2)
		return
	events()
	console()
	horn()
	feelings()
	rod()
	await process_frame
	await process_frame
	if errors == 0: print("IDLE_MODULES_OK")
	else: print("IDLE_MODULES_FAILED ",errors)
	quit(1 if errors else 0)

func observe(node: Node, label: String) -> void:
	if node.name == &"IdleProbe": seen.append(label)

func events() -> void:
	mods.on_node("class:Marker3D",observe.bind("class"))
	mods.on_node("group:idle_test",observe.bind("group"))
	mods.on_node(func(n: Node) -> bool: return n.name == &"IdleProbe",observe.bind("predicate"))
	for i in 2:
		var n := Marker3D.new()
		n.name = "IdleProbe"
		if i == 0: n.add_to_group("idle_test")
		root.add_child(n)
		n.free()
	expect(seen == ["class","group","predicate","class","predicate"],"ready order and dynamic group membership")

func console() -> void:
	var output := load("res://mods/output_console/main.gd").new() as Node
	var logger: Variant = output.get("_logger")
	for i in 2019: logger._push(0, str(i), "test.gd")
	var batch: Array = []
	var cursor: int = logger.read_since(-1, batch)
	expect(batch.size() == 2000 and batch[0].text == "19" and batch.back().text == "2018","console ring and order")
	batch.clear()
	logger._push(1, "next", "test.gd")
	logger.read_since(cursor, batch)
	expect(batch.size() == 1 and batch[0].text == "next" and batch[0].level == 1, "console increment")
	output.free()

func horn() -> void:
	var magic: Node = load("res://world/characters/magic/unicorn_magic.gd").new()
	root.add_child(magic)
	magic.set_process(false)
	var glow: Node = load("res://mods/horn_glow/glow.gd").new()
	glow.set("magic",magic)
	magic.add_child(glow)
	expect(not glow.is_processing(),"unlit horn sleeps")
	magic.call("_light_up")
	expect(glow.is_processing(),"spell wakes glow")
	magic.set_process(false)
	glow.call("_process",0.016)
	expect(not glow.is_processing(),"finished horn rests")
	glow.call("glow_from_outside",0.6)
	expect(glow.is_processing(),"external effect wakes glow")
	magic.free()

func feelings() -> void:
	var pony := Pony.new()
	root.add_child(pony)
	var activity: Node = load("res://world/characters/hybrid_mare/excitement.gd").new()
	pony.excitement = activity
	pony.add_child(activity)
	activity.call("setup",pony)
	var fx: Node = load("res://mods/kissing/feelings.gd").new()
	fx.name = "KissingFeelings"
	fx.set("mare",pony)
	pony.add_child(fx)
	var host := Host.new()
	host._hooked[pony] = true
	var idle: RefCounted = load("res://mods/kissing/idle.gd").new(host)
	idle.call("tick",0.02)
	expect(not fx.is_processing() and activity.get("horn_effect_owner") == fx,"calm pony rests")
	activity.set("_until",0.5)
	activity.call("_on_beat")
	expect(fx.is_processing(),"activity wakes effects")
	activity.set("_until",0.0)
	idle.call("tick",0.02)
	expect(not fx.is_processing(),"effects return to sleep")
	idle.call("detach")
	expect(activity.get("horn_effect_owner") == null and activity.get_signal_connection_list("active_beat").is_empty(),"disable detaches effects")
	pony.free()
	host.free()

func rod() -> void:
	var path := "res://world/minigames/fishing/fishing_rod.gd"
	var owner := Seen.new()
	owner.name = "IdleProbeObserver"
	mods.add_child(owner)
	mods.on_node(path,owner.count_rod)
	var item: Node3D = load(path).new()
	root.add_child(item)
	var line: RefCounted = load("res://mods/fishing/line.gd").new()
	line.set("rod",item)
	line.call("reset",item.call("tip"))
	item.set("line",line)
	var fx: Node3D = load("res://mods/fishing/feedback.gd").new()
	item.add_child(fx)
	fx.call("setup",item,line,null,null)
	fx.call("_physics_process",0.02)
	expect(not fx.is_physics_processing(),"rod rests")
	line.call("cast",item.call("tip"),Vector3.FORWARD)
	expect(fx.is_physics_processing(),"cast wakes rod")
	line.call("reset",item.call("tip"))
	fx.set("_bend",0.025)
	for i in 85:
		if fx.is_physics_processing(): fx.call("_physics_process",0.02)
	expect(not fx.is_physics_processing() and fx.get("_bend") == 0.0,"used rod settles")
	line.call("cast",item.call("tip"),Vector3.FORWARD)
	expect(fx.is_physics_processing(),"recast wakes rod")
	item.free()
	mods.call("_stop","IdleProbeObserver")
	var other: Node3D = load(path).new()
	root.add_child(other)
	other.free()
	expect(owner.hits == 1,"stopped mod leaves no cached callbacks")
