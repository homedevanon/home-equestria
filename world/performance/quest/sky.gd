extends RefCounted
## Quest profile package: the sky (shaders/sky.gdshader, world/sky_controller.gd).
## Report: docs/QUEST3_PERFORMANCE_2026_12_14.md, "Sky, tonemap check, probe fix".
##
## sky_lite: the sky shader asks for a half-resolution pass for the volumetric clouds. The engine
## draws that pass on every frame, also when the clouds are the flat painted ones (Very Low) and
## the pass only writes zeros. On a tile GPU it is one more render pass before the eye image.
## The headset draws the flat painted clouds always and has no half-resolution pass. The sky
## colours, the sun, the moon, the stars and the flat cloud layers do not change. A player who
## forces volumetric clouds in the settings gets the flat clouds.
##
## sky_fast (needs sky_lite): the same sky with less arithmetic per pixel, one full-resolution
## pass as before. Each change gives the same value (to float rounding, or under 1e-5 of the glow):
##   - no second normalize of EYEDIR (the engine gives it normalized); pow(x, 3) as x * x * x;
##   - the sun glow pow() only on the half of the sky that faces the sun (it is 0 on the other);
##   - the moon (disc: two inverse trigonometric functions, a texture read, two normalize; glow:
##     pow 400) only within 14 degrees of the moon, where pow(0.97, 400) = 5e-6 ends the glow;
##     it ran over the whole night sky. (A narrower test for the disc alone changed its rim: the
##     texture read takes its mip level from the neighbouring pixels.)
##   - cloud bank: no texture read where the band is 0, no detail read and no colour where the
##     broad read alone cannot pass the coverage (the mask is at most 1.12 x the broad read);
##     overhead layer: no second read and no colour where the first read is 0;
##   - the engine's sky fog (Godot 4.5 sky.glsl fog_process) done in the shader: render_mode
##     disable_fog, the same sum, with pow(x, 8) as three squares and a light of energy 0 left
##     out. The fog values come from the Environment before each frame (feed_fog), written only
##     when they change. The reflection cubemap pass keeps the original code (it had no fog).
## sky_quarter_res (trial, needs sky_lite): the gradient, glow, flat clouds, ground fade and fog
## at quarter resolution (Godot's AT_QUARTER_RES_PASS, 1/16 of the pixels); the full-resolution
## pass reads that picture and adds the sun disc, the moon disc and the stars behind it (ALPHA of
## the small picture: how much shows through the clouds). Cloud edges become soft and stepped,
## and the small pass covers the whole image also where the ground hides the sky.
## Rejected on the PC proxy (2026-12-14): the same at half resolution (slower than as shipped in a
## real view: its pass is full-screen), and the clouds kept at full resolution (no gain).
const QUEST := preload("res://world/performance/quest_profile.gd")
const SKY_SHADER := "res://shaders/sky.gdshader"
const LITE_MARK := "// Quest: no half-resolution sky pass (world/performance/quest/sky.gd)."
## sky_fast is a default cut; a trial named in the switch file is used in its place.
const VARIANTS := ["sky_fast", "sky_quarter_res"]

static var _hooked := false
static var _fog_live := false
static var _fog_written := {}


static func pins() -> Dictionary:
	return {
		"volume_clouds": [false, "sky_lite"],
	}


static func shader_patches() -> Array:
	var chosen := "sky_quarter_res" if QUEST.trial(&"sky_quarter_res") else "sky_fast"
	return [lite_patch(), variant(chosen)]


static func lite_patch() -> Dictionary:
	return {"cut": "sky_lite", "path": SKY_SHADER, "edits": [
		["render_mode use_half_res_pass;", LITE_MARK],
		# A read of HALF_RES_COLOR turns the pass on again by itself.
		["vec4 layer = HALF_RES_COLOR;", "vec4 layer = vec4(0.0);"],
		# The volumetric branch draws no clouds without that pass: use the flat clouds.
		["	} else if (volume_clouds) {", "	} else if (false) {"],
	]}


