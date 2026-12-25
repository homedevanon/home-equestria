extends RefCounted
## Local prints. The ticket stores the digest of a bounded, normalized PNG.
## The source path never leaves the open order and never enters saved JSON.
const ART := preload("res://world/painting/art_files.gd")
const PIECE := preload("res://world/customization/thread/piece.gd")
const MAX_BYTES:=12*1024*1024
const MAX_EDGE:=6144
const MAX_PIXELS:=16777216
const PREVIEW:=768
const PNG:="89504e470d0a1a0a"
const SOF:=[0xc0,0xc1,0xc2]
const MAX_PRINT_BYTES:=3*1024*1024
const FOLDER:="user://tailoring/"
static var _cache:={}


static func _word(b:PackedByteArray,start:int)->int:
	return (int(b[start])<<8)+int(b[start+1])


static func _long(b:PackedByteArray,start:int)->int:
	return (_word(b,start)<<16)+_word(b,start+2)


static func _png_size(bytes:PackedByteArray)->Vector2i:
	if bytes.size()<45 or bytes.slice(0,8).hex_encode()!=PNG or _long(bytes,8)!=13 or _long(bytes,12)!=0x49484452:return Vector2i.ZERO
	var w:=_long(bytes,16)
	var h:=_long(bytes,20)
	if w>MAX_EDGE or h>MAX_EDGE:return Vector2i.ZERO
	return Vector2i(w,h)


static func _jpeg_size(b:PackedByteArray)->Vector2i:
	if b.size()<14 or _word(b,0)!=0xffd8:return Vector2i.ZERO
	var at:=2
	var count:=0
	while at+4<=b.size() and count<1024:
		count+=1
		if b[at]!=0xff:return Vector2i.ZERO
		while at<b.size() and b[at]==0xff:at+=1
		if at+2>=b.size():break
		var mark:=int(b[at])
		at+=1
		if mark==0xda or mark==0xd9:return Vector2i.ZERO
		if mark==0x01 or mark in range(0xd0,0xd8):continue
		var length:=_word(b,at)
		if length<2 or at+length>b.size():return Vector2i.ZERO
		if mark in SOF:
			if length<8 or b[at+2]!=8:return Vector2i.ZERO
			return Vector2i(_word(b,at+5),_word(b,at+3))
		at+=length
	return Vector2i.ZERO


static func _size_ok(s:Vector2i)->bool:
	return s.x>0 and s.y>0 and maxi(s.x,s.y)<=MAX_EDGE and s.x*s.y<=MAX_PIXELS


static func _digest(buffer:PackedByteArray)->String:
	var context:=HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(buffer)
	return context.finish().hex_encode().left(PIECE.STAMP)


static func _buffer(path:String,limit:int)->PackedByteArray:
	if not FileAccess.file_exists(path):return PackedByteArray()
	var f:=FileAccess.open(path,FileAccess.READ)
	if f==null:return PackedByteArray()
	var size:=f.get_length()
	if size>limit or size<14:
		f.close()
		return PackedByteArray()
	var b:=f.get_buffer(size)
	f.close()
	return b if b.size()==size else PackedByteArray()


static func import_print(path:String)->Dictionary:
	var ext:=path.get_extension().to_lower()
	if ext not in ["png","jpeg","jpg"]:return {"error":"Choose a PNG or JPEG."}
	var b:=_buffer(path,MAX_BYTES)
	if b.is_empty():return {"error":"Choose a readable picture up to 12 MiB."}
	var kind:=ext=="png"
	var size:=_png_size(b) if kind else _jpeg_size(b)
	if not _size_ok(size):return {"error":"Choose a valid picture up to 16 megapixels and 6144 px per edge."}
	var image:=Image.new()
	var e:=image.load_png_from_buffer(b) if kind else image.load_jpg_from_buffer(b)
	if e!=OK or image.get_size()!=size:return {"error":"The picture could not be decoded."}
	image.convert(Image.FORMAT_RGBA8)
	var factor:=minf(1.,float(PREVIEW)/maxi(size.x,size.y))
	if factor<1.:image.resize(maxi(1,roundi(size.x*factor)),maxi(1,roundi(size.y*factor)),Image.INTERPOLATE_LANCZOS)
	if image.get_used_rect().size==Vector2i.ZERO:return {"error":"That picture is fully transparent."}
	var normalized:=image.save_png_to_buffer()
	if normalized.is_empty() or normalized.size()>MAX_PRINT_BYTES:return {"error":"Could not prepare the print."}
	var key:=_digest(normalized)
	image.generate_mipmaps()
	return {"error":"","image":key,"bytes":normalized,"texture":ImageTexture.create_from_image(image),"size":image.get_size()}


