extends RefCounted
## A quiet plaster field, one pair of hand-painted sprigs and the household's
## door colour. The place selects the paint. The shell only locates the sprigs.
const PAINT := preload("res://world/interiors/horseville/palette.gd")
const SURFACE := preload("res://world/interiors/horseville/frontage.gdshader")
const BOOK := "res://world/interiors/horseville/frontage.json"
const FLOURISHES := preload("res://world/interiors/horseville/flourishes.res")
## Designs in the show's shape. Their closed houses carry three sets of parts and may stand mirrored, chosen by the lot.
const SHOW := "abcdefgh"
const PARTS := "res://world/interiors/horseville/house_parts.gdshaderinc"
## Where the painted sprigs sit on the new fronts: centre and height, clearance, width and height of one sprig.
## Small letters are the closed houses, capitals the homes with rooms.
const BAYS := {
	"a": [0.0, 4.154, 1.694, 1.363, 1.081],
	"b": [0.0, 4.172, 1.582, 0.987, 1.081],
	"c": [0.0, 60.0, 0.0, 1.0, 1.0],
	"d": [-0.52, 4.503, 0.851, 0.987, 0.799],
	"e": [-2.27, 4.977, 1.655, 1.081, 1.034],
	"f": [0.0, 4.388, 3.925, 0.799, 0.94],
	"g": [-0.685, 4.428, 1.613, 0.893, 1.034],
	"h": [-1.385, 4.444, 1.668, 1.034, 1.034],
	"A": [-0.3, 7.454, 0.135, 1.081, 1.081],
	"B": [0.1, 4.172, 1.539, 1.222, 1.081],
	"C": [0.99, 4.4, 1.524, 0.423, 0.517],
	"D": [-0.17, 4.253, 5.238, 0.564, 0.517],
	"E": [-2.42, 5.252, 2.494, 0.752, 0.987],
	"F": [0.1, 4.263, 1.472, 0.705, 0.799],
	"G": [-0.735, 4.203, 0.059, 0.752, 0.705],
	"H": [-1.385, 4.194, 1.611, 0.799, 0.658],
}
static var _show_parts: Shader
static var _book := {}
static var _street := PackedVector4Array()

static func _ink(html: String) -> Vector3:
	var c := Color.from_string(html,Color.MAGENTA).srgb_to_linear()
	return Vector3(c.r,c.g,c.b)

# The two plaster leaves at the arch were authored in the Exterior mesh.
# Both remain room finish for the full width of the side room.
static func _shared_wall(plan: Dictionary) -> Vector4:
	if plan.is_empty() or plan.rooms.size() < 2: return Vector4(1,1,-1,-1)
	var wing: Array = plan.rooms[1].rect
	var depth := float(plan.wall_thickness) + 0.002 # packed vertex tolerance in metres
	if plan.passage.side == "front":
		return Vector4(wing[0],wing[1],wing[2],float(wing[1])+depth)
	return Vector4(wing[0],wing[1],float(wing[0])+depth,wing[3])

# The closed cottages share one material per design, even when a batch has
# eight different colour families. One row per style, eight colours per row.
static func scenery(design: String) -> ShaderMaterial:
	var mat := finish(design,"scenery:"+design,PAINT.scenery(design))
	if _street.is_empty():
		var drawings: Dictionary = FLOURISHES.get_meta(&"drawings")
		for style: String in PAINT.STYLES:
			var row: Dictionary = _book.styles[style]
			var dye: Dictionary = row.inks
			for html: String in [dye.outside,dye.beam,dye.thatch,dye.hay,dye.shutter,row.stem,row.bloom,row.dot]:
				var c := _ink(html)
				_street.append(Vector4(c.x,c.y,c.z,drawings[row.mark]))
	mat.set_shader_parameter(&"street_palette",_street)
	if design in SHOW: mat.shader = _with_parts(mat.shader)
	return mat

