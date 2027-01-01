extends SceneTree
## Run in an empty project with the test layer. Never bind or dispatch a failed set.
func _initialize() -> void:
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		quit(2)
		return
	var source := RDShaderSource.new()
	source.source_compute = """
#version 450
layout(local_size_x = 1) in;
layout(set = 0, binding = 0, std430) buffer Data { uint value; } data;
void main() { data.value = 42u; }
"""
	var shader := rd.shader_create_from_spirv(rd.shader_compile_spirv_from_source(source))
	var buffer := rd.storage_buffer_create(16)
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	uniform.binding = 0
	uniform.add_id(buffer)
	OS.set_environment("HE_TEST_POOL_PHASE", "first")
	var first := rd.uniform_set_create([uniform], shader, 0)
	if not first.is_valid():
		quit(2)
		return
	OS.set_environment("HE_TEST_POOL_PHASE", "second")
	var second := rd.uniform_set_create([uniform], shader, 0)
	OS.unset_environment("HE_TEST_POOL_PHASE")
	var recovered := second.is_valid() and rd.uniform_set_is_valid(second) and rd.uniform_set_is_valid(first)
	if second.is_valid(): rd.free_rid(second)
	rd.free_rid(first)
	rd.free_rid(buffer)
	rd.free_rid(shader)
	print("POOL_PROBE recovered=", recovered)
	quit(0 if recovered else 1)
