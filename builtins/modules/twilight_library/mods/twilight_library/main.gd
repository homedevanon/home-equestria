extends Node
## Twilight's Library. Each of the five ground-floor bookshelf bays in the Golden Oak Library keeps a
## section for one genre (Adventure, History, Magic, Nature, Science) on its eye-level shelf, with a
## small sign under it: the genre's symbol (the one on every book's spine) and its name. Ten of the
## user's own books stand in each section (models/book_<genre>_<colour>.scn, baked from
## M:/Home equestria projects/Books by tools/twilight_library/bake_books.gd).
## Now and then (any season) Twilight writes Anon a letter asking for a hand (a favour, reward
## "thanks", so the game never pays automatically). A sorting spell of hers went wrong: all fifty
## books lie around the ground floor. Anon picks them up one at a time and puts each on its genre's
## shelf (a wrong shelf is refused and Twilight puts him right), until all fifty are back. Twilight is
## then told so and offers him a few bits from her own purse; her AI only pays ([pay_player]) if he
## accepts. If the favour runs out first, she puts the rest back herself.
## The books Anon carries are data: merge/world/food/definitions.json ("food:twilight-book-<genre>-
## <colour>", written by tools/twilight_library/make_data.gd), tagged "tool" in
## merge/world/inventory/item_tags.json so they cannot be gifted or sold. The favour's notebook
## words come from merge/world/mechanics/data/events.json.

const MOD := "twilight_library"
const MODELS := "res://mods/twilight_library/models/%s"
const ITEM := "food:twilight-book-%s-%s"
const ITEM_PREFIX := "food:twilight-book-"
const TWILIGHT := "twilight_sparkle"
const FAVOUR := "event:twilight_library"
const FAVOUR_WHY := "she needs a hand at the library"
const FAVOUR_HOURS := 24.0
## What she offers when it is done, at most (less if her purse is lighter).
const OFFER_BITS := 10

## When she asks: any season, on a day that rolls under ASK_CHANCE, at least COOLDOWN_DAYS after
## the last time, from ASK_HOUR in the morning.
const ASK_CHANCE := 0.2         # user 2026-11-17: 20% (was 25%)
const COOLDOWN_DAYS := 6
const ASK_HOUR := 7.0

## Genre -> [name, spine symbol, bay]. The bays are world/buildings/golden_oak/interior.gd's carved
## shelves CarvedBookshelf00..04, the five on the ground floor (00 by the door, round to 04).
const GENRES := {
	"adventure": ["Adventure", "circle", 0],
	"history": ["History", "square", 1],
	"magic": ["Magic", "star", 2],
	"nature": ["Nature", "heart", 3],
	"science": ["Science", "triangle", 4],
}
const ORDER := ["adventure", "history", "magic", "nature", "science"]
const COLOURS := ["blue", "brown", "green", "purple", "red"]
const PER_GENRE := 10

const LIBRARY_PATH := "Zones/PonyvilleTown/RNLScenery/West/Library/goldenoaklibrary_01/UsableLibrary/LibraryInterior"
## In a bay's own frame (furniture_shelves.gd: origin at the floor, +Z out into the room): the
## eye-level shelf (levels every 0.42 m from 0.27, 0.37 m clear), the middle of it kept for the
## genre, the books' fronts where the game's own shelf books stand.
const SECTION_FLOOR := 1.11
const SECTION_HALF := 0.31
const BOOK_FRONT := -0.37
const SIGN_SIZE := Vector2(0.27, 0.075)

## Scattering, in the library's frame (interior.gd: floor y 0, room radius 5, door at +Z 4.4): within
## SCATTER_RADIUS of the middle, on whatever is there (floor, rug, the reading table), away from the
## stairs, the door, the floor cushions and each other.
const SCATTER_RADIUS := 3.7
const SCATTER_GAP := 0.42
const KEEP_CLEAR := [[Vector3(0.16, 0, 4.4), 0.9], [Vector3(1.72, 0, 0.2), 0.45], [Vector3(0.0, 0, -1.52), 0.45], [Vector3(-1.72, 0, 0.2), 0.45]]

const BOOK_REACH := 2.6         # desktop, from the camera to a book on the floor
const BOOK_AIM := 0.16
const SHELF_REACH := 3.0        # desktop, from the camera to a section
const SHELF_AIM := 0.32
const VR_BOOK_REACH := 0.28
const VR_SHELF_REACH := 0.38
## Twilight puts Anon right about a wrong shelf at most this often (seconds).
const WRONG_EVERY := 20.0

const HAND_OVER := preload("res://world/mechanics/hand_over.gd")
const FACTS := preload("res://world/mechanics/facts.gd")
const ASKS := preload("res://world/mechanics/asks/asks.gd")
const LEDGER := preload("res://world/mechanics/ledger.gd")
const ITEM_CATALOG := preload("res://world/inventory/item_catalog.gd")
const DEV := preload("res://world/dev_tools.gd")
const ESSENCE := preload("res://world/life/essence.gd")
const LIFE_CORE := preload("res://world/life/living_world.gd")
const LETTER_POST := preload("res://world/letters/letter_post.gd")
const LETTER_STORE := preload("res://world/letters/letter_store.gd")
## Twilight waits in her library from the letter until the last book is back (or the favour runs
## out); RELEASE_AFTER seconds later she goes back to her day.
const OWNER := "twilight_library:"
const ENCOUNTER := "twilight_library:%s"
const RELEASE_AFTER := 45.0
const WAIT_AT := Vector3(1.4, 0.0, 1.5)     # library frame: by the café table, looking over the room
const LOOK_AT := Vector3(0.0, 1.0, -0.5)
const WAIT_REASON := "Waiting in the Golden Oak Library for Anon's help with the books"
const LETTER_TEXT := "Dear Anon,\nCould you come by the library when you have a moment? I could really use a hand with something.\nThank you!\nTwilight Sparkle"
const ENCOUNTER_KNOWS := "This morning one of your sorting spells went wrong and sent fifty books flying off the shelves: they now lie all over the ground floor of the Golden Oak Library. You wrote Anon a short letter only asking him to come by and lend a hand, so he does not know what the job is yet. When he comes, or asks what you need, explain it: each of the five ground-floor bookshelves has a section for one genre, with a little sign under it showing the genre's symbol, and every book has the same symbol on its spine: Adventure is a circle, History a square, Magic a star, Nature a heart, Science a triangle. He picks the books up one at a time and puts each one in its section, until all fifty are back. Also tell him, a little embarrassed, why you can't just do it yourself: the spell backfired on your horn and your magic keeps fizzling, so you can't levitate them right now, and carrying fifty books one by one in your mouth would take you all day. You stay in the library and watch him, and you are glad to help if he is unsure where a book goes."
const WRONG_CUE := "Anon just tried to put a %s book (it has a %s on its spine) on the %s shelf. Gently put him right: it goes on the %s shelf, the one whose sign shows a %s. One or two short sentences, in character."

