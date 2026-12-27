extends RefCounted
## Books on house bookshelves (dev 2026-09-26: "theres NO BOOKS on it"). Each shelf gets a row of
## slots across every shelf. Real books from the player's library can be taken or placed
## (group "shelf_books"; E on desktop, grip in VR) and read. A taken book stays taken
## (book_library.gd mark_taken), so shelves do not refill on the next load.
##
## Works in the bookcase's own frame, in metres: origin at the bottom centre of its front-facing
## box, +Z out of the shelves. The shelf levels come from the kit ("shelves" in interior_kit.json).

const AIM := preload("res://world/books/shelf_aim.gd")
const LIBRARY := preload("res://world/books/book_library.gd")
const BOOK := preload("res://world/books/book_item.gd")
const DISPLAY := preload("res://world/books/display_book.gd")

# Old worlds generated a few named positions among filler books. Consume
# exactly the old dye draws so the location keys remain byte-for-byte stable.
static func _legacy_dye(rng: RandomNumberGenerator, palette: Dictionary) -> void:
	rng.randi_range(0,15)
	if palette.has("fabric") and rng.randf() < .3: rng.randf_range(.1,.35)
	rng.randf_range(-.08,.12)

## Adds the books under `anchor` (a Node3D in bookcase metres). `spec` is the kit's shelf entry,
## `density` the house style's liking for books, `palette` the house fabric palette.
static func fill(anchor: Node3D, spec: Dictionary, rng: RandomNumberGenerator, key_prefix: String, density := 1.0, palette := {}) -> int:
	var x0: float = spec.x[0]
	var x1: float = spec.x[1]
	var front: float = spec.front
	var real := 0
	var library: Array = LIBRARY.books()
	if library.is_empty(): return 0
	var old_count := LIBRARY.original_count()
	if old_count == 0: old_count = library.size()
	var expanded := LIBRARY.expanded()
	var bay := int(key_prefix.get_slice(":",2)) if key_prefix.begins_with("golden_oak:carved_shelf:") else -1
	if expanded and bay >= 0: _index_cases(library)
	var scrolls := LIBRARY.scrolls()
	var levels: Array = spec.levels
	anchor.add_to_group("book_shelves")
	anchor.set_meta("book_width", Vector2(x0, x1))
	var shelf_height := 0.0
	for level: Array in levels: shelf_height = maxf(shelf_height, float(level[0]) + float(level[1]))
	anchor.set_meta("shelf_radius", Vector3(maxf(absf(x0), absf(x1)), shelf_height, absf(front) + BOOK.SIZE.x).length())
	var legacy_levels := int(spec.get("legacy_levels",levels.size()))
	for level_index in legacy_levels:
		var level: Array = levels[level_index]
		var floor_y: float = level[0]
		var clear: float = level[1]
		if rng.randf() > clampf(0.55 + 0.35 * density, 0.2, 1.0): continue   # an empty shelf now and then
		var x := x0 + rng.randf_range(0.0, 0.06)
		var end := x1 - rng.randf_range(0.0, 0.25 / maxf(density, 0.4))
		var real_here := 0
		while x < end - 0.02:
			var roll := rng.randf()
			if roll < 0.08 and end - x > 0.26:
				for n in rng.randi_range(2, 4):
					rng.randf_range(.17,.24)
					rng.randf_range(.13,.17)
					rng.randf_range(.025,.04)
					rng.randf_range(-.12,.12)
					_legacy_dye(rng,palette)
				x += .27
				continue

			# A readable library book, standing among the others (not on the low top shelf).
			if library.size() > 0 and clear > 0.24 and real_here < 2 and roll < 0.14 * density and end - x > BOOK.SIZE.y + 0.01:
				var book: Dictionary = library[rng.randi_range(0, old_count - 1)]
				var key := "%s:%d:%d" % [key_prefix, level_index, int(x * 100)]
				_real_book(anchor, book, Vector3(x + BOOK.SIZE.y * 0.5, floor_y, front), key, clear)
				if not LIBRARY.taken(key): real += 1
				# Reserve taken slots too: borrowing must not change the seeded layout.
				real_here += 1
				x += BOOK.SIZE.y + 0.004
				continue
			var height := minf(rng.randf_range(0.17, 0.28), clear - 0.015)
			rng.randf_range(0.12, 0.18)
			var thick := rng.randf_range(0.018, 0.05)
			var lean := 0.0
			if roll > 0.93 and x > x0 + 0.1:
				lean = rng.randf_range(0.18, 0.32)       # leaning against its neighbour
			rng.randf_range(0.0, 0.02)
			if lean > 0.0: x += sin(lean) * height
			_legacy_dye(rng,palette)

			x += thick + rng.randf_range(0.0, 0.004)
			if lean > 0.0: break
	# Keep the old seeded readable-book positions/keys so existing loans stay taken.
	# Fill the remaining width with stable slots; no decorative book occupies a usable slot.
	for level_index in levels.size():
		var level: Array = levels[level_index]
		if float(level[1]) < .10: continue
		var floor_y: float = level[0]
		var clear: float = level[1]
		var added := 0
		var x: float = x0 + BOOK.SIZE.y * .5
		var old_stock := clampi(roundi(4.0 * density), 3, 8) if level_index < legacy_levels else 0
		var stock := int(spec.get("stock",old_stock))
		# Personal shelves get a mix without moving a single older slot.
		# The eight carved cases retain their complete genre and scroll index.
		var mix_seed := hash(LIBRARY.world_key + "|" + key_prefix + ":" + str(level_index))
		var roll_at := posmod(mix_seed, stock) if stock > 1 and bay < 0 and not scrolls.is_empty() else -1
		var selection := RandomNumberGenerator.new()
		selection.seed = hash("%s:editions:%d" % [key_prefix,level_index])
		var extra := _editions(selection,library.size(),maxi(0,stock-old_stock),
				(level_index*7+old_stock-1)%library.size() if old_stock else -1)
		while x <= x1 - BOOK.SIZE.y * .5:
			var occupied := false
			for child: Node in anchor.get_children():
				if child is Node3D and child.has_meta("shelf_floor") and is_equal_approx(float(child.get_meta("shelf_floor")), floor_y) and absf(child.position.x - x) < BOOK.SIZE.y + .004:
					occupied = true; break
			if not occupied:
				var book: Dictionary = {}
				var height := clear
				if added < stock:
					if expanded and bay >= 0:
						book = _case_book(bay,level_index,added)
					elif expanded:
						book = library[posmod(mix_seed + added * 137, library.size())]
					elif added < old_stock:
						book = library[(level_index * 7 + added) % library.size()]
					else:
						book = library[extra[added-old_stock]]
					if added >= old_stock:
						height = minf(clear,BOOK.SIZE.z + .025 - selection.randf_range(0.,.043))
				# The shelf address is independent of its new contents. Give
				# rolls only repeat positions beyond the primary fiction run.
				if added == roll_at:
					book = scrolls[posmod(hash("roll:" + str(mix_seed)), scrolls.size())]
				elif bay >= 0 and bay < 8 and not scrolls.is_empty() and level_index<5 and added>=15 and added<20:
					var index := _scroll_index(bay,level_index,added-15)
					if index<scrolls.size(): book = scrolls[index]
				var key := "%s:slot:%d:%d" % [key_prefix, level_index, roundi(x * 1000.0)]
				_real_book(anchor, book, Vector3(x, floor_y, front), key, height)
				if not str(anchor.get_child(-1).get_meta("item_id", "")).is_empty(): real += 1
				added += 1
			x += BOOK.SIZE.y + .008
	return real

