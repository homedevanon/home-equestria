extends RefCounted
## Terrain3D 1.0.2 orders GPU layers by the native region dictionary. Keep
## surviving layers in place, reuse retired indices and upload only changed
## images. The native region index, collision builder, material and callbacks
## remain authoritative. No terrain, edit or extra region is stored here.
const BANKS:=3
const ALL_MAPS:=3
const MAX_ACTIVE:=160
## Optional fixed reserve for a group of nearby settlements. Keep the
## normal rebuild policy for a sparse coast or separated player and camera.
var preferred_capacity:=0
var _capacity:=0
var _rids:Array=[]
var _locations:Array=[]
var stats:Dictionary={}


static func _ids(data:Object)->Array:
	return [data.get_height_maps_rid(),data.get_control_maps_rid(),data.get_color_maps_rid()]


static func _images(data:Object)->Array:
	return [data.get_height_maps(),data.get_control_maps(),data.get_color_maps()]


func invalidate()->void:
	_rids.clear()
	_locations.clear()
	_capacity=0


## Grow all three arrays together once at a cold load. The padding is never
## in the region map, so it cannot be walked on, queried or drawn. Replacing
## an RID's content preserves the plugin's ownership and normal lifetime.
func _reserve(data:Object,count:int)->bool:
	if count<1 or count>MAX_ACTIVE or RenderingServer.get_rendering_device()==null:return false
	var ids:=_ids(data)
	var images:=_images(data)
	var copies:=_images(data)
	for i:int in BANKS:
		var bank:Array=images[i]
		if bank.is_read_only() or not is_same(bank,copies[i]) or bank.size()!=count or not ids[i].is_valid():return false
		if not (bank[0] is Image) or bank[0].is_empty():return false
	var wanted:=count+clampi(ceili(sqrt(float(count))*2.),4,10)
	if count<=preferred_capacity and count*2>=preferred_capacity-6:
		wanted=preferred_capacity
	var materialized:Array[RID]=[]
	for bank:Array in images:
		var padded:Array[Image]=[]
		padded.assign(bank)
		while padded.size()<wanted:padded.append(padded[0])
		var next:=RenderingServer.texture_2d_layered_create(padded,RenderingServer.TEXTURE_LAYERED_2D_ARRAY)
		if not next.is_valid():
			for rid:RID in materialized:RenderingServer.free_rid(rid)
			return false
		materialized.append(next)
	for i:int in BANKS:RenderingServer.texture_replace(ids[i],materialized[i])
	_rids=ids
	_capacity=wanted
	_locations=data.get_region_locations().duplicate()
	data.emit_signal("maps_changed")
	return true


func _rebuild(data:Object,why:String)->void:
	invalidate()
	data.update_maps()
	var count:int=data.get_region_count()
	var valid:=_reserve(data,count)
	stats={"strategy":"rebuild","reason":why,"capacity":_capacity if valid else count,"uploads":count*BANKS}


## Keep the old number for each surviving tile wherever possible. With fewer
## tiles, the ones at the end occupy gaps earlier in the array. Only the order
## of the native map changes. No entries enter or leave the active set.
func _arrange(all:Dictionary)->Dictionary:
	var awaiting:=all.duplicate()
	var keys:Array=[]
	var holes:Array[int]=[]
	for i:int in all.size():
		if i<_locations.size() and awaiting.has(_locations[i]):
			keys.append(_locations[i])
			awaiting.erase(_locations[i])
		else:
			keys.append(null)
			holes.append(i)
	var add:=awaiting.keys()
	for i:int in holes.size():keys[holes[i]]=add[i]
	var output:Dictionary=all.duplicate()
	output.clear()
	for location:Vector2i in keys:output[location]=all[location]
	return output


func publish(data:Object)->void:
	if _capacity==0 or _ids(data)!=_rids:
		_rebuild(data,"new textures")
		return
	var all:Dictionary=data.get_regions_all()
	var count:=all.size()
	if count==0 or count>_capacity or count*2<_capacity-6:
		_rebuild(data,"resize")
		return
	if all.is_read_only() or not is_same(all,data.get_regions_all()) or data.get_region_locations().size()!=count:
		_rebuild(data,"foreign dictionary")
		return
	var banks:=_images(data)
	for bank:Array in banks:
		if bank.size()!=_locations.size() or bank.is_read_only():
			_rebuild(data,"foreign arrays")
			return
	var ordered:=_arrange(all)
	var uploads:Array=[]
	var idx:=0
	for loc:Vector2i in ordered:
		var tile:Object=ordered[loc]
		if tile==null or tile.is_deleted() or tile.get_location()!=loc:
			_rebuild(data,"nonresident")
			return
		var maps:=[tile.get_height_map(),tile.get_control_map(),tile.get_color_map()]
		for i:int in BANKS:
			var pages:Array=banks[i]
			var source:Image=maps[i]
			var template:Image=pages[0]
			if source==null or source.is_empty() or source.get_format()!=template.get_format() or source.get_size()!=template.get_size() or source.has_mipmaps()!=template.has_mipmaps():
				_rebuild(data,"format")
				return
			if idx>=pages.size() or pages[idx]!=source or tile.is_edited():
				uploads.append([i,idx,source])
		idx+=1
	# No caller can observe a partially updated bank. All validation and
	# data collection above finishes before editing the shared containers.
	all.assign(ordered)
	if all.keys()!=ordered.keys():
		all.clear()
		for loc:Vector2i in ordered:all[loc]=ordered[loc]
	for bank:Array in banks:bank.resize(count)
	for op:Array in uploads:
		banks[op[0]][op[1]]=op[2]
		if op[0]==2 and preload("res://world/terrain/flat_colour.gd").small:continue
		RenderingServer.texture_2d_update(_rids[op[0]],op[2],op[1])
	data.calc_height_range(false)
	# add_region/remove_regionl marked the index dirty. Let Terrain3D rebuild
	# its coordinate lookup and dynamic bodies without discarding the textures.
	data.update_maps(ALL_MAPS,false,false)
	if data.get_region_locations()!=ordered.keys() or _ids(data)!=_rids:
		_rebuild(data,"plugin changed layout")
		return
	_locations=ordered.keys()
	data.emit_signal("height_maps_changed")
	data.emit_signal("control_maps_changed")
	data.emit_signal("color_maps_changed")
	stats={"strategy":"partial","capacity":_capacity,"uploads":uploads.size()}