## The grab router (world/inventory/grab_router.gd) only asks providers whose `inventory` is the player's.
var inventory: Node
var _game: Node
var _library: Node3D
var _sections := {}             # genre -> {"bay": Node3D, "root": Node3D, "books": Node3D, "shown": [models]}
var _floor_root: Node3D
var _floor_nodes := {}          # floor index -> Node3D
var _floor_points := {}         # floor index -> world point to aim at
var _sizes := {}                # model -> AABB of the book (its own frame)
var _scenes := {}               # model -> PackedScene
var _retry := 0.0
var _vr_check := 0.0
var _release_in := -1.0
var _wrong_wait := 0.0
## debug_do presses for a headless test, where the player's controls count as locked.
var _debug_press := false


func _ready() -> void:
	add_to_group("grab_providers")
	add_to_group("interaction_hint_sources")
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_physics_process(false)
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_clear()
	_game = game
	inventory = game.get("inventory") as Node
	_retry = 0.0
	set_physics_process(true)


func _on_closed(_game_node: Node) -> void:
	_clear()
	_game = null
	inventory = null
	set_physics_process(false)


func _exit_tree() -> void:
	# Switched off mid-game: Twilight gets her day back.
	if is_instance_valid(_game) and _game.is_inside_tree(): _release_twilight()
	_clear()


func _clear() -> void:
	for section: Dictionary in _sections.values():
		if is_instance_valid(section.root): (section.root as Node).queue_free()
	_sections = {}
	if is_instance_valid(_floor_root): _floor_root.queue_free()
	_floor_root = null
	_floor_nodes = {}
	_floor_points = {}
	_library = null


func _state() -> Dictionary:
	return Mods.state(MOD)


func _today() -> int:
	return int(FACTS.clock().day)


func _hours() -> float:
	return float(FACTS.clock().hours)


func _active() -> bool:
	return bool(_state().get("active", false))


## What stands in each section: genre -> [model, ...] (model = "<genre>_<colour>"). A new world starts
## sorted, ten books a genre: each of the five colours twice. Shelves saved with another count (the
## first build had eight a genre) start again sorted.
func _shelved() -> Dictionary:
	var state := _state()
	var saved: Variant = state.get("shelves")
	var fits := saved is Dictionary
	if fits:
		for genre: String in ORDER:
			if not (saved as Dictionary).get(genre) is Array or ((saved as Dictionary)[genre] as Array).size() != PER_GENRE: fits = false
	if not fits:
		var shelves := {}
		for genre: String in ORDER:
			var row: Array = []
			for i in PER_GENRE: row.append("%s_%s" % [genre, COLOURS[(i + ORDER.find(genre)) % COLOURS.size()]])
			shelves[genre] = row
		state["shelves"] = shelves
	return state.shelves


## The scattered books while a favour runs: [x, y, z, yaw, model, where] in the library's frame;
## where 0 on the floor, 1 in Anon's hands (or briefcase), 2 back on its shelf.
func _floor() -> Array:
	var state := _state()
	if not state.get("floor") is Array: state["floor"] = []
	return state.floor


## Once a second: find the library (built when Ponyville loads), roll the day, keep the favour, the
## books and Twilight in step. In VR, a held book near a section is checked more often.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_wrong_wait = maxf(0.0, _wrong_wait - delta)
	_vr_check -= delta
	if _vr_check <= 0.0:
		_vr_check = 0.2
		_vr_check_books()
	_retry -= delta
	if _retry > 0.0: return
	_retry = 1.0
	# Nothing while the world is still being built under the loading cover (Mods.world_ready comes
	# early): the pantyhose mod crashed the exported game by reaching into the town then (2026-11-16).
	if _game.get_node_or_null("LoadingCover") != null: return
	if not _find_library(): return
	_roll_day()
	_start_if_due()
	_check_favour()
	_keep_floor()
	_reconcile_carried()
	_keep_twilight()


# --- the library ------------------------------------------------------------------------------------

func _find_library() -> bool:
	if is_instance_valid(_library) and _library.is_inside_tree():
		_keep_sections()
		return true
	_clear()
	# By its exact path only: no search through the town's tree.
	var found := _game.get_node_or_null(LIBRARY_PATH) as Node3D
	if found == null or not found.is_inside_tree(): return false
	for genre: String in ORDER:
		if found.get_node_or_null("CarvedBookshelf%02d" % int(GENRES[genre][2])) == null: return false
	_library = found
	for genre: String in ORDER: _build_section(genre)
	print("[twilight_library] the genre sections are set up in the Golden Oak Library")
	return true


## One genre's section: its sign, and the books standing in it (rebuilt whenever they change).
func _build_section(genre: String) -> void:
	var bay := _library.get_node("CarvedBookshelf%02d" % int(GENRES[genre][2])) as Node3D
	var root := Node3D.new()
	root.name = "TwilightSection_" + genre
	bay.add_child(root)
	var books := Node3D.new()
	books.name = "Books"
	root.add_child(books)
	_sections[genre] = {"bay": bay, "root": root, "books": books, "shown": [-1]}
	_add_sign(root, bay, genre)
	_clear_game_books(bay)
	_show_section(genre)


func _show_section(genre: String) -> void:
	var section: Dictionary = _sections.get(genre, {})
	if section.is_empty(): return
	var models: Array = _on_shelf(genre)
	if models == section.shown: return
	section.shown = models.duplicate()
	var holder := section.books as Node3D
	for child: Node in holder.get_children(): child.queue_free()
	var x := -SECTION_HALF + 0.02
	for model: String in models:
		var size := _size(model)
		var book := _book_node(model)
		if book == null: continue
		holder.add_child(book)
		book.position = Vector3(x + size.size.x * 0.5, SECTION_FLOOR, BOOK_FRONT - size.size.z * 0.5)
		x += size.size.x + 0.003


## The models in a section now: all of them, less those scattered and not yet put back.
func _on_shelf(genre: String) -> Array:
	if not _active(): return (_shelved().get(genre, []) as Array).duplicate()
	var models: Array = []
	for row: Array in _floor():
		if int(row[5]) == 2 and str(row[4]).begins_with(genre + "_"): models.append(str(row[4]))
	return models


