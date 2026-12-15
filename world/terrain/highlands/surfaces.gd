extends Resource
## The distant clipmap and the full terrain use exactly one set of material
## textures. Save images, not renderer RIDs, so a headless bake also works.
@export var slices: Array[Image] = []
@export var relief: Image
static var _rock: Texture2DArray
static var _relief: ImageTexture
static var _canopy: ImageTexture

static func local_detail() -> Texture2DArray:
	return _rock

static func bind(material: Object) -> void:
	if DisplayServer.get_name() == "headless": return
	if _rock == null:
		var data: Resource = load("res://world/terrain/highlands/surfaces.res")
		if data == null or data.slices.size() != 4 or data.relief == null: return
		var layers := Texture2DArray.new()
		if layers.create_from_images(data.slices) != OK: return
		_rock = layers
		_relief = ImageTexture.create_from_image(data.relief)
		_canopy = ImageTexture.create_from_image(load("res://world/foliage/canopy.res"))
	if material is ShaderMaterial:
		material.set_shader_parameter("highland_layers",_rock)
		material.set_shader_parameter("highland_relief",_relief)
		material.set_shader_parameter("fir_canopy",_canopy)
		material.set_shader_parameter("highland_active",true)
	else:
		material.set_shader_param("highland_layers",_rock)
		material.set_shader_param("highland_relief",_relief)
		material.set_shader_param("fir_canopy",_canopy)
		material.set_shader_param("highland_active",true)