## Four at a time, starting at eye height. The original twenty stay
## where they were. Add the fifth on each row only after all forty rows
## have four. A fifth row on some older cases has a shorter stock run.
const ROLL_ROWS := [2,1,3,0,4]

static func _scroll_index(bay: int, level: int, offset: int) -> int:
	var row := ROLL_ROWS.find(level)*8 + bay
	return row*4 + offset if offset<4 else 160 + row

## The eight carved cases have five rows apiece. Deal a complete catalogue
## before any row's extra copies. Each case gets a contiguous run by subject
## and title. The opposite case supplies second copies. Original RNG slots,
## empty gaps, recorded returns and loan keys keep their previous meanings.
static var _revision := -1
static var _ordered: Array = []
const SECTIONS := ["adventure","wild-sad","human-adventure","wild-slice","wild-scifi-mystery","wild-comedy","mare-human-romance"]

static func _index_cases(library: Array) -> void:
	if _revision == LIBRARY.revision: return
	_revision = LIBRARY.revision
	_ordered = library.duplicate()
	_ordered.sort_custom(_compare)

static func _compare(a: Dictionary,b: Dictionary) -> bool:
	var left := posmod(SECTIONS.find(a.get("category","")),SECTIONS.size()+1)
	var right := posmod(SECTIONS.find(b.get("category","")),SECTIONS.size()+1)
	if left != right: return left < right
	return str(a.get("title","")).naturalnocasecmp_to(str(b.get("title",""))) < 0