## The game's own shelf books in the section are hidden (decorative instances shrunk away, empty or
## filled library slots switched off), and stay so: a stock batch rebuilt later is caught again.
func _clear_game_books(bay: Node3D) -> void:
	for child: Node in bay.get_children():
		if child is MultiMeshInstance3D and not child.has_meta(&"twilight_cleared"):
			var view := child as MultiMeshInstance3D
			view.set_meta(&"twilight_cleared", true)
			var mm := view.multimesh
			if mm == null: continue
			for i in mm.instance_count:
				var at := view.transform * mm.get_instance_transform(i).origin
				if _in_section(at): mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), mm.get_instance_transform(i).origin))
		elif child is Node3D and child.has_meta("shelf_floor") and not child.has_meta(&"twilight_cleared"):
			var slot := child as Node3D
			if absf(float(slot.get_meta("shelf_floor")) - SECTION_FLOOR) > 0.02 or absf(slot.position.x) > SECTION_HALF + 0.03: continue
			slot.set_meta(&"twilight_cleared", true)
			for group: String in ["shelf_slots", "shelf_books"]:
				if slot.is_in_group(group): slot.remove_from_group(group)
			if slot is CollisionObject3D: (slot as CollisionObject3D).collision_layer = 0
			slot.hide()


func _in_section(at: Vector3) -> bool:
	return absf(at.x) < SECTION_HALF + 0.03 and at.y > SECTION_FLOOR - 0.01 and at.y < SECTION_FLOOR + 0.40


## Every second: new stock batches cleared, sections showing what they hold.
func _keep_sections() -> void:
	for genre: String in _sections:
		var section: Dictionary = _sections[genre]
		if not is_instance_valid(section.bay): continue
		_clear_game_books(section.bay)
		_show_section(genre)


## A small dark-wood sign on the shelf's front edge, under the section: the genre's symbol (cut from
## the purple book's spine) and its name in gold.
func _add_sign(root: Node3D, bay: Node3D, genre: String) -> void:
	var edge := _shelf_edge(bay)
	var sign := Node3D.new()
	sign.name = "Sign"
	root.add_child(sign)
	sign.position = Vector3(0.0, edge.y - SIGN_SIZE.y * 0.5 - 0.004, edge.x + 0.006)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("5a3420")
	wood.roughness = 0.7
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color("e2b84f")
	gold.metallic = 0.6
	gold.roughness = 0.35
	_box(sign, Vector3(SIGN_SIZE.x, SIGN_SIZE.y, 0.012), 0.0, wood)
	_box(sign, Vector3(SIGN_SIZE.x - 0.012, SIGN_SIZE.y - 0.012, 0.002), 0.0055, gold)
	_box(sign, Vector3(SIGN_SIZE.x - 0.02, SIGN_SIZE.y - 0.02, 0.002), 0.0065, wood)
	var symbol := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (SIGN_SIZE.y - 0.026)
	symbol.mesh = quad
	var face := StandardMaterial3D.new()
	face.albedo_texture = load(MODELS % ("symbol_%s.res" % genre)) as Texture2D
	face.roughness = 0.6
	symbol.material_override = face
	symbol.position = Vector3(-SIGN_SIZE.x * 0.5 + 0.013 + quad.size.x * 0.5, 0.0, 0.0081)
	sign.add_child(symbol)
	var label := Label3D.new()
	label.text = str(GENRES[genre][0])
	label.font_size = 64
	label.pixel_size = 0.0004
	label.modulate = Color("f4cf5e")
	label.outline_modulate = Color("2a1608")
	label.outline_size = 10
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.shaded = true
	label.double_sided = false
	label.position = Vector3(0.018, 0.0, 0.0082)
	sign.add_child(label)


static func _box(parent: Node3D, size: Vector3, z: float, material: Material) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = material
	mesh.position.z = z
	parent.add_child(mesh)


## Where the eye-level shelf board's front edge is, in the bay's frame: (front z, top y). From the
## carved shelf mesh whose top is nearest SECTION_FLOOR; a fallback if none is found.
func _shelf_edge(bay: Node3D) -> Vector2:
	var best := Vector2(-0.30, SECTION_FLOOR)
	var nearest := 0.08
	for child: Node in bay.get_children():
		if not child is MeshInstance3D or not str(child.name).begins_with("AlcoveShelf"): continue
		var mesh := (child as MeshInstance3D).mesh
		if mesh == null: continue
		var box := (child as MeshInstance3D).transform * mesh.get_aabb()
		var top := box.position.y + box.size.y
		if absf(top - SECTION_FLOOR) < nearest:
			nearest = absf(top - SECTION_FLOOR)
			best = Vector2(box.position.z + box.size.z, top)
	return best


func _book_node(model: String) -> Node3D:
	if not _scenes.has(model): _scenes[model] = load(MODELS % ("book_%s.scn" % model))
	var scene := _scenes[model] as PackedScene
	if scene == null: return null
	var book: Node3D = scene.instantiate()
	for mesh: GeometryInstance3D in book.find_children("*", "GeometryInstance3D", true, false):
		mesh.visibility_range_end = 30.0
	return book


## A book's box in its own frame (origin bottom centre, X thickness, Y height, Z depth, spine +Z).
func _size(model: String) -> AABB:
	if _sizes.has(model): return _sizes[model]
	var box := AABB(Vector3(-0.02, 0, -0.1), Vector3(0.04, 0.28, 0.2))
	var book := _book_node(model)
	if book != null:
		var mi := book.find_children("*", "MeshInstance3D", true, false)
		if not mi.is_empty(): box = (mi[0] as MeshInstance3D).transform * (mi[0] as MeshInstance3D).mesh.get_aabb()
		book.free()
	_sizes[model] = box
	return box


# --- the scattered books ----------------------------------------------------------------------------

## A lying book's transform in the library's frame: on its side (thickness up, so its bottom edge
## points along -X), turned by `yaw`, its middle over the row's point.
func _lying(row: Array) -> Transform3D:
	var size := _size(str(row[4]))
	var flat := Basis(Vector3.BACK, PI * 0.5)       # book X (thickness) -> up, book Y (height) -> -X
	var basis := Basis(Vector3.UP, float(row[3])) * flat
	var middle := basis * Vector3(0.0, size.size.y * 0.5, 0.0)
	var at := Vector3(float(row[0]), float(row[1]) + size.size.x * 0.5, float(row[2]))
	return Transform3D(basis, at - Vector3(middle.x, 0.0, middle.z))


