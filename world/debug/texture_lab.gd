extends CanvasLayer
## Texture lab (dev 2026-12-05: "put a system in game that lets me pick the textures to apply to what
## in real time"; "make the mountains textured with this stuff ... add the option to change the
## grass"). Developer tool, desktop only, opened by the console command `textures`.
##
## Pick a ground target, click any texture in a folder of extracted packs, and the ground changes at
## once. Targets are Terrain3D layers (world/terrain/textures.json ids: grass, cliff, snow ...) and
## the open-land surface bank (world/terrain/gaea_material.gd: slot 9 is the mountain rock). The far
## landscape's mean colours follow the grass and rock. Nothing is written to the game's files: Save
## keeps the choices in user://texture_lab.json so the chosen set can be baked in later.
const DEV := preload("res://world/dev_tools.gd")
const GAEA := preload("res://world/terrain/gaea_material.gd")
const IMG := preload("res://world/resource_image.gd")
## Grey, colour and hue per target (dev 2026-12-06): world/debug/texture_grade.gd.
const GRADE := preload("res://world/debug/texture_grade.gd")
const SAVE := "user://texture_lab.json"
const DEFAULT_DIR := "Projects/art-source/ue-textures"  # under $HOME
const SIZE := 1024  # world_terrain.gd ALBEDO_SIZE: every Terrain3D layer shares it
## [key, kind, ids, group, hint]: kind "auto" = auto material layer, "t3d" = Terrain3D layer ids,
## "bank" = open-land surface slots, "all_rock" = open-land rock + every cliff layer.
const TARGETS := [
	["Auto grass", "auto", [0], "auto", "flat ground"],
	["Auto dirt", "auto", [4], "auto", "between zones"],
	["Auto scree", "auto", [1], "auto", "medium slopes"],
	["Auto rock", "auto", [2], "auto", "steep faces"],
	["Auto snow", "auto", [3], "auto", "high up"],
	["Main grass", "t3d", [0], "layer", ""],
	["Light grass", "t3d", [2], "layer", ""],
	["Bright grass", "t3d", [17], "layer", ""],
	["All grass", "t3d", [0, 2, 17], "layer", ""],
	["All rock", "all_rock", [], "layer", ""],
	["Open-land rock", "bank", [9], "layer", ""],
	["Cliff layers", "t3d", [6, 7, 12, 13, 14, 15, 21], "layer", ""],
	["Snow", "t3d", [19], "layer", ""],
	["Ice", "t3d", [20], "layer", ""],
	["Field dirt", "t3d", [3], "layer", ""],
	["Trail", "t3d", [1], "layer", ""],
	["Mud", "t3d", [16], "layer", ""],
	["Sand", "t3d", [8, 9], "layer", ""],
	["Forest floor", "t3d", [10, 11], "layer", ""],
	["Gravel", "t3d", [5], "layer", ""],
	["River bed", "t3d", [18], "layer", ""],
	["Shore", "bank", [4, 5], "layer", ""],
]
const ROCK_T3D := [6, 7, 12, 13, 14, 15, 21]
## Packed and helper maps, not colour: hidden from the list.
const MAP_SUFFIX := "(^|[_ ])(n|nrm|nor|normal|normals|normalmap|r|rough|roughness|h|height|heightmap|ao|ambient_occlusion|occlusion|m|mask|msk|rma|rha|rsd|orm|arm|mra|disp|displacement|opacity|metallic|metalness|spec|specular|emissive|alpha|cavity|curvature|gloss|sss)$"
const COLOUR_SUFFIX := "([_ ])(d|diffuse|col|color|colour|basecolor|base_color|alb|albedo|bc|c)$"
## Texture kinds for the filter buttons: [name, words in the file name].
const KINDS := [["Grass", ["grass", "moss", "meadow", "forest", "leaves", "leaf"]], ["Dirt", ["dirt", "mud", "ground", "soil", "earth", "road", "path", "debris", "dust", "terrain"]],
	["Rock", ["rock", "cliff", "scree", "stone", "slab", "pebble", "boulder", "mountain", "gravel", "crater"]], ["Snow", ["snow", "winter"]],
	["Ice", ["ice", "icicle", "frost", "frozen"]], ["Sand", ["sand", "desert", "dune", "beach"]],
	["Water", ["water", "sea", "wave", "pond", "pool", "tide", "reef", "coral", "weed", "barnacle", "foam", "puddle"]]]
const THUMB := 112

var game: Node
var panel: PanelContainer
var dir_field: LineEdit
var search_field: LineEdit
var list: ItemList
var tile_slider: HSlider
var tile_label: Label
var status: Label
var rules_box: VBoxContainer
var _target := 0
var _target_buttons: Array[Button] = []
var _kind := "All"
var _files: Array[String] = []
var _thumbs := {}  # file -> ImageTexture
var _thumb_queue: Array[String] = []
var _item_of := {}  # file -> list index
var _mouse_before := Input.MOUSE_MODE_CAPTURED
var _lock_owned := false
var _originals := {}  # "t3d:<id>" -> {albedo, normal, uv}; "bank:<slot>" -> true
var _choices := {}  # target key -> {file ("" = the game's own texture), tile_m, grade: texture_grade.gd settings}
var grader: Node
var grey_check: CheckButton
var picker: ColorPicker
var hue_slider: HSlider
var hue_label: Label
var _grade_timer: Timer
var _grading := false
var _grade_pending := {}  # target index -> true, waiting for a regrade
var _bank_means: Variant = null
var _auto: Texture2DArray
var auto_check: CheckButton
## Auto material shader uniforms (gaea_surface.gdshaderinc auto_*) as the sliders set them.
var _auto_params := {"auto_tile_m": Vector4(6.0, 5.0, 14.0, 8.0), "auto_far_mult": 7.0, "auto_rock_slope": Vector2(.30, .48),
	"auto_scree_slope": Vector2(.12, .30), "auto_snow_line": 650.0, "auto_macro": .35, "auto_dirt_tile_m": 6.0, "auto_dirt_amount": .5}
