extends RefCounted
## The stand and the six rests are one authored unit. Only the reading
## copies belong to the display. Each uses its original edition id.
const KEY := "horseville:market:books"
const TILT := Basis(Vector3.RIGHT, .3 * PI)
const SPEC := {
	"id":KEY, "title":"Bookshop", "anchor":"RNLScenery/Town/Market/Bookshop",
	"at":Vector3.ZERO, "counter":true, "columns":6, "spacing":Vector2(.48,.68),
	"items":[], "daily_titles":true,
	"ticket_rail":Vector2(.949,.625), "pickup":{"place":"bookshop","front":Vector2(0.,1.97)},
	"surfaces":[
		Transform3D(TILT,Vector3(-1.20,1.134,.288)),
		Transform3D(TILT,Vector3(-.72,1.134,.288)),
		Transform3D(TILT,Vector3(-.24,1.134,.288)),
		Transform3D(TILT,Vector3(.24,1.134,.288)),
		Transform3D(TILT,Vector3(.72,1.134,.288)),
		Transform3D(TILT,Vector3(1.20,1.134,.288)),
	]
}

## A physical address even if nobody is attending the counter.
static func install(market: Node3D) -> void:
	if not is_instance_valid(market) or market.has_node("Bookshop"): return
	var tent:=market.get_node_or_null("tent_friagram_pinkish_01") as Node3D
	if not is_instance_valid(tent): return
	# The original layout has a sloped lane below the tents. The narrower
	# market has a level end bay. Measure between stalls in the market
	# frame, so moving the town preserves its own fitted pitch.
	var west:=market.get_node_or_null("kiosk_01_02") as Node3D
	if west==null:return
	var display:=Node3D.new()
	display.name="Bookshop"
	var wide:=absf(tent.position.x-west.position.x)>20.
	var offset:=Vector3(-13.5,-.75,21.48) if wide else Vector3(-2.9,-.094,31.44)
	display.transform=tent.transform * Transform3D(Basis(Vector3.UP,PI if wide else PI+.245),offset)
	market.add_child(display)
	var shell:=MeshInstance3D.new()
	shell.name="Bookshop"
	shell.mesh=load("res://world/shop/stalls/bindery_mesh.res")
	shell.visibility_range_end=105.
	display.add_child(shell)
	var support:=StaticBody3D.new()
	support.name="Cabinet"
	support.collision_mask=0
	var shape:=CollisionShape3D.new()
	shape.shape=load("res://world/shop/stalls/bindery_collision.res")
	support.add_child(shape)
	display.add_child(support)
	preload("res://world/buildings/house_nav_ceiling.gd").above(display,display.global_position.y)

const LIB:=preload("res://world/books/book_library.gd")
static var _revision:=-1
static var _lists:Array[PackedStringArray]=[]

## Advance in complete rows through the published catalogue. Reaching
## the end wraps within a row. Reloading never consumes a random draw.
static func editions(day:int)->PackedStringArray:
	var seen:=LIB.revision
	if _revision!=seen or _lists.is_empty():
		_lists=[LIB.public_editions(false),LIB.public_editions(true)]
		_revision=LIB.revision
	var result:=PackedStringArray()
	for section in 2:
		var titles:=_lists[section]
		var count:=4 if section==0 else 2
		for index in count:
			if index>=titles.size():result.append("")
			else:result.append(titles[posmod(day*count+index,titles.size())])
	return result


## Restocking is by paid slot. Move unpaid gaps (including legacy
## stock) to the corresponding place, never rename a purchased book.
static func remap(taken:Array,items:PackedStringArray)->Array:
	var result:=[]
	for key:String in taken:
		var slot:=key.get_slice(":",0)
		if not slot.is_valid_int():continue
		var index:=int(slot)
		if index<0 or index>=items.size() or items[index].is_empty():continue
		var next:="%d:%s"%[index,items[index]]
		if next not in result:result.append(next)
	return result

