extends RefCounted
## Inside a cloud. The sky draws its clouds behind everything, and Better Clouds lays the same
## clouds over the land in a second pass. In the heart of a cloud the two were a shade apart and a
## few percent of the land came through, so a mountain's outline stood in the white. In there the
## fog closes in on the land, and the surface haze stops tinting the sky (sky_controller.gd
## _write_cloud_air). Ask the active mod for the same density and night clearing as the sky.
const MOD := ^"/root/Mods/better_clouds"
const EVERY := 0.1            # seconds between reads
const EASE := 1.4             # of the whole change, a second
const LOWEST := 250.0         # no cloud reaches down here
## A town on a mountain, and one in the sky, is above the stock clouds' base. (Better Clouds lifts its
## clouds there.)
const CITIES := ["cantertown", "cloudsdale"]
const CITY_EDGE := 500.0

var depth := 0.0              # 0 clear air .. 1 the heart of a cloud, eased
var overlaid := false         # Better Clouds draws the cloud over the land as well
var _goal := 0.0
var _wait := 0.0
var _noise: Texture3D
var _cells := PackedByteArray()
var _side := Vector3i.ZERO


## True when the depth changed.
func advance(sky: Node, eye: Vector3, delta: float) -> bool:
	_wait -= delta
	if _wait <= 0.0:
		_wait = EVERY
		_goal = smoothstep(0.25, 1.1, density(sky, eye))
	if is_equal_approx(depth, _goal): return false
	depth = move_toward(depth, _goal, delta * EASE)
	return true


## The cloud's density at a point, as the sky's shader has it: 0 in clear air, up to about 1.6.
func density(sky: Node, at: Vector3) -> float:
	overlaid = false
	var material: ShaderMaterial = sky.get("_sky_material")
	if at.y < LOWEST or material == null or material.get_shader_parameter(&"volume_clouds") != true: return 0.0
	var mod := sky.get_node_or_null(MOD)
	if mod == null or material.get_shader_parameter(&"cloud_detail") == null:
		return _stock(sky, material, at)
	if mod.has_method(&"cloud_air_density"):
		overlaid = true
		return float(mod.call(&"cloud_air_density", sky, material, at))
	# Older external versions expose only the individual sampling helpers.
	if mod.has_method(&"_body_at") and mod.has_method(&"_cloud_facts") \
			and mod.has_method(&"_noise_ready") and mod.has_method(&"_even_noise"):
		overlaid = true
		if not mod.call(&"_noise_ready", mod.call(&"_even_noise", material.get_shader_parameter(&"cloud_noise"))): return 0.0
		var facts: Dictionary = mod.call(&"_cloud_facts", sky, material)
		return float(mod.call(&"_body_at", at, facts.c, facts.seed, facts.off, facts.shape, facts.thick))
	return _stock(sky, material, at)


## cloud_density_at() of shaders/sky.gdshader, line for line.
func _stock(sky: Node, material: ShaderMaterial, at: Vector3) -> float:
	if not _read(material.get_shader_parameter(&"cloud_noise")): return 0.0
	var base := _value(material, &"cloud_base", 700.0)
	var thick := _value(material, &"cloud_thickness", 650.0)
	var h := (at.y - base) / thick
	if h < 0.0 or h > 1.0: return 0.0
	var scale := _value(material, &"cloud_shape_scale", 0.00032)
	var seeded: Variant = material.get_shader_parameter(&"cloud_seed")
	var seed_at: Vector2 = seeded if seeded is Vector2 else Vector2.ZERO
	var drift: Vector2 = sky.get("_cloud_offset")
	var state: Vector3 = sky.get("_cloud_now")
	var q := at + Vector3(drift.x, 0.0, drift.y)
	var weather := _at(Vector3(q.x * scale * 0.18 + seed_at.x, q.z * scale * 0.18 + seed_at.y, 0.37))
	var cover := smoothstep(1.0 - state.x - 0.12, 1.0 - state.x + 0.18, weather)
	if cover <= 0.0: return 0.0
	var top := lerpf(0.35, 1.0, cover)
	var profile := smoothstep(0.0, 0.08, h) * (1.0 - smoothstep(top * 0.55, top, h))
	if profile <= 0.0: return 0.0
	var sp := q * scale + Vector3(seed_at.x, 0.0, seed_at.y)
	var shape := _at(sp) * 0.62 + _at(sp * 2.7 + Vector3.ONE * 0.13) * 0.26 + _at(sp * 7.3 + Vector3.ONE * 0.41) * 0.12
	var lumpy := smoothstep(0.7, 0.95, state.x)
	var lumps := lerpf(1.0, 0.55 + _at(sp * 1.9 + Vector3.ONE * 0.7) * 0.9, lumpy) if lumpy > 0.0 else 1.0
	var d := shape * profile * cover * lumps - (0.52 - state.x * 0.25)
	return smoothstep(0.0, 0.09, d) * 1.6 * state.y * _open_country(at)


static func _open_country(at: Vector3) -> float:
	var open := 1.0
	for city: String in CITIES:
		var region := WorldLayout.region(city)
		if region.is_empty(): continue
		var middle := WorldLayout.center(city)
		var reach := float(region.get("radius", 400.0))
		open = minf(open, smoothstep(reach, reach + CITY_EDGE, Vector2(at.x - middle.x, at.z - middle.z).length()))
	return open


static func _value(material: ShaderMaterial, name: StringName, other: float) -> float:
	var v: Variant = material.get_shader_parameter(name)
	return float(v) if v is float or v is int else other


## The noise texture's cells, read once. It is made on a thread, and hands out a small stand-in
## until it is done.
func _read(texture: Variant) -> bool:
	if not texture is Texture3D: return false
	if texture == _noise and not _cells.is_empty(): return true
	var source: Texture3D = texture
	var slices: Array[Image] = source.get_data()
	if slices.size() != source.get_depth() or slices.is_empty() or slices[0].get_width() != source.get_width(): return false
	var cells := PackedByteArray()
	for slice: Image in slices:
		var plain := slice.duplicate() as Image
		if plain.is_compressed(): plain.decompress()
		plain.convert(Image.FORMAT_R8)
		if plain.has_mipmaps(): plain.clear_mipmaps()
		cells.append_array(plain.get_data())
	var side := Vector3i(source.get_width(), source.get_height(), source.get_depth())
	if cells.size() != side.x * side.y * side.z: return false
	_noise = source; _cells = cells; _side = side
	return true


## texture(cloud_noise, p).r: between the eight cells around it, repeating.
func _at(p: Vector3) -> float:
	var g := p * Vector3(_side) - Vector3.ONE * 0.5
	var c := Vector3i(g.floor())
	var f := g - g.floor()
	var x0 := posmod(c.x, _side.x); var x1 := posmod(c.x + 1, _side.x)
	var y0 := posmod(c.y, _side.y) * _side.x; var y1 := posmod(c.y + 1, _side.y) * _side.x
	var z0 := posmod(c.z, _side.z) * _side.x * _side.y; var z1 := posmod(c.z + 1, _side.z) * _side.x * _side.y
	var near := lerpf(lerpf(_cells[z0 + y0 + x0], _cells[z0 + y0 + x1], f.x), lerpf(_cells[z0 + y1 + x0], _cells[z0 + y1 + x1], f.x), f.y)
	var far := lerpf(lerpf(_cells[z1 + y0 + x0], _cells[z1 + y0 + x1], f.x), lerpf(_cells[z1 + y1 + x0], _cells[z1 + y1 + x1], f.x), f.y)
	return lerpf(near, far, f.z) / 255.0
