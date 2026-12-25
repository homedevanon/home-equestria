extends RefCounted
## Shared, actor-relative station choices. A station that only supplies a
## cursor hint or a UI callback has no autonomous behaviour. Caller text
## never selects a method. World code computes choices on demand.
const NATIVE:=preload("res://world/mechanics/stations/stations.gd")
const GROUP:="mechanics_station_nodes"
const LIMIT:=8
const TYPES:=["station","animal","plant","water_source","watering_can"]
const ACTIONS:=["borrow","fill","water","return_tool","buy","work","activate"]
const SHARED:=["available","awake","name","empty","free","wet","ready","thirsty","count","capacity","owner","type","held","state","stock","price","raining","need","mine","item"]
const FLAGS:=["available","awake","empty","free","wet","ready","thirsty","held","raining","mine"]
const COUNTS:=["count","capacity","stock","price","need"]


static func label(v:Variant)->bool:
	if not v is String or v.length()<1 or v.length()>40:return false
	for c in v:
		if c not in "abcdefghijklmnopqrstuvwxyz0123456789_":return false
	return true


static func _choice(v:Variant,player:bool)->Dictionary:
	if not v is Dictionary or not label(v.get("action")) or not v.get("available") is bool:return {}
	var category:Variant=v.get("mode")
	if category not in ["local","purchase","player"]:return {}
	# A registered action can be physically ready while the actor has no
	# permission. A provider may restrict access, never grant a pony a menu.
	var granted:Variant=v.get("allowed",true)
	if not granted is bool:return {}
	var result:={"action":v.action,"mode":category,"available":v.available,"allowed":granted and (player or category!="player")}
	if v.has("with"):
		if v["with"] not in TYPES:return {}
		result["with"]=v["with"]
	if category=="purchase":
		if v.action!="buy" or not label(v.get("item")):return {}
		if not v.get("price") is int or v.price<1 or v.price>9999:return {}
		if not v.get("stock") is int or v.stock<0 or v.stock>1000000:return {}
		if not label(v.get("lot")) or not v.get("seller") is String or not v.get("product") is String:return {}
		if v.has("delivery_day"):
			if not v.delivery_day is int or v.delivery_day< -1:return {}
			result.delivery_day=v.delivery_day
		result.merge({"price":v.price,"item":v.item,"stock":v.stock,"product":v.product,"lot":v.lot,"seller":v.seller})
	elif v.has("price") or v.action=="buy":return {}
	return result


static func entries(node:Node3D,id:String)->Array:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.is_queued_for_deletion() or not node.is_visible_in_tree():return []
	if not node.is_in_group(GROUP):return []
	if not node.has_method("station_entries"):
		# The existing production registry already owns the inputs,
		# work eligibility and output. Discover it without emulating a
		# player's hands or exposing other callbacks as AI operations.
		if id=="player" or not "station_id" in node:return []
		var registry:Node=NATIVE.of(node.get_tree())
		if not is_instance_valid(registry) or not registry.has_method("process_entry"):return []
		var native:Dictionary=registry.process_entry(node,id)
		return [] if native.is_empty() else [native]
	var raw:Variant=node.station_entries(id)
	if not raw is Array or raw.size()>LIMIT:return []
	var result:=[]
	var ids:={}
	for e:Variant in raw:
		if not e is Dictionary or not label(e.get("key")) or e.get("kind") not in TYPES or ids.has(e.key):return []
		ids[e.key]=true
		var target:Variant=e.get("node",node)
		if not is_instance_valid(target) or not target is Node3D or (target!=node and not node.is_ancestor_of(target)):return []
		if not target.is_visible_in_tree() or target.is_queued_for_deletion():continue
		if not e.get("point") is Vector3 or not e.point.is_finite() or target.global_position.distance_to(e.point)>2.5:return []
		var row:={"key":e.key,"kind":e.kind,"point":e.point,"node":target,"station":node,"choices":[],"facts":{}}
		if e.get("front") is Vector3 and e.front.is_finite() and e.front.distance_to(e.point)<3.5:row.front=e.front
		if not e.get("choices") is Array or e.choices.size()>LIMIT or not e.get("facts") is Dictionary:return []
		for field:String in SHARED:
			if not e.facts.has(field):continue
			# Mods may supply human-facing titles or wake flags as private
			# metadata. Only a typed animal opts into these public fields.
			if field in ["name","awake"] and e.kind!="animal":continue
			var value:Variant=e.facts[field]
			if field in FLAGS:
				if not value is bool:return []
			elif field in COUNTS:
				if not value is int or value<0 or value>1000000:return []
			elif not label(value):return []
			row.facts[field]=value
		var seen:={}
		for raw_option:Variant in e.choices:
			var choice:=_choice(raw_option,id=="player")
			if choice.is_empty() or seen.has(choice.action):return []
			seen[choice.action]=true
			row.choices.append(choice)
		result.append(row)
	return result


static func entry(node:Node3D,id:String,key:String)->Dictionary:
	for row:Dictionary in entries(node,id):
		if row.key==key:return row
	return {}


static func select(row:Dictionary,action:String)->Dictionary:
	for option:Dictionary in row.get("choices",[]):
		if option.action==action:return option
	return {}
