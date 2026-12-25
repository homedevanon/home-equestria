extends RefCounted
## Bounded on-demand samples from existing object registries. Each target
## must pass the same visibility and identity checks as an explicit find.
const VIEW:=preload("res://world/companions/observations.gd")
const PROPERTIES:=preload("res://world/companions/visible_properties.gd")
const DISPLAY:=preload("res://world/companions/displays.gd")
const TOPICS:=["nearby","people","objects","furniture","changes"]
const OFFER:=["player","pony","seat","door","food","book","instrument","piano","wheel","towel","bath","stove","landmark"]
const FURNITURE:=["bed","bookshelf","shelf","wardrobe","chair","couch","sofa","lamp","mirror","desk","fridge","stool","bench","dresser","sideboard","counter","table","sill"]
const PROBES:=18
const WINDOW:=32


static func furnishing(node:Node3D)->String:
	if not node.is_in_group("house_furniture") and not node.is_in_group("companion_surfaces"):return ""
	var label:=str(node.get_meta("furniture",""))
	if label in DISPLAY.KINDS:return DISPLAY.KINDS[label]
	return label if label in FURNITURE else ""


static func _queue(candidates:Array,seen:Dictionary,node:Node3D,tag:String,centre:Vector3,range2:float,info:Dictionary={})->void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.is_queued_for_deletion() or node in seen:return
	var d:=centre.distance_squared_to(node.global_position)
	if not is_finite(d) or d>range2:return
	var n:=candidates.size()
	while n>0 and d<candidates[n-1].distance:n-=1
	if n>=WINDOW:return
	seen[node]=true
	candidates.insert(n,{"node":node,"distance":d,"kind":tag,"info":info})
	if candidates.size()>WINDOW:candidates.pop_back()


static func around(adapter:RefCounted,run:RefCounted,args:Dictionary)->Dictionary:
	var topic:String=args.get("kind","nearby")
	var radius:float=args.get("within",5.)
	var service:Node=run.service
	var centre:Vector3=run.actor.global_position
	var queue:=[]
	var seen:={}
	if topic in ["objects","nearby","changes","station","animal","held_item"]:
		if topic!="held_item" and service.allowed("stations"):
			var family:="animal" if topic=="animal" else "station" if topic in ["objects","station"] else "nearby"
			for station:Dictionary in service.adapters.stations.nearby(run,family,centre,radius):
				_queue(queue,seen,station.node,station.kind,centre,radius*radius,station)
		if topic not in ["station","animal"]:
			for item:Dictionary in PROPERTIES.held(service,run.actor,adapter,service.player()):
				_queue(queue,seen,item.node,"held_item",centre,radius*radius,item)
	for kind:String in OFFER:
		if topic not in TOPICS and kind!=topic:continue
		if topic=="people" and kind not in ["player","pony"]:continue
		if topic=="objects" and kind in ["player","pony","seat","door","bath"]:continue
		if topic=="furniture" and kind not in ["seat","stove","instrument","piano","bath","wheel"]:continue
		for candidate:Dictionary in adapter._candidates(run,kind,centre,radius):
			_queue(queue,seen,candidate.node,kind,centre,radius*radius)
	if topic in ["nearby","furniture","changes"]:
		for group:String in ["house_furniture","companion_surfaces"]:
			for node:Node in service.get_tree().get_nodes_in_group(group):
				if node is Node3D and not furnishing(node).is_empty():
					_queue(queue,seen,node,"furniture",centre,radius*radius)
	var checked:=0
	var tags:=[]
	for entry:Dictionary in queue:
		if checked>=PROBES or tags.size()>=VIEW.LIMIT:break
		checked+=1
		var item:Dictionary=entry.info if not entry.info.is_empty() else adapter._candidate(run,entry.node,entry.kind)
		if item.is_empty():continue
		var report:Dictionary=adapter.finding(run,item)
		if report.is_empty() or topic=="changes" and not report.get("changed",false):continue
		var ref:String=run.view.issue(item.kind,item.node,item.data)
		if ref.is_empty():return adapter.fail("limit")
		tags.append(ref)
	# Never infer a departure from a truncated or newly obstructed scan.
	var reason:="sample" if checked<queue.size() else "observed" if not tags.is_empty() else "nothing_seen"
	return adapter.ok(tags,reason)