var _auto_files := {}  # layer -> file
var _auto_start: Array[Image] = []  # the five layers as the game had them

static func open_for(host: Node) -> void:
	var lab: Node = host.get_node_or_null("TextureLab")
	if lab == null:
		lab = load("res://world/debug/texture_lab.gd").new(); lab.name = "TextureLab"
		host.add_child(lab); lab.setup(host)
	lab.open()

## Three steps top to bottom (dev 2026-12-05: "make the tab more intuitive ... this huge list of
## text isnt very helpful"): what to change (picture buttons), a picture grid of textures with kind
## filters, then the sliders.
func setup(host: Node) -> void:
	game = host; layer = 121; visible = false; set_process(false); set_process_input(false)
	panel = PanelContainer.new(); panel.theme = preload("res://world/ui/readable_text_theme.gd").make()
	var style := StyleBoxFlat.new(); style.bg_color = Color(.055, .065, .08, .95); style.set_corner_radius_all(10)
	for edge in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]: style.set_content_margin(edge, 14)
	panel.add_theme_stylebox_override("panel", style); add_child(panel)
	panel.anchor_left = 1.0; panel.anchor_right = 1.0; panel.anchor_bottom = 1.0
	panel.offset_left = -880; panel.offset_right = -12; panel.offset_top = 12; panel.offset_bottom = -12
	var column := VBoxContainer.new(); column.add_theme_constant_override("separation", 8); panel.add_child(column)
	var head := HBoxContainer.new(); column.add_child(head)
	var title := Label.new(); title.text = "Ground textures"; title.add_theme_font_size_override("font_size", 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; head.add_child(title)
	var shut := Button.new(); shut.text = "Close  (Esc)"; shut.pressed.connect(close); head.add_child(shut)

	_heading(column, "1   What do you want to change?")
	_small(column, "Mountains and hills: the game picks grass, scree, rock or snow by slope and height.")
	var group := ButtonGroup.new()
	var auto_row := HBoxContainer.new(); auto_row.add_theme_constant_override("separation", 8); column.add_child(auto_row)
	var others := HFlowContainer.new(); others.add_theme_constant_override("h_separation", 6); others.add_theme_constant_override("v_separation", 6)
	for i in TARGETS.size():
		var t: Array = TARGETS[i]
		var b := Button.new(); b.toggle_mode = true; b.button_group = group; b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_select_target.bind(i))
		if t[3] == "auto":
			b.text = "%s\n%s" % [String(t[0]).trim_prefix("Auto "), t[4]]
			b.custom_minimum_size = Vector2(150, 150); b.expand_icon = true
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER; b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			auto_row.add_child(b)
		else:
			b.text = t[0]; others.add_child(b)
		_target_buttons.append(b)
	auto_check = CheckButton.new(); auto_check.text = "Mountain textures on"; auto_check.focus_mode = Control.FOCUS_NONE
	auto_check.toggled.connect(_auto_toggled); column.add_child(auto_check)
	_small(column, "Or one painted ground layer (towns, paths, fields):")
	column.add_child(others)

	_heading(column, "2   Click a texture")
	var chips := HBoxContainer.new(); chips.add_theme_constant_override("separation", 4); column.add_child(chips)
	var kinds := ButtonGroup.new()
	for name: String in ["All"] + KINDS.map(func(k: Array) -> String: return k[0]) + ["Other"]:
		var chip := Button.new(); chip.text = name; chip.toggle_mode = true; chip.button_group = kinds; chip.focus_mode = Control.FOCUS_NONE
		chip.button_pressed = name == "All"
		chip.pressed.connect(func() -> void: _kind = name; _fill())
		chips.add_child(chip)
	search_field = LineEdit.new(); search_field.placeholder_text = "search"; search_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_field.text_changed.connect(func(_t: String) -> void: _fill()); chips.add_child(search_field)
	list = ItemList.new(); list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.icon_mode = ItemList.ICON_MODE_TOP; list.max_columns = 0; list.same_column_width = true
	list.fixed_column_width = THUMB + 16; list.fixed_icon_size = Vector2i(THUMB, THUMB); list.max_text_lines = 2
	list.add_theme_font_size_override("font_size", 12)
	list.item_selected.connect(_picked); column.add_child(list)

	_heading(column, "3   Adjust")
	var tiles := HBoxContainer.new(); column.add_child(tiles)
	tile_label = Label.new(); tile_label.custom_minimum_size = Vector2(190, 0); tiles.add_child(tile_label)
	tile_slider = HSlider.new(); tile_slider.min_value = 1; tile_slider.max_value = 80; tile_slider.step = 0.5
	tile_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL; tiles.add_child(tile_slider)
	tile_slider.value_changed.connect(_tile_changed)
	# Colour (dev 2026-12-06: "a spectrum map where i can drag around a pointer ... not a bunch of
	# pre-picked colors"): the picked colour becomes the ground's average colour and brightness.
	grader = GRADE.new(); grader.name = "Grade"; add_child(grader)
	_grade_timer = Timer.new(); _grade_timer.one_shot = true; _grade_timer.wait_time = .12
	_grade_timer.timeout.connect(_run_regrade); add_child(_grade_timer)
	var colour_row := HBoxContainer.new(); colour_row.add_theme_constant_override("separation", 12); column.add_child(colour_row)
	picker = ColorPicker.new(); picker.picker_shape = ColorPicker.SHAPE_OKHSL_CIRCLE
	picker.presets_visible = false; picker.can_add_swatches = false; picker.color_modes_visible = false
	picker.sliders_visible = false; picker.hex_visible = false; picker.sampler_visible = false; picker.edit_alpha = false
	picker.color_changed.connect(func(c: Color) -> void: _grade_set("colour", GRADE.to_stored(c)))
	colour_row.add_child(picker)
	var colour_side := VBoxContainer.new(); colour_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL; colour_row.add_child(colour_side)
	grey_check = CheckButton.new(); grey_check.text = "Grey (pattern only, game brightness)"; grey_check.focus_mode = Control.FOCUS_NONE
	grey_check.toggled.connect(func(on: bool) -> void: _grade_set("grey", on)); colour_side.add_child(grey_check)
	hue_label = Label.new(); colour_side.add_child(hue_label)
	hue_slider = HSlider.new(); hue_slider.min_value = -180; hue_slider.max_value = 180; hue_slider.step = 1
	hue_slider.value_changed.connect(func(v: float) -> void: hue_label.text = "Hue shift: %d°" % int(v); _grade_set("hue", v))
	colour_side.add_child(hue_slider)
	var own := Button.new(); own.text = "Texture's own colour"; own.focus_mode = Control.FOCUS_NONE
	own.pressed.connect(_own_colour); colour_side.add_child(own)
	_small(colour_side, "Pack textures start grey at the game's brightness: dark ones went black at night.")
	rules_box = VBoxContainer.new(); rules_box.visible = false
	var rules := Button.new(); rules.text = "▸  Mountain rules: where rock, scree and snow start"; rules.flat = true
	rules.alignment = HORIZONTAL_ALIGNMENT_LEFT
	rules.pressed.connect(func() -> void:
		rules_box.visible = not rules_box.visible
		rules.text = ("▾" if rules_box.visible else "▸") + "  Mountain rules: where rock, scree and snow start")
	column.add_child(rules); column.add_child(rules_box)
	_auto_slider(rules_box, "Rock from slope", .05, .8, .01, func(v: float) -> void: _auto_params.auto_rock_slope = Vector2(v, v + .18), func() -> float: return _auto_params.auto_rock_slope.x)
	_auto_slider(rules_box, "Scree from slope", .02, .6, .01, func(v: float) -> void: _auto_params.auto_scree_slope = Vector2(v, v + .18), func() -> float: return _auto_params.auto_scree_slope.x)
	_auto_slider(rules_box, "Snow line (m)", 50, 1600, 10, func(v: float) -> void: _auto_params.auto_snow_line = v, func() -> float: return _auto_params.auto_snow_line)
	_auto_slider(rules_box, "Far scale ×", 1, 20, .5, func(v: float) -> void: _auto_params.auto_far_mult = v, func() -> float: return _auto_params.auto_far_mult)
	# Dirt between grass, scree, rock and snow (dev 2026-12-06: "add dirt in the interim").
	_auto_slider(rules_box, "Dirt amount", 0, 1, .05, func(v: float) -> void: _auto_params.auto_dirt_amount = v, func() -> float: return _auto_params.auto_dirt_amount)
	_auto_slider(rules_box, "Colour variation", 0, 1, .05, func(v: float) -> void: _auto_params.auto_macro = v, func() -> float: return _auto_params.auto_macro)
	var folder := HBoxContainer.new(); rules_box.add_child(folder)
	var folder_label := Label.new(); folder_label.text = "Texture folder"; folder_label.custom_minimum_size = Vector2(190, 0); folder.add_child(folder_label)
	dir_field = LineEdit.new(); dir_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dir_field.text = OS.get_environment("HOME").path_join(DEFAULT_DIR); folder.add_child(dir_field)
	var scan := Button.new(); scan.text = "Reload"; scan.pressed.connect(_scan); folder.add_child(scan)

	var buttons := HBoxContainer.new(); buttons.add_theme_constant_override("separation", 6); column.add_child(buttons)
	for b in [["Undo this one", _reset_target], ["Undo everything", _reset_all], ["Save", _save], ["Load saved", _load_saved]]:
		var button := Button.new(); button.text = b[0]; button.pressed.connect(b[1]); button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL; buttons.add_child(button)
	status = Label.new(); status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; column.add_child(status)
	_select_target(0)

