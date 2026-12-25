extends Node3D
## Each handle is a single physical offer. Player, guest and program use
## the same quote. Changing the day does not create another permanent lot.
const SALE := preload("res://world/mechanics/stations/station_sale.gd")
const INPUT := preload("res://world/mechanics/stations/station_input.gd")
const FORM := preload("res://world/life/player_form.gd")
const FOOD := preload("res://world/food/food_catalog.gd")
const STOCK := preload("res://world/companions/provisions.gd")
const ITEMS := ["food:still-water","food:fresh-cider",STOCK.CIDER]
const KEYS := ["water_tap","fresh_cider_tap","hard_cider_tap"]
const NAMES := ["Water","Fresh cider (alcohol free)","Hard cider (alcoholic)"]
const PRICES := [1,3,6]
const PORTIONS := [48,24,12]
const SELLER := "business:public_house"
var pump: int
var handle: MeshInstance3D

func configure(index: int, mesh: ArrayMesh) -> void:
	pump = index
	handle = MeshInstance3D.new()
	handle.name = "Enamel"
	handle.mesh = mesh
	handle.visibility_range_end = 32.
	handle.visibility_range_end_margin = 2.
	add_child(handle)


func _ready() -> void:
	add_to_group("mechanics_station_nodes")
	add_to_group("public_house_taps")


func service() -> Node:
	return get_tree().get_first_node_in_group("pony_companions")


func allowed_for(s: Node, id: String) -> bool:
	if pump != 2: return true
	if id == "player": return not FORM.is_young(FORM.active(get_tree()))
	var actor: Node3D = s.actor(id)
	if not is_instance_valid(actor) or not STOCK.adult(id,actor): return false
	return STOCK.drunk(STOCK.read(s.transfers.records,id),s.day()*24.+s.hour())<2.5


func station_entries(id: String) -> Array:
	var s := service()
	if not is_instance_valid(s) or not is_instance_valid(s.game) or s.transfers==null: return []
	var key: String = KEYS[pump]
	var deal: Dictionary = SALE.quote(s,key,SELLER,ITEMS[pump],PRICES[pump],PORTIONS[pump],maxi(0,s.day()))
	if deal.is_empty(): return []
	deal.allowed = allowed_for(s,id)
	return [{"key":key,"kind":"station","point":to_global(Vector3(.0,.435,.111)),
		"front":to_global(Vector3(.0,-1.02,1.176)),
		"facts":{"type":key,"stock":deal.stock,"item":deal.item,"price":deal.price,
			"available":bool(deal.available) and bool(deal.allowed),"state":"alcohol" if pump==2 else "soft_drink"},
		"choices":[deal]}]


func station_hint(ui: Node, side: String) -> Dictionary:
	var chosen := INPUT._shared(ui,side,self)
	if chosen.is_empty(): return _refusal(ui,side)
	var press := "Click" if side=="desktop" else "Grip"
	return {"target": self, "point":chosen.entry.point, "outline":handle,
		"text":"%s · %s · %d %s"%[press,NAMES[pump],chosen.choice.price,"bit" if chosen.choice.price==1 else "bits"]}


## Why this tap gives nothing, for whoever stands before it.
func _refusal(ui: Node, side: String) -> Dictionary:
	var rows := station_entries("player")
	if rows.is_empty(): return {}
	var point: Vector3 = rows[0].point
	var deal: Dictionary = rows[0].choices[0]
	if deal.available and deal.allowed: return {}
	var near: bool = INPUT.HAND.looking_at(ui,point,.21,INPUT.REACH) if side=="desktop" else INPUT._origin(ui,side).distance_to(point)<.25
	if not near: return {}
	return {"target":self,"point":point,"outline":null,
		"text":NAMES[pump]+(" · None left today" if not deal.available else " · Grown ponies only")}


func station_use(ui: Node, side: String, down: bool) -> bool:
	if not down:return true
	var chosen := INPUT._shared(ui,side,self)
	var s := service()
	if chosen.is_empty() or not is_instance_valid(s) or s.game.get("inventory")!=ui: return false
	var result: String = SALE.purchase(s,"player",chosen.entry,chosen.choice,1,chosen.choice.price,SALE.TX.key())
	var bar: Node = ui.get("hotbar")
	if is_instance_valid(bar):
		var words: String = "In your briefcase · "+NAMES[pump]
		match result:
			"": pass
			"unaffordable": words = "%s costs %d %s"%[NAMES[pump],PRICES[pump],"bit" if PRICES[pump]==1 else "bits"]
			"no_space": words = "No room in your briefcase"
			_: words = result.replace("_"," ").capitalize()
		bar.set_message(words)
	return true