static func _case_book(bay: int, row: int, n: int) -> Dictionary:
	var total := _ordered.size()
	var share := mini(19,ceili(float(total)/40.))
	var index := (bay * 5 + row) * share + n
	if n >= share:
		index = (((bay + 4) % 8) * 5 + row) * share + n - share
	return _ordered[index % total]

## A partial shuffle uses space proportional to the row, even for a large
## personal library. Keep the previous title away from a new deck's front.
static func _editions(rng: RandomNumberGenerator, total: int, count: int, previous: int) -> Array[int]:
	var out: Array[int] = []
	var deck := {}
	while out.size() < count:
		deck.clear()
		for n in mini(total,count-out.size()):
			var j := rng.randi_range(n,total-1)
			if n == 0 and j == previous and total > 1: j = (j+1)%total
			previous = deck.get(j,j)
			deck[j] = deck.get(n,n)
			out.append(previous)
	return out

## Spine out (-X toward +Z), printed head up (-Z toward +Y), front to the right.
static func _upright() -> Basis:
	return Basis(Vector3.FORWARD, Vector3.RIGHT, Vector3.DOWN)

## Wide carved cases with individual board heights. One shuffled deck
## per case avoids repeats. Empty positions and borrowed copies never
## advance the shuffle on their own. They keep a stable, addressable slot.
static func cabinet(piece: Node3D, spec: Dictionary, prefix: String) -> Node3D:
	var slots: Array[Callable] = []
	var anchor := plan_cabinet(piece, spec, prefix, slots)
	for install in slots: install.call()
	return anchor

## Shuffle just once, in the same order for a hidden approach and a direct
## arrival. Attach the case to its owner so abandoning a room also frees
## its unfinished stock. Batch the spines only once after the last slot.
static func plan_cabinet(piece: Node3D, spec: Dictionary, prefix: String, slots: Array[Callable]) -> Node3D:
	var anchor := Node3D.new()
	anchor.name = "LendingShelves"
	piece.add_child(anchor)
	var library := LIBRARY.books()
	var rolls := LIBRARY.scrolls()
	if library.is_empty() or spec.levels.is_empty(): return anchor
	var span := Vector2(float(spec.x[0]),float(spec.x[1]))
	var width := span.y-span.x
	var count := maxi(3,floori(width/.062))
	var pitch := width/count
	var depth := minf(float(spec.depth),BOOK.SIZE.x)
	var front := float(spec.front)
	var random := RandomNumberGenerator.new()
	random.seed = hash("%s/case/%s" % [LIBRARY.world_key,prefix])
	var total: int = count*spec.levels.size()
	var novels := _editions(random,library.size(),total,-1)
	var papyri := _editions(random,rolls.size(),total,-1) if not rolls.is_empty() else []
	var top: Array = spec.levels.back()
	anchor.add_to_group("book_shelves")
	anchor.set_meta("book_width",span)
	anchor.set_meta("shelf_radius",Vector3(width*.5,top[0]+top[1],front+.05).length())
	if STOCK_BATCH: anchor.set_meta(&"stock_pending",true)
	var a := 0
	var b := 0
	for row in spec.levels.size():
		var base: float = spec.levels[row][0]
		var clear: float = spec.levels[row][1]
		var stride := random.randi_range(5,8)
		var first := random.randi_range(0,mini(stride,count)-1)
		var spare := maxi(1,roundi(random.randf_range(.074,.174)*count))
		var gap := random.randi_range(0,count-spare)
		# Leave a few adjacent spaces at a time, like books in circulation.
		if gap<=first and gap+spare>first:gap=count-spare if first<count-spare else 0
		for j in count:
			var edition := {}
			if j<gap or j>=gap+spare:
				if not papyri.is_empty() and j>=first and (j-first)%stride==0:
					edition=rolls[papyri[b]]
					b+=1
				else:
					edition=library[novels[a]]
					a+=1
			var high := minf(BOOK.SIZE.z,clear-.011)*random.randf_range(.811,1.)
			var size := Vector3(depth,pitch*random.randf_range(.744,.953),high)
			var at := Vector3(span.x+pitch*(j+.5),base+high*.5,front-depth*.5)
			var pose := Transform3D(_upright(),at)
			slots.append(_install.bind(anchor,edition,"%s:row:%d:%d" % [prefix,row,j],size,pose,base,clear,false))
	if STOCK_BATCH: slots.append(_finish_cabinet.bind(anchor))
	return anchor