static func source(key:String)->String:
	if not PIECE.hex_text(key,PIECE.STAMP):return ""
	return ART.path("fabric_"+key+".png")


static func _read(path:String,key:String)->PackedByteArray:
	if path=="":return PackedByteArray()
	var bytes:=_buffer(path,MAX_PRINT_BYTES)
	var size:=_png_size(bytes)
	if not _size_ok(size) or maxi(size.x,size.y)>PREVIEW or _digest(bytes)!=key:return PackedByteArray()
	return bytes


static func preserve(preview:Dictionary)->bool:
	var key:String=preview.get("image","")
	var path:=source(key)
	if path.is_empty() or not preview.get("bytes") is PackedByteArray:return false
	var data:PackedByteArray=preview.bytes
	var size:=_png_size(data)
	if not _size_ok(size) or maxi(size.x,size.y)>PREVIEW or data.size()>MAX_PRINT_BYTES or key!=_digest(data):return false
	if FileAccess.file_exists(path):return not _read(path,key).is_empty()
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir())!=OK:return false
	var temp:=path+"."+Crypto.new().generate_random_bytes(6).hex_encode()+".tmp"
	var f:=FileAccess.open(temp,FileAccess.WRITE)
	if f==null:return false
	f.store_buffer(data)
	f.flush()
	var ok:=f.get_error()==OK
	f.close()
	if not ok or _read(temp,key).is_empty():return false
	if FileAccess.file_exists(path):return not _read(path,key).is_empty()
	return DirAccess.rename_absolute(temp,path)==OK


static func texture(key:String)->Texture2D:
	var path:=source(key)
	if path.is_empty():return null
	if _cache.has(path):
		var cached:Texture2D=_cache[path].get_ref()
		if cached!=null:return cached
	var data:=_read(path,key)
	if data.is_empty():return null
	var image:=Image.new()
	if image.load_png_from_buffer(data)!=OK:return null
	image.generate_mipmaps()
	var tex:=ImageTexture.create_from_image(image)
	while _cache.size()>=32:_cache.erase(_cache.keys()[0])
	_cache[path]=weakref(tex)
	return tex


## Mod and local swatches remain plain files. A change to a mod does
## not affect a sewn piece, which already has its own immutable copy.
static func files()->PackedStringArray:
	var names:=PackedStringArray()
	if not DirAccess.dir_exists_absolute(FOLDER):return names
	for file:String in DirAccess.get_files_at(FOLDER):
		if file.get_extension().to_lower() in ["png","jpg","jpeg"]:names.append(file)
		if names.size()>=128:break
	names.sort()
	return names


## Ask only when the player opens the swatch drawer. Mods can provide
## raw files in their own pack. They cannot redirect the picker to an
## arbitrary personal path or alter an already purchased piece.
static func options(host:Node,cut:String)->Array[Dictionary]:
	var opts:Array[Dictionary]=[]
	var mods:=host.get_node_or_null("/root/Mods") if host and host.is_inside_tree() else null
	if mods!=null and mods.has_method("filter"):
		var entries:Variant=mods.call("filter","boutique.prints",[],{"cut":cut})
		if entries is Array:
			for entry:Variant in entries.slice(0,128):
				if not entry is Dictionary or not entry.get("label") is String or not entry.get("path") is String:continue
				var path:String=entry.path
				if path.length()>2048 or not path.begins_with("res://mods/") or path!=path.simplify_path() or "\\" in path:continue
				if path.get_extension().to_lower() not in ["png","jpeg","jpg"]:continue
				var title:String=entry.label.left(52).replace("\n"," ").replace("\r"," ").strip_edges()
				if title.is_empty() or not FileAccess.file_exists(path):continue
				opts.append({"label":title,"path":path})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	for file:String in files():
		opts.append({"label":file.get_basename().left(52).replace("\n"," ").replace("\r"," "),"path":FOLDER.path_join(file)})
	return opts
