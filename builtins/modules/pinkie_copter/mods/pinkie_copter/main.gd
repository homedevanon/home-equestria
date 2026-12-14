extends Node
## Pinkie's Pedal Copter (mod entry). The copter is a briefcase item, "food:pinkie-copter" (defined
## in merge/world/food/retired_definitions.json, so it is never sold). The player has one, kept wherever
## he left it (session_item.gd, which also shows its picture). It lives at Sugarcube Corner (copter_home.gd):
## a world's first is parked there, one with none anywhere gets a new one there, and one left out
## a day without him near it goes back there. The map marks it. Out of the briefcase, copter_item.gd on
## its world body grows it into the copter (copter.gd) when it is set down and shrinks it when it is
## picked up. One the world no longer holds where it was set down (an update or a mod changed the ground)
## is set down again on open ground nearby, else back at Sugarcube Corner, else in the briefcase
## (set_down_rescue.gd).

const ITEM := "food:pinkie-copter"
const ITEM_SCRIPT := preload("res://mods/pinkie_copter/copter_item.gd")
const SESSION_ITEM := preload("res://mods/pinkie_copter/session_item.gd")
const ICON := preload("res://mods/pinkie_copter/icons/pinkie_copter.png")
const HOME := preload("res://mods/pinkie_copter/copter_home.gd")
const RESCUE := preload("res://mods/pinkie_copter/set_down_rescue.gd")
## Every so often the map marks where it is set down (world_map_view.gd set_activity_markers).
const MARK_EVERY := 2.0

var game: Node
var home: Node
var _mark_left := 0.0
## copter_item.gd on every copter item out of the briefcase (in hand, set down or grown).
var copters: Array[Node] = []
var session: Node
var rescue: Node


func _ready() -> void:
	_name_imports()
	home = HOME.new()
	home.name = "CopterHome"
	home.set("mod", self)
	add_child(home)
	session = SESSION_ITEM.new()
	session.name = "SessionItem"
	session.set("item_id", ITEM)
	session.set("mod_id", "pinkie_copter")
	session.set("icon", ICON)
	session.set("before_clear", _put_riders_off)
	session.set("place_new", Callable(home, "park_new"))
	add_child(session)
	rescue = RESCUE.new()
	rescue.name = "SetDownRescue"
	rescue.set("item_id", ITEM)
	rescue.set("mod_id", "pinkie_copter")
	rescue.set("label", "The pedal copter")
	rescue.set("fits", Callable(home, "_fits"))
	rescue.set("fallback", Callable(home, "rescue_home"))
	rescue.set("busy", func(token: String) -> bool: return bool(session.call("switched_off")) or _in_use(token))
	add_child(rescue)
	Mods.world_ready.connect(_on_world_ready)
	Mods.world_closed.connect(_on_world_closed)
	Mods.on_node("res://world/food/food_item.gd", _on_food_item)
	if is_instance_valid(Mods.game): _on_world_ready(Mods.game)


## The copter set down under this loan token has someone on it, or is in the air (settling down by
## itself after he jumped off: its item goes along with it, set_down_rescue.gd would take it for one
## floating).
func _in_use(token: String) -> bool:
	var briefcase: Node = game.get("inventory") if is_instance_valid(game) else null
	var body: Variant = (briefcase.get("loose") as Dictionary).get(token) if briefcase != null else null
	var holder: Node = (body as Node).get_node_or_null("PinkieCopter") if body is Node and is_instance_valid(body) else null
	var copter: Variant = holder.get("copter") if holder != null else null
	return copter is Node and is_instance_valid(copter) and ((copter as Node).get("rider") != null or not bool((copter as Node).get("landed")))


## The model finds its texture by the UID the texture's import gave it (models/*.import), but a mod
## pack's UIDs are not in the game's UID cache, so loading the model warned "invalid UID ... using text
## path instead" (it still found the texture by its path). Naming them here, before anything loads the
## model (copter.gd loads it when a copter grows), quiets that.
func _name_imports() -> void:
	var folder := "res://mods/pinkie_copter/models"
	for file: String in DirAccess.get_files_at(folder):
		if not file.ends_with(".import"): continue
		var text := FileAccess.get_file_as_string(folder.path_join(file))
		var at := text.find("uid=\"uid://")
		if at < 0: continue
		var id := ResourceUID.text_to_id(text.substr(at + 5, text.find("\"", at + 5) - at - 5))
		if id != ResourceUID.INVALID_ID and not ResourceUID.has_id(id): ResourceUID.add_id(id, folder.path_join(file.trim_suffix(".import")))


## The entry node goes (the game quitting; the mod merges data, so switching it off takes effect at the
## next launch, and session_item.gd takes the copter out of the world meanwhile): every grown copter is
## a pocket copter again where it stood, a rider put off first. The items stay the player's.
func _exit_tree() -> void:
	_put_riders_off()
	copters.clear()
	_show_markers([])


func _process(delta: float) -> void:
	_mark_left -= delta
	if _mark_left > 0.0: return
	_mark_left = MARK_EVERY
	var markers: Array[Dictionary] = []
	var at: Vector3 = home.marker_at() if is_instance_valid(game) and not session.call("switched_off") else Vector3.INF
	if at.is_finite(): markers.append({"id": "activity:pinkie_copter", "name": "Pedal Copter", "kind": "pinkie_copter", "position": Vector2(at.x, at.z), "activity": "pinkie_copter"})
	_show_markers(markers)


func _show_markers(markers: Array[Dictionary]) -> void:
	if not is_inside_tree(): return
	for map_view: Node in get_tree().get_nodes_in_group("world_map_views"):
		map_view.set_activity_markers("pinkie_copter", markers)


## Every grown copter back to a pocket copter where it stands, its rider put off first. `keep` is the
## loan token of the one a new session keeps (session_item.gd before_clear): it stays as it is, since a
## released copter is a pocket copter that never grows again.
func _put_riders_off(keep := "") -> void:
	for copter in copters.duplicate():
		if not is_instance_valid(copter): continue
		var item: Variant = copter.get("item")
		if keep != "" and is_instance_valid(item) and str((item as Node).get_meta("token", "")) == keep: continue
		copter.call("release")


func _on_world_ready(world: Node) -> void:
	game = world


func _on_world_closed(_world: Node) -> void:
	game = null


func inventory_store() -> Object:
	var briefcase: Node = game.get("inventory") if is_instance_valid(game) else null
	return briefcase.get("inventory") if briefcase != null else null


## A copter item out of the briefcase gets copter_item.gd on its world body.
func _on_food_item(visual: Node) -> void:
	if str(visual.get("food_id")) != ITEM: return
	var item := visual.get_parent() as RigidBody3D
	if item == null or not item.has_meta("token") or item.get_node_or_null("PinkieCopter") != null: return
	var copter: Node = ITEM_SCRIPT.new()
	copter.name = "PinkieCopter"
	copter.set("item", item)
	copter.set("mod", self)
	item.add_child.call_deferred(copter)   # the item is still being put in the world here
	copters.append(copter)
	copter.tree_exiting.connect(func() -> void: copters.erase(copter))