func _heading(parent: Node, text: String) -> void:
	var label := Label.new(); label.text = text; label.add_theme_font_size_override("font_size", 19)
	label.add_theme_color_override("font_color", Color(.62, .82, 1.0)); parent.add_child(label)

func _small(parent: Node, text: String) -> void:
	var label := Label.new(); label.text = text; label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(.75, .78, .82)); label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)

func _select_target(index: int) -> void:
	_target = index
	_target_buttons[index].set_pressed_no_signal(true)
	_sync_tile()
	var chosen: Dictionary = _choices.get(TARGETS[index][0], {})
	list.deselect_all()
	if chosen.has("file") and _item_of.has(chosen.file):
		list.select(int(_item_of[chosen.file])); list.ensure_current_is_visible()
	_sync_grade_ui()
	status.text = "Changing: %s. Click a texture below, or set its colour." % TARGETS[index][0]

func open() -> void:
	if visible: return
	var body: Node = game.get("player")
	if body == null or game.get("xr_active"): return
	_mouse_before = Input.mouse_mode
	if not body.controls_locked:
		body.controls_locked = true; _lock_owned = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE; visible = true
	set_process_input(true)
	if _files.is_empty(): _scan()
	set_process(not _thumb_queue.is_empty())

func close() -> void:
	if not visible: return
	visible = false; set_process(false); set_process_input(false)
	var body: Node = game.get("player")
	if _lock_owned and is_instance_valid(body): body.controls_locked = false
	_lock_owned = false; Input.mouse_mode = _mouse_before

