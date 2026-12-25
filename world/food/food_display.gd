extends Node3D
const TICKET := preload("res://world/shop/price_ticket.gd")
const CURRENCY := preload("res://world/ui/currency.gd")
## Attach at a chosen counter/stall surface. Finite stock, no world scan or respawn timer.
signal stock_changed(state: Dictionary)
const CATALOG: Script = preload("res://world/food/food_catalog.gd")
const SPAWN: Script = preload("res://world/food/food_spawn.gd")
const MERGE: Script = preload("res://world/food/food_mesh_merge.gd")
## Pre-made food only (dev 2026-10-14: "nobody is gonna buy ... a bottom bun or top bun or
## tomato ... it just needs to be pre-made food items"). Preset names stay as the saved stall
## keys: "pantry" is now the market's hot-snack stand and "regional" the fair's treat stall.
## Removed shelf entries are listed in world/shop/archived_stock.json.
# Two rows of ready meals. Append a row rather than interleaving copies:
# every previous menu index is also a durable stock key.
const MEALS: Array = ["hayburger", "carrot-dog", "hay-fries", "daffodil-daisy-sandwich", "grass-pancakes", "sweet-carrot-pancakes", "spicy-flat-noodle-soup"]
const PRESETS: Dictionary = {
	"restaurant": MEALS + MEALS,
	"produce": ["red-apple", "green-apple", "carrot", "strawberry", "buttered-corn", "apricot", "orchard-pear"],
	"loaves": ["bread-loaf"],
	"bakery": ["cupcake", "apple-fritter", "caramel-apple", "candy-apple", "rainbow-pie"],
	# Sugarcube Corner's second case (dev 2026-10-18: "add muffins to sugarcube corner + more pastries").
	"pastries": ["blueberry-muffin", "chocolate-chip-muffin", "banana-nut-muffin", "croissant", "cinnamon-roll", "cherry-danish", "sprinkle-donut", "chocolate-chip-cookie", "strawberry-cake-slice"],
	"drinks": ["sweet-apple-acres-cider", "sunflower-smoothie"],
	"pantry": ["carrot-dog", "hay-fries", "buttered-corn", "daffodil-daisy-sandwich"],
	"regional": ["buttered-corn", "caramel-apple", "candy-apple"],
	"celebration": ["apple-pie"],
	# Separate useful supplies; the ready-meal menus above keep their saved identities.
	"cooking": ["flour", "egg", "butter", "carrot", "mushroom", "spices"],
	"pony-feed": ["oats", "hay-bundle"],
}
## The stock before 2026-10-15, kept only so saved "taken" keys from older games still load
## (world/food/food_world.gd valid_snapshot); they are dropped on restore.
const LEGACY_PRESETS: Dictionary = {
	"restaurant": ["hayburger", "carrot-dog", "hay-fries", "daffodil-daisy-sandwich", "grass-pancakes", "sweet-carrot-pancakes", "spicy-flat-noodle-soup"],
	"produce": ["red-apple", "green-apple", "carrot", "strawberry", "blueberries", "raspberries", "cherries", "pear", "peach", "potato", "tomato", "lettuce", "corn", "mushroom", "oats", "hay-bundle"],
	"bakery": ["chimi-cherry-chonga", "cupcake", "strawberry-cinnamon-cilantro-cupcake", "spicy-rainbow", "rainbow-pie", "apple-fritter", "apple-pie", "caramel-apple", "candy-apple"],
	"drinks": ["sweet-apple-acres-cider", "sunflower-smoothie", "nectar"],
	"pantry": ["bread-loaf", "burger-bun-bottom", "burger-bun-top", "hay-patty", "cheese-slice", "tomato-slice", "lettuce-leaf", "zap-apple-jam", "flour", "egg", "butter", "spices"],
	"regional": ["crystal-berries", "crystal-corn", "edible-gems"],
	"celebration": ["marzipan-mascarpone-meringue-madness"],
}
@export_enum("restaurant", "produce", "bakery", "pastries", "drinks", "pantry", "regional", "celebration", "cooking", "pony-feed", "loaves") var preset: String = "restaurant"
## A category printed on each physical price card, never a floating world label.
@export var category_label: String = ""
## Optional explicit food: IDs, in display order. Empty uses the chosen finite preset.
@export var item_ids: PackedStringArray = PackedStringArray()
@export_range(1, 4) var copies_per_item: int = 1
@export_range(1, 8) var columns: int = 4
@export var build_surface: bool = true
## Clear space beyond each food's bounds. Narrow counters may use closer columns.
@export var spacing_margin: Vector2 = Vector2(0.10, 0.18)
## Optional measured places in the display's frame, for a counter that is partly taken: one slot and
## one card per portion, and where a customer stands. Empty retains the even grid.
var slot_transforms: Array[Transform3D] = []
var card_transforms: Array[Transform3D] = []
var queue: Array[Vector3] = []
## Shop stock is paid by default. Complimentary/player-owned displays opt out explicitly.
@export var for_sale: bool = true
## Main can key snapshot()/restore_stock() by this stable authored location ID.
@export var display_id: String = ""
## Stock inside a shop room stops drawing with the shut room (food_mesh_merge.gd cap_indoor).
@export var indoor: bool = false
var _taken: Dictionary = {}
var _items: Dictionary = {}
var _populated: bool = false
var _surface_built: bool = false
var _cards: Dictionary = {}