static func _finish_cabinet(anchor: Node3D) -> void:
	anchor.remove_meta(&"stock_pending")
	_queue_stock(anchor)

## Horizontal loans use the same world state and transfer path as the cases.
## A stack is always accessed from the top so it can never be left floating.
static func stack(parent: Node3D, pose: Transform3D, prefix: String, count: int, size: Vector3, spread := false) -> Node3D:
	var anchor := Node3D.new()
	anchor.name = "BookStack"
	anchor.transform = pose
	parent.add_child(anchor)
	var library := LIBRARY.books()
	if library.is_empty() or count <= 0: return anchor
	anchor.add_to_group("book_shelves")
	anchor.set_meta("book_stack", true)
	anchor.set_meta("shelf_radius", size.length() + size.y * count)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(prefix)
	var start := rng.randi_range(0,library.size()-1)
	var rolls := LIBRARY.scrolls()
	var toss := hash("%s/stack/%s" % [LIBRARY.world_key, prefix])
	# An open display starts with a bound edition. Upright and furled
	# copies can both be returned to any free position on the pile.
	var roll_index := posmod(toss, count) if count > 1 and not spread and not rolls.is_empty() else -1
	for index in count:
		var book: Dictionary = library[(start+index)%library.size()]
		if index == roll_index: book = rolls[posmod(hash(prefix+"/roll"), rolls.size())]
		var pos := Vector3(0,(index+.5)*size.y,0)
		var frame := Basis.IDENTITY
		if count > 1:
			pos += Vector3(rng.randf_range(-.009,.009),0,rng.randf_range(-.009,.009))
			frame = Basis(Vector3.UP,rng.randf_range(-.155,.155))
		_install(anchor,book,"%s:stack:%d" % [prefix,index],size,Transform3D(frame,pos),0.,count*size.y,spread and count==1)
	return anchor

static func _real_book(anchor: Node3D, book: Dictionary, at: Vector3, key: String, clearance: float = 1.0) -> void:
	if not anchor.has_meta("book_width"):
		anchor.add_to_group("book_shelves")
		anchor.set_meta("book_width",Vector2(at.x-BOOK.SIZE.y*.5,at.x+BOOK.SIZE.y*.5))
		anchor.set_meta("shelf_radius",at.length()+BOOK.SIZE.length())
	var size := BOOK.SIZE
	size.z = minf(size.z, clearance - .025)
	var pose := Transform3D(_upright(), at + Vector3(0, size.z * .5, -size.x * .5 - .005))
	_install(anchor,book,key,size,pose,at.y,clearance,false)