## One of VARIANTS, as a patch that applies after lite_patch(). The cubemap passes keep the
## original code, which follows the inserted branch.
static func variant(id: String) -> Dictionary:
	var mode := "disable_fog"
	var body := FAST.replace("@CLOUDS@", CLOUDS.replace("@MIX@", "q_col = mix(q_col, cloud_tint, cover);"))
	if id == "sky_quarter_res":
		mode = "use_quarter_res_pass, disable_fog"
		body = SPLIT_LOW.replace("@CLOUDS@", CLOUDS.replace("@MIX@", "q_col = mix(q_col, cloud_tint, cover);\n\t\t\t\tq_through *= 1.0 - cover;")) + SPLIT_FULL
	return {"cut": id, "path": SKY_SHADER, "edits": [
		[LITE_MARK, "render_mode %s; // Quest %s (world/performance/quest/sky.gd)\n" % [mode, id]
			+ "uniform vec3 quest_fog_color = vec3(0.0);\nuniform vec4 quest_fog = vec4(0.0); // sky affect (0: no fog), aerial perspective, sun scatter"],
		["void sky() {\n", SCATTER + "void sky() {\n" + body],
		["\tCOLOR = col * exposure;\n\t}\n\t}\n}", "\tCOLOR = col * exposure;\n\t}\n\t}\n\t}\n}"],
	]}


## Sun scatter of the engine's sky fog (sky.glsl fog_process), for each sky light.
const SCATTER := """vec3 quest_scatter(vec3 dir) {
	vec3 s = vec3(0.0);
	if (LIGHT0_ENABLED && LIGHT0_ENERGY != 0.0) {
		float a = max(dot(dir, LIGHT0_DIRECTION), 0.0);
		a *= a; a *= a; a *= a;
		s += LIGHT0_COLOR * (LIGHT0_ENERGY * a);
	}
	if (LIGHT1_ENABLED && LIGHT1_ENERGY != 0.0) {
		float a = max(dot(dir, LIGHT1_DIRECTION), 0.0);
		a *= a; a *= a; a *= a;
		s += LIGHT1_COLOR * (LIGHT1_ENERGY * a);
	}
	if (LIGHT2_ENABLED && LIGHT2_ENERGY != 0.0) {
		float a = max(dot(dir, LIGHT2_DIRECTION), 0.0);
		a *= a; a *= a; a *= a;
		s += LIGHT2_COLOR * (LIGHT2_ENERGY * a);
	}
	if (LIGHT3_ENABLED && LIGHT3_ENERGY != 0.0) {
		float a = max(dot(dir, LIGHT3_DIRECTION), 0.0);
		a *= a; a *= a; a *= a;
		s += LIGHT3_COLOR * (LIGHT3_ENERGY * a);
	}
	return s * (PI * quest_fog.z);
}

vec3 quest_fog_mix(vec3 col, vec3 dir) {
	if (quest_fog.x > 0.0) {
		vec3 fog_col = mix(quest_fog_color, col, quest_fog.y);
		if (quest_fog.z > 0.001) {
			fog_col += quest_scatter(dir);
		}
		col = mix(col, fog_col, quest_fog.x);
	}
	return col;
}

"""

