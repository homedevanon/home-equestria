extends SceneTree
## Mounted through the standard mod catalogue, with the real sky controller and no live profile.
var errors:=0

func _initialize()->void:
	check_clouds.call_deferred()

func expect(ok:bool,what:String)->bool:
	if not ok:errors+=1
	print("CLOUD ", "PASS " if ok else "FAIL ", what)
	return ok

func settle()->void:
	for i in 5:await process_frame

func check_clouds()->void:
	if not OS.get_user_data_dir().begins_with("/tmp/") or not "--no-ai" in OS.get_cmdline_user_args() or DisplayServer.get_name()=="headless":
		quit(2)
		return
	var mods=root.get_node("Mods")
	var row:Dictionary={}
	for entry in mods.list():
		if entry.id=="better_clouds":row=entry
	if not expect(not row.is_empty() and mods.is_active(row.id),"mounted module"):
		quit(2)
		return
	var host=Node3D.new()
	root.add_child(host)
	var light=DirectionalLight3D.new()
	var moon=DirectionalLight3D.new()
	var eye=Camera3D.new()
	light.name="Sun"
	moon.name="Moon"
	host.add_child(light)
	host.add_child(moon)
	host.add_child(eye)
	var sky=load("res://world/sky_controller.gd").new()
	host.add_child(sky)
	await settle()
	var source:Shader=load("res://shaders/sky.gdshader")
	var mat:ShaderMaterial=sky._sky_material
	var noise=mat.get_shader_parameter("cloud_noise")
	for cycle in 2:
		var bc=mods.get_node("better_clouds")
		expect(bc._swapped.size()==1 and bc._swapped.has(sky),"single sky registration")
		expect(mat.shader!=source and mat.get_shader_parameter("cloud_detail")!=null,"shared detail texture")
		expect(bc._overlays.size()==1 and bc._overlays.has(sky),"depth overlay")
		sky.set_volume_clouds(false)
		await settle()
		expect(mat.get_shader_parameter("volume_clouds")==false,"plain cloud setting")
		sky.set_volume_clouds(true)
		await settle()
		expect(mat.get_shader_parameter("volume_clouds")==true,"volume setting")
		for height in [4.,722.,1450.]:
			eye.position=Vector3(-240.,height,-3160.)
			await RenderingServer.frame_post_draw
		expect(mods.switch(row.file,false),"disable")
		await settle()
		expect(mat.shader==source,"original shader restored")
		expect(mat.get_shader_parameter("cloud_noise")==noise,"noise preserved")
		expect(host.find_children("BetterCloudsOverlay*","",true,false).is_empty(),"overlay released")
		expect(is_finite(sky.environment.fog_depth_end) and sky.environment.fog_depth_end>0.,"finite fog distance")
		if cycle==0:
			expect(mods.switch(row.file,true),"enable in an existing world")
			await settle()
	host.queue_free()
	await settle()
	if errors==0:print("CLOUD_MODULE_OK")
	quit(int(errors>0))