static func _install(anchor: Node3D, book: Dictionary, key: String, size: Vector3, pose: Transform3D, level: float, clear: float, spread: bool) -> void:
	var body := StaticBody3D.new()
	body.name = "LibraryBook"
	body.collision_layer = 1 << 17       # the inventory's item layer: E and grip find it, ponies do not
	body.collision_mask = 0
	var initial := LIBRARY.item_id(int(book.id)) if book.has("id") else ""
	var item := LIBRARY.shelf_item(key, initial)
	body.set_meta("item_id", item)
	body.set_meta("shelf_floor", level)
	if anchor.has_meta("book_stack"): body.set_meta("book_stack", true)
	if spread: body.set_meta("display_open", true)
	body.set_meta("shelf_key", key)
	body.set_meta("shelf_initial",initial)
	if not item.is_empty(): body.add_to_group(edition_group(item))
	body.set_meta("shelf_book", true)
	body.add_to_group("shelf_slots")
	if not item.is_empty(): body.add_to_group("shelf_books")
	else:
		body.hide()
		body.collision_layer = 0
	body.transform = pose
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size * Vector3(2.,1.45,1.) if spread else size
	shape.shape = box
	body.add_child(shape)
	body.set_meta("shelf_size", size)
	if not item.is_empty(): _bind(body,item,size)
	anchor.add_child(body)
	AIM.record(anchor,body,level,clear)
	if not spread: _batch_slot(anchor,body)

static func _bind(slot: Node3D, item: String, size: Vector3) -> void:
	var upright := not slot.has_meta("book_stack")
	var scroll := LIBRARY.is_scroll(item)
	var collision := slot.get_child(0) as CollisionShape3D
	if collision!=null:
		var box := collision.shape as BoxShape3D
		collision.position = Vector3(-.121,0.,.022595)*(size/BOOK.SIZE) if scroll and upright else Vector3.ZERO
		if scroll:
			box.size = (Vector3(.036,.036,.275) if upright else Vector3(.275,.036,.034))*(size/BOOK.SIZE)
		else:
			box.size = size * Vector3(2.,1.45,1.) if slot.has_meta("display_open") else size
	if slot.has_meta("display_open") and not scroll:
		var book := DISPLAY.new()
		book.name = "Book"
		book.scale = size / BOOK.SIZE
		book.present(LIBRARY.id_of(item),BOOK.JACKETS.binding(item,true,Engine.get_main_loop() as SceneTree))
		slot.add_child(book)
	else:
		BOOK.build(slot,item,size)

## One draw per atlas per case regardless of row height. Resting volumes
## keep their transfer body and individual mesh for the selection outline.
const STOCK_BATCH := true
const BATCHED := &"batched_hidden"

static func _batch_slot(anchor: Node3D, slot: Node3D) -> void:
	if not STOCK_BATCH: return
	var mesh := slot.get_node_or_null("Book") as MeshInstance3D
	if mesh != null:
		_mark_for_browsing(mesh)
	var redo := _queue_stock.bind(anchor)
	if not slot.visibility_changed.is_connected(redo): slot.visibility_changed.connect(redo)
	_queue_stock(anchor)

static func _mark_for_browsing(mesh: MeshInstance3D) -> void:
	mesh.set_meta(BATCHED, true)
	mesh.visible = false
	(mesh.material_override as ShaderMaterial).set_shader_parameter("browsing", true)
	# The individual copy appears only under the blue outline. Keep the
	# batched copies exactly where they are for picking and returning.
	if not mesh.get_parent().has_meta("book_stack"): mesh.position.x = -.027

static func _queue_stock(anchor: Node3D) -> void:
	if not is_instance_valid(anchor) or anchor.has_meta(&"stock_pending"): return
	anchor.set_meta(&"stock_pending", true)
	_rebuild_stock.call_deferred(anchor.get_instance_id())

static func _rebuild_stock(anchor_id: int) -> void:
	var anchor := instance_from_id(anchor_id) as Node3D
	if anchor == null: return
	anchor.remove_meta(&"stock_pending")
	var groups := {}
	for child: Node in anchor.get_children():
		if child.has_meta(&"stock_batch"):
			anchor.remove_child(child)
			child.queue_free()
			continue
		if not child.is_in_group("shelf_slots") or not (child as Node3D).visible: continue
		var volume := child.get_node_or_null("Book") as MeshInstance3D
		if volume == null or not volume.has_meta(BATCHED): continue
		var mat := volume.material_override as ShaderMaterial
		var press: ShaderMaterial = mat.get_meta("press")
		if not groups.has(press): groups[press] = []
		groups[press].append([(child as Node3D).transform * Transform3D(volume.basis, Vector3.ZERO), float(mat.get_shader_parameter("plate")),volume.mesh])
	for press: ShaderMaterial in groups:
		var entries: Array = groups[press]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = entries[0][2]
		mm.instance_count = entries.size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, entries[i][0])
			mm.set_instance_custom_data(i, Color(entries[i][1],0.,0.,1.))
		var view := MultiMeshInstance3D.new()
		view.name = "ShelfStock"
		view.set_meta(&"stock_batch",true)
		if anchor.has_meta("genre_display"): view.set_meta(&"twilight_cleared",true)
		view.multimesh = mm
		view.material_override = press
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.visibility_range_end = 30.0
		anchor.add_child(view)

