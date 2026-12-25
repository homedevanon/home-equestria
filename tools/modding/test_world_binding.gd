extends SceneTree
## Test ordering around ready without loading the game or any player profile.
## The passenger scene checks the full game and an installed consumer.
class Trial extends Node:
	var player:Node

class InProgress extends Trial:
	var world_context:Node

var recorded:=[]
var errors:=0


func _initialize()->void:
	_check.call_deferred()


func _expect(ok:bool,what:String)->void:
	if not ok:errors+=1
	print(("PASS " if ok else "FAIL ")+what)


func _check()->void:
	var mods:Node=root.get_node("Mods")
	_expect(mods.game==null,"no world on a bare script boot")
	mods.world_ready.connect(func(n:Node)->void:recorded.append("open "+n.name))
	mods.world_closed.connect(func(n:Node)->void:recorded.append("close "+n.name))
	mods.player_ready.connect(func(n:Node)->void:recorded.append("player "+n.name))
	var first:=Trial.new()
	first.name="First"
	first.player=Node.new()
	first.player.name="Rider"
	first.add_child(first.player)
	mods._watch_game(first)
	mods._watch_game(first)
	root.add_child(first)
	mods._watch_game(first)
	_expect(mods.game==first and recorded==["open First","player Rider"],"one callback through repeated early and late registration")
	root.remove_child(first)
	first.free()
	_expect(mods.game==null and recorded.size()==3 and recorded.back()=="close First","unregister at world exit")
	var old:=Trial.new()
	old.name="Old"
	root.add_child(old)
	mods._watch_game(old)
	_expect(mods.game==old and recorded.back()=="open Old","late autoload attaches to an existing scene")
	root.remove_child(old)
	var fresh:=Trial.new()
	fresh.name="New"
	root.add_child(fresh)
	mods._watch_game(fresh)
	fresh.player=Node.new()
	fresh.player.name="Current"
	fresh.add_child(fresh.player)
	old.player=Node.new()
	old.player.name="Previous"
	old.add_child(old.player)
	await process_frame
	await process_frame
	_expect(recorded.slice(3)==["open Old","close Old","open New","player Current"] and mods.game==fresh,"old delayed player cannot replace the new one")
	old.free()
	fresh.free()
	_expect(mods.game==null and recorded.size()==8,"all registrations cleaned up")
	var half:=InProgress.new()
	half.name="Loading"
	root.add_child(half)
	mods._watch_game(half)
	mods._watch_game(half)
	await process_frame
	_expect(mods.game==null and recorded.size()==8,"no world announcement until persistent state exists")
	half.world_context=Node.new()
	half.add_child(half.world_context)
	await process_frame
	await process_frame
	_expect(mods.game==half and recorded.size()==9,"late persistent state announces precisely once")
	half.free()
	var incomplete:=InProgress.new()
	incomplete.name="Interrupted"
	root.add_child(incomplete)
	mods._watch_game(incomplete)
	incomplete.free()
	await process_frame
	await process_frame
	_expect(mods.game==null and recorded.size()==10,"aborted load emits neither open nor close")
	if errors==0:print("WORLD_BINDING_DONE")
	quit(0 if errors==0 else 1)
