extends RefCounted
## Public approach points shared by the base and replacement towns.
## Preserve the existing destination id for older plans and day tables.
const SITES:={"sweet_apple_acres":{
	"landmark":"landmark:appleacres_barned_01","house":"house:sweet_apple_acres_barn",
	"label":"Sweet Apple Acres barn","alt":"farm orchard apple farm"}}


## A town can supply either a scenery anchor or a walk-in building. The
## latter has an interior position. Meet at the exterior door instead.
static func approaches(places:Array)->Dictionary:
	var points:={}
	for id:String in SITES:
		var site:Dictionary=SITES[id]
		var interior:Node=null
		for entry:Dictionary in places:
			if entry.id==site.landmark and entry.position.is_finite():
				points[id]=entry.position
				break
			if entry.id==site.house and is_instance_valid(entry.get("node")):
				interior=entry.node
		if points.has(id) or not is_instance_valid(interior) or not interior.is_inside_tree() or interior.is_queued_for_deletion():continue
		if not interior.has_method("outside"):continue
		var door:Variant=interior.call("outside")
		if not door is Vector3 or not door.is_finite():continue
		points[id]=door
		places.append({"id":site.landmark,"label":site.label,"kind":"landmark","position":door,
			"node":interior,"open_ground":true,"inside_id":site.house})
	return points