## The desktop cursor and both controller rays use the same selection.
static func aimed_slot(tree: SceneTree, origin: Vector3, direction: Vector3) -> Node3D:
	return AIM.aim(tree, origin, direction, true).get("slot")

static func return_slot(tree: SceneTree, item: Node3D) -> Node3D:
	if LIBRARY.id_of(str(item.get_meta("item_id", ""))) < 0: return null
	return AIM.near(tree, item.global_position, true).get("slot")

## Scene-tree groups index the currently loaded copies by edition. Slot
## identity and shelf overrides remain authoritative during a checkout.
static func edition_group(item: String) -> StringName:
	return StringName("shelf_edition_%d"%LIBRARY.id_of(item))

static func current(slot: Node3D, empty: bool) -> bool:
	if not is_instance_valid(slot) or not slot.is_inside_tree() or not slot.is_in_group("shelf_slots"): return false
	if not slot.get_parent().is_visible_in_tree() or slot.visible == empty: return false
	if slot.has_meta("book_stack") and AIM.stack_slot(slot.get_parent(),empty)!=slot: return false
	var key := str(slot.get_meta("shelf_key",""))
	if key.is_empty(): return false
	var item := LIBRARY.shelf_item(key,str(slot.get_meta("shelf_initial",slot.get_meta("item_id",""))))
	if empty: return item.is_empty()
	return not item.is_empty() and slot.is_in_group("shelf_books") and slot.get_meta("item_id","")==item

static func remove_copy(slot: Node3D) -> void:
	slot.set_meta("shelf_generation",int(slot.get_meta("shelf_generation",0))+1)
	var group := edition_group(str(slot.get_meta("item_id","")))
	if slot.is_in_group(group): slot.remove_from_group(group)
	if slot.is_in_group("shelf_books"): slot.remove_from_group("shelf_books")
	slot.hide()
	slot.collision_layer = 0

static func return_book(slot: Node3D, inventory: RefCounted, token: String) -> bool:
	if not is_instance_valid(slot) or not slot.is_inside_tree() or slot.visible: return false
	if not slot.is_in_group("shelf_slots") or not slot.get_parent().is_visible_in_tree(): return false
	if slot.has_meta("book_stack") and AIM.stack_slot(slot.get_parent(),true) != slot: return false
	if not inventory.loans.has(token): return false
	var item_id := str(inventory.loans[token].id)
	if LIBRARY.id_of(item_id) < 0: return false
	var key := str(slot.get_meta("shelf_key", ""))
	var before := LIBRARY.snapshot()
	if not LIBRARY.set_shelf_item(key, item_id): return false
	if not inventory.consume(token):
		if not LIBRARY.restore(before): push_error("Failed to undo a shelf return")
		return false
	place_copy(slot,item_id)
	return true

static func place_copy(slot: Node3D, item_id: String) -> void:
	slot.set_meta("shelf_generation",int(slot.get_meta("shelf_generation",0))+1)
	var group := edition_group(str(slot.get_meta("item_id","")))
	if slot.is_in_group(group): slot.remove_from_group(group)
	slot.set_meta("item_id", item_id)
	var previous := slot.get_node_or_null("Book")
	if previous != null: slot.remove_child(previous); previous.free()
	var size: Vector3 = slot.get_meta("shelf_size", BOOK.SIZE)
	_bind(slot,item_id,size)
	if STOCK_BATCH and not slot.has_meta("display_open"):
		var built := slot.get_node_or_null("Book") as MeshInstance3D
		if built != null: _mark_for_browsing(built)
	slot.show()
	slot.collision_layer = 1 << 17
	slot.add_to_group("shelf_books")
	slot.add_to_group(edition_group(item_id))