func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		close(); get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	if visible: close()

# --- the texture grid --------------------------------------------------------------------------------

func _scan() -> void:
	_files.clear()
	var root := dir_field.text.strip_edges()
	# A sorted list beside the textures (colour_textures.json: real colour textures only, no masks,
	# height stamps, brushes or skies) wins over the plain folder scan.
	var sorted: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join("colour_textures.json"))) if FileAccess.file_exists(root.path_join("colour_textures.json")) else null
	if sorted is Dictionary and (sorted as Dictionary).get("textures") is Array:
		for rel in sorted.textures:
			if FileAccess.file_exists(root.path_join(str(rel))): _files.append(root.path_join(str(rel)))
	else:
		var stack: Array[String] = [root]
		var skip := RegEx.create_from_string(MAP_SUFFIX)
		while not stack.is_empty():
			var dir := stack.pop_back() as String
			var d := DirAccess.open(dir)
			if d == null: continue
			for sub in d.get_directories():
				if not sub.begins_with("_") and not sub.begins_with("."): stack.append(dir.path_join(sub))
			for f in d.get_files():
				if f.get_extension().to_lower() not in ["png", "jpg", "jpeg", "tga", "webp"]: continue
				if skip.search(f.get_basename().to_lower()) != null: continue
				_files.append(dir.path_join(f))
	_files.sort_custom(func(a: String, b: String) -> bool: return _short(a).naturalnocasecmp_to(_short(b)) < 0)
	_fill()
	status.text = "%d textures. Pick what to change, then click one." % _files.size() if not _files.is_empty() else "No textures found in " + root

## The texture's kind (KINDS) by its file name, "Other" when none fits.
static func _kind_of(path: String) -> String:
	var name := path.get_file().to_lower()
	for k: Array in KINDS:
		for word: String in k[1]:
			if name.contains(word): return k[0]
	return "Other"

## A short readable name: no T_/TEX_/TX_ prefix, colour suffix or underscores.
static func _short(path: String) -> String:
	var stem := path.get_file().get_basename()
	for prefix in ["TEX_MWAM_", "TEX_MW_", "TEX_", "TX_", "T_", "Vol_"]:
		if stem.begins_with(prefix): stem = stem.substr(prefix.length()); break
	var m := RegEx.create_from_string("(?i)" + COLOUR_SUFFIX).search(stem)
	if m != null: stem = stem.substr(0, m.get_start())
	return stem.replace("_", " ").strip_edges()

func _fill() -> void:
	list.clear(); _item_of.clear(); _thumb_queue.clear()
	var root := dir_field.text.strip_edges()
	var words := search_field.text.to_lower().split(" ", false)
	for f in _files:
		if _kind != "All" and _kind_of(f) != _kind: continue
		var low := f.trim_prefix(root).to_lower(); var ok := true
		for w in words:
			if not low.contains(w):
				ok = false; break
		if not ok: continue
		var index := list.add_item(_short(f), _thumbs.get(f))
		list.set_item_metadata(index, f)
		list.set_item_tooltip(index, f.trim_prefix(root).trim_prefix("/"))
		_item_of[f] = index
		if not _thumbs.has(f): _thumb_queue.append(f)
	set_process(visible and not _thumb_queue.is_empty())

## Thumbnails load a few per frame so the panel opens at once.
func _process(_delta: float) -> void:
	for n in 3:
		if _thumb_queue.is_empty(): set_process(false); return
		var f: String = _thumb_queue.pop_front()
		if _thumbs.has(f): continue
		var image := Image.load_from_file(_preview_path(f))
		if image == null: continue
		if image.is_compressed(): image.decompress()
		image.resize(THUMB, THUMB, Image.INTERPOLATE_BILINEAR)
		_thumbs[f] = ImageTexture.create_from_image(image)
		if _item_of.has(f): list.set_item_icon(int(_item_of[f]), _thumbs[f])

func _preview_path(path: String) -> String:
	var root := dir_field.text.strip_edges()
	var rel := path.trim_prefix(root).trim_prefix("/")
	var pv := root.path_join("_PREVIEWS").path_join("%s - %s.jpg" % [rel.get_slice("/", 0), path.get_file().get_basename()])
	return pv if FileAccess.file_exists(pv) else path

func _picked(index: int) -> void:
	var path: String = list.get_item_metadata(index)
	var t: Array = TARGETS[_target]
	status.text = "Applying %s…" % _short(path)
	var source := Image.load_from_file(path)
	if source == null or source.is_empty(): status.text = "Cannot read " + path; return
	# A pack texture starts grey at the game's brightness; a colour already set for this target stays.
	var before: Dictionary = _choices.get(t[0], {})
	var grade: Dictionary = before.grade if str(before.get("file", "")) != "" and before.has("grade") else GRADE.pack_default()
	var why := _apply(t, path, tile_slider.value, await grader.apply(source, grade))
	status.text = why if why != "" else "%s  →  %s" % [_short(path), t[0]]
	print("[texture-lab] %s <- %s: %s" % [t[0], path.get_file(), why if why != "" else "applied"])
	if why != "": return
	_choices[t[0]] = {"file": path, "tile_m": tile_slider.value, "grade": grade}
	_sync_grade_ui()
	if _thumbs.has(path): _target_buttons[_target].icon = _thumbs[path]

