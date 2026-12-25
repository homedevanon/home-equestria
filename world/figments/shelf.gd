extends RefCounted
## Every figment that became a thing in this world. Each keeps its two drawings and what it does in
## figments/ beside the world's paintings. The item id is "figment:<id>"; the id stays the same
## through every touch-up, so changing the drawing changes the thing one already has.
const PAGE:=preload("res://world/figments/page.gd")
const DRAWING:=preload("res://world/figments/drawing.gd")
const VOXEL:=preload("res://world/figments/voxel.gd")
const FILES:=preload("res://world/painting/art_files.gd")
const PREFIX:="figment:"
## Only the active bundled entry supplies an item behaviour. File and
## inventory access stay available even when no mod has been loaded.
static var behaviour:Script
static var _rows:={}
static var _from:=""

static func directory()->String:
	return FILES.directory.get_base_dir().path_join("figments") if not FILES.directory.is_empty() else "user://figments/made"

static func key_of(item_id:String)->String:return item_id.trim_prefix(PREFIX)
static func path(key:String,off:=false)->String:return directory().path_join(key+("-off" if off else "")+".json")

## Keeps both drawings and returns the item's id, or "" when nothing could be kept.
static func put(still:PAGE,off:PAGE)->String:
	var key:=str(still.about.get("id",""))
	if still.shapes.is_empty() or not key.is_valid_identifier():return ""
	if not still.save(path(key)) or not off.save(path(key,true)):return ""
	_rows.erase(key)
	return PREFIX+key

## {"about","picture","still":{mesh,bounds},"off":{…}}. A figment whose file is gone is a blank page.
static func row(item_id:String)->Dictionary:
	if _from!=directory():
		_from=directory()
		_rows.clear()
	var key:=key_of(item_id)
	if _rows.has(key):return _rows[key]
	var still:=PAGE.new()
	var off:=PAGE.new()
	var there:=still.open(path(key))
	off.open(path(key,true))
	if not there or still.shapes.is_empty():
		var sheet:Array[Dictionary]=[DRAWING.shape(PackedVector2Array([Vector2(20,10),Vector2(80,10),Vector2(80,90),Vector2(20,90)]),Color("3b2a33"),2.,Color("fbf4d6"),true)]
		still.shapes=sheet
	var about:=still.about
	var grip:Vector2=about.grip*DRAWING.PX if about.has("grip") else Vector2.INF
	var picture:=DRAWING.picture_of(still.shapes)
	var solid:=VOXEL.build(picture,grip,about.get("cm",Vector2.ZERO))
	var made:={"about":about,"picture":picture,"still":solid,"off":{}}
	if not off.shapes.is_empty() and not solid.is_empty():made.off=VOXEL.build(DRAWING.picture_of(off.shapes),grip,Vector2.ZERO,solid.frame)
	if made.off.is_empty():made.off=made.still
	_rows[key]=made
	return made

static func about(item_id:String)->Dictionary:return row(item_id).about

static func name_of(item_id:String)->String:
	var said:=str(about(item_id).get("name",""))
	return said if not said.is_empty() else "Figment"

static func definition(item_id:String)->Dictionary:
	var does:Dictionary=about(item_id).get("does",{})
	return {"name":name_of(item_id),"description":str(does.get("about","")) if not does.is_empty() else "You drew it, and here it is.","stack":1,"figment":true}

static func icon(item_id:String)->Texture2D:
	var one:=row(item_id)
	if not one.has("icon"):
		var picture:Image=one.picture
		var used:=picture.get_used_rect()
		var side:=maxi(maxi(used.size.x,used.size.y),1)
		var made:=Image.create_empty(side,side,false,Image.FORMAT_RGBA8)
		made.blit_rect(picture,used,(Vector2i(side,side)-used.size)/2)
		var big:=maxi(1,ceili(160./side))
		if big>1:made.resize(side*big,side*big,Image.INTERPOLATE_NEAREST)
		one.icon=ImageTexture.create_from_image(made)
	return one.icon
