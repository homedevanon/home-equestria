extends RefCounted
## Quest profile package: water. The canal, river, sea and pond shaders read the scene depth
## behind the water (shore foam, see-through shallows, soft edge). On the Mobile renderer one
## depth read anywhere in view ends the single render pass: the whole eye image is stored,
## its depth resolved, and loaded again for the water. On a tile GPU that is paid every frame
## the water is in view. The headset draws the same water surface, shape, colour, waves, flow
## and ice without that read: opaque water with a hard shoreline.
const SCENE_DEPTH := "float scene_depth = texture(DEPTH_TEXTURE, SCREEN_UV).r;"
const DEPTH_DIFF := "float depth_diff = linear_scene_depth - linear_water_depth;"
const EDITS := [
	["uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear;", "// Quest: no scene depth read (world/performance/quest/water.gd)."],
	[SCENE_DEPTH, "float scene_depth = 0.0;"],
	# Every place reads as 3 m of water: full water colour, no foam line, no edge fade.
	[DEPTH_DIFF, "float depth_diff = 3.0;"],
]


static func shader_patches() -> Array:
	return [
		{"cut": "water_no_depth", "path": "res://addons/godotshaders/toon_water.gdshader", "edits": EDITS},
		{"cut": "water_no_depth", "path": "res://world/water/inland_water.gdshader", "edits": EDITS},
	]
