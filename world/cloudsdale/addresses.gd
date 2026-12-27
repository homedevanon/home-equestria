extends RefCounted
## The address book of Cloudsdale: which resident lives behind which door. Like the capital's book
## (world/cantertown/addresses.gd) it outlives the loaded rooms, keeps every saved address that still
## fits, and gives the rest a free home by name, so the same pony finds the same door in every world.
## It reads the city's own list and never the scene. With no released city it knows no home at all.
const SKY:=preload("res://world/cloudsdale/sky_day.gd")
const PLANS:=preload("res://world/cloudsdale/room_plans.gd")
const FAMILIES:=preload("res://world/population/pony_households.gd")
const REGION:=SKY.REGION
const PREFIX:=REGION+":"
const GROUP:=&"cloudsdale_homes"
## Homes that belong to somepony who is not in the roster. Nopony else moves in.
const KEPT:={"shy_home":"Flustershy's parents"}
## A row marked "vacant" in places.json opens to visitors. No resident is given it, because the walk
## map has no floor for it, and so every resident keeps the house she has.
## One bed for two at most.
const ROOM:=2

static func open()->bool:
	return SKY.city()!=null

static func _homes()->Dictionary:
	var city:=SKY.city()
	return city.places().get("homes",{}) if city!=null else {}

static func place(id:String)->String:
	return PREFIX+id

static func ours(address:String)->bool:
	return address.begins_with(PREFIX)

## The row of places.json, or {}.
static func row(address:String)->Dictionary:
	return _homes().get(address.trim_prefix(PREFIX),{}) if ours(address) else {}

static func label(id:String)->String:
	var number:=id.get_slice("-",1)
	return "House %d in Cloudsdale"%number.to_int() if number.is_valid_int() else "The Shy family's home in Cloudsdale"

static func _point(raw:Array)->Vector3:
	return SKY.city().data.root+Vector3(raw[0],raw[1],raw[2])

## In front of the door, in the world. INF for an address that is not up here.
static func front(address:String)->Vector3:
	var home:=row(address)
	if home.is_empty():return Vector3.INF
	for stand:Dictionary in home.get("stand",[]):
		if str(stand.id).ends_with("threshold"):return _point(stand.pos)
	return _inside(home,"front")

## The middle of the room, in the world: where she is while no body stands for her.
static func room(address:String)->Vector3:
	var home:=row(address)
	return _inside(home,"centre") if not home.is_empty() else Vector3.INF

static func _inside(home:Dictionary,what:String)->Vector3:
	var kind:=str(home.get("kind",""))
	var plan:=PLANS.of(kind)
	if plan.is_empty():return Vector3.INF
	var at:Vector3=plan.front if what=="front" else PLANS.point(plan,int(plan[what]))
	return Transform3D(Basis(Vector3.UP,deg_to_rad(float(home.at.yaw))),_point(home.at.pos))*(PLANS.frame(kind)*at)

## The loaded home at this address, or null.
static func house(tree:SceneTree,address:String)->Node3D:
	for home:Node in tree.get_nodes_in_group(GROUP):
		if home.address==address and not home.is_queued_for_deletion():return home as Node3D
	return null

## Her home is up here and the city is not standing yet.
static func pending(address:String)->bool:
	if not ours(address):return false
	var city:=SKY.city()
	return city!=null and not city.settled()

## `waiting`: residents missing for this session only. Their addresses stay theirs.
static func assign(ids:Array,saved:Dictionary,waiting:Dictionary={})->bool:
	var vacant:Array=_homes().keys().filter(func(id:String)->bool:return not KEPT.has(id) and not _homes()[id].get("vacant",false) and not PLANS.of(str(_homes()[id].get("kind",""))).is_empty())
	vacant.sort()
	if vacant.is_empty():return false
	var groups:={}
	for id:String in ids:groups.get_or_add(FAMILIES.bedtime_key(id),[]).append(id)
	var order:Array=groups.keys()
	order.sort()
	var taken:={}
	for id:String in waiting:
		if ours(str(saved.get(id,""))):taken[str(saved[id]).trim_prefix(PREFIX)]=true
	var given:={}
	# Whoever lives somewhere stays there.
	for group:String in order:
		groups[group].sort()
		for id:String in groups[group]:
			var home:=str(saved.get(id,"")).trim_prefix(PREFIX)
			if not ours(str(saved.get(id,""))) or not home in vacant or taken.has(home):continue
			taken[home]=true
			given[group]=home
			break
	for group:String in order:
		if given.has(group):continue
		if groups[group].size()>ROOM:push_warning("[homes] %d ponies share one bed in Cloudsdale"%groups[group].size())
		var start:=posmod(group.hash(),vacant.size())
		for step:int in vacant.size():
			var home:String=vacant[(start+step)%vacant.size()]
			if taken.has(home):continue
			taken[home]=true
			given[group]=home
			break
		if not given.has(group):push_warning("[homes] No free home in Cloudsdale for "+group)
	var changed:=false
	for id:String in saved.keys():
		if ours(str(saved[id])) and not id in ids and not waiting.has(id):
			saved.erase(id)
			changed=true
	for group:String in given:
		for id:String in groups[group]:
			if saved.get(id)==place(given[group]):continue
			saved[id]=place(given[group])
			changed=true
	return changed
