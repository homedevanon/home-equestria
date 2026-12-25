extends Node3D
## What the tables of the Public House have in common: who is there, who is looking at whom, and
## asking a pony over. She answers for herself (`liking`, and the marks darts.gd `would` reads), and
## her own day brings her (pub_table.gd).
const TABLE := preload("res://world/life/day/actions/pub_table.gd")
const HELD := preload("res://world/mechanics/stations/held_items.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const CONFIG := preload("res://world/population/pony_population_config.gd")
const PLAYER := "player"
var chairs: Array[Node3D] = []
var refused := {}
## What one does here: "arm wrestle", "play cards".
var does := ""


static func _point(row: Array) -> Vector3: return Vector3(row[0],row[1],row[2])
func room() -> Node3D: return get_parent() as Node3D
func title(id: String) -> String: return CONFIG.pony_name(id)
func _service() -> Node: return get_tree().get_first_node_in_group("pony_companions")
func _runner() -> Node: return get_tree().get_first_node_in_group("day_runner")
func _seating() -> Node: return get_tree().get_first_node_in_group("pony_seating")
func _ui() -> Node:
	var s := _service()
	var ui: Variant = s.game.get("inventory") if is_instance_valid(s) and is_instance_valid(s.game) else null
	return ui as Node if is_instance_valid(ui) else null
func _actor(id: String) -> Node3D:
	var s := _service()
	var body: Variant = s.actor(id) if is_instance_valid(s) and not id.is_empty() else null
	return body as Node3D if is_instance_valid(body) and body.is_inside_tree() else null
func _viewer() -> Node3D:
	var s := _service()
	var body: Variant = s.player() if is_instance_valid(s) else null
	return body as Node3D if is_instance_valid(body) else null
func _tell(text: String) -> void:
	var ui := _ui()
	var bar: Variant = ui.get("hotbar") if ui!=null else null
	if is_instance_valid(bar): bar.set_message(text)


## His body, which sits and has arms. _viewer() is only his eyes.
func _player() -> Node3D:
	var s := _service()
	var body: Variant = s.game.get("player") if is_instance_valid(s) and is_instance_valid(s.game) else null
	return body as Node3D if is_instance_valid(body) else null


## Which of these chairs the player sits on, or -1.
func player_seat() -> int:
	var body := _player()
	var seat: Variant = body.get("seat") if body!=null else null
	return chairs.find(seat) if is_instance_valid(seat) else -1


## How much she cares for this game. Her own, and the same every day.
static func fancy(game: String, id: String) -> float: return float(rand_from_seed(hash("%s keen/%s"%[game,id]))[0]%1000)/999.


## From a seat at one side the whole room can be asked over.
const CALL := 18.

## The grown pony in this room he is looking at, the nearest to the middle of his view.
func _candidate(ui: Node) -> String:
	var s := _service()
	var population: Variant = s.game.get("population") if is_instance_valid(s) and is_instance_valid(s.game) else null
	var camera: Variant = ui.get("camera") if is_instance_valid(ui) else null
	if not is_instance_valid(population) or not is_instance_valid(camera): return ""
	var best := ""
	var off := INF
	for id: String in population.live:
		var body := _actor(id)
		if body==null or id in CONFIG.FILLIES or not room().contains(body.global_position): continue
		var chest := body.global_position+Vector3.UP*.8
		if not HELD.looking_at(ui,chest,.42,CALL): continue
		var turn: float = (-camera.global_basis.z).angle_to(chest-camera.global_position)
		if turn<off:
			off = turn
			best = id
	return best


## The pony he could ask over right now, or "".
func _asking(_view: Node) -> String: return ""


## Sitting here and looking at a pony shows the click that asks her. Her own greeting (boop, carry)
## would otherwise hide it (interaction_hints.gd), as at the dart board.
func interaction_hint() -> Dictionary:
	if player_seat()<0: return {}
	var ui := _ui()
	if ui==null or not ui.get("_desktop") or not is_instance_valid(ui.get("camera")): return {}
	var friend := _asking(ui)
	if friend.is_empty(): return {}
	return {"target":_actor(friend),"point":_actor(friend).global_position+Vector3.UP*.9,"text":"Click · Ask %s to %s"%[title(friend),does],"outline":null,"visible_pick":true}


## A no holds for the day, whoever asks and however often.
func _willing(id: String, likes_it: bool) -> bool:
	var today: int = _service().day()
	if refused.get(id,-1)!=today and likes_it and room().darts.would(id): return true
	refused[id] = today
	_tell(title(id)+" would rather watch.")
	return false


## This hand is at this place of the table: the view on a desktop, the palm itself in a headset.
func _reached(ui: Node, which: String, point: Vector3, radius: float, reach := 1.7) -> bool:
	if which=="desktop": return HELD.looking_at(ui,point,radius,reach)
	var sample: Dictionary = ui.hand_sample(which)
	return sample.get("active",false) and Vector3(sample.get("grip_position",sample.pose.origin)).distance_to(point)<radius+.04