# The same paint, with the choice of parts in front of it. Built from the shader text like the sheets below.
static func _with_parts(paint: Shader) -> Shader:
	if _show_parts == null:
		_show_parts = Shader.new()
		_show_parts.code = paint.code.replace("void vertex() {",
			"#include \"" + PARTS + "\"\nvoid vertex() {\n\tturned = house_parts(MODEL_MATRIX, UV2, VERTEX, NORMAL);").replace(
			"FRONT_FACING", "(FRONT_FACING != (turned == 1))")
	return _show_parts

static func finish(design: String, place: String, stock: ShaderMaterial, plan := {}) -> ShaderMaterial:
	if _book.is_empty():
		_book = JSON.parse_string(FileAccess.get_file_as_string(BOOK))
	var seed := PAINT.choices(place)
	var style: String = PAINT.STYLES[seed[0] % PAINT.STYLES.size()]
	var recipe: Dictionary = _book.styles[style]
	var inks: Dictionary = recipe.inks.duplicate()
	if (seed[1] & 1) != 0: inks.merge(recipe.second,true)
	var sash := PAINT._stain(inks.sash,PAINT._signed(seed,14)*3.0,1.0,1.0+PAINT._signed(seed,16)*0.06).srgb_to_linear()
	var colors: PackedVector4Array = stock.get_shader_parameter(&"pigments").duplicate()
	var slots: Dictionary = PAINT.BASE.get_meta(&"color_slots")
	var returns := colors.slice(0, int(slots.inset)+1)
	# Use the same dye variation as the inside of the door. Lime and straw
	# need a much smaller value range to look light in a shaded street.
	var shift := PAINT._signed(seed,2)
	var sat := 1.0 + PAINT._signed(seed,4)*0.052
	for role: String in inks:
		if role == "sash": continue # The two window faces have different colours.
		var angle := 1.32*shift + PAINT._signed(seed,14)*3.0
		var value := 1.0 + PAINT._signed(seed,16)*0.065
		match role:
			"outside":
				angle = shift*3.0
				value = 1.0 + PAINT._signed(seed,6)*0.014
			"door","inset","shutter","deep":
				angle = shift*1.5 + PAINT._signed(seed,8)*2.7
				value = 1.0 + PAINT._signed(seed,10)*0.075
			"thatch","hay","straw":
				angle = PAINT._signed(seed,12)*1.6
				value = 1.0 + PAINT._signed(seed,18)*0.025
		var c := PAINT._stain(inks[role],angle,sat,value).srgb_to_linear()
		colors[slots[role]] = Vector4(c.r,c.g,c.b,1.0)
	var mat := ShaderMaterial.new()
	mat.shader = SURFACE
	for param: StringName in [&"prints",&"print_layers",&"joinery",&"wall_roll",&"roof_roll"]:
		mat.set_shader_parameter(param,stock.get_shader_parameter(param))
	mat.set_shader_parameter(&"shared_wall",_shared_wall(plan))
	if stock.get_shader_parameter(&"closed_house"):
		mat.set_shader_parameter(&"closed_house",true)
		mat.set_shader_parameter(&"street_doors",stock.get_shader_parameter(&"street_doors"))
	else:
		mat.set_shader_parameter(&"house_lean",stock.get_shader_parameter(&"house_lean"))
	mat.set_shader_parameter(&"pigments",colors)
	mat.set_shader_parameter(&"returns",returns)
	var panel: Array = BAYS[design if stock.get_shader_parameter(&"closed_house") else design.to_upper()]
	var drawings: Dictionary = FLOURISHES.get_meta(&"drawings")
	mat.set_shader_parameter(&"flourishes",FLOURISHES)
	mat.set_shader_parameter(&"panel",Vector4(panel[0],panel[1],1.0/float(panel[3]),1.0/float(panel[4])))
	mat.set_shader_parameter(&"figure",Vector4(panel[2],drawings[recipe.mark],
		0.045*PAINT._signed(seed,26),0.043*PAINT._signed(seed,22)))
	mat.set_shader_parameter(&"outer_sash",Vector3(sash.r,sash.g,sash.b))
	mat.set_shader_parameter(&"stem",_ink(recipe.stem))
	mat.set_shader_parameter(&"bloom",_ink(recipe.bloom))
	mat.set_shader_parameter(&"dot_ink",_ink(recipe.dot))
	return mat


