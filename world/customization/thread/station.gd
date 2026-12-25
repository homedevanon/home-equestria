extends Node3D
## The existing household router checks the first solid along the eye or
## controller ray. Keep the point in the furniture's own space for later
## checks, including after a shift change or moving the player.
const TARGET:=1<<27
const RAIL:=preload("res://world/customization/thread/rail.gd")
const STATION:="res://world/customization/thread/station.gd"
const SHOP:="horseville:boutique:outfits"
const FITTING:="house:carousel_boutique.fitting"
const TAILOR:="charity"
var body:StaticBody3D
var site:String
var cut:String
var highlight:Node3D


static func install(target:StaticBody3D,address:String,sample:="",mark:Node3D=null)->Node3D:
	if not is_instance_valid(target) or target.has_node("Tailoring"):return null
	if sample.is_empty() and not RAIL.room(address):return null
	if not sample.is_empty() and sample not in RAIL.PIECE.CUTS:return null
	var place:Node3D=load(STATION).new()
	place.name="Tailoring"
	place.body=target
	place.site=address if sample.is_empty() else ""
	place.cut=sample
	place.highlight=mark if is_instance_valid(mark) else target
	target.set_meta("fixture_id","tailor")
	target.collision_layer|=TARGET
	target.add_to_group("fixed_controls")
	target.add_child(place)
	if not sample.is_empty():place.add_to_group("boutique_orders")
	return place


static func _present(thing:Node3D)->bool:
	return is_instance_valid(thing) and thing.is_inside_tree() and not thing.is_queued_for_deletion() and thing.is_visible_in_tree() and thing.global_transform.is_finite()


static func keep(anchor:Dictionary,host:Node)->bool:
	if not is_instance_valid(host) or not host.is_inside_tree():return false
	var surface:Variant=anchor.get("surface")
	if not is_instance_valid(surface) or not _present(surface) or not _present(host.camera):return false
	if surface.get_world_3d()!=host.camera.get_world_3d():return false
	var here:Vector3=surface.to_global(anchor.local)
	var eye:Vector3=host.camera.global_position
	if not here.is_finite() or eye.distance_to(here)>3.32:return false
	var exclude:Array[RID]=[surface.get_rid()]
	if host.player_body is CollisionObject3D:exclude.append(host.player_body.get_rid())
	if eye.distance_to(here)>.025:
		var end:=here.move_toward(eye,.024)
		var q:=PhysicsRayQueryParameters3D.create(eye,end,1,exclude)
		q.hit_from_inside=true
		if not host.camera.get_world_3d().direct_space_state.intersect_ray(q).is_empty():return false
	if anchor.cut.is_empty():return RAIL.room(anchor.site)
	var station:Node=surface.get_node_or_null("Tailoring")
	var clerk:Variant=anchor.get("clerk")
	return station!=null and station.cut==anchor.cut and is_instance_valid(clerk) and clerk==station.tailor()


static func request(ui:Node,item:StaticBody3D,at:Vector3,address:String,sample:="",clerk:Node3D=null)->bool:
	if not is_instance_valid(ui) or not ui.has_method("_show_clothes") or not at.is_finite():return false
	if not _present(item) or not item.has_meta("fixture_id"):return false
	var visit:={"surface":item,"local":item.to_local(at),"site":address,"cut":sample,"clerk":clerk}
	if not keep(visit,ui):return false
	if not sample.is_empty() and ui._pony():
		ui.hotbar.set_message("Pony accessories are on the shelves. Come back on two legs for a fitting.")
		return true
	ui._show_clothes(visit)
	return ui.customizer.opened


func tailor()->Node3D:
	if not _present(body):return null
	var clock:=get_node_or_null("/root/TimeOfDay")
	if clock!=null and (clock.hours<9. or clock.hours>=17.):return null
	var room:=body.get_parent_node_3d()
	if room==null:return null
	for worker:Node3D in get_tree().get_nodes_in_group("boutique_tailors"):
		if not _present(worker) or worker.get_world_3d()!=body.get_world_3d():continue
		if not worker.has_meta("boutique_work") or worker.get_meta("boutique_work")!=room:continue
		if worker.get("sleeping")==true or worker.get_meta("boutique_id","")!=TAILOR:continue
		var delta:Vector3=worker.global_position-global_position
		if absf(delta.y)>1.62 or delta.slide(Vector3.UP).length()>2.35:continue
		return worker
	return null


func prompt(_key:String,_point:Vector3,_handle:String)->String:
	if cut.is_empty():return "Open wardrobe"
	return "Order a "+str(RAIL.PIECE.LABELS[cut]).to_lower()+"  ·  %d bits"%RAIL.PIECE.PRICE if tailor()!=null else "Check shop hours"


func outline(_key:String)->Node3D:
	return highlight if is_instance_valid(highlight) else body


func use_control(_key:String,ui:Node,_side:String,point:Vector3,_handle:="")->bool:
	if cut.is_empty():return request(ui,body,point,site)
	var clerk:=tailor()
	if clerk==null:
		ui.hotbar.set_message("Fittings run from 9 am to 5 pm when the dressmaker is here.")
		return true
	return request(ui,body,point,"",cut,clerk)