# --- applying ----------------------------------------------------------------------------------------

func _terrain() -> Node:
	return WorldTerrain.instance.terrain if WorldTerrain.instance != null else null

## `source` is the image to put on (graded); null loads `path` as it is.
func _apply(t: Array, path: String, tile_m: float, source: Image = null) -> String:
	if source == null: source = Image.load_from_file(path)
	if source == null or source.is_empty(): return "Cannot read " + path
	if source.is_compressed(): source.decompress()
	match String(t[1]):
		"all_rock":
			var why := _apply_bank([9], source)
			if why != "": return why
			return _apply_t3d(ROCK_T3D, path, source, tile_m)
		"bank": return _apply_bank(t[2], source)
		"auto": return _apply_auto(int(t[2][0]), path, source, tile_m)
	return _apply_t3d(t[2], path, source, tile_m)

func _apply_t3d(ids: Array, path: String, source: Image, tile_m: float) -> String:
	var terrain := _terrain()
	if terrain == null or terrain.assets == null: return "No Terrain3D in this world."
	var albedo := source.duplicate() as Image
	albedo.convert(Image.FORMAT_RGBA8)
	if albedo.get_width() != SIZE or albedo.get_height() != SIZE: albedo.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	# Terrain3D reads albedo alpha as height: the pack's height map when there is one, else flat.
	# The layer's own texture (path "", regraded) keeps its own height in its alpha.
	if path != "":
		var height := _sibling(path, "(h|height|heightmap|disp|displacement)")
		var height_image := _gray(height)
		var data := albedo.get_data()
		var hdata := height_image.get_data() if height_image != null else PackedByteArray()
		for i in range(3, data.size(), 4): data[i] = hdata[i >> 2] if not hdata.is_empty() else 128
		albedo.set_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data)
	var albedo_tex := IMG.upload(albedo)
	# Terrain3D packs every layer into one texture array: every albedo and every normal must share
	# one size and compressed format, or the whole array fails (the ground broke, 2026-12-05).
	var first: Object = terrain.assets.get_texture(0)
	if first != null and first.albedo_texture != null and albedo_tex.get_format() != first.albedo_texture.get_format():
		return "Format mismatch (%d vs %d): not applied." % [albedo_tex.get_format(), first.albedo_texture.get_format()]
	var normal_tex := _normal_texture(path, first.normal_texture.get_format() if first != null and first.normal_texture != null else -1) if path != "" else null
	for id in ids:
		var asset: Object = terrain.assets.get_texture(int(id))
		if asset == null: continue
		var key := "t3d:%d" % int(id)
		if not _originals.has(key): _originals[key] = {"albedo": asset.albedo_texture, "normal": asset.normal_texture, "uv": asset.uv_scale}
		asset.albedo_texture = albedo_tex
		if normal_tex != null: asset.normal_texture = normal_tex
		asset.uv_scale = 1.0 / maxf(tile_m, 0.5)
	_far_means(ids, source)
	return ""

## The pack's normal map (DirectX green flipped to Godot's) with roughness in alpha, as Terrain3D
## wants; null keeps the layer's flat normal.
func _normal_texture(path: String, want_format := -1) -> ImageTexture:
	var n := _sibling(path, "(n|nrm|nor|normal|normals|normalmap)")
	if n == "": return null
	var image := Image.load_from_file(n)
	if image == null: return null
	if image.is_compressed(): image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	if image.get_width() != SIZE or image.get_height() != SIZE: image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	var rough := _gray(_sibling(path, "(r|rough|roughness)"))
	var data := image.get_data()
	var rdata := rough.get_data() if rough != null else PackedByteArray()
	# The game's flat normals carry no roughness (alpha 1 compresses to DXT1); keep that format.
	var keep_alpha := want_format != Image.FORMAT_DXT1
	for i in range(0, data.size(), 4):
		data[i + 1] = 255 - data[i + 1]
		data[i + 3] = (rdata[i >> 2] if not rdata.is_empty() else 230) if keep_alpha else 255
	image.set_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data)
	var texture := IMG.upload(image)
	return texture if want_format < 0 or texture.get_format() == want_format else null

## A single-channel SIZE x SIZE copy of the image at `path`, or null.
func _gray(path: String) -> Image:
	if path == "": return null
	var image := Image.load_from_file(path)
	if image == null: return null
	if image.is_compressed(): image.decompress()
	image.convert(Image.FORMAT_L8)
	if image.get_width() != SIZE or image.get_height() != SIZE: image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return image

## The file beside `path` with the same name stem and one of the `kinds` suffixes, or "".
func _sibling(path: String, kinds: String) -> String:
	var stem := path.get_file().get_basename()
	var colour := RegEx.create_from_string("(?i)" + COLOUR_SUFFIX)
	var m := colour.search(stem)
	var root := stem.substr(0, m.get_start()) if m != null else stem
	var want := RegEx.create_from_string("(?i)^" + _escape(root) + "[_ ]?" + kinds + "$")
	var d := DirAccess.open(path.get_base_dir())
	if d == null: return ""
	for f in d.get_files():
		if want.search(f.get_basename()) != null: return path.get_base_dir().path_join(f)
	return ""

static func _escape(text: String) -> String:
	var out := ""
	for c in text: out += ("\\" + c) if c in ".^$*+?()[]{}|\\" else c
	return out