## The floor books shown as they are in the state; positions made the first time the library is here.
func _keep_floor() -> void:
	if not _active():
		if is_instance_valid(_floor_root): _floor_root.visible = false
		return
	var rows := _floor()
	if rows.size() != PER_GENRE * ORDER.size():
		_scatter()
		rows = _floor()
		if rows.is_empty(): return
	if not is_instance_valid(_floor_root):
		_move_off_furniture()
		_floor_root = Node3D.new()
		_floor_root.name = "TwilightFloorBooks"
		_library.add_child(_floor_root)
		_floor_nodes = {}
		_floor_points = {}
	_floor_root.visible = true
	for index in rows.size():
		var row: Array = rows[index]
		var node: Node3D = _floor_nodes.get(index)
		if int(row[5]) == 0:
			if node == null:
				node = _book_node(str(row[4]))
				if node == null: continue
				node.name = "FloorBook_%d" % index
				_floor_root.add_child(node)
				node.transform = _lying(row)
				_floor_nodes[index] = node
				_floor_points[index] = _library.to_global(Vector3(float(row[0]), float(row[1]) + _size(str(row[4])).size.x, float(row[2])))
		elif node != null:
			node.queue_free()
			_floor_nodes.erase(index)
			_floor_points.erase(index)


## Fifty books thrown about: every book from the sections, each set down where a ray from above
## meets something low and flat inside the room (floor, rug, reading table), apart from the others.
func _scatter() -> void:
	var space := _library.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("twilight_library:%s" % str(_state().get("ask_id", _today())))
	var stairs: Array = _library.get_meta("stair_path", [])
	var models: Array = []
	for genre: String in ORDER: models.append_array(_shelved().get(genre, []))
	var rows: Array = []
	var placed: Array[Vector3] = []
	var tries := 0
	while rows.size() < models.size() and tries < 4000:
		tries += 1
		var angle := rng.randf() * TAU
		var radius := sqrt(rng.randf()) * SCATTER_RADIUS
		var at: Variant = _spot(space, Vector3(cos(angle) * radius, 0.0, sin(angle) * radius), stairs, placed)
		if at == null: continue
		placed.append(at)
		rows.append([snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001), snappedf(rng.randf() * TAU, 0.01), str(models[rows.size()]), 0])
	if rows.size() < models.size():
		push_warning("[twilight_library] only found room for %d books" % rows.size())
		var stacked := 0.0
		for i in range(rows.size(), models.size()):
			# The rest in a neat stack beside the reading table.
			rows.append([0.9, stacked, -0.4, 0.0, str(models[i]), 0])
			stacked += _size(str(models[i])).size.x
	_state()["floor"] = rows
	Mods.save_changed()
	print("[twilight_library] %d books scattered (%d tries)" % [rows.size(), tries])


## Where a book can lie at `local` (library frame, y ignored): the point a ray from above meets, or
## null when that is not a good spot: too close to the stairs, door, cushions or another book, not
## low and flat, or on something Anon can use (a bed or seat would take his click: user 2026-11-16,
## books on the bed could not be picked up, pressing E lay him down on it).
func _spot(space: PhysicsDirectSpaceState3D, local: Vector3, stairs: Array, placed: Array[Vector3]) -> Variant:
	if not _clear_of(local, stairs, placed): return null
	var from := _library.to_global(local + Vector3.UP * 1.4)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, _library.to_global(local + Vector3.DOWN * 0.3), 1))
	if hit.is_empty() or _usable(hit.collider): return null
	var normal: Vector3 = _library.global_basis.inverse() * (hit.normal as Vector3)
	var at := _library.to_local(hit.position as Vector3)
	if normal.y < 0.92 or at.y > 0.8 or at.y < -0.2: return null
	if not _flat_around(space, local, at.y): return null
	return at


## The whole book lies flat there: rays a book's length around the spot meet the same height (not a
## cushion's side, the table's edge or a step) and nothing Anon can use, so no book pokes into
## anything or hangs over a bed's edge.
func _flat_around(space: PhysicsDirectSpaceState3D, local: Vector3, height: float) -> bool:
	for offset: Vector3 in [Vector3(0.17, 0, 0.17), Vector3(-0.17, 0, 0.17), Vector3(0.17, 0, -0.17), Vector3(-0.17, 0, -0.17)]:
		var at := local + offset
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(_library.to_global(at + Vector3.UP * 1.4), _library.to_global(at + Vector3.DOWN * 0.3), 1))
		if hit.is_empty() or _usable(hit.collider) or absf(_library.to_local(hit.position as Vector3).y - height) > 0.03: return false
	return true


const USABLE_WORDS := ["bed", "seat", "cushion", "basket", "sofa", "chair", "stool", "bench"]

## Whether `collider` is part of something Anon can use with a click (a bed, a seat, a cushion,
## Spike's basket...): it or a parent up to the library carries a bed or seat mark or such a name.
func _usable(collider: Variant) -> bool:
	var node := collider as Node
	while node != null and node != _library:
		if node.has_meta("bed_size") or node.has_meta("seat") or node.has_meta("side_local"): return true
		var name := str(node.name).to_lower()
		for word: String in USABLE_WORDS:
			if word in name: return true
		node = node.get_parent()
	return false


## Books of a favour scattered before beds and seats were kept clear (0.1.0) move to a good spot,
## once a load: those on something usable, or with nothing under them now.
func _move_off_furniture() -> void:
	var rows := _floor()
	if rows.is_empty(): return
	var space := _library.get_world_3d().direct_space_state
	var stairs: Array = _library.get_meta("stair_path", [])
	var placed: Array[Vector3] = []
	var bad: Array[int] = []
	for index in rows.size():
		var row: Array = rows[index]
		var at := Vector3(float(row[0]), float(row[1]), float(row[2]))
		if int(row[5]) != 0:
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(_library.to_global(at + Vector3.UP * 0.3), _library.to_global(at + Vector3.DOWN * 0.3), 1))
		if hit.is_empty() or _usable(hit.collider): bad.append(index)
		else: placed.append(at)
	if bad.is_empty(): return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("twilight_library:move:%s" % str(_state().get("ask_id", "")))
	var moved := 0
	for index in bad:
		for attempt in 600:
			var angle := rng.randf() * TAU
			var radius := sqrt(rng.randf()) * SCATTER_RADIUS
			var at: Variant = _spot(space, Vector3(cos(angle) * radius, 0.0, sin(angle) * radius), stairs, placed)
			if at == null: continue
			placed.append(at)
			rows[index][0] = snappedf((at as Vector3).x, 0.001)
			rows[index][1] = snappedf((at as Vector3).y, 0.001)
			rows[index][2] = snappedf((at as Vector3).z, 0.001)
			moved += 1
			break
	Mods.save_changed()
	print("[twilight_library] moved %d of %d books off beds and seats" % [moved, bad.size()])