## Both flat cloud layers (and the old painted ones). @MIX@ puts one layer over the colour.
const CLOUDS := """		vec2 toward_sun = vec2(0.0, 0.004);
		if (LIGHT0_ENABLED) {
			toward_sun = normalize(LIGHT0_DIRECTION.xz + vec2(0.0001)) * 0.006;
		}
		vec3 cloud_tint = cloud_shade;
		if (!grassy_clouds_enabled && q_up > 0.012 && q_up < 0.30) {
			float bank_band = smoothstep(0.018, 0.052, q_up) * (1.0 - smoothstep(0.16, 0.28, q_up));
			if (bank_band > 0.0) {
				vec2 bank_plane = sky_eye.xz + q_dir.xz / max(q_up, 0.012) * cloud_bank_height;
				vec2 bank_uv = bank_plane * cloud_bank_scale + cloud_wind * sky_time * 0.62;
				float bank_broad = texture(cloud_texture, bank_uv).r;
				if (bank_broad * 1.12 > cloud_bank_coverage) {
					float bank_detail = texture(cloud_texture, bank_uv * 2.37 + vec2(0.31, 0.17)).r;
					float bank_mask = bank_broad * (0.78 + bank_detail * 0.34);
					float bank_body = smoothstep(cloud_bank_coverage, cloud_bank_coverage + 0.18, bank_mask);
					float bank_lit = smoothstep(0.32, 0.76, bank_detail);
					cloud_tint = mix(cloud_shade, cloud_lit, bank_lit);
					cloud_tint = mix(cloud_tint, cloud_tint * vec3(1.0, 0.72, 0.5), golden * daylight);
					cloud_tint *= mix(0.08, 1.0, daylight);
					float cover = bank_body * bank_band * cloud_bank_opacity;
					@MIX@
				}
			}
		}
		if (!grassy_clouds_enabled && q_up > 0.02) {
			vec2 plane = sky_eye.xz + q_dir.xz / q_up * cloud_height;
			vec2 uv = plane * cloud_scale + cloud_wind * sky_time;
			float body = texture(cloud_texture, uv).r;
			if (body > 0.0) {
				float cap = texture(cloud_texture, uv + toward_sun).r;
				float lit = smoothstep(0.35, 0.75, cap);
				cloud_tint = mix(cloud_shade, cloud_lit, lit);
				cloud_tint = mix(cloud_tint, cloud_tint * vec3(1.0, 0.72, 0.5), golden * daylight);
				cloud_tint *= mix(0.08, 1.0, daylight);
				float cover = body * cloud_opacity * smoothstep(0.02, 0.14, q_up);
				@MIX@
			}
		}
		if (grassy_clouds_enabled && q_up > 0.01) {
			vec4 low_clouds = grassy_cloud_layer(q_dir, 8.0, 0.18, 0.0);
			vec4 high_clouds = grassy_cloud_layer(q_dir, 5.0, 0.67, 1.0);
			{
				cloud_tint = low_clouds.rgb;
				float cover = low_clouds.a;
				@MIX@
			}
			{
				cloud_tint = high_clouds.rgb;
				float cover = high_clouds.a;
				@MIX@
			}
		}
"""

## sky_fast: the whole sky in one full-resolution pass, in the original order.
const FAST := """	if (!AT_CUBEMAP_PASS) {
		vec3 q_dir = EYEDIR;
		float q_up = clamp(q_dir.y, -1.0, 1.0);
		float h = clamp(1.0 - abs(q_up), 0.0, 1.0);
		h = h * h * h;
		vec3 zenith = mix(night_zenith, day_zenith, daylight);
		vec3 horizon = mix(night_horizon, day_horizon, daylight);
		zenith = mix(zenith, golden_zenith, golden * daylight * 0.8);
		horizon = mix(horizon, golden_horizon, golden * daylight);
		vec3 q_col = mix(zenith, horizon, h);
		float q_night = 1.0 - smoothstep(0.0, 0.35, daylight);
		if (q_night > 0.001 && q_up > -0.05) {
			q_col += vec3(stars(q_dir, sky_time)) * star_brightness * q_night * smoothstep(-0.05, 0.25, q_up);
		}
		if (LIGHT0_ENABLED) {
			float sun_d = dot(q_dir, LIGHT0_DIRECTION);
			float disk = smoothstep(1.0 - sun_size, 1.0 - sun_size * 0.35, sun_d);
			float glow = sun_d > 0.0 ? pow(sun_d, sun_glow_size) * sun_glow_strength : 0.0;
			q_col += LIGHT0_COLOR * (disk * 6.0 + glow * (1.0 + golden * 2.5));
		}
		if (LIGHT1_ENABLED && q_night > 0.0) {
			float moon_d = dot(q_dir, LIGHT1_DIRECTION);
			if (moon_d > 0.97) {
				// No narrower test for the disc: the texture read takes its mip level from the
				// neighbouring pixels, which must run the same code (else the disc rim changes).
				vec3 m_dir = normalize(q_dir);
				moon_d = dot(m_dir, LIGHT1_DIRECTION);
				vec3 moon_add = vec3(0.0);
				{
					float disk = smoothstep(1.0 - moon_size, 1.0 - moon_size * 0.5, moon_d);
					vec3 m_right = normalize(cross(vec3(0.0, 1.0, 0.0), LIGHT1_DIRECTION));
					vec3 m_up = cross(LIGHT1_DIRECTION, m_right);
					float disc_r = sqrt(max(2.0 * moon_size - moon_size * moon_size, 0.0001));
					vec2 off = clamp(vec2(dot(m_dir, m_right), dot(m_dir, m_up)) / disc_r, -1.0, 1.0);
					float zz = sqrt(max(1.0 - dot(off, off), 0.0));
					float lon = atan(off.x, zz) + moon_rotation;
					float lat = asin(clamp(off.y, -1.0, 1.0));
					vec2 moon_uv = vec2(lon / (2.0 * PI) + 0.5, 0.5 - lat / PI);
					vec3 moon_albedo = texture(moon_texture, moon_uv).rgb * moon_albedo_gain;
					vec3 moon_n = normalize(m_right * off.x + m_up * off.y - LIGHT1_DIRECTION * zz);
					float lit = smoothstep(-0.03, 0.08, dot(moon_n, LIGHT0_DIRECTION));
					moon_add = disk * moon_albedo * (0.05 + 0.95 * lit);
				}
				float centre_lit = clamp(dot(-LIGHT1_DIRECTION, LIGHT0_DIRECTION) * 0.5 + 0.5, 0.0, 1.0);
				float glow = pow(moon_d, 400.0) * moon_glow_strength * (0.15 + 0.85 * centre_lit);
				q_col += moon_color * (moon_add + glow) * q_night;
			}
		}
@CLOUDS@		q_col = mix(q_col, ground_color, smoothstep(0.0, -0.12, q_up));
		COLOR = quest_fog_mix(q_col * exposure, q_dir);
	} else {
"""