func _apply_bank(slots: Array, source: Image) -> String:
	var terrain := _terrain()
	if terrain == null or GAEA._array == null or GAEA._bank == null: return "The open-land surface bank is not active."
	if _bank_means == null: _bank_means = GAEA._bank.means.duplicate()
	for slot in slots:
		var reference: Image = GAEA._bank.images[int(slot)]
		var image := _matched(source, reference)
		if image == null: return "Cannot match the bank's format (%d)" % reference.get_format()
		GAEA._array.update_layer(image, int(slot))
		_originals["bank:%d" % int(slot)] = true
		_bank_means[int(slot)] = _mean(source)
	terrain.material.set_shader_param("surface_mean", _bank_means)
	if 9 in slots: _far_set("mean_rock", _mean(source))
	return ""

## `source` in the size, mipmaps and format of `reference` (Texture2DArray.update_layer needs all
## three to match), or null.
static func _matched(source: Image, reference: Image) -> Image:
	var image := source.duplicate() as Image
	if image.is_compressed(): image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	image.resize(reference.get_width(), reference.get_height(), Image.INTERPOLATE_LANCZOS)
	var want := reference.get_format()
	if want in [Image.FORMAT_DXT1, Image.FORMAT_RGB8]: image.convert(Image.FORMAT_RGB8)
	if reference.has_mipmaps(): image.generate_mipmaps()
	match want:
		Image.FORMAT_DXT1, Image.FORMAT_DXT3, Image.FORMAT_DXT5: image.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB)
		Image.FORMAT_BPTC_RGBA: image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
		Image.FORMAT_ETC2_RGB8, Image.FORMAT_ETC2_RGBA8: image.compress(Image.COMPRESS_ETC2, Image.COMPRESS_SOURCE_SRGB)
		_: if image.get_format() != want: image.convert(want)
	return image if image.get_format() == want and image.has_mipmaps() == reference.has_mipmaps() else null

## Linear mean colour (the shaders sample these textures as sRGB).
static func _mean(source: Image) -> Vector3:
	var small := source.duplicate() as Image
	small.convert(Image.FORMAT_RGB8); small.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
	var c := small.get_pixel(0, 0).srgb_to_linear()
	return Vector3(c.r, c.g, c.b)

func _far_means(ids: Array, source: Image) -> void:
	if 0 in ids: _far_set("mean_grass_a", _mean(source))
	if 2 in ids: _far_set("mean_grass_b", _mean(source))
	if 14 in ids: _far_set("mean_rock", _mean(source))

func _far_set(param: String, value: Vector3) -> void:
	for far in get_tree().get_nodes_in_group(FarLandscape.LANDSCAPE_GROUP):
		if far is FarLandscape and far.get("_material") is ShaderMaterial:
			(far.get("_material") as ShaderMaterial).set_shader_parameter(param, value)

# --- colour: grey, picked colour, hue shift (texture_grade.gd) ------------------------------------------

## The parts a target puts textures on: [kind, id] with kind "auto", "t3d" or "bank".
func _parts(t: Array) -> Array:
	match String(t[1]):
		"auto": return [["auto", int(t[2][0])]]
		"bank": return t[2].map(func(slot: int) -> Array: return ["bank", slot])
		"all_rock": return [["bank", 9]] + ROCK_T3D.map(func(id: int) -> Array: return ["t3d", id])
	return t[2].map(func(id: int) -> Array: return ["t3d", id])

## A part's texture as the game had it before the lab changed it, or null.
func _original_image(part: Array) -> Image:
	var id := int(part[1])
	match String(part[0]):
		"auto":
			if _auto_array() == null or id >= _auto_start.size(): return null
			return _auto_start[id]
		"bank": return GAEA._bank.images[id] if GAEA._bank != null else null
	var terrain := _terrain()
	if terrain == null: return null
	var key := "t3d:%d" % id
	var texture: Texture2D = _originals[key].albedo if _originals.has(key) else (terrain.assets.get_texture(id).albedo_texture if terrain.assets.get_texture(id) != null else null)
	return texture.get_image() if texture != null else null

## The current grade of the selected target: its saved one, else the one that changes nothing.
func _grade_of(t: Array) -> Dictionary:
	var chosen: Dictionary = _choices.get(t[0], {})
	if chosen.has("grade"): return chosen.grade
	var source: Image = Image.load_from_file(chosen.file) if str(chosen.get("file", "")) != "" else _original_image(_parts(t)[0])
	return GRADE.identity(source) if source != null else {"grey": false, "colour": [1.0, 1.0, 1.0], "hue": 0.0}

func _sync_grade_ui() -> void:
	var grade := _grade_of(TARGETS[_target])
	picker.set_pick_color(GRADE.to_colour(grade.colour))
	grey_check.set_pressed_no_signal(bool(grade.grey))
	hue_slider.set_value_no_signal(float(grade.hue)); hue_label.text = "Hue shift: %d°" % int(grade.hue)

## One control changed: store it and regrade shortly (several changes while dragging make one regrade).
func _grade_set(key: String, value: Variant) -> void:
	var t: Array = TARGETS[_target]
	var grade := _grade_of(t).duplicate(true)
	grade[key] = value
	if not _choices.has(t[0]): _choices[t[0]] = {"file": "", "tile_m": tile_slider.value}
	_choices[t[0]].grade = grade
	_grade_pending[_target] = true
	_grade_timer.start()

func _own_colour() -> void:
	var t: Array = TARGETS[_target]
	if _choices.has(t[0]): _choices[t[0]].erase("grade")
	var grade := _grade_of(t)
	_sync_grade_ui()
	if not _choices.has(t[0]): return
	_choices[t[0]].grade = grade
	_grade_pending[_target] = true; _grade_timer.start()

