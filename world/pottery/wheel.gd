extends "res://world/pottery/wheel_art.gd"
signal dismiss
const STORE:=preload("res://world/pottery/vase_store.gd")
const PAINT:=preload("res://world/pottery/painting.gd")
const AUDIO:=preload("res://world/audio/interaction_sounds.gd")
var ui:Node
var spot:Node3D
var parts:Array
var last:=Vector2.INF
var ramp:=.0
var room_body:Node3D
var partners: RefCounted
var partner_id := ""
var clay := ""

func _paired()->bool:
	return partners!=null and not partner_id.is_empty() and not editing and not fired

func _changed_shape()->void:
	if _paired(): partners.keep_draft(self)

func _exchange()->void:
	if not _paired():return
	partner_shapes=not partner_shapes
	spinning=not partner_shapes
	status="Turn the wheel to help." if partner_shapes else "You shape the clay."
	held=""
	_set_tick()
	queue_redraw()

func mounted()->void:
	stage=STAGE.new()
	add_child(stage)
	from_wheel=original==""
	editing=not from_wheel
	variants=STORE.options(ui)
	if editing:decorate(original)
	else:
		values=CODE.SAMPLES[0].duplicate()
		_preview()
	spinning=false
	if partners!=null and from_wheel:partners.attached(self)
	_set_tick()
	AUDIO.play_at(spot,"cover")

func leaving()->void:
	if partners!=null:partners.detached(self)
	if editing:painting.release()
	if is_instance_valid(room_body): room_body.queue_free()
	for p:Dictionary in parts:
		if not is_instance_valid(p.node):continue
		if p.get("action")=="vase":p.node.show()
		if p.get("action")=="turn":p.node.transform=p.rest
	set_process(false)

func _preview()->void:
	stage.direct(values,angle)
	if not parts.is_empty() and not is_instance_valid(room_body):
		for p:Dictionary in parts:
			if p.get("action")!="vase":continue
			p.node.hide()
			room_body=STAGE.ITEM.new()
			spot.add_child(room_body)
			room_body.transform=p.rest
	if is_instance_valid(room_body):
		room_body.apply(values)
		room_body.rotation.y=angle
	queue_redraw()

func decorate(id:String)->void:
	original=id
	page=maxi(0,variants.find(id))
	editing=true
	painting=PAINT.new()
	painting.begin(id)
	values=CODE.shape(id)
	_preview()
	_upload()
	status="This painting is missing. The original will stay safe." if painting.missing else ""

func _upload()->void:
	stage.upload(painting.canvas)
	if is_instance_valid(room_body):room_body.finish(stage.face)
	queue_redraw()

func key(code:int)->void:
	match code:
		KEY_ESCAPE:request_exit()
		KEY_LEFT:activate("left")
		KEY_RIGHT:activate("right")
		KEY_SPACE:activate("spin")
		KEY_TAB:_exchange()
		KEY_Z:if editing:activate("undo")
		KEY_Y:if editing:activate("redo")
		KEY_UP,KEY_DOWN:
			if not editing and not fired:_change(selected,values[selected]+(.042 if code==KEY_UP else -.042))
		KEY_ENTER:activate("finish" if editing else ("paint" if fired else "fire"))

func request_exit()->void:
	if editing and painting.dirty:
		confirm="leave"
		held=""
		status="Leave this painting without saving?"
		spinning=false
		_set_tick()
		queue_redraw()
	else:dismiss.emit()

func _change(index:int,new_value:float)->void:
	if editing or fired or (_paired() and partner_shapes):return
	values[index]=clampf(new_value,0.,1.)
	selected=index
	changed_since=true
	status=""
	_preview()
	_changed_shape()

func _fire()->void:
	if fired or editing:return
	var id:=CODE.fresh(values)
	if _paired():
		var result:String=partners.fire_together(self,id)
		if result!="":
			status="No room in your case." if result=="no_space" else "Couldn't fire. Your clay is safe."
			queue_redraw()
			return
	elif ui.inventory.grant(id,1)<0:
		status="Make a little room in your case first."
		return
	AUDIO.play_at(spot,"stow")
	original=id
	values=CODE.shape(id)
	_preview()
	variants=[id]
	status=""
	fired=true
	spinning=false
	_set_tick()

func _save()->void:
	if not editing or confirm!="":return
	painting.release()
	if not STORE.finish(ui,original,painting.canvas):
		status="Couldn’t save the glaze. Your vase is still safe."
		return
	if is_instance_valid(ui.get("hotbar")):ui.hotbar.set_message("Vase painted.")
	AUDIO.play_at(spot,"stow")
	dismiss.emit()

func _request(action:String)->void:
	if painting.dirty or (action=="unpaint" and CODE.glaze(original)!=""):
		confirm=action
		status="Rinse this design away?" if action=="unpaint" else "Discard unsaved changes?"
		spinning=false
		_set_tick()
	else:_accept(action)

