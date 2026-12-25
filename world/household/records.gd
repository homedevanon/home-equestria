extends RefCounted
## Local listening copies live outside world saves. Only these explicitly
## named record folders are read, with no recursion or media scanning.
const LIMIT:=64
const MAX_BYTES:=24*1024*1024

static func folders()->PackedStringArray:
	var paths:=PackedStringArray([ProjectSettings.globalize_path("user://records")])
	if OS.has_feature("pc"):
		var music:=OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
		if music.is_absolute_path():paths.append(music.path_join("Home Equestria/Records"))
	return paths


static func catalogue()->Array[Dictionary]:
	var rows:Array[Dictionary]=[]
	for location:String in folders():
		if not DirAccess.dir_exists_absolute(location):continue
		var library:=DirAccess.open(location)
		if library==null:continue
		for name:String in library.get_files():
			if rows.size()>=LIMIT:return rows
			if name.begins_with(".") or name.get_extension().to_lower() not in ["ogg","mp3"] or library.is_link(name):continue
			var label:=name.get_basename().validate_filename().strip_edges().replace("[","(").replace("]",")")
			if label.is_empty():continue
			var path:=location.path_join(name)
			var file:=FileAccess.open(path,FileAccess.READ)
			if file==null or file.get_length()<64 or file.get_length()>MAX_BYTES:continue
			rows.append({"file":path,"label":label.left(80)})
	return rows


static func open_record(row:Dictionary)->AudioStream:
	var path:String=row.file
	var parent:=DirAccess.open(path.get_base_dir())
	if parent==null or parent.is_link(path.get_file()):return null
	var file:=FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()<64 or file.get_length()>MAX_BYTES:return null
	var bytes:=file.get_buffer(file.get_length())
	match path.get_extension().to_lower():
		"ogg":
			if bytes.slice(0,4).get_string_from_ascii()!="OggS":return null
			return AudioStreamOggVorbis.load_from_buffer(bytes)
		"mp3":
			return AudioStreamMP3.load_from_buffer(bytes)
	return null