func _ready() -> void:
	populate.call_deferred()

func selected_ids() -> Array[String]:
	var result: Array[String] = []
	if not item_ids.is_empty():
		for id: String in item_ids:
			if CATALOG.has(id):
				result.append(id)
	else:
		for slug: String in PRESETS.get(preset, []):
			result.append("food:" + slug)
	return result

func populate() -> void:
	if _populated or not is_inside_tree():
		return
	_populated = true
	var ids: Array[String] = selected_ids()
	if ids.is_empty():
		return
	var spacing: Vector2 = _spacing(ids)
	var spacing_x: float = spacing.x
	var spacing_z: float = spacing.y
	var count: int = ids.size() * clampi(copies_per_item, 1, 4)
	var width: int = mini(clampi(columns, 1, 8), count)
	var rows: int = ceili(float(count) / width)
	if not slot_transforms.is_empty() and (slot_transforms.size() != count or card_transforms.size() != count):
		push_error("Food slots must match the portion count: " + display_id); return
	if build_surface and not _surface_built:
		_surface_built = true
		_make_surface(Vector3(width * spacing_x + 0.08, 0.06, rows * spacing_z + 0.08))
	for index: int in count:
		var id: String = ids[index / clampi(copies_per_item, 1, 4)]
		var key: String = "%d:%s" % [index, id]
		if (_taken.has(key) and _cards.has(key)) or is_instance_valid(_items.get(key)):
			continue
		var point: Vector3 = Vector3((float(index % width) - (width - 1) * 0.5) * spacing_x, 0.0, (float(index / width) - (rows - 1) * 0.5) * spacing_z)
		var surface: Transform3D = global_transform.orthonormalized() * Transform3D(Basis.IDENTITY, point)
		var card_at := surface.translated_local(Vector3(0,.002,spacing_z*.5-.05))
		if not slot_transforms.is_empty():
			surface = global_transform.orthonormalized() * slot_transforms[index]
			card_at = global_transform.orthonormalized() * card_transforms[index]
		if _taken.has(key):
			_cards[key] = _make_price_card(id,card_at)
			TICKET.write(_cards[key],str(CATALOG.definition(id).name)+"\nSold out")
			continue
		var item: RigidBody3D = SPAWN.spawn(self, id, surface, for_sale)
		if item == null:
			continue
		_items[key] = item
		var visual: Node = item.get_meta("food_visual")
		visual.acquired.connect(_on_acquired.bind(key))
		if indoor:
			MERGE.cap_indoor(visual, _interior_range())
			visual.acquired.connect(MERGE.uncap_indoor.bind(visual), CONNECT_ONE_SHOT)
		if _cards.has(key): refresh_card(key,-1)
		else:
			_cards[key] = _make_price_card(id,card_at)

## Metre footprint including the physical cards; used by authored shop table legs.
## A standing point in front of the product's public price card.
## Available even when the shelf is empty. Does not reveal stock.
func customer_position(product:String)->Vector3:
	var ids:=selected_ids()
	var col:=ids.find(product)
	if col<0:return Vector3.INF
	if not queue.is_empty() and col<slot_transforms.size():return to_global(TICKET.before(queue,slot_transforms[col].origin.x))
	var copies:=clampi(copies_per_item,1,4)
	var width:=mini(clampi(columns,1,8),ids.size()*copies)
	var x:float=((col*copies)%width-(width-1)*.5)*_spacing(ids).x
	var facing:=global_basis.z
	facing.y=0.
	return global_position+global_basis.x.normalized()*x+facing.normalized()*1.5-Vector3.UP*1.05


func surface_size() -> Vector3:
	var ids: Array[String] = selected_ids()
	if ids.is_empty():
		return Vector3.ZERO
	var spacing: Vector2 = _spacing(ids)
	var count: int = ids.size() * clampi(copies_per_item, 1, 4)
	var width: int = mini(clampi(columns, 1, 8), count)
	return Vector3(width * spacing.x + 0.08, 0.06, ceili(float(count) / width) * spacing.y + 0.08)

