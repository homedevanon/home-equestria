extends SceneTree
## Simulate autoload registration when the first scene already entered.
## No replacement pack, real save or provider.
class Hub extends "res://world/modding/mods.gd":
	func _ready() -> void:
		pass

class Pending extends Marker3D:
	var initialized:=false
	func _ready()->void:
		initialized=true
		add_to_group(&"late_join")

class Register extends Node:
	var hub:Node
	var seen:Array[String]=[]
	func observe(n:Node,mode:String)->void:
		if n is Pending:seen.append(mode if n.initialized else "too soon")
	func _ready()->void:
		hub.on_node("class:Marker3D",observe.bind("class"))
		hub.on_node("group:late_join",observe.bind("group"))
		hub.on_node(func(node:Node)->bool:return node is Pending,observe.bind("predicate"))

func _initialize():trial.call_deferred()
func trial():
	if not OS.get_user_data_dir().begins_with("/tmp/") or not "--no-ai" in OS.get_cmdline_user_args():
		quit(2)
		return
	var hub:=Hub.new()
	root.add_child(hub)
	var scene:=Node.new()
	var mod:=Register.new()
	mod.hub=hub
	var actor:=Pending.new()
	scene.add_child(mod)
	scene.add_child(actor)
	root.add_child(scene)
	var ok:bool=mod.seen==["class","group","predicate"]
	print("LATE_WATCHERS ",mod.seen)
	hub.on_node("class:Marker3D",mod.observe.bind("retroactive"))
	ok=ok and mod.seen==["class","group","predicate","retroactive"]
	var again:=Pending.new()
	hub._on_node_added(again)
	hub._on_node_added(again)
	scene.add_child(again)
	ok=ok and mod.seen==["class","group","predicate","retroactive","class","group","predicate","retroactive"]
	scene.free()
	hub.free()
	if ok:print("PENDING_WATCHERS_OK")
	quit(int(not ok))
