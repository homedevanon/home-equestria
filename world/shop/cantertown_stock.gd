extends RefCounted
## Links each permanent stock key to a physical, artist-measured surface.
## An unloaded display still has a row in the economy's stock catalogue.
const COUNTERS := [
	{"id":"cantertown:pets:care","title":"Pet Shop","place":"pets","board":"care",
		"items":["goods:pet-bowl","goods:treat-tin","goods:grooming-brush"]},
	{"id":"cantertown:salon:finishing","title":"Mane Salon","place":"salon","board":"finishing",
		"items":["wear:cat-eye-glasses:0","wear:scarf:13","wear:aviators:0"]},
	{"id":"cantertown:post:paper","title":"Royal Post","place":"post","board":"paper",
		"items":["goods:paper-plain","goods:paper-cream","goods:paper-floral","goods:paper-hearts","goods:quill","notebook"]},
	{"id":"cantertown:jewel:case","title":"Jewel Box","place":"gem","board":"stones",
		"items":["goods:sunstone","goods:moonstone","goods:rainstone","wear:spa-necklace:0"]},
	{"id":"cantertown:carousel:formal","title":"Cantertown Carousel","place":"boutique","board":"formal",
		"items":["outfit:opera-night","outfit:garden-party","outfit:observatory","outfit:cantertown-evening","outfit:manehattan-business","outfit:saddle-arabian-travel"]},
	{"id":"cantertown:carousel:ribbons","title":"Ribbon counter","place":"boutique","board":"ribbons",
		"items":["wear:scarf:14","wear:bowtie:0","wear:necktie:0"]},
	{"id":"cantertown:milliner:crowns","title":"The Hat Stand","place":"hat","board":"crowns",
		"items":["wear:cowpony-hat:0","wear:detective-hat:0","wear:nurse-cap:0","wear:wizard_hat:4"]},
]


static func mounted(shop:Node,displays:Dictionary)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	if not shop.is_inside_tree():return result
	var town:=shop.get_tree().get_first_node_in_group("civic_buildings") as Node3D
	if town==null or town.get("venues")==null:return result
	var shop_scene:=shop.get_viewport().get_camera_3d()
	if not is_instance_valid(shop_scene) or shop_scene.get_world_3d()!=town.get_world_3d():return result
	for spec:Dictionary in COUNTERS:
		var venue:Variant=town.venues.open.get(spec.place)
		var old:Variant=displays.get(spec.id)
		var present:bool=is_instance_valid(venue) and venue.is_inside_tree() and not venue.is_queued_for_deletion()
		if is_instance_valid(old):
			if present and old.is_inside_tree() and old.get_parent()==venue.art and not old.is_queued_for_deletion():continue
			old.queue_free()
		displays.erase(spec.id)
		if not present:continue
		var counter:Dictionary=venue.doc.attrs.get("service",{}).get(spec.board,{})
		if counter.is_empty():continue
		var p:Array=counter.p
		result.append({"id":spec.id,"counter":true,"items":spec.items,"columns":spec.items.size(),"parent":venue.art,
			"at":Vector3(p[0],p[1],p[2]),"turn":float(counter.yaw),"title":spec.title,
			"spacing":Vector2(float(counter.width)/spec.items.size(),float(counter.depth))})
	return result
