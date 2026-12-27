extends RefCounted
## Keep the surveyed paint and relief lossless. The two repeating detail
## maps share a separate BC7 array. All three terrain materials reuse both.
static var bank: Texture2DArray
static var detail: Texture2DArray


static func bind(material: Object) -> bool:
	if DisplayServer.get_name() == "headless": return false
	if bank == null:
		var source: Resource = load("res://world/cantertown/stone.res")
		if not source or not source.has_meta("maps"): return false
		var maps: Array[Image] = []
		maps.assign(source.get_meta("maps"))
		if maps.size() != 4: return false
		var survey := Texture2DArray.new()
		var repeats := Texture2DArray.new()
		if survey.create_from_images(maps.slice(0, 2)) != OK: return false
		if repeats.create_from_images(maps.slice(2, 4)) != OK: return false
		bank = survey
		detail = repeats
	if material is ShaderMaterial:
		material.set_shader_parameter("ct_stone_bank", bank)
		material.set_shader_parameter("ct_stone_detail", detail)
		material.set_shader_parameter("ct_stone_ready", true)
	else:
		material.set_shader_param("ct_stone_bank", bank)
		material.set_shader_param("ct_stone_detail", detail)
		material.set_shader_param("ct_stone_ready", true)
	return true