func _clear_of(local: Vector3, stairs: Array, placed: Array[Vector3]) -> bool:
	var flat := Vector2(local.x, local.z)
	for spot: Array in KEEP_CLEAR:
		if flat.distance_to(Vector2((spot[0] as Vector3).x, (spot[0] as Vector3).z)) < float(spot[1]): return false
	if flat.distance_to(Vector2(WAIT_AT.x, WAIT_AT.z)) < 0.8: return false
	for point: Variant in stairs:
		var p := point as Vector3
		if p.y < 3.3 and flat.distance_to(Vector2(p.x, p.z)) < 1.0: return false
	for other: Vector3 in placed:
		if flat.distance_to(Vector2(other.x, other.z)) < SCATTER_GAP: return false
	return true


## Books Anon took but no longer has (set down somewhere and lost, or gone from the briefcase) go
## back where they lay; book items he has while no favour runs are taken from him.
func _reconcile_carried() -> void:
	if not is_instance_valid(inventory): return
	var owned := _owned_books()
	if not _active():
		for id: String in owned: _take_away(id)
		return
	var wanted := {}
	var rows := _floor()
	for index in rows.size():
		if int(rows[index][5]) != 1: continue
		var id := _item(str(rows[index][4]))
		wanted[id] = int(wanted.get(id, 0)) + 1
		if int(wanted[id]) > int(owned.get(id, 0)):
			rows[index][5] = 0
			Mods.save_changed()
			print("[twilight_library] a carried book went missing; it is back where it lay")


## {item id: how many} of the mod's books Anon has: briefcase units and loose ones (in a hand or set down).
func _owned_books() -> Dictionary:
	var out := {}
	var store: Variant = inventory.get("inventory")
	if store == null: return out
	for slot: Variant in store.get("slots"):
		if slot is Dictionary and not (slot as Dictionary).is_empty():
			var id := ITEM_CATALOG.canonical(str(slot.get("id", "")))
			if id.begins_with(ITEM_PREFIX): out[id] = int(out.get(id, 0)) + int(slot.get("count", 0))
	for loan: Variant in (store.get("loans") as Dictionary).values():
		if not loan is Dictionary or bool((loan as Dictionary).get("equipped", false)): continue
		var id := ITEM_CATALOG.canonical(str(loan.get("id", "")))
		if id.begins_with(ITEM_PREFIX): out[id] = int(out.get(id, 0)) + 1
	return out


func _take_away(id: String) -> void:
	var store: Variant = inventory.get("inventory")
	if store != null: store.call("discard", id)
	for side: String in ["desktop", "left", "right"]:
		var item := _held_item(side)
		if item != null and ITEM_CATALOG.canonical(str(item.get_meta("item_id", ""))) == id: _consume_held(side, item)


func _item(model: String) -> String:
	return ITEM % [model.get_slice("_", 0), model.get_slice("_", 1)]


## "food:twilight-book-magic-blue" -> "magic_blue"; "" for anything else.
func _model_of(id: String) -> String:
	var canonical := ITEM_CATALOG.canonical(id)
	if not canonical.begins_with(ITEM_PREFIX): return ""
	return canonical.trim_prefix(ITEM_PREFIX).replace("-", "_")


# --- the day's roll and the favour --------------------------------------------------------------------

## Once a day, from ASK_HOUR: does Twilight ask today?
func _roll_day() -> void:
	var today := _today()
	if int(_state().get("rolled_day", -1)) == today or _hours() < ASK_HOUR: return
	_state()["rolled_day"] = today
	var since := today - int(_state().get("last_ask", -1000))
	if not _active() and since >= COOLDOWN_DAYS and _friends_with_anon(TWILIGHT) and randf() < ASK_CHANCE:
		_state()["due_day"] = today
		print("[twilight_library] Twilight asks today (day %d)" % today)
	Mods.save_changed()