func _accept(action:String)->void:
	confirm=""
	status=""
	match action:
		"leave":dismiss.emit()
		"prev","next":
			var index:=posmod(page+(1 if action=="next" else -1),variants.size())
			decorate(variants[index])
		"unpaint":
			painting.session.clear_canvas()
			painting.canvas=painting.session.canvas.get_image()
			painting.dirty=true
			_upload()

func activate(action:String)->void:
	if action=="leave":request_exit();return
	if _paired():
		if action=="swap":_exchange();return
		if partner_shapes and (action=="reset" or action.begins_with("t") or action.begins_with("c")):return
		if not partner_shapes and action in ["spin","left","right"]:return
	if confirm!="":
		if action=="remain":
			status=""
			confirm=""
		elif action=="discard":_accept(confirm)
		queue_redraw()
		return
	status=""
	if action in ["left","right"]:
		_turn(-PI/8. if action=="left" else PI/8.)
	elif action=="spin":
		spinning=not spinning
		_set_tick()
	elif action=="fire":_fire()
	elif action=="paint" and fired:decorate(original)
	elif action=="more" and fired:
		partner_id=""
		partner_name=""
		partners=null
		fired=false
		original=""
		changed_since=true
	elif action=="finish":_save()
	elif editing:
		painting.release()
		if action in ["undo","redo"]:
			if painting.history(action=="redo"):_upload()
		elif action=="blend":mixing=not mixing
		elif action in ["prev","next","unpaint"]:_request(action)
		elif action.begins_with("tool"):painting.tool=painting.TOOLS[action.right(1).to_int()]
		elif action.begins_with("well"):painting.dip(action.right(1).to_int(),mixing)
		elif action.begins_with("w"):painting.weight(action.right(1).to_int()+1)
	elif not fired:
		if action.begins_with("t") or action=="reset":
			if action!="reset":template=action.right(1).to_int()
			values=CODE.SAMPLES[template].duplicate()
			changed_since=false
			_preview()
			_changed_shape()
		elif action.begins_with("c"):
			values[5]=action.right(1).to_int()
			changed_since=true
			_preview()
			_changed_shape()
	queue_redraw()

func _set_tick()->void:
	set_process(spinning or absf(ramp)>.01)

func animating()->bool:
	return is_processing() or stage.drawn>0

func _turn(delta:float)->void:
	angle=wrapf(angle+delta,-PI,PI)
	stage.vase.rotation.y=angle
	if is_instance_valid(room_body):room_body.rotation.y=angle
	for p:Dictionary in parts:
		if p.get("action")=="turn" and is_instance_valid(p.node):p.node.transform=Transform3D(Basis(Vector3.UP,angle)*p.rest.basis,p.rest.origin)
	stage.changed()
	queue_redraw()

func _process(delta:float)->void:
	ramp=move_toward(ramp,1.71 if spinning else .0,delta*9.2)
	_turn(ramp*delta)
	if _paired() and partner_shapes and spinning:partners.shape_together(self,delta)
	if editing and last.is_finite() and confirm=="":_touch(last)
	_set_tick()

func _pick(p:Vector2)->String:
	for k:String in hit:
		if hit[k].has_point(p):return k
	return ""

func _touch(p:Vector2)->void:
	var contact:Dictionary=stage.point(p)
	stage.stylus(painting.tool,contact,painting.colour())
	if held=="canvas" and not contact.is_empty():
		if painting.stroke(contact.uv):_upload()
	else:painting.release()

func _drag(p:Vector2)->void:
	if confirm!="":return
	if not editing and held.begins_with("s") and held.length()==2:
		var i:=held.right(1).to_int()
		_change(i,(p.x-822.)/276.)
	elif held=="rotate" or (held=="canvas" and not editing):
		if last.is_finite() and not (_paired() and not partner_shapes):_turn((p.x-last.x)*.016)
	elif editing:_touch(p)

func _gui_input(event:InputEvent)->void:
	if event is InputEventMouseMotion:
		hover=_pick(event.position)
		mouse_default_cursor_shape=CURSOR_POINTING_HAND if hover!="" else CURSOR_ARROW
		_drag(event.position)
		last=event.position
		queue_redraw()
	if not event is InputEventMouseButton:return
	accept_event()
	var p:Vector2=event.position
	var h:=_pick(p)
	last=p
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if _paired() and not partner_shapes:return
		_turn(.169 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -.169)
	elif event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			held=h
			_drag(p)
		else:
			if editing:painting.release()
			var from:=held
			held=""
			if h==from and h!="" and h!="canvas" and not (h.length()==2 and h.begins_with("s")):activate(h)
	queue_redraw()

