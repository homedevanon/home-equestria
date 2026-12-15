extends RefCounted
## A shell tells us where to put the paint. The stable plot ID picks the paint.
const BASE := preload("res://world/interiors/horseville/paint.res")
const COLOURS := "res://world/interiors/horseville/palettes.json"
const OPTIONS := "res://world/interiors/horseville/variations.json"
const STREET := "res://world/interiors/horseville/street.json"
const ACCENTS := "res://world/interiors/horseville/plot_accents.json"
# Fixed order so reformatting a JSON file cannot redecorate an existing save.
const STYLES := ["house_a","house_b","house_c","house_d","house_e","house_f","house_g","house_h"]
const PLOT_ACCENTS := {
	"house_a":["buttercup","peony","orchard","cornflower"],
	"house_b":["cornflower","bluebell","peony","buttercup"],
	"house_c":["lilac","buttercup","sunset","peony"],
	"house_d":["orchard","verbena","buttercup","sunset"],
	"house_e":["peony","sunset","lilac","orchard"],
	"house_f":["verbena","cornflower","orchard","peony"],
	"house_g":["bluebell","lilac","verbena","buttercup"],
	"house_h":["sunset","bluebell","cornflower","lilac"],
}
static var _colours: Dictionary = {}
static var _options: Dictionary = {}
static var _accents: Dictionary = {}
static var _street: Dictionary = {}
static var _materials: Dictionary = {}

static func _paint(inks: Dictionary) -> ShaderMaterial:
	var mat := BASE.duplicate(false) as ShaderMaterial
	var colors: PackedVector4Array = BASE.get_meta("swatches")
	colors = colors.duplicate()
	var slots: Dictionary = BASE.get_meta("color_slots")
	for role: String in inks:
		var ink := Color.from_string(inks[role],Color.MAGENTA).srgb_to_linear()
		colors[slots[role]] = Vector4(ink.r,ink.g,ink.b,1.)
	mat.set_shader_parameter("pigments",colors)
	return mat

static func choices(place_id: String) -> PackedByteArray:
	# Use separate bytes for independent choices. No shared RNG or load-order state.
	return ("interior:"+preload("res://world/names/id_alias.gd").legacy_id(place_id)).sha256_buffer()

static func _signed(seed: PackedByteArray, offset: int) -> float:
	return seed.decode_u16(offset)/32767.5-1.0

static func _stain(ink: String, degrees: float, saturation: float, light: float) -> Color:
	var c := Color.from_string(ink,Color.MAGENTA)
	return Color.from_hsv(fposmod(c.h+degrees/360.,1.),clampf(c.s*saturation,0.,1.),clampf(c.v*light,0.,1.))

static func _pigments(source: Dictionary, seed: PackedByteArray) -> Dictionary:
	var inks := source.duplicate()
	var hue := _signed(seed,2)*6.
	var sat := 1.+_signed(seed,4)*.052
	var value := 1.+_signed(seed,6)*.035
	for role: String in inks:
		var rotation := hue
		var light := value
		match role:
			"door","inset":
				rotation = hue*.25+_signed(seed,8)*2.7
				light = 1.+_signed(seed,10)*.075
			"curtain","pleat","lining":
				rotation = hue*.4+_signed(seed,12)*10.
			"beam","frame","panel":
				rotation = hue*.22+_signed(seed,14)*3.
				light = 1.+_signed(seed,16)*.075
			"floor":
				rotation = hue*.20+_signed(seed,18)*2.6
				light = 1.+_signed(seed,20)*.075
			"gold","brass","trim","lightwood":
				rotation *= .4
		inks[role] = _stain(inks[role],rotation,sat,light).to_html(false)
	return inks

static func _layer(key: String, second: bool) -> int:
	var extra: Dictionary = BASE.get_meta("alternate_layers")
	if second and extra.has(key): return int(extra[key])
	var prints: PackedStringArray = BASE.get_meta("printed_layers")
	return prints.find(key)

static func _architecture(inks: Dictionary, seed: PackedByteArray) -> ShaderMaterial:
	var mat := _paint(inks)
	mat.set_shader_parameter("joinery",Vector4(_layer("timber",true),_layer("panel",true),
		_signed(seed,28)*.5,_signed(seed,30)*.5))
	return mat

# The linings are authored in metres. Split across the middle of the
# partition, independent of the plot scale, without dividing the mesh.
static func _wing_curtains(mat: ShaderMaterial, plan: Dictionary, dyes: Array) -> void:
	var rect: Array = plan.rooms[1].rect
	var front: bool = plan.passage.side == "front"
	var boundary := float(rect[1 if front else 0]) + float(plan.wall_thickness) * .5
	var inks := PackedVector4Array()
	for dye: String in dyes:
		var c := Color.html(dye).srgb_to_linear()
		inks.append(Vector4(c.r,c.g,c.b,1.))
	mat.set_shader_parameter("curtain_plane", Vector3(0,1,-boundary) if front else Vector3(1,0,-boundary))
	mat.set_shader_parameter("wing_curtains", inks)