## Starts the favour once it is in the notebook. She may already have another favour open; then it
## waits, but only for today.
func _start_if_due() -> void:
	if not _state().has("due_day"): return
	if int(_state().due_day) != _today():
		_state().erase("due_day")
		Mods.save_changed()
		return
	if _active(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var made := _ask_twilight(asks)
	if bool(made.get("ok", false)): _begin(str(made.id))


## Her favour (source "letter": the game then sends no note of its own) and her letter.
func _ask_twilight(asks: Node) -> Dictionary:
	var made: Dictionary = asks.create(TWILIGHT, FAVOUR, "thanks", FAVOUR_WHY, "letter", FAVOUR_HOURS)
	if bool(made.get("ok", false)): _send_letter()
	return made


## Her note goes into the post due now: Derpy drops it in Anon's mailbox, or swoops in and hands it
## to him while he has no home (world/letters/courier/letter_courier.gd).
func _send_letter() -> void:
	var post := LETTER_POST.find(get_tree())
	if post == null:
		push_warning("[twilight_library] no letter post; Twilight's letter was not sent")
		return
	var now := float(post.call("_now"))
	var id := LETTER_STORE.create(post.call("_context"), {"kind": "note", "from": TWILIGHT, "to": "player", "stationery": "plain",
		"status": "scheduled", "text": LETTER_TEXT, "written_at": now, "due_at": now, "gist": "asking him to come by the library and lend a hand", "ai": "fallback"})
	if id.is_empty(): return
	var context: Variant = post.call("_context")
	if context != null and (context as Node).has_method("record"):
		(context as Node).call("record", "letter_to_anon", "You wrote Anon a short note asking him to come by the library and lend you a hand.",
			[TWILIGHT], [TWILIGHT, "player"], "note:" + id)
	var courier: Variant = post.call("_courier")
	if courier != null: (courier as Node).call("schedule_drop", id, now)
	print("[twilight_library] Twilight sent Anon a letter (%s)" % id)


## The favour starts: every book comes off its shelf and lies somewhere on the ground floor.
func _begin(ask_id: String) -> void:
	var state := _state()
	state.erase("due_day")
	state["active"] = true
	state["ask_id"] = ask_id
	state["last_ask"] = _today()
	state["floor"] = []
	Mods.save_changed()
	if is_instance_valid(_library):
		_keep_floor()
		_keep_sections()
	print("[twilight_library] the books are all over the floor; favour ", ask_id)


## The favour gone from the notebook without Anon finishing (expired, cancelled): Twilight puts the
## rest back herself.
func _check_favour() -> void:
	if not _active(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var id := str(_state().get("ask_id", ""))
	for row: Dictionary in asks.open_rows():
		if str(row.id) == id: return
	_end()
	print("[twilight_library] the favour closed without Anon finishing; Twilight shelves the rest")


func _end() -> void:
	var state := _state()
	state["active"] = false
	state.erase("ask_id")
	state["floor"] = []
	Mods.save_changed()
	if is_instance_valid(_floor_root): _floor_root.queue_free()
	_floor_root = null
	_floor_nodes = {}
	_floor_points = {}
	if is_instance_valid(_library): _keep_sections()


## All fifty are back: the favour is done (for her thanks, no automatic payment) and Twilight hears
## it and offers to pay him.
func _done() -> void:
	var asks := ASKS.of(get_tree())
	var id := str(_state().get("ask_id", ""))
	_end()
	_release_in = RELEASE_AFTER
	if asks != null and not id.is_empty():
		var closed: Dictionary = asks._close(id, "done")
		if not closed.is_empty(): closed["outcome"] = "Anon put all fifty books back on their genre shelves."
		var impressions: Variant = asks.context.get("impressions") if is_instance_valid(asks.context) else null
		if is_instance_valid(impressions): impressions.commit(TWILIGHT, {"friendship": 2}, "ask:" + id)
		if is_instance_valid(asks.facts):
			asks.facts.add("ask_done", {"actor": "player", "target": TWILIGHT, "ref": id},
				"Anon sorted the scattered books back onto the Golden Oak Library's shelves.", [TWILIGHT, "player"])
	_offer_pay(asks)
	print("[twilight_library] Anon put every book back")


func _offer_pay(asks: Node) -> void:
	var director: Variant = _game.get("director")
	if not is_instance_valid(director) or not (director as Node).has_method("told_paid"): return
	var purse := LEDGER.purse(asks.context, TWILIGHT) if asks != null and is_instance_valid(asks.context) else OFFER_BITS
	var offer := mini(OFFER_BITS, purse)
	var note := "Anon just put all fifty books back on their genre shelves, the favour you asked him."
	if offer > 0:
		note += (" Thank him and offer him %d bits for his help. Only hand them over with [pay_player: %d]" +
			" if he accepts; if he turns the money down, respect that and do not pay him.") % [offer, offer]
	else:
		note += " Thank him warmly; your purse is empty, so you cannot pay him today."
	(director as Node).call("told_paid", TWILIGHT, note)


## Anon picks up the floor book `index` into `side`'s hand.
func _pick(index: int, side: String) -> bool:
	var rows := _floor()
	if index < 0 or index >= rows.size() or int(rows[index][5]) != 0: return false
	var where := HAND_OVER.give_to_anon(inventory, _item(str(rows[index][4])), side)
	if where.is_empty(): return false
	rows[index][5] = 1
	Mods.save_changed()
	_keep_floor()
	if inventory.has_method("_haptic"): inventory.call("_haptic", side)
	return true


## The held book goes on `genre`'s shelf: true when it did (the right genre); a wrong one is refused
## and Twilight puts Anon right.
func _shelve(genre: String, side: String, item: Node) -> bool:
	var model := _model_of(str(item.get_meta("item_id", "")))
	if model.is_empty(): return false
	var book_genre := model.get_slice("_", 0)
	if book_genre != genre:
		_wrong(book_genre, genre)
		return false
	var rows := _floor()
	var index := -1
	for i in rows.size():
		if int(rows[i][5]) == 1 and str(rows[i][4]) == model: index = i; break
	if index < 0 or not _consume_held(side, item): return false
	rows[index][5] = 2
	Mods.save_changed()
	_show_section(genre)
	if inventory.has_method("_haptic"): inventory.call("_haptic", side)
	var back := rows.filter(func(row: Array) -> bool: return int(row[5]) == 2).size()
	print("[twilight_library] %s book back on its shelf (%d/%d)" % [GENRES[genre][0], back, rows.size()])
	if back >= rows.size():
		var shelves := {}
		for g: String in ORDER: shelves[g] = []
		for row: Array in rows: (shelves[str(row[4]).get_slice("_", 0)] as Array).append(str(row[4]))
		_state()["shelves"] = shelves
		_done()
	return true


func _wrong(book_genre: String, shelf_genre: String) -> void:
	if _wrong_wait > 0.0: return
	_wrong_wait = WRONG_EVERY
	print("[twilight_library] %s book offered to the %s shelf: refused" % [GENRES[book_genre][0], GENRES[shelf_genre][0]])
	var director: Node = _game.get("director") as Node if is_instance_valid(_game) else null
	if director == null or not director.has_method("queue_generated_intent"): return
	var book: Array = GENRES[book_genre]
	var shelf: Array = GENRES[shelf_genre]
	var purpose := WRONG_CUE % [book[0], book[1], shelf[0], book[0], book[1]]
	var key := "twilight_library:wrong:%s:%d" % [str(_state().get("ask_id", "")), Time.get_ticks_msec()]
	director.call("queue_generated_intent", TWILIGHT, purpose, key, func() -> bool: return _active(), Callable(), true)


# --- Twilight waits in her library ------------------------------------------------------------------

func _keep_twilight() -> void:
	if _release_in > 0.0: _release_in -= 1.0
	var wanted := _active() or _release_in > 0.0
	if not wanted:
		if _state().has("held") or _state().has("paused"): _release_twilight()
		return
	if _active(): _state()["held"] = str(_state().get("ask_id", ""))
	var key := ENCOUNTER % str(_state().get("held", ""))
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters):
		var story := {
			"title": "sorting the scattered books", "place": "the Golden Oak Library",
			"participants": [TWILIGHT], "movers": {TWILIGHT: [OWNER]}, "hold": true,
			"knows": {TWILIGHT: [ENCOUNTER_KNOWS]},
			"commitment": {TWILIGHT: "Stay in the library until Anon has put all the books back."},
			"allowed": "You stay in the library until the books are all back. If Anon asks you to go somewhere, follow or sit, that waits until the books are sorted.",
			"beats": []}
		if not bool((encounters as Node).call("active", key)):
			if _active(): (encounters as Node).call("begin", key, story)
		else:
			var row: Variant = ((encounters as Node).call("_store") as Dictionary).get(key)
			if row is Dictionary and (row as Dictionary).get("knows") != story.knows:
				for field: String in ["knows", "commitment", "allowed"]: (row as Dictionary)[field] = story[field]
				(encounters as Node).call("_changed")
	var spot := _library.to_global(WAIT_AT)
	var actor := _twilight()
	if actor != null:
		_lift_essence_pause()
		_walk_to_spot(actor, spot)
	elif _active():
		_park_essence(spot)


func _twilight() -> Node3D:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population): return null
	var live: Variant = (population as Node).get("live")
	var row: Variant = (live as Dictionary).get(TWILIGHT) if live is Dictionary else null
	var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
	return actor as Node3D if is_instance_valid(actor) and actor is Node3D and (actor as Node3D).is_inside_tree() else null