func _spacing(ids: Array[String]) -> Vector2:
	var spacing: Vector2 = Vector2(0.30, 0.30)
	for id: String in ids:
		var size: Array = CATALOG.definition(id).get("size_m", [0.20, 0.20, 0.20])
		spacing.x = maxf(spacing.x, float(size[0]) + spacing_margin.x)
		spacing.y = maxf(spacing.y, float(size[2]) + spacing_margin.y)
	return spacing

func _make_price_card(id: String, at: Transform3D) -> Label3D:
	var card:=TICKET.mount(self,at,_card_text(id,CATALOG.price_bits(id)),CURRENCY.font(TICKET.TYPE),true)
	if indoor: MERGE.cap_indoor(card,_interior_range())
	return card.get_node("PriceLabel") as Label3D

## The card's words for a price (a [sell] offer, world/mechanics/market/market.gd) or the list price.
func _card_text(id: String, price: int) -> String:
	var text := str(CATALOG.definition(id).name) + "\n" + (CURRENCY.amount(price) if for_sale else "Complimentary")
	return category_label + " · " + text if not category_label.is_empty() else text

func _interior_range() -> float:
	var quality: Node = get_node_or_null("/root/Quality")
	return float(quality.get_value("interior_range", 0.0)) if quality != null else 0.0

func _make_surface(size: Vector3) -> void:
	var support: StaticBody3D = StaticBody3D.new()
	support.name = "FoodDisplaySurface"
	support.top_level = true
	support.transform = global_transform.orthonormalized()
	support.position -= support.basis.y * size.y * 0.5
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	support.add_child(collision)
	var visual: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color("987249")
	material.roughness = 0.9
	mesh.material = material
	visual.mesh = mesh
	support.add_child(visual)
	add_child(support)

func _on_acquired(key: String) -> void:
	_sold(key)
	stock_changed.emit(snapshot())


func _sold(key:String)->void:
	var print_line: Label3D = _cards.get(key)
	if is_instance_valid(print_line):
		var id := key.substr(key.find(":")+1)
		TICKET.write(print_line,str(CATALOG.definition(id).name)+"\nSold out")
	_taken[key] = true
	_items.erase(key)


## Called synchronously after the owner has committed a checked multi-item
## transaction. Readers see one consistent update even if the lot was split
## between two rows. Freeing a visual must not release an unowned item.
func publish_sale(keys:Array)->void:
	for key:String in keys:
		var body:Node=_items.get(key)
		if is_instance_valid(body):
			body.set_meta("food_claiming",true)
			if body.is_in_group("world_food"):body.remove_from_group("world_food")
			body.queue_free()
		_sold(key)
	stock_changed.emit(snapshot())

## The 06:00 refill (world/shop/shop_world.gd): every sold portion is back on the table.
func restock() -> void:
	if _taken.is_empty():
		return
	_taken.clear()
	_populated = false
	populate()
	stock_changed.emit(snapshot())

func snapshot() -> Dictionary:
	return {"display_id": display_id, "taken": _taken.keys()}

## Call before attaching/populating. Save ownership stays with main's world save.
func restore_stock(state: Dictionary) -> bool:
	if _populated or str(state.get("display_id", "")) != display_id or not state.get("taken") is Array:
		return false
	var taken: Dictionary = {}
	for key: Variant in state.taken:
		if not key is String:
			return false
		taken[key] = true
	_taken = taken
	return true

func available_count() -> int:
	return _items.size()

# Uniform stock API for the market (world/mechanics/market/market.gd, P7): ponies buy and give
# from stalls, keepers refill only the slots they pay for, and [sell] offers show on the card.

## Untaken portions on the counter: [{key, id, node}].
func stock_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for key: String in _items:
		if is_instance_valid(_items[key]) and not _taken.has(key): rows.append({"key": key, "id": key.substr(key.find(":") + 1), "node": _items[key]})
	return rows

## A pony took this portion: it leaves the counter.
func take(key: String) -> bool:
	if key.is_empty() or _taken.has(key): return false
	var item: Variant = _items.get(key)
	if is_instance_valid(item): (item as Node).queue_free()
	_on_acquired(key)
	return true

## The 06:00 refill of only these slots (the keeper paid for them).
func restock_keys(keys: Array) -> void:
	var changed := false
	for key: Variant in keys:
		if _taken.erase(str(key)): changed = true
	if not changed: return
	_populated = false
	populate()
	stock_changed.emit(snapshot())

## A [sell] price on one card (`price` < 0 puts the list price back).
func refresh_card(key: String, price: int) -> void:
	if _taken.has(key): return
	var label: Variant = _cards.get(key)
	if not label is Label3D or not is_instance_valid(label): return
	var id := key.substr(key.find(":") + 1)
	TICKET.write(label,_card_text(id, CATALOG.price_bits(id) if price < 0 else price))