static func interior(home: Node3D, plan: Dictionary = {}) -> ShaderMaterial:
	# Room materials live exactly as long as the home. They share the one array
	# with the exterior and kit, even when hundreds of lots have distinct pigments.
	if home.has_meta("cottage_inside"):
		return home.get_meta("cottage_inside") as ShaderMaterial
	if _colours.is_empty():
		_colours = JSON.parse_string(FileAccess.get_file_as_string(COLOURS))
		_options = JSON.parse_string(FileAccess.get_file_as_string(OPTIONS))
	var seed := choices(str(home.place_id()))
	var style: String = STYLES[seed[0]%STYLES.size()]
	var second := seed[1]%2==1
	var scheme: Dictionary = _colours[style]
	var options: Dictionary = _options[style]
	var source: Dictionary = scheme.inks.duplicate()
	if second: source.merge(options.second,true)
	var mat := _architecture(_pigments(source,seed),seed)
	if options.has("wing_curtains") and plan.get("rooms",[]).size()>1:
		_wing_curtains(mat,plan,options.wing_curtains)
	# Use one vertical repeat across the entire interior. The source panels
	# have a 1.91 metre UV square, independent of their historical paper tags.
	var density := 1.91/float(options.repeat_m)*(1.+_signed(seed,26)*.052)
	mat.set_shader_parameter("wall_roll",Vector4(_layer(options.paper,false),density,0.,_signed(seed,28)*.5))

	var boards: String = options.boards
	mat.set_shader_parameter("board_roll",Vector2(_layer(boards,second),2.46 if boards=="chevron" else 3.))
	mat.set_shader_parameter("board_scale",Vector2(1.+_signed(seed,22)*.10,1.+_signed(seed,24)*.16))
	home.set_meta("interior_scheme",scheme.name)
	home.set_meta("interior_candidate",2 if second else 1)
	home.set_meta("cottage_inside",mat)
	return mat

# Use the same palette book for the furnished street and distant scenery.
# A paint choice cannot change the room layout or consume another system's RNG.
static func outside(place_id: String) -> ShaderMaterial:
	if _street.is_empty():
		_street = JSON.parse_string(FileAccess.get_file_as_string(STREET))
	var seed := ("street:"+preload("res://world/names/id_alias.gd").legacy_id(place_id)).sha256_buffer()
	var inks: Dictionary = _street.common.duplicate()
	inks.merge(_street.walls[seed[0]%_street.walls.size()])
	inks.merge(_street.accents[seed[1]%_street.accents.size()])
	inks.merge(_street.gardens[seed[28]%_street.gardens.size()],true)
	var hue := _signed(seed,2)*2.5
	var value := 1.+_signed(seed,4)*.048
	var sat := 1.+_signed(seed,6)*.047
	for role: String in inks:
		var angle := hue
		var light := value
		match role:
			"door","inset","shutter","deep":
				angle = _signed(seed,8)*5.
				light = 1.+_signed(seed,10)*.092
			"beam","endgrain","lightwood","sash":
				angle *= 1.35
				light = 1.+_signed(seed,12)*.085
			# The old roofs were sun-bleached. Keep even a shady lot in that range.
			"thatch","hay","straw":
				angle = _signed(seed,14)*1.7
				light = 1.+_signed(seed,16)*.024
			"outside":
				light = 1.+_signed(seed,4)*.012
			"rose","lilac","petal":
				angle = _signed(seed,30)*7.
			"brick","stone","shade","mortar","lace":
				angle = _signed(seed,18)*5.
				light = 1.+_signed(seed,20)*.098
		inks[role] = _stain(inks[role],angle,sat,light).to_html(false)
	var mat := _architecture(inks,seed)
	mat.set_shader_parameter("wall_roll",Vector4(_layer("plaster",true),.77+_signed(seed,26)*.069,
		.187,_signed(seed,28)*.5))
	mat.set_shader_parameter("roof_roll",Vector4(_layer("straw",true),.85+_signed(seed,22)*.11,
		_signed(seed,24)*.5,_signed(seed,26)*.5))
	return mat

# A town block shares a single surface per scenery design. The shader uses
# the instance origin to pick a door from the same eight street swatches.
static func scenery(design: String) -> ShaderMaterial:
	var mat := outside("scenery:"+design)
	var doors := PackedVector4Array()
	for dye: String in _street.closed_doors:
		var c := Color.from_string(dye,Color.MAGENTA).srgb_to_linear()
		doors.append(Vector4(c.r,c.g,c.b,1.))
	mat.set_shader_parameter(&"street_doors",doors)
	mat.set_shader_parameter(&"closed_house",true)
	return mat

static func furniture(key: String) -> ShaderMaterial:
	if not _materials.has(key):
		if _accents.is_empty():
			_accents = JSON.parse_string(FileAccess.get_file_as_string(ACCENTS))
		_materials[key] = _paint(_accents[key])
	return _materials[key] as ShaderMaterial

static func of(home: Node3D) -> ShaderMaterial:
	if home.has_meta("cottage_paint"): return home.get_meta("cottage_paint") as ShaderMaterial
	var design: String = home.get_parent().get_meta("horseville_cottage")
	var choice := posmod(hash(str(home.place_id())+":colours"),4)
	var key: String = PLOT_ACCENTS[design][choice]
	# In G the bed, kitchen and nursery share a sightline. On primrose paper
	# separate the quilt and rug from the cabinets without retinting shared Bluebell.
	if design == "house_g" and key == "bluebell" and home.get_meta(&"interior_scheme","") == "Buttermilk":
		key = "peony"
	home.set_meta("colourway",key)
	var result := furniture(key)
	home.set_meta("cottage_paint",result)
	return result