func _run_regrade() -> void:
	if _grading: _grade_timer.start(); return
	_grading = true
	var targets := _grade_pending.keys(); _grade_pending.clear()
	for index: int in targets:
		var why := await _regrade(TARGETS[index])
		status.text = why if why != "" else "Colour set: " + String(TARGETS[index][0])
	_grading = false

## Puts the target's textures on again with its grade: the chosen pack texture, or each part's own.
func _regrade(t: Array) -> String:
	var chosen: Dictionary = _choices.get(t[0], {})
	if not chosen.has("grade"): return ""
	var tile := float(chosen.get("tile_m", tile_slider.value))
	if str(chosen.get("file", "")) != "":
		var source := Image.load_from_file(chosen.file)
		if source == null: return "Cannot read " + str(chosen.file)
		return _apply(t, chosen.file, tile, await grader.apply(source, chosen.grade))
	for part: Array in _parts(t):
		var original := _original_image(part)
		if original == null: continue
		var graded: Image = await grader.apply(original, chosen.grade)
		var why := ""
		match String(part[0]):
			"auto": why = _apply_auto(int(part[1]), "", graded, tile)
			"bank": why = _apply_bank([int(part[1])], graded)
			_: why = _apply_t3d([int(part[1])], "", graded, tile)
		if why != "": return why
	return ""

# --- the auto material ---------------------------------------------------------------------------------

func _auto_slider(parent: Node, caption: String, low: float, high: float, step: float, write: Callable, read: Callable) -> void:
	var row := HBoxContainer.new(); parent.add_child(row)
	var label := Label.new(); label.custom_minimum_size = Vector2(170, 0); row.add_child(label)
	var slider := HSlider.new(); slider.min_value = low; slider.max_value = high; slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(slider)
	slider.set_value_no_signal(float(read.call())); label.text = "%s: %s" % [caption, str(snappedf(slider.value, step))]
	slider.value_changed.connect(func(v: float) -> void:
		write.call(v); label.text = "%s: %s" % [caption, str(snappedf(v, step))]; _auto_push())

## The five auto layers start as the game's own grass, field dirt, open-land rock, snow and dirt trail
## (field dirt is already the scree's start, so the dirt layer starts as a different earth).
func _auto_array() -> Texture2DArray:
	if _auto != null: return _auto
	var terrain := _terrain()
	var start: Array[Image] = []
	for id in [0, 3, -9, 19, 1]:
		var image: Image = null
		if id == -9 and GAEA._bank != null: image = (GAEA._bank.images[9] as Image).duplicate()
		elif id >= 0 and terrain != null and terrain.assets.get_texture(id) != null and terrain.assets.get_texture(id).albedo_texture != null:
			image = terrain.assets.get_texture(id).albedo_texture.get_image()
		if image == null: image = Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8); image.fill(Color(.4, .5, .3))
		start.append(_auto_image(image))
	_auto_start = start
	_auto = Texture2DArray.new()
	if _auto.create_from_images(start) != OK: _auto = null
	return _auto

## Layer `layer`'s near tile size: layers 0-3 share the auto_tile_m vector, dirt (4) has its own.
func _auto_tile(layer: int) -> float:
	return float(_auto_params.auto_dirt_tile_m) if layer == 4 else float((_auto_params.auto_tile_m as Vector4)[layer])

func _set_auto_tile(layer: int, metres: float) -> void:
	if layer == 4: _auto_params.auto_dirt_tile_m = metres; return
	var tiles: Vector4 = _auto_params.auto_tile_m; tiles[layer] = metres; _auto_params.auto_tile_m = tiles

static func _auto_image(source: Image) -> Image:
	var image := source.duplicate() as Image
	if image.is_compressed(): image.decompress()
	if image.has_mipmaps(): image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	image.generate_mipmaps()
	return image

func _apply_auto(layer: int, path: String, source: Image, tile_m: float) -> String:
	var terrain := _terrain()
	if terrain == null or GAEA._bank == null: return "The open-land material is not active in this world."
	var array := _auto_array()
	if array == null: return "Cannot build the auto material's texture array."
	array.update_layer(_auto_image(source), layer)
	_auto_files[layer] = path
	_set_auto_tile(layer, tile_m)
	auto_check.set_pressed_no_signal(true)
	_auto_push()
	if layer == 0: _far_set("mean_grass_a", _mean(source)); _far_set("mean_grass_b", _mean(source))
	if layer == 2: _far_set("mean_rock", _mean(source))
	return ""

func _auto_toggled(on: bool) -> void:
	if on and _auto_array() == null: auto_check.set_pressed_no_signal(false); return
	_auto_push()
	status.text = "Auto material " + ("on" if on else "off")

func _auto_push() -> void:
	var terrain := _terrain()
	if terrain == null: return
	terrain.material.set_shader_param("auto_enabled", auto_check.button_pressed and _auto != null)
	if _auto != null: terrain.material.set_shader_param("auto_tex", _auto)
	for key: String in _auto_params: terrain.material.set_shader_param(key, _auto_params[key])
	# The far landscape (far_landscape.gdshader) wears the same auto material beyond the terrain.
	for far in get_tree().get_nodes_in_group(FarLandscape.LANDSCAPE_GROUP):
		var material: Variant = far.get("_material") if far is FarLandscape else null
		if not (material is ShaderMaterial): continue
		material.set_shader_parameter("auto_enabled", auto_check.button_pressed and _auto != null)
		if _auto != null: material.set_shader_parameter("auto_tex", _auto)
		for key: String in _auto_params: material.set_shader_parameter(key, _auto_params[key])