## sky_quarter_res, small pass: gradient, sun and moon glow, clouds, ground fade and fog. ALPHA:
## how much of what the full pass adds behind it shows through.
const SPLIT_LOW := """	if (AT_CUBEMAP_PASS && AT_QUARTER_RES_PASS) {
		COLOR = vec3(0.0);
		ALPHA = 0.0;
	} else if (!AT_CUBEMAP_PASS) {
		vec3 q_dir = EYEDIR;
		float q_up = clamp(q_dir.y, -1.0, 1.0);
		float q_night = 1.0 - smoothstep(0.0, 0.35, daylight);
		if (AT_QUARTER_RES_PASS) {
		float h = clamp(1.0 - abs(q_up), 0.0, 1.0);
		h = h * h * h;
		vec3 zenith = mix(night_zenith, day_zenith, daylight);
		vec3 horizon = mix(night_horizon, day_horizon, daylight);
		zenith = mix(zenith, golden_zenith, golden * daylight * 0.8);
		horizon = mix(horizon, golden_horizon, golden * daylight);
		vec3 q_col = mix(zenith, horizon, h);
		if (LIGHT0_ENABLED) {
			float sun_d = dot(q_dir, LIGHT0_DIRECTION);
			q_col += LIGHT0_COLOR * (sun_d > 0.0 ? pow(sun_d, sun_glow_size) * sun_glow_strength * (1.0 + golden * 2.5) : 0.0);
		}
		if (LIGHT1_ENABLED && q_night > 0.0) {
			float moon_d = dot(q_dir, LIGHT1_DIRECTION);
			if (moon_d > 0.97) {
				float centre_lit = clamp(dot(-LIGHT1_DIRECTION, LIGHT0_DIRECTION) * 0.5 + 0.5, 0.0, 1.0);
				q_col += moon_color * (pow(moon_d, 400.0) * moon_glow_strength * (0.15 + 0.85 * centre_lit)) * q_night;
			}
		}
		float q_through = 1.0;
@CLOUDS@		float to_ground = smoothstep(0.0, -0.12, q_up);
		q_col = mix(q_col, ground_color, to_ground);
		q_through *= 1.0 - to_ground;
		COLOR = quest_fog_mix(q_col * exposure, q_dir);
		ALPHA = q_through;
		} else {
"""

