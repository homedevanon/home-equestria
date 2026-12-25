extends RefCounted
## These are observations of the live avatar and physical props. No bag
## slots, custom text, prices in storage, purchase history or hidden outfit.
const FOOD:=preload("res://world/food/food_interaction.gd")
const ITEMS:=preload("res://world/inventory/item_catalog.gd")
const PIECE:=preload("res://world/customization/thread/piece.gd")
const CLOTHES:=preload("res://world/customization/clothing_profile.gd")
const EXPR:=preload("res://world/companions/expressions.gd")
const VIEW:=preload("res://world/companions/observations.gd")
const HANDS:=["desktop","left","right"]


static func item_type(item:String)->String:
	if FOOD.has(item):return str(FOOD.CATALOG.slug(item)).replace("-","_")
	if item.begins_with("book:"):return "book"
	if item.begins_with("art:"):return "painting"
	if item.begins_with("letter:"):return "letter"
	if PIECE.valid(item):return PIECE.cut(item)
	if ITEMS.POTTERY.valid(item):return "vase"
	if ITEMS.ITEMS.has(item):return item.replace("-","_").replace(":","_")
	return ""


static func _garments(ui:Node,target:Node3D,report:Dictionary)->void:
	var suit:Node3D=ui.get("avatar") as Node3D
	var profile:Variant=ui.get("clothing")
	if not is_instance_valid(suit) or not suit.is_visible_in_tree() or not VIEW.near(suit,target,2.6):return
	if not profile is CLOTHES or profile.bathing:return
	if not profile._actors.any(func(w:WeakRef)->bool:return w.get_ref()==suit):return
	if CLOTHES._expressions_actor(suit):
		report.top="suit"
		report.trousers=true
		report.footwear="shoes"
		return
	var base:Dictionary=profile._base_layers()
	if base.get("top",false):report.top="suit"
	if base.get("trousers",false):report.trousers=true
	if base.get("shoes",false):report.footwear="shoes"
	if profile.data.get("wing_sandals",false):report.footwear="wing_sandals"
	if not profile._managed:return
	# Keep the cut, never a local painting identifier or a private recipe.
	for slot:String in ["shirt","coat","hat"]:
		var cut:=PIECE.cut(str(profile._wear.get(slot,"")))
		if cut not in ["shirt","vest","cap","suit"]:continue
		report[{"shirt":"top","coat":"outer","hat":"headwear"}[slot]]=cut


static func held(service:Node,actor:Node3D,query:RefCounted,player:Node3D)->Array:
	var seen:=[]
	var ui:Node=service.game.get("inventory")
	if not is_instance_valid(ui) or not ui.get("held") is Dictionary:return seen
	if not query._visible(actor,player,"player"):return seen
	for side:String in HANDS:
		var prop:=ui.held.get(side) as Node3D
		if not is_instance_valid(prop) or not VIEW.near(player,prop,2.4) or not query._visible(actor,prop,"held_item"):continue
		var kind:=item_type(str(prop.get_meta("item_id","")))
		if not EXPR.identifier(kind):continue
		# A handle, unlike its description, pins the physical hand loan.
		# The private token is never part of a report or the prompt.
		var data:={"type":kind,"hand":side}
		if kind=="vase":data.token=str(prop.get_meta("token",""))
		seen.append({"kind":"held_item","node":prop,"data":data})
	return seen


static func describe_player(service:Node,actor:Node3D,player:Node3D,query:RefCounted,report:Dictionary)->void:
	report.who="player"
	var ui:Node=service.game.get("inventory")
	if not is_instance_valid(ui):return
	_garments(ui,player,report)
	var seen:=held(service,actor,query,player)
	for item:Dictionary in seen:
		var at:String=item.data.hand
		if at!="desktop":report[at+"_hand"]=item.data.type
		if seen.size()==1:report.holding=item.data.type
		var book:Node=item.node.get_node_or_null("BookItem")
		if is_instance_valid(book) and book.get("opened")==true and item.data.type=="book":
			report.using="book"
			report.activity="reading"
	if ui.get("held") is Dictionary and ui.held.is_empty():report.holding="nothing"
	var grabber:Node=service.game.get("grabber")
	if is_instance_valid(grabber) and grabber.has_method("held_pony"):
		for hand:String in ["left","right"]:
			var pony:Node3D=grabber.held_pony(hand)
			if is_instance_valid(pony) and query._visible(actor,pony,"pony"):
				report.activity="carrying"
				report.using="pony"
				break


static func actions(service:Node,kind:String,report:Dictionary)->void:
	# An affordance describes the interface. Permission, current
	# availability and an actual reservation are separate questions.
	var tool:=""
	match kind:
		"seat":tool="sit" if service.allowed("places") else ""
		"door":tool="hold_open" if service.allowed("places") else ""
		"loan":
			if service.allowed("keepsakes"):tool="put_copy" if report.held else "take_copy"
		"copy","book":tool="borrow_copy" if service.allowed("reading") else ""
		"food":
			if report.get("for_sale",false):tool="buy"
			elif report.get("edible",false):tool="eat"
		"surface","measurement":tool="place" if service.allowed("keepsakes") else ""
		"instrument","piano":tool="play" if service.allowed("music") else ""
		"stove":tool="cook" if service.allowed("kitchen") else ""
		"pony","player":tool="face"
		"wheel":tool="spin" if service.allowed("studio") else ""
	if tool!="" and service.handlers.has(tool) and service.allowed(service.adapters.find_key(service.handlers[tool])):
		report.affords=tool