# --- tile size, reset, save --------------------------------------------------------------------------

func _sync_tile() -> void:
	var t: Array = TARGETS[_target]
	var t3d := String(t[1]) == "t3d"
	if String(t[1]) == "auto":
		tile_slider.editable = true
		tile_slider.set_value_no_signal(_auto_tile(int(t[2][0])))
		tile_label.text = "Near tile: %.1f m" % tile_slider.value
		return
	tile_slider.editable = t3d
	if t3d and _terrain() != null:
		var asset: Object = _terrain().assets.get_texture(int(t[2][0]))
		if asset != null: tile_slider.set_value_no_signal(1.0 / maxf(asset.uv_scale, 0.0001))
	tile_label.text = ("Tile size: %.1f m" % tile_slider.value) if t3d else "Tile size: fixed (shader)"

func _tile_changed(value: float) -> void:
	var t: Array = TARGETS[_target]
	tile_label.text = "Tile size: %.1f m" % value
	if String(t[1]) == "auto":
		_set_auto_tile(int(t[2][0]), value)
		tile_label.text = "Near tile: %.1f m" % value; _auto_push()
		if _choices.has(t[0]): _choices[t[0]].tile_m = value
		return
	if String(t[1]) != "t3d" or _terrain() == null: return
	for id in t[2]:
		var asset: Object = _terrain().assets.get_texture(int(id))
		if asset != null: asset.uv_scale = 1.0 / value
	if _choices.has(t[0]): _choices[t[0]].tile_m = value

func _reset_target() -> void:
	var t: Array = TARGETS[_target]
	if String(t[1]) == "auto":
		var layer := int(t[2][0])
		if _auto != null and layer < _auto_start.size(): _auto.update_layer(_auto_start[layer], layer)
		_auto_files.erase(layer); _choices.erase(t[0]); _target_buttons[_target].icon = null
		status.text = "Undone: " + String(t[0]); return
	var ids: Array = ROCK_T3D if String(t[1]) == "all_rock" else (t[2] if String(t[1]) == "t3d" else [])
	var slots: Array = [9] if String(t[1]) == "all_rock" else (t[2] if String(t[1]) == "bank" else [])
	_restore(ids, slots); _choices.erase(t[0]); _sync_tile()
	status.text = "Reset: " + String(t[0])

func _reset_all() -> void:
	var ids: Array = []; var slots: Array = []
	for key: String in _originals.keys():
		if key.begins_with("t3d:"): ids.append(int(key.get_slice(":", 1)))
		else: slots.append(int(key.get_slice(":", 1)))
	_restore(ids, slots); _choices.clear(); _sync_tile()
	auto_check.set_pressed_no_signal(false); _auto_push()
	if _auto != null:
		for layer in _auto_start.size(): _auto.update_layer(_auto_start[layer], layer)
	for b in _target_buttons: b.icon = null
	status.text = "Everything back to the game's own textures (auto material off)."

func _restore(ids: Array, slots: Array) -> void:
	var terrain := _terrain()
	if terrain == null: return
	for id in ids:
		var key := "t3d:%d" % int(id)
		if not _originals.has(key): continue
		var asset: Object = terrain.assets.get_texture(int(id))
		var o: Dictionary = _originals[key]
		asset.albedo_texture = o.albedo; asset.normal_texture = o.normal; asset.uv_scale = o.uv
		_originals.erase(key)
	for slot in slots:
		if not _originals.has("bank:%d" % int(slot)): continue
		GAEA._array.update_layer(GAEA._bank.images[int(slot)], int(slot))
		_bank_means[int(slot)] = GAEA._bank.means[int(slot)]
		_originals.erase("bank:%d" % int(slot))
	if _bank_means != null: terrain.material.set_shader_param("surface_mean", _bank_means)

func _save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f == null: status.text = "Cannot write " + SAVE; return
	var out := _choices.duplicate(true)
	var params := {}
	for key: String in _auto_params:
		var v: Variant = _auto_params[key]
		params[key] = [v.x, v.y, v.z, v.w] if v is Vector4 else ([v.x, v.y] if v is Vector2 else v)
	out["_auto"] = {"on": auto_check.button_pressed, "params": params}
	f.store_string(JSON.stringify(out, "\t"))
	status.text = "Saved %d choices to %s" % [_choices.size(), ProjectSettings.globalize_path(SAVE)]

func _load_saved() -> void:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE)) if FileAccess.file_exists(SAVE) else null
	if not (doc is Dictionary): status.text = "Nothing saved yet."; return
	var done := 0
	var auto: Variant = (doc as Dictionary).get("_auto")
	if auto is Dictionary:
		for key: String in (auto.get("params", {}) as Dictionary):
			var v: Variant = auto.params[key]
			_auto_params[key] = Vector4(v[0], v[1], v[2], v[3]) if v is Array and v.size() == 4 else (Vector2(v[0], v[1]) if v is Array else float(v))
	for t in TARGETS:
		if not (doc as Dictionary).has(t[0]): continue
		var c: Dictionary = doc[t[0]]
		# Saves from before colours (2026-12-06): a pack texture starts grey, like a new pick.
		if not c.has("grade") and str(c.get("file", "")) != "": c.grade = GRADE.pack_default()
		_choices[t[0]] = c
		if await _regrade(t) == "": done += 1
		else: _choices.erase(t[0])
	if auto is Dictionary and bool(auto.get("on", false)) and _auto_array() != null: auto_check.set_pressed_no_signal(true)
	_auto_push()
	status.text = "Loaded %d saved choices." % done
	_sync_tile()