## sky_quarter_res, full pass: the small picture, then the stars, the sun disc and the moon disc
## behind it. The fog mix is linear in the colour (slope 1 - affect * (1 - aerial perspective)).
const SPLIT_FULL := """		vec4 q_smooth = QUARTER_RES_COLOR;
		vec3 q_add = vec3(0.0);
		if (q_night > 0.001 && q_up > -0.05) {
			q_add += vec3(stars(q_dir, sky_time)) * star_brightness * q_night * smoothstep(-0.05, 0.25, q_up);
		}
		if (LIGHT0_ENABLED) {
			q_add += LIGHT0_COLOR * (smoothstep(1.0 - sun_size, 1.0 - sun_size * 0.35, dot(q_dir, LIGHT0_DIRECTION)) * 6.0);
		}
		if (LIGHT1_ENABLED && q_night > 0.0) {
			vec3 m_dir = normalize(q_dir);
			float moon_d = dot(m_dir, LIGHT1_DIRECTION);
			if (moon_d > 0.97) {
				float disk = smoothstep(1.0 - moon_size, 1.0 - moon_size * 0.5, moon_d);
				vec3 m_right = normalize(cross(vec3(0.0, 1.0, 0.0), LIGHT1_DIRECTION));
				vec3 m_up = cross(LIGHT1_DIRECTION, m_right);
				float disc_r = sqrt(max(2.0 * moon_size - moon_size * moon_size, 0.0001));
				vec2 off = clamp(vec2(dot(m_dir, m_right), dot(m_dir, m_up)) / disc_r, -1.0, 1.0);
				float zz = sqrt(max(1.0 - dot(off, off), 0.0));
				float lon = atan(off.x, zz) + moon_rotation;
				float lat = asin(clamp(off.y, -1.0, 1.0));
				vec2 moon_uv = vec2(lon / (2.0 * PI) + 0.5, 0.5 - lat / PI);
				vec3 moon_albedo = texture(moon_texture, moon_uv).rgb * moon_albedo_gain;
				vec3 moon_n = normalize(m_right * off.x + m_up * off.y - LIGHT1_DIRECTION * zz);
				float lit = smoothstep(-0.03, 0.08, dot(moon_n, LIGHT0_DIRECTION));
				q_add += moon_color * (disk * moon_albedo * (0.05 + 0.95 * lit)) * q_night;
			}
		}
		COLOR = q_smooth.rgb + q_add * (exposure * q_smooth.a * (1.0 - quest_fog.x * (1.0 - quest_fog.y)));
		}
	} else {
"""


static func boot() -> void:
	for row: String in QUEST.patched:
		if row.get_slice("@", 0) in VARIANTS: _fog_live = true


static func world_ready(_game: Node) -> void:
	if _hooked or not _fog_live: return
	_hooked = true
	RenderingServer.frame_pre_draw.connect(feed_fog)


## Before each frame: the active Environment's depth fog values into the patched sky's uniforms.
## A write marks the reflection cubemap dirty, so only changed values are written (the sky
## controller moves the fog colour with the clock and the weather, a few times a second at most).
static func feed_fog() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null: return
	var camera := tree.root.get_camera_3d()
	var env: Environment = camera.environment if camera != null and camera.environment != null else null
	if env == null and tree.root.world_3d != null: env = tree.root.world_3d.environment
	if env == null or env.background_mode != Environment.BG_SKY or env.sky == null: return
	var material := env.sky.sky_material as ShaderMaterial
	if material == null: return
	var light := env.fog_light_color.srgb_to_linear() * env.fog_light_energy
	var colour := Vector3(light.r, light.g, light.b)
	var values := Vector4(env.fog_sky_affect if env.fog_enabled else 0.0, env.fog_aerial_perspective, env.fog_sun_scatter, 0.0)
	var id := material.get_instance_id()
	var last: Array = _fog_written.get(id, [])
	if not last.is_empty() and last[0] == colour and last[1] == values: return
	_fog_written[id] = [colour, values]
	material.set_shader_parameter(&"quest_fog_color", colour)
	material.set_shader_parameter(&"quest_fog", values)
