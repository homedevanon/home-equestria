extends CanvasLayer
## Create a Figment!, opened from the round menu wherever the player is. "Make it!" keeps the drawing,
## makes the thing and puts it in the hand. The town goes on meanwhile and the player stands still.
## On the desktop it fills the window. In a headset it hangs in front of him like the other menus: the
## right hand points, the trigger draws, and a keyboard lies under the page while a line is written.
const MENU:=preload("res://world/figments/draw_menu.gd")
const SHELF:=preload("res://world/figments/shelf.gd")
const PANEL:=preload("res://world/ui/spatial_menu_panel.gd")
const POINTER:=preload("res://world/ui/controller_pointer.gd")
const KEYBOARD:=preload("res://world/ui/panel_keyboard.gd")
const LAYER:=112
const PAGE:=Vector2i(928,596)
const KEYS:=264
## Sounds are never part of the game. A folder with the player's own files can lie here.
const OWN_SOUNDS:="user://figments/sounds"
## Set by a private preview only: where the AI's address and the sounds are.
static var ai_from:=""
static var sounds:=""
signal made(item_id:String)
var game:Node
var ui:Node
var menu:Control
var panel:PANEL
var pointer:Node3D
var keyboard:Control
var _armed:=false
var _locked:=false
var _mouse:=Input.MOUSE_MODE_CAPTURED
var _physics:=true
var _clips:={}
var _levels:={}
var _voice:AudioStreamPlayer

## Controlled by Settings → Mods → Bundled Mods → Figments.
static func enabled()->bool:return SHELF.behaviour!=null

static func open(game_:Node)->Node:
	if not enabled():return null
	var old:=game_.get_node_or_null("FigmentStudio")
	if old!=null:return old
	return (load("res://world/figments/studio.gd") as GDScript).new().begin(game_)

func begin(game_:Node)->Node:
	game=game_
	ui=game.get("inventory")
	if not is_instance_valid(ui) or (ui._desktop and not ui._release_desktop_activity()):
		# A player build has no bare free(): with it this script and the round menu do not compile there.
		queue_free()
		return null
	name="FigmentStudio"
	layer=LAYER
	game.add_child(self)
	return self

func _flat()->bool:return ui._desktop
func _hand()->Dictionary:return ui.hand_sample("right")

func _ready()->void:
	add_to_group("figment_studio")
	var config:=preload("res://world/ai/ai_config.gd")
	var from:RefCounted=config.load_config([ai_from]) if not ai_from.is_empty() else config.load_config()
	var folder:=sounds
	if folder.is_empty() and DirAccess.dir_exists_absolute(OWN_SOUNDS):folder=OWN_SOUNDS
	menu=MENU.make(from.section("llm") if from!=null else {},"user://figments/page.json",folder)
	if folder==OWN_SOUNDS:_bring_sounds()
	if _flat():add_child(menu)
	else:_hang()
	menu.closed.connect(close)
	menu.make_it.connect(_make)
	menu.offer()
	var body:Node=ui.player_body
	_locked=body.controls_locked
	body.controls_locked=true
	if _flat():
		_mouse=Input.mouse_mode
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	set_process(not _flat())

func _hang()->void:
	panel=PANEL.new()
	add_child(panel)
	panel.resize(PAGE+Vector2i(0,KEYS))
	panel.display.texture_filter=BaseMaterial3D.TEXTURE_FILTER_NEAREST
	panel.content.theme=preload("res://world/ui/menu_style.gd").theme()
	panel.content.add_child(menu)
	menu.set_anchors_preset(Control.PRESET_TOP_LEFT)
	menu.position=Vector2.ZERO
	menu.size=PAGE
	keyboard=KEYBOARD.new()
	keyboard.setup(panel,PAGE.x-28.,20)
	keyboard.set_provider_mode(false)
	keyboard.position=Vector2(14,PAGE.y+6)
	panel.content.add_child(keyboard)
	keyboard.hide()
	pointer=POINTER.new()
	add_child(pointer)
	_physics=ui.is_physics_processing()
	ui._claim("right",true)
	ui._claim("left",true)
	ui.set_physics_process(false)
	var eye:Transform3D=ui.camera.global_transform
	panel.global_position=eye.origin-eye.basis.z*1.25-Vector3.UP*.08
	panel.look_at(eye.origin,Vector3.UP,true)

