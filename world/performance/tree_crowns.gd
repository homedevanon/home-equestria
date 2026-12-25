extends RefCounted
## The vegetation_classic_crowns global only changes spring, so in summer "classic" and "safe" drew exactly what
## Standard drew (board card 72: "the tree-crown settings seemingly do nothing"). They now also put
## the 0.3.0 leaf shader (leaves_classic.gdshader, the source players confirmed draws on AMD Windows)
## into the shared leaves.gdshader resource. Every leaf material shares that one Shader, and this
## renderer keeps it loaded, so later-loaded trees get the same code. The copies made from the leaf
## code (impostor fade band, town tree shadows) sit in static caches keyed by this Shader, so they
## follow only at the next game start: hence "(restart)" on the label.
const LEAF_SHADER_PATH := "res://world/terrain/kits/grassy_fields/leaves.gdshader"
const CLASSIC_LEAF_SHADER_PATH := "res://world/terrain/kits/grassy_fields/leaves_classic.gdshader"
var _leaf_shader: Shader
var _leaf_shader_standard_code := ""

func apply(classic: bool) -> void:
	RenderingServer.global_shader_parameter_set(&"vegetation_classic_crowns", classic)
	if _leaf_shader == null:
		if not classic: return
		_leaf_shader = load(LEAF_SHADER_PATH) as Shader
		if _leaf_shader == null: return
		_leaf_shader_standard_code = _leaf_shader.code
	var want := _leaf_shader_standard_code
	if classic:
		var source := load(CLASSIC_LEAF_SHADER_PATH) as Shader
		if source == null: return
		want = source.code
	if _leaf_shader.code != want: _leaf_shader.code = want