func _walk_to_spot(actor: Node3D, spot: Vector3) -> void:
	actor.set_meta("event_placed", true)
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return
	var owner_now := str(nav.get("command_owner"))
	# Someone else steering her right now (a conversation turning her to Anon): leave it be.
	if not owner_now.is_empty() and not owner_now.begins_with(OWNER) and not owner_now.begins_with("ai:"): return
	if not owner_now.begins_with(OWNER):
		nav.call("stay")
		nav.set("command_owner", OWNER + TWILIGHT)
		nav.set("wander_enabled", false)
	var away := Vector2(actor.global_position.x - spot.x, actor.global_position.z - spot.z).length()
	if away > 1.2:
		if not bool(nav.get("_has_target")): nav.call("go_to", spot, 0)   # Gait.TROT
		nav.set("face_point", Vector3.INF)
	else:
		if bool(nav.get("_has_target")): nav.call("stay")
		nav.set("face_point", _library.to_global(LOOK_AT))


func _park_essence(spot: Vector3) -> void:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population) or not ESSENCE.unloaded(population, TWILIGHT): return
	var resident := ESSENCE.record(population, TWILIGHT)
	if resident.is_empty(): return
	var core: RefCounted = ESSENCE.core(population)
	if not _state().has("paused"):
		ESSENCE.leave_outing(population, TWILIGHT, WAIT_REASON)
		if core != null and not bool(resident.get("paused", false)):
			core.pause_resident(TWILIGHT, true, WAIT_REASON)
			_state()["paused"] = true
			Mods.save_changed()
	resident.position = LIFE_CORE.vector(spot)
	resident.last_reason = WAIT_REASON


func _lift_essence_pause() -> void:
	if not _state().has("paused"): return
	_state().erase("paused")
	Mods.save_changed()
	var core: RefCounted = ESSENCE.core(_game.get("population"))
	if core != null: core.pause_resident(TWILIGHT, false)


func _release_twilight() -> void:
	_release_in = -1.0
	var held := str(_state().get("held", ""))
	_state().erase("held")
	Mods.save_changed()
	_lift_essence_pause()
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters) and not held.is_empty(): (encounters as Node).call("complete", ENCOUNTER % held)
	var actor := _twilight()
	if actor == null: return
	if actor.has_meta("event_placed"): actor.remove_meta("event_placed")
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null and str(nav.get("command_owner")).begins_with(OWNER):
		nav.set("face_point", Vector3.INF)
		nav.call("stay")
		nav.set("command_owner", "")
		nav.set("wander_enabled", true)
	print("[twilight_library] Twilight goes back to her day")


# --- hands ------------------------------------------------------------------------------------------

func _held_item(side: String) -> Node:
	if not is_instance_valid(inventory): return null
	var held: Variant = inventory.get("held")
	if not held is Dictionary or not (held as Dictionary).has(side): return null
	var item: Variant = held[side]
	return item as Node if is_instance_valid(item) else null


## The book in that hand ("<genre>_<colour>"), or "".
func _held_book(side: String) -> String:
	var item := _held_item(side)
	return _model_of(str(item.get_meta("item_id", ""))) if item != null else ""


## The held item leaves Anon's hand for good (the same steps as a gift in hand_feeding.gd).
func _consume_held(side: String, item: Node) -> bool:
	var token := str(item.get_meta("token", ""))
	var store: Variant = inventory.get("inventory")
	if store == null or not (store.get("loans") as Dictionary).has(token) or not bool(store.call("consume", token)): return false
	var held: Dictionary = inventory.get("held")
	held.erase(side)
	(inventory.get("loose") as Dictionary).erase(token)
	(inventory.get("_track") as Dictionary).erase(side)
	inventory.call("_claim", side, false)
	item.queue_free()
	inventory.call("_refresh_holding")
	return true


func _section_point(genre: String) -> Vector3:
	var section: Dictionary = _sections.get(genre, {})
	if section.is_empty() or not is_instance_valid(section.bay): return Vector3.INF
	return (section.bay as Node3D).to_global(Vector3(0.0, SECTION_FLOOR + 0.15, BOOK_FRONT - 0.08))


## VR: a held book brought into a section goes on it (a wrong one is refused, and Twilight told).
func _vr_check_books() -> void:
	if not _active() or not _available() or bool(inventory.get("_desktop")) or not is_instance_valid(_library): return
	for side: String in ["left", "right"]:
		if _held_book(side).is_empty(): continue
		var item := _held_item(side) as Node3D
		var genre := _nearest_section(item.global_position, VR_SHELF_REACH)
		if not genre.is_empty() and _shelve(genre, side, item): return


func _nearest_section(at: Vector3, reach: float) -> String:
	var best := ""
	var best_distance := reach
	for genre: String in _sections:
		var distance := at.distance_to(_section_point(genre))
		if distance < best_distance:
			best = genre
			best_distance = distance
	return best


func _nearest_book(at: Vector3, reach: float) -> int:
	var best := -1
	var best_distance := reach
	for index: int in _floor_points:
		var distance := at.distance_to(_floor_points[index])
		if distance < best_distance:
			best = index
			best_distance = distance
	return best


# --- desktop: look and click or press E -----------------------------------------------------------

func _available() -> bool:
	if not is_instance_valid(inventory): return false
	if _debug_press: return true
	var body: Variant = inventory.get("player_body")
	if not is_instance_valid(body) or bool((body as Node).get("controls_locked")): return false
	if inventory.has_method("_quick_blocked") and bool(inventory.call("_quick_blocked")): return false
	return true


## How far off the look line `point` is, or INF when it is out of reach or behind.
func _aim_miss(point: Vector3, reach: float) -> float:
	var camera: Camera3D = inventory.get("camera") as Camera3D
	if camera == null or not point.is_finite(): return INF
	var forward := -camera.global_basis.z
	var to := point - camera.global_position
	var along := to.dot(forward)
	if along <= 0.0 or to.length() > reach: return INF
	return (to - forward * along).length()


## {"do": "pick", "book": index} / {"do": "shelve" or "wrong", "genre": genre} or {}.
func _desktop_action() -> Dictionary:
	if not _active() or not _available() or not bool(inventory.get("_desktop")) or not is_instance_valid(_library): return {}
	var held := _held_book("desktop")
	if not held.is_empty():
		var best := ""
		var best_miss := SHELF_AIM
		for genre: String in _sections:
			var miss := _aim_miss(_section_point(genre), SHELF_REACH)
			if miss < best_miss:
				best = genre
				best_miss = miss
		if best.is_empty(): return {}
		return {"do": "shelve" if held.get_slice("_", 0) == best else "wrong", "genre": best}
	if _held_item("desktop") != null: return {}
	var index := -1
	var best_miss := BOOK_AIM
	for i: int in _floor_points:
		var miss := _aim_miss(_floor_points[i], BOOK_REACH)
		if miss < best_miss:
			index = i
			best_miss = miss
	return {"do": "pick", "book": index} if index >= 0 else {}


