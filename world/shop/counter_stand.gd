extends Node3D
## Departments sharing one counter share one bell and one local attendant. The
## seller (and whose purse keeps the bits) still belongs to the economy.
const BELL := preload("res://world/shop/stalls/bell.res")
const OPEN := 10.0
const CLOSE := 15.0
const GROUP := &"shop_counters"
# Work at the open ends. The apparent gap behind some counters is a solid canvas wall.
# Each post is measured from the first display, flattened to the street.
const PLAN := {
	"horseville:market:goods": ["Market provisions",Vector3(1.31,0,.52),Vector3(1.96,-.94,1.04),
		["amethyst_star","lemon_hearts","daisy"],["stationery","cooking","pony-feed"]],
	"horseville:market:produce":["Orchard & garden",Vector3(1.236,0,.06),Vector3(1.83,-1.21,.96),
		["golden_harvest","roseluck","lily_valley"],[]],
	"horseville:market:bakery":["Market bakery",Vector3(-.627,0,.397),Vector3(1.48,-.92,1.12),
		["sweetie_drops","cherry_berry","strawberry_sunrise"],["celebration","loaves"]],
	"horseville:market:pantry":["Hot snacks",Vector3(1.38,0,.02),Vector3(2.12,-1.01,.83),
		["caramel","berry_punch","pokey_pierce"],[]],
	"horseville:market:furniture":["Cottage furnishings",Vector3(.83,0,.52),Vector3(-1.89,-.95,1.02),
		["shoeshine","lyra_heartstrings","comet_tail"],[]],
	"horseville:fair:regional":["Fairground treats",Vector3(1.206,0,.08),Vector3(1.83,-1.21,.96),
		["noteworthy","derpy_hooves","vinyl_scratch"],[]],
	"horseville:fair:drinks":["Cider & smoothies",Vector3(.922,0,.03),Vector3(2.32,-.92,1.11),
		["flitter","octavia_melody","minuette"],[]],
}
const OTHER := {
	"horseville:boutique:outfits":"Carousel Boutique",
	"horseville:trixie:stall":"At the wagon",
	"sweet-apple-acres:farm:cider":"Orchard supplies","horseville:sugarcube:bakery":"Bakery",
	"horseville:sugarcube:pastries":"Pastries","horseville:sugarcube:drinks":"Cold drinks",
	"horseville:sugarcube:cake":"Celebration cakes","horseville:hayburger:meals":"Hayburger"
}
var primary := ""
var title := ""
var displays: Array[Node3D] = []
var bell: MeshInstance3D
var clerk: Node3D
var staff_name := ""
var post := Vector3.INF
var _clerk_id := ""
var _assigned_day := -1
var _next_try := 0
var _day_serial := -1
var _attendance := {}
var _clock: Node
var _jingle: AudioStreamPlayer3D
var _announced_at := -2000
var _customer := Vector3.INF
var _customer_time := 0

static func is_open(hours: float) -> bool:
	return hours>=OPEN and hours<CLOSE

static func primary_id(id: String) -> String:
	# Three saved departments share two physical cabinets. Each cabinet is browsed as one.
	if id.begins_with("horseville:boutique:"):return "horseville:boutique:outfits"
	if id in ["horseville:market:stationery","horseville:market:cooking","horseville:market:pony-feed"]:
		return "horseville:market:goods"
	if id in ["horseville:market:loaves","horseville:market:celebration"]:return "horseville:market:bakery"
	return id

func setup(display: Node3D) -> void:
	primary=display.display_id
	name="Counter"
	display.add_child(self)
	register(display)
	add_to_group(GROUP)
	_clock=get_node_or_null("/root/TimeOfDay")
	title=OTHER.get(primary,"Market stall")
	if not PLAN.has(primary):return
	var row:Array=PLAN[primary]
	title=row[0]
	post=global_position + Basis(Vector3.UP,global_rotation.y)*(row[2] as Vector3)
	bell=MeshInstance3D.new()
	bell.name="ServiceBell"
	bell.mesh=BELL
	bell.position=row[1]
	bell.visibility_range_end=16.
	bell.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bell)
	_jingle=AudioStreamPlayer3D.new()
	_jingle.stream=preload("res://world/audio/soundscape/bell.ogg")
	_jingle.volume_db=-16.
	_jingle.max_distance=7.
	_jingle.pitch_scale=2.15
	if AudioServer.get_bus_index("SFX")>=0:_jingle.bus="SFX"
	bell.add_child(_jingle)

func register(display: Node3D) -> void:
	if displays.has(display):return
	displays.append(display)
	display.set_meta("shop_counter",self)
	display.set_meta("counter_taken",display._taken.size())
	display.stock_changed.connect(_sale.bind(display))
	display.tree_exiting.connect(_forget.bind(display),CONNECT_ONE_SHOT)

func _forget(display: Node3D) -> void:
	displays.erase(display)
	if display.has_meta("shop_counter") and display.get_meta("shop_counter")==self:
		display.remove_meta("shop_counter")

func _sale(state: Dictionary, display: Node3D) -> void:
	if not is_instance_valid(display):return
	var taken: int=state.get("taken",[]).size()
	var before:int=int(display.get_meta("counter_taken",0))
	display.set_meta("counter_taken",taken)
	if taken>before and serving():
		var camera:=get_viewport().get_camera_3d()
		if is_instance_valid(camera):greet(camera.global_position)

func ring(at: Vector3) -> void:
	if Time.get_ticks_msec()-_announced_at<800:return
	_announced_at=Time.get_ticks_msec()
	if is_instance_valid(_jingle):
		_jingle.play()
		bell.scale.y=.82
		create_tween().tween_property(bell,"scale:y",1.,.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if serving():greet(at)

func greet(at: Vector3) -> void:
	_customer=at
	_customer_time=Time.get_ticks_msec()
	if serving():clerk.set_meta("counter_customer_at",_customer_time)

func facing() -> Vector3:
	if _customer.is_finite() and Time.get_ticks_msec()-_customer_time<3600:return _customer
	return global_position+Basis(Vector3.UP,global_rotation.y)*Vector3.BACK*2.1

func serving() -> bool:
	if not is_instance_valid(clerk) or not clerk.is_inside_tree() or not is_instance_valid(_clock):return false
	if not is_open(float(_clock.hours)) or clerk.global_position.distance_squared_to(post)>2.25:return false
	var nav:=clerk.get_node_or_null("Navigator")
	return nav!=null and nav.get("command_owner")=="day:"+_clerk_id and not clerk.get("sleeping")

func sign_in(actor: Node3D, id: String) -> bool:
	if _clerk_id!=id or (is_instance_valid(clerk) and clerk!=actor):return false
	clerk=actor
	staff_name=id.replace("_"," ").capitalize()
	return true

func sign_out(actor: Node3D) -> void:
	if not is_instance_valid(clerk) or clerk!=actor:return
	if clerk.has_meta("counter_customer_at"):clerk.remove_meta("counter_customer_at")
	clerk=null
	staff_name=""