## Forward+ can instance matching surfaces without changing individual bounds,
## ranges or LODs. A sheet is local to one street owner and design. It stores
## eight full-precision sets of dyes, UV offsets and gable cuts. The moving
## windows keep their original finish when a leaf leaves the closed batch.
const SHEET_SIZE := 8
const STRIDE := 96
const SHEETS := &"_cottage_paint_sheets"
const ROW := &"cottage_offset"
static var _variants := {}
static var _enabled := "--cottage-instancing=off" not in OS.get_cmdline_user_args()

class Sheet:
	var material: ShaderMaterial
	var rows := PackedVector4Array()
	var used := 0

	func append(source: ShaderMaterial, front: bool) -> int:
		var start := used * STRIDE
		var colors: PackedVector4Array = source.get_shader_parameter(&"pigments")
		for i in mini(colors.size(),64): rows[start+i] = colors[i]
		var index := start + 64
		for key: StringName in [&"house_lean",&"joinery",&"wall_roll",&"roof_roll"]:
			rows[index] = source.get_shader_parameter(key)
			index += 1
		if front:
			var returns: PackedVector4Array = source.get_shader_parameter(&"returns")
			for i in 18: rows[index+i] = returns[i]
			index += 18
			for key: StringName in [&"panel",&"figure",&"shared_wall"]:
				rows[index] = source.get_shader_parameter(key)
				index += 1
			for key: StringName in [&"outer_sash",&"stem",&"bloom",&"dot_ink"]:
				var color: Vector3 = source.get_shader_parameter(key)
				rows[index] = Vector4(color.x,color.y,color.z,0.)
				index += 1
		used += 1
		material.set_shader_parameter(&"cottage_paint",rows)
		return start

## One shader variant per source. The same vertex and fragment code runs in
## both paths. Only the source of the plot-specific uniforms changes.
static func _sheet(town: Node, design: String, source: ShaderMaterial, front: bool) -> Sheet:
	var shader := source.shader
	if not _variants.has(shader):
		var variant := Shader.new()
		var flag := "#define COTTAGE_FRONTAGE\n" if front else ""
		variant.code = "#define COTTAGE_SHEET\n" + flag + shader.code
		_variants[shader] = variant
	if not town.has_meta(SHEETS): town.set_meta(SHEETS,{})
	var sheets: Dictionary = town.get_meta(SHEETS)
	var key := [design,shader,source.get_shader_parameter(&"prints"),source.get_shader_parameter(&"print_layers")]
	if front: key.append(source.get_shader_parameter(&"flourishes"))
	var sheet: Sheet = sheets.get(key)
	if sheet == null or sheet.used == SHEET_SIZE:
		sheet = Sheet.new()
		sheet.rows.resize(STRIDE*SHEET_SIZE)
		sheet.material = ShaderMaterial.new()
		sheet.material.shader = _variants[shader]
		for param: StringName in [&"prints",&"print_layers"]:
			sheet.material.set_shader_parameter(param,source.get_shader_parameter(param))
		if front: sheet.material.set_shader_parameter(&"flourishes",source.get_shader_parameter(&"flourishes"))
		sheets[key] = sheet
	return sheet

static func bind_street(town: Node, design: String, front: ShaderMaterial, outer: ShaderMaterial,
		walls: Array[MeshInstance3D], trim: Array[MeshInstance3D]) -> void:
	if not _enabled or town == null or DisplayServer.get_name() == "headless": return
	if RenderingServer.get_current_rendering_method() != "forward_plus": return
	for face: bool in [true,false]:
		var draws: Array[MeshInstance3D] = walls if face else trim
		if draws.is_empty(): continue
		var source := front if face else outer
		if source.shader == null or not source.shader.code.contains("COTTAGE_INK"): continue
		var sheet := _sheet(town,design,source,face)
		var start := sheet.append(source,face)
		for mesh in draws:
			if mesh.name == &"MergedFrames": mesh.set_meta(&"moving_leaf_finish",source)
			mesh.material_override = sheet.material
			mesh.set_instance_shader_parameter(ROW,start)