func interaction_hint() -> Dictionary:
	if not is_instance_valid(inventory) or not bool(inventory.get("_desktop")): return {}
	var action := _desktop_action()
	match str(action.get("do", "")):
		"pick":
			var index := int(action.book)
			var genre := str(_floor()[index][4]).get_slice("_", 0)
			return {"target": _floor_nodes.get(index), "point": _floor_points[index], "text": "Click / E · Pick up the %s book" % GENRES[genre][0], "outline": null}
		"shelve":
			return {"target": _sections[action.genre].root, "point": _section_point(action.genre), "text": "Click / E · Put it on the %s shelf" % GENRES[action.genre][0], "outline": null}
		"wrong":
			var held := _held_book("desktop").get_slice("_", 0)
			return {"target": _sections[action.genre].root, "point": _section_point(action.genre),
				"text": "The %s shelf (%s) · this book has a %s" % [GENRES[action.genre][0], GENRES[action.genre][1], GENRES[held][1]], "outline": null}
	return {}


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	pressed = pressed or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E)
	if pressed and press(): get_viewport().set_input_as_handled()


## What a desktop click / E does here. True when it did something.
## (Public so the playtest bridge can press it headless, where the mouse is never captured.)
func press() -> bool:
	var action := _desktop_action()
	match str(action.get("do", "")):
		"pick": return _pick(int(action.book), "desktop")
		"shelve":
			var item := _held_item("desktop")
			return item != null and _shelve(str(action.genre), "desktop", item)
		"wrong":
			var item := _held_item("desktop")
			if item != null: _shelve(str(action.genre), "desktop", item)
			return true
	return false


# --- VR: reach for a book and squeeze the grip ------------------------------------------------------

func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if not _active() or not _available() or bool(inventory.get("_desktop")) or _held_item(side) != null: return {}
	if not bool(sample.get("active", false)): return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var from: Vector3 = sample.get("grip_position", pose.origin)
	if not from.is_finite(): return {}
	var index := _nearest_book(from, VR_BOOK_REACH)
	if index < 0: return {}
	var genre := str(_floor()[index][4]).get_slice("_", 0)
	return {"target": _floor_nodes.get(index), "point": _floor_points[index], "distance": from.distance_to(_floor_points[index]),
		"text": side.capitalize() + " grip · Pick up the %s book" % GENRES[genre][0], "book": index}


func grab_take(side: String, offer: Dictionary, _sample: Dictionary) -> bool:
	return _pick(int(offer.get("book", -1)), side)


# --- testing ----------------------------------------------------------------------------------------

## Testing: Ctrl+Shift+O (Golden Oak; L is the mailbox mod's) makes Twilight ask now, whatever the roll or cooldown. Only while the
## game's developer tools are on (editor runs, or Settings > Updates pressed five times).
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	var key := event as InputEventKey
	if key.physical_keycode != KEY_O or not key.ctrl_pressed or not key.shift_pressed: return
	if not DEV.enabled(): return
	print("[twilight_library] ", debug_ask())
	get_viewport().set_input_as_handled()


## Twilight asks now and says what happened (also for the playtest bridge `call`).
func debug_ask() -> String:
	if not is_instance_valid(_library): return "The library is not found yet."
	if _active(): return "Twilight already asked."
	var asks := ASKS.of(get_tree())
	if asks == null: return "Favours are not ready yet."
	var made := _ask_twilight(asks)
	if not bool(made.get("ok", false)): return "Twilight could not ask: " + str(made.get("error", "?"))
	_begin(str(made.id))
	return "Twilight sent Anon a letter; the books are on the floor."


## Where things are, for the playtest bridge.
func debug_where() -> Dictionary:
	var out := {"library": is_instance_valid(_library), "active": _active()}
	if not is_instance_valid(_library): return out
	out["library_at"] = _library.global_position
	var counts := [0, 0, 0]
	for row: Array in _floor(): counts[int(row[5])] += 1
	out["floor_carried_back"] = counts
	var sections := {}
	for genre: String in _sections: sections[genre] = {"point": _section_point(genre), "books": (_sections[genre].shown as Array).size()}
	out["sections"] = sections
	var books := {}
	for index: int in _floor_points: books[str(index)] = [_floor()[index][4], _floor_points[index]]
	out["floor_books"] = books
	var twilight := _twilight()
	out["twilight"] = twilight.global_position if twilight != null else "not loaded"
	return out


## Aims the desktop camera at a floor book or a section and presses, the way a desktop player
## would (for the playtest bridge): "pick <index>" or "shelf <genre>".
func debug_do(what: String) -> Dictionary:
	var camera: Camera3D = inventory.get("camera") as Camera3D
	var parts := what.split(" ")
	var point := Vector3.INF
	var from := Vector3.INF
	if parts[0] == "pick" and parts.size() > 1:
		point = _floor_points.get(int(parts[1]), Vector3.INF)
		if point.is_finite(): from = point + _library.global_basis * Vector3(0.0, 1.2, 0.5)
	elif parts[0] == "shelf" and parts.size() > 1 and _sections.has(parts[1]):
		point = _section_point(parts[1])
		from = (_sections[parts[1]].bay as Node3D).to_global(Vector3(0.0, SECTION_FLOOR + 0.4, 1.2))
	if not point.is_finite() or camera == null: return {"error": "nothing there"}
	camera.global_transform = Transform3D(Basis.looking_at(point - from), from)
	_debug_press = true
	var action := _desktop_action()
	var did := press()
	_debug_press = false
	var in_hand := _held_item("desktop")
	return {"action": action, "did": did, "held": str(in_hand.get_meta("item_id", "")) if in_hand != null else "", "counts": debug_where().get("floor_carried_back")}


## User 2026-11-17: she only asks Anon (and sends him a letter) once she is at least his Friend:
## level FRIEND_LEVEL on the game's friendship ladder (bond_ladder.gd: Stranger 0, Acquaintance 1,
## Friend 2, Good Friend 3, ...), read through pony_impressions.gd ladder_provider.
const FRIEND_LEVEL := 2


func _friends_with_anon(id: String) -> bool:
	var asks: Node = preload("res://world/mechanics/asks/asks.gd").of(get_tree())
	var context: Variant = asks.get("context") if asks != null else null
	var impressions: Variant = (context as Node).get("impressions") if is_instance_valid(context) else null
	var ladder: Variant = (impressions as Object).get("ladder_provider") if is_instance_valid(impressions) else null
	if not ladder is Callable or not (ladder as Callable).is_valid(): return false
	var rows: Variant = (ladder as Callable).call(id)
	var row: Variant = (rows as Dictionary).get("friendship") if rows is Dictionary else null
	return row is Dictionary and int((row as Dictionary).get("level", 0)) >= FRIEND_LEVEL
