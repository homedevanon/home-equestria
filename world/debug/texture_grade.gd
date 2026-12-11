extends Node
## Texture grade for the texture lab (dev 2026-12-06: "make all of them grey and add a way for me to
## hue shift any texture and adjust the color of any texture in-game"). The pack textures are 5-10x
## darker than the game's own (mean linear luminance .05-.11 against .46-.65 for grass), so moonlight
## left them black while ours kept their colour.
##
## out = hue_rotate(detail * colour): detail is the texture (or its grey luminance) divided by its own
## mean luminance, so its average is 1; the picked colour then IS the ground's average colour and
## brightness. Grey off, colour = grey at the texture's own mean, hue 0 gives the texture back unchanged
## (identity()). Runs on the GPU in a SubViewport, so the lab can regrade while a picker is dragged.
const SIZE := 1024
## Bright grey for pack textures: linear luminance .45, the game's own grass level.
const PACK_GREY := .45
const SHADER := """
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D src : filter_linear;
uniform bool grey = false;
uniform vec3 tint = vec3(1.0);
uniform float hue = 0.0;
uniform float mean_lum = .5;
vec3 to_lin(vec3 c) { return mix(c / 12.92, pow((c + .055) / 1.055, vec3(2.4)), step(.04045, c)); }
vec3 to_srgb(vec3 c) { return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - .055, step(.0031308, c)); }
// Rotation about the grey axis: turns the hue, keeps grey grey.
vec3 hue_rotate(vec3 c, float a) {
	const vec3 k = vec3(.57735027);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}
void fragment() {
	vec4 s = texture(src, UV);
	vec3 c = to_lin(s.rgb);
	vec3 base = grey ? vec3(dot(c, vec3(.2126, .7152, .0722))) : c;
	vec3 o = max(hue_rotate(base / max(mean_lum, .002) * tint, hue), vec3(0.0));
	COLOR = vec4(to_srgb(clamp(o, 0.0, 1.0)), s.a);
}
"""

var _viewport: SubViewport
var _rect: ColorRect
var _material: ShaderMaterial

func _ready() -> void:
	_viewport = SubViewport.new(); _viewport.size = Vector2i(SIZE, SIZE); _viewport.transparent_bg = true
	_viewport.disable_3d = true; _viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	# A ColorRect always draws its area; a TextureRect with no texture of its own draws nothing.
	_rect = ColorRect.new(); _rect.size = Vector2(SIZE, SIZE)
	_material = ShaderMaterial.new(); var shader := Shader.new(); shader.code = SHADER; _material.shader = shader
	_rect.material = _material; _viewport.add_child(_rect)

## Linear luminance of an image's mean colour.
static func mean_luminance(image: Image) -> float:
	var small := image.duplicate() as Image
	if small.is_compressed(): small.decompress()
	small.convert(Image.FORMAT_RGB8); small.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
	var c := small.get_pixel(0, 0).srgb_to_linear()
	return .2126 * c.r + .7152 * c.g + .0722 * c.b

## The settings that give `image` back unchanged.
static func identity(image: Image) -> Dictionary:
	var l := mean_luminance(image)
	return {"grey": false, "colour": [l, l, l], "hue": 0.0}

## The default for a pack texture: grey at the game's own brightness.
static func pack_default() -> Dictionary:
	return {"grey": true, "colour": [PACK_GREY, PACK_GREY, PACK_GREY], "hue": 0.0}

## The picked colour (an sRGB Color from the picker) as the stored linear triple, and back.
static func to_stored(colour: Color) -> Array:
	var c := colour.srgb_to_linear(); return [c.r, c.g, c.b]

static func to_colour(stored: Array) -> Color:
	return Color(float(stored[0]), float(stored[1]), float(stored[2])).linear_to_srgb()

## `source` graded by `grade` ({grey, colour: linear [r, g, b], hue: degrees}) as an RGBA8 SIZE x SIZE
## image (alpha kept). Await it: the result needs one rendered frame.
func apply(source: Image, grade: Dictionary) -> Image:
	var image := source.duplicate() as Image
	if image.is_compressed(): image.decompress()
	if image.has_mipmaps(): image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	if image.get_width() != SIZE or image.get_height() != SIZE: image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	var colour: Array = grade.get("colour", [1.0, 1.0, 1.0])
	_material.set_shader_parameter("src", ImageTexture.create_from_image(image))
	_material.set_shader_parameter("grey", bool(grade.get("grey", false)))
	_material.set_shader_parameter("tint", Vector3(float(colour[0]), float(colour[1]), float(colour[2])))
	_material.set_shader_parameter("hue", deg_to_rad(float(grade.get("hue", 0.0))))
	_material.set_shader_parameter("mean_lum", mean_luminance(image))
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var out := _viewport.get_texture().get_image()
	if out.get_format() != Image.FORMAT_RGBA8: out.convert(Image.FORMAT_RGBA8)
	return out