func _process(_delta:float)->void:
	if panel==null:return
	panel.refresh() # the crayon lines are redrawn all the time
	keyboard.visible=menu.stage.gui_get_focus_owner() is LineEdit
	var sample:=_hand()
	var pose:Transform3D=sample.get("aim",Transform3D.IDENTITY)
	if not sample.get("active",false) or not pose.is_finite():
		_armed=false
		panel.press(false)
		pointer.hide()
		return
	var down:bool=float(sample.get("trigger",0.))>.6
	if not down:_armed=true
	var pixel:Vector2=panel.ray_to_pixel(pose.origin,-pose.basis.z)
	if pixel.x>=0.:panel.point_at(pixel)
	panel.press(down and _armed and pixel.x>=0.)
	pointer.aim(pose.origin,panel.pixel_to_world(pixel) if pixel.x>=0. else pose.origin-pose.basis.z*2.)

## With a headset on, a real keyboard still writes on the page and closes it.
func _input(event:InputEvent)->void:
	if panel==null or not event is InputEventKey:return
	panel.send_key(event)
	get_viewport().set_input_as_handled()

func close()->void:
	if is_queued_for_deletion():return
	if is_instance_valid(menu) and menu.artist!=null and menu.artist.waiting():menu.artist.stop()
	if is_instance_valid(ui):
		if is_instance_valid(ui.player_body):ui.player_body.controls_locked=_locked
		if panel!=null:
			panel.press(false)
			ui._claim("right",false)
			ui._claim("left",false)
			ui.set_physics_process(_physics)
	if panel==null:Input.mouse_mode=_mouse
	queue_free()

## The files as they are, one at a time, as quiet as levels.json beside them says.
func _bring_sounds()->void:
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(OWN_SOUNDS.path_join("levels.json"))) if FileAccess.file_exists(OWN_SOUNDS.path_join("levels.json")) else {}
	if raw is Dictionary:_levels=raw
	_voice=AudioStreamPlayer.new()
	_voice.bus="SFX"
	add_child(_voice)
	menu.noises.played.connect(_sound)

func _sound(file:String)->void:
	if not _clips.has(file):
		var at:=OWN_SOUNDS.path_join(file)
		_clips[file]=AudioStreamWAV.load_from_file(at+".wav") if FileAccess.file_exists(at+".wav") else AudioStreamOggVorbis.load_from_file(at+".ogg")
	if _clips[file]==null:return
	var level:Dictionary=_levels.get(file,{})
	_voice.stream=_clips[file]
	_voice.volume_db=linear_to_db(clampf(float(level.get("gain",.12)),0.,1.))
	_voice.play(maxf(0.,float(level.get("from",0.))))

func _make()->void:
	if not enabled() or is_queued_for_deletion():return
	var id:=SHELF.put(menu.pages[0],menu.pages[1])
	if id.is_empty():
		menu.say("It could not be kept. Try again?")
		return
	# Touched up: the one that is out in the world already changes where it is.
	var out:=false
	for body:Node in ui.held.values()+ui.loose.values():
		if is_instance_valid(body) and body.get_meta("item_id","")==id:
			out=true
			for part:Node in body.get_children():
				if part.has_method("refresh"):part.refresh()
	if not out:
		var at:=-1
		for i:int in ui.inventory.slots.size():
			if ui.inventory.slots[i].get("id","")==id:at=i
		if at<0:at=ui.inventory.grant(id)
		if at<0:
			menu.say("Your briefcase is full. Make some room first.")
			return
		var side:="desktop" if _flat() else "right"
		if panel!=null:
			ui._claim("right",false)
			ui._claim("left",false)
		if not ui._select_slot(side,at,ui.camera.global_transform) and ui.hotbar!=null:ui.hotbar.set_message("It is in your briefcase.")
	ui.inventory.changed.emit()
	made.emit(id)
	close()
