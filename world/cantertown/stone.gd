extends RefCounted
## Shared bank, linear data and colour in distinct slices. Avoid a second
## upload on streaming or when the main landscape toggles quality.
static var bank: Texture2DArray

static func bind(material: Object) -> bool:
	if DisplayServer.get_name()=="headless": return false
	if bank==null:
		var source: Resource = load("res://world/cantertown/stone.res")
		if not source: return false
		var maps: Array[Image] = []
		maps.assign(source.get_meta("maps"))
		if maps.size()!=4: return false
		var texture := Texture2DArray.new()
		if texture.create_from_images(maps)!=OK: return false
		bank = texture
	if material is ShaderMaterial:
		material.set_shader_parameter("ct_stone_bank",bank)
		material.set_shader_parameter("ct_stone_ready",true)
	else:
		material.set_shader_param("ct_stone_bank",bank)
		material.set_shader_param("ct_stone_ready",true)
	return true
