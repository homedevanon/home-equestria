extends Node
## A second desktop camera frames the real merchandise. The player's eyes,
## body, held objects and all VR cameras remain under their normal owners.
const SALE:=preload("res://world/shop/shop_purchase.gd")
const PAD:=preload("res://world/ui/market/order_pad.gd")
const FOCUS:=preload("res://world/ui/market/stock_focus.gd")
const OWNER:=preload("res://player/desktop_action_owner.gd")
const TYPING:=preload("res://autoload/typing_guard.gd")
const COIN:=preload("res://world/ui/currency.gd")
const RANGE:=3.15
const WORLD:=1
const MERCH:=1<<17
var bag: Node
var _view: Camera3D
var _eye: Camera3D
var _previous: Camera3D
var _hud: CanvasLayer
var _pad: Control
var _mouse:=Input.MOUSE_MODE_CAPTURED
var _home:=Vector3.ZERO
var _entry:=Vector3.INF
var _available:=false
var _near: Array[Node3D]=[]
var _scan_left:=0.
var _aim_left:=0.
var _sync_left:=0.
var _note_left:=0.
var _on_bell:=false
var _cabinet_face:=Vector3.ZERO
var _xr_ready:={}
var _xr_last:={}
var _focus:={}
var _frame_size:=Vector2.ZERO
var desk: Node3D
var candidate: Node3D
var active:=false

func setup(inventory: Node) -> void:
	bag=inventory
	_eye=bag.camera
	process_mode=Node.PROCESS_MODE_PAUSABLE
	set_process_input(false)
	if not bag._desktop:bag.set_meta("shop_pointer",self)

func _exit_tree() -> void:
	if active:cancel_desktop_activity()
	if is_instance_valid(bag) and bag.has_meta("shop_pointer") and bag.get_meta("shop_pointer")==self:
		bag.remove_meta("shop_pointer")
	for light in _focus.values():
		if is_instance_valid(light):light.clear()

func _light(side: String) -> Node3D:
	if not _focus.has(side):
		var fx:=FOCUS.new()
		add_child(fx)
		fx.setup(side!="desktop")
		_focus[side]=fx
	return _focus[side]

func _reset(side: String) -> void:
	if _focus.has(side):_focus[side].clear()

func _ready_pad() -> void:
	if _pad!=null:return
	_view=Camera3D.new()
	_view.name="OverTheCounter"
	_view.near=.034
	_view.far=75.
	_view.keep_aspect=Camera3D.KEEP_HEIGHT
	_view.cull_mask=_eye.cull_mask
	add_child(_view)
	_hud=CanvasLayer.new()
	_hud.layer=8
	add_child(_hud)
	_pad=PAD.new()
	_hud.add_child(_pad)
	_pad.setup()

func _clear_path(from: Vector3, to: Vector3, ignore: RID=RID()) -> bool:
	var ray:=PhysicsRayQueryParameters3D.create(from,to,WORLD)
	if ignore.is_valid():ray.exclude=[ignore]
	return _eye.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _ray_near(at: Vector3, forward: Vector3, point: Vector3) -> float:
	var v:=point-at
	var t:=forward.dot(v)
	if t<.02 or t>RANGE:return INF
	return v.distance_to(forward*t)

func _find_near() -> void:
	_near.clear()
	var at:=_eye.global_position
	for d: Node3D in get_tree().get_nodes_in_group("shop_counters"):
		if not d.is_visible_in_tree():continue
		var indoor_rack:bool=d.primary.begins_with("horseville:boutique:")
		if at.distance_squared_to(d.global_position)>(196. if indoor_rack else 37.):continue
		_near.append(d)

func _ticket(display: Node3D,key: String) -> Node3D:
	var n:Node3D=display._cards.get(key)
	if n is Label3D:return n.get_parent() as Node3D
	return n

func _find_counter() -> void:
	candidate=null
	_cabinet_face=Vector3.ZERO
	_on_bell=false
	if _near.is_empty() or not OWNER.available(bag):return
	var origin:=_eye.global_position
	var direction:=-_eye.global_basis.z
	var best:=.81
	var where:=Vector3.INF
	for d in _near:
		if not is_instance_valid(d) or not d.is_visible_in_tree():continue
		if is_instance_valid(d.bell):
			var b:Vector3=d.bell.global_position+Vector3.UP*.094
			if _ray_near(origin,direction,b)<.144 and _clear_path(origin,b):
				candidate=d
				_on_bell=true
				return
		for display: Node3D in d.displays:
			if not is_instance_valid(display):continue
			for key:String in display._cards:
				var tag:=_ticket(display,key)
				if not is_instance_valid(tag) or not tag.is_visible_in_tree():continue
				var spot:=tag.global_position+Vector3.UP*.071
				var score:=_ray_near(origin,direction,spot)
				if score<best and origin.distance_squared_to(spot)<RANGE*RANGE:
					best=score
					candidate=d
					where=spot
					_cabinet_face=tag.global_basis.z
	if candidate!=null and not _clear_path(origin,where):candidate=null

func hint() -> Array:
	if active or not _available or not is_instance_valid(candidate):return []
	if _on_bell:return [["LMB","","Ring for service"],["B","","Browse counter"]]
	return [["B","","Browse counter"]]

func _measure(display:Node3D,key:String) -> Dictionary:
	var id:=key.substr(key.find(":")+1)
	var body: RigidBody3D=display._items.get(key)
	var ticket:=_ticket(display,key)
	if not is_instance_valid(ticket) or not ticket.is_visible_in_tree():return {}
	if is_instance_valid(body):id=str(body.get_meta("item_id",id))
	var food:=SALE.FOOD.has(id)
	var info: Dictionary=SALE.FOOD.definition(id) if food else SALE.ITEMS.definition(id)
	var box:=AABB(ticket.global_position-Vector3(.1,0,.04),Vector3(.2,.05,.08))
	if is_instance_valid(body):box=body.global_transform*FOCUS.bounds(body)
	var owned:bool=is_instance_valid(body) and not food and display._owned.get(key,"")=="owned"
	return {"display":display,"key":key,"id":id,"ticket":ticket,"body":body,"area":box,
		"title":str(info.get("name",id)),"price":SALE.quote(display,body) if is_instance_valid(body) else 0,
		"sold":not is_instance_valid(body),"owned":owned,"wardrobe":SALE.ITEMS.wardrobe_only(id)}

func _rows() -> Array[Dictionary]:
	var result:Array[Dictionary]=[]
	var shelves:bool=desk.primary.begins_with("horseville:boutique:")
	for display: Node3D in desk.displays:
		if not is_instance_valid(display):continue
		for key: String in display._cards:
			var row:=_measure(display,key)
			if row.is_empty():continue
			# A department can span cabinets. Keep the cabinet the player aimed at,
			# including the sandals and the two accessories on the outfit shelves.
			if shelves:
				if _cabinet_face.is_zero_approx():_cabinet_face=row.ticket.global_basis.z
				if _cabinet_face.dot(row.ticket.global_basis.z)<.9:continue
			result.append(row)
	return result

func _sync() -> void:
	_sync_left=.22
	var clerk:String=desk.staff_name if desk.serving() else ""
	var redraw:bool=clerk!=_pad.clerk or _pad.balance!=bag.inventory.bits
	_pad.balance=bag.inventory.bits
	_pad.clerk=clerk
	var changed:=false
	for i in _pad.rows.size():
		var row:Dictionary=_pad.rows[i]
		if not is_instance_valid(row.display) or not is_instance_valid(row.ticket):
			cancel_desktop_activity()
			return
		var body: Variant=row.display._items.get(row.key)
		if not is_instance_valid(body):
			if not row.sold:
				row.sold=true
				changed=true
		elif body!=row.body or row.sold or row.owned!=bool(row.display.get("_owned") is Dictionary and row.display._owned.get(row.key,"")=="owned"):
			var update:=_measure(row.display,row.key)
			if update.is_empty():
				cancel_desktop_activity()
				return
			_pad.rows[i]=update
			changed=true
		else:
			var value:=SALE.quote(row.display,body)
			if row.price!=value:
				row.price=value
				changed=true
	if changed:_select(_pad.focus,true)
	elif redraw:_pad.queue_redraw()

func _frame() -> void:
	_frame_size=get_viewport().get_visible_rect().size
	if _frame_size.x<1. or _frame_size.y<1.:return
	var forward:Vector3=desk.global_basis.z
	forward.y=0.
	forward=forward.normalized()
	var shelves:bool=desk.primary.begins_with("horseville:boutique:")
	var tall:bool=desk.primary.ends_with(":furniture") or desk.primary.ends_with(":parlour")
	if shelves:
		forward=_pad.rows[0].ticket.global_basis.z
		forward.y=0.
		forward=forward.normalized()
	# Inclined displays have low cloth awnings. Keep the camera and the
	# full ray to the rear edge of the shelf under the front scallop.
	var pitch:=.25 if shelves else .47 if tall else .61
	if desk.primary.ends_with(":parlour"):pitch=.67
	elif desk.primary.ends_with(":goods"):pitch=1.02
	elif desk.primary.ends_with(":bakery"):pitch=.53
	var basis:=Basis.looking_at(-forward,Vector3.UP)*Basis(Vector3.RIGHT,-pitch)
	var turn:=basis.inverse()
	var area:=AABB()
	var first:=true
	for row: Dictionary in _pad.rows:
		for i in 8:
			var point:Vector3=turn*(row.area as AABB).get_endpoint(i)
			area=AABB(point,Vector3.ZERO) if first else area.expand(point)
			first=false
		area=area.expand(turn*(row.ticket.global_position+Vector3.UP*.035))
	if is_instance_valid(desk.bell):area=area.expand(turn*desk.bell.global_position)
	var aspect:=_frame_size.aspect()
	var fraction:=clampf(_pad._origin.x/_frame_size.x,.52,.88)
	var span:=maxf((area.size.y+.32)/.81,(area.size.x+.45)/(aspect*(fraction-.05)))
	_view.fov=58. if shelves or tall else 74.
	var distance:=.5*span/tan(deg_to_rad(_view.fov)*.5)
	var centre:Vector3=area.get_center()
	if not shelves and not tall and not desk.primary.ends_with(":goods"):
		var top:=float(desk.global_position.y)+1.075
		var limit:float=(top-centre.y*basis.y.y)/basis.z.y-area.end.z
		distance=minf(distance,maxf(.81,limit))
		_view.fov=rad_to_deg(2.*atan2(.5*span,distance))
	centre.z=area.end.z+distance
	centre.x+=(1.-fraction)*.5*span*aspect
	_view.global_transform=Transform3D(basis,basis*centre)

func open_counter(next:Node3D) -> bool:
	if not bag._desktop or active or not _available or not is_instance_valid(next):return false
	if not _eye.current or bag.player_body.get("controls_locked")==true or not OWNER.claim(bag,self):return false
	desk=next
	var offers:=_rows()
	if offers.is_empty():
		OWNER.release(bag,self)
		return false
	_ready_pad()
	_home=_eye.global_position
	_entry=bag.player_body.global_position
	_previous=_eye
	_mouse=Input.mouse_mode
	bag.player_body.controls_locked=true
	bag.hud_hidden=true
	bag.hotbar.set_hud_visible(false)
	_pad.rows=offers
	_pad.nameplate=desk.title
	_pad.page=0
	_pad.message=""
	_pad.hover=-1
	_pad.focus=-1
	_hud.show()
	_pad.fit()
	active=true
	_sync()
	_frame()
	_view.make_current()
	_reset("desktop")
	desk.ring(_home)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	set_process_input(true)
	return true

func cancel_desktop_activity() -> void:
	if not active:return
	active=false
	_reset("desktop")
	_hud.hide()
	_pad.rows.clear()
	if is_instance_valid(_previous) and _previous.is_inside_tree() and _view.current:
		_previous.make_current()
	if is_instance_valid(bag) and OWNER.current(bag)==self:
		OWNER.release(bag,self)
		if is_instance_valid(bag.player_body):bag.player_body.controls_locked=false
		bag.hud_hidden=false
		bag.hotbar.set_hud_visible(true)
		Input.mouse_mode=_mouse
	desk=null
	candidate=null
	_scan_left=0.
	_aim_left=0.
	set_process_input(false)

func _select(index: int,refresh:=false) -> void:
	if not refresh and index==_pad.focus:return
	_pad.focus=index
	_pad.queue_redraw()
	if index<0:
		_reset("desktop")
		return
	_pad.page=index/PAD.PAGE
	var row:Dictionary=_pad.rows[index]
	if row.sold or row.owned or not is_instance_valid(row.body):
		_reset("desktop")
	else:_light("desktop").offer(row.body)

func _move_page(turn:int) -> void:
	var p:=clampi(_pad.page+turn,0,ceili(float(_pad.rows.size())/PAD.PAGE)-1)
	if p!=_pad.page:_select(p*PAD.PAGE)

func _pick(pixel: Vector2) -> int:
	var key:int=_pad.command(pixel)
	if key!=-1:return key
	var origin:=_view.project_ray_origin(pixel)
	var normal:=_view.project_ray_normal(pixel)
	var best:=INF
	var chosen:=-1
	for i in _pad.rows.size():
		var row:Dictionary=_pad.rows[i]
		if not is_instance_valid(row.ticket):continue
		var bounds: AABB=row.area
		if _pad.focus==i and not row.sold:bounds.size.y+=.076
		var hit:Variant=bounds.grow(.027).intersects_ray(origin,normal)
		if hit!=null and origin.distance_squared_to(hit)<best:
			best=origin.distance_squared_to(hit)
			chosen=i
		var ticket:Node3D=row.ticket
		var local:=ticket.global_transform.affine_inverse()
		var test:Variant=AABB(Vector3(-.127,.0,-.05),Vector3(.254,.058,.1)).intersects_ray(local*origin,local.basis*normal)
		if test!=null and origin.distance_squared_to(ticket.global_position)<best:
			best=origin.distance_squared_to(ticket.global_position)
			chosen=i
	return chosen

func _point(pixel: Vector2) -> int:
	var hit:=_pick(pixel)
	if hit>=0:_select(hit)
	if _pad.hover!=hit:
		_pad.hover=hit
		_pad.queue_redraw()
	return hit

func _buy(index:int) -> void:
	if index<0 or index>=_pad.rows.size() or not active:return
	if not is_instance_valid(desk) or not _view.current or OWNER.current(bag)!=self:
		cancel_desktop_activity()
		return
	var row:Dictionary=_pad.rows[index]
	if row.owned or row.sold:return
	var complaint:=SALE.order(bag,"desktop",row)
	_pad.success=complaint.is_empty()
	if _pad.success:
		_reset("desktop")
		_pad.message=row.title+(" in your wardrobe" if row.wardrobe else " packed")
		if desk.serving():_pad.message=desk.staff_name+" packed "+row.title if not row.wardrobe else row.title+" fitted"
	else:_pad.message=complaint
	_note_left=2.3
	_pad.queue_redraw()
	_sync()

func _input(event:InputEvent) -> void:
	if TYPING.active() or get_tree().paused:return
	var key:Key=KEY_NONE
	if event is InputEventKey and event.pressed and not event.echo:
		key=event.physical_keycode if event.physical_keycode else event.keycode
	var left:bool=event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed
	if not active:
		if key!=KEY_B and not (left and _on_bell):return
		if _available and is_instance_valid(candidate):
			_find_counter()
			if (key==KEY_B or _on_bell) and open_counter(candidate):get_viewport().set_input_as_handled()
		return
	if key in [KEY_I,KEY_U,KEY_TAB,KEY_J]:
		cancel_desktop_activity()
		return
	if key in [KEY_B,KEY_ESCAPE]:
		cancel_desktop_activity()
	elif event is InputEventMouseMotion:_point(event.position)
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				var target:=_point(event.position)
				match target:
					-2:cancel_desktop_activity()
					-3:_move_page(-1)
					-4:_move_page(1)
					-5:_buy(_pad.focus)
					_:_buy(target)
			MOUSE_BUTTON_RIGHT:cancel_desktop_activity()
			MOUSE_BUTTON_WHEEL_DOWN:_move_page(1)
			MOUSE_BUTTON_WHEEL_UP:_move_page(-1)
	elif key in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:_buy(_pad.focus)
	elif key in [KEY_LEFT,KEY_UP,KEY_RIGHT,KEY_DOWN]:
		var step: int=-1 if key in [KEY_LEFT,KEY_UP] else 1
		_select(posmod(_pad.focus+step,_pad.rows.size()) if _pad.focus>=0 else 0)
	elif key in [KEY_PAGEDOWN,KEY_PAGEUP]:_move_page(1 if key==KEY_PAGEDOWN else -1)
	elif not event is InputEventMouse and not event is InputEventKey:return
	get_viewport().set_input_as_handled()

func tick(delta:float,available:bool,physical:Variant) -> void:
	_available=available and not bag.hud_hidden
	if active:
		if not is_instance_valid(desk) or not _view.current or not is_instance_valid(bag.player_body) or bag.player_body.global_position.distance_squared_to(_entry)>.64 or OWNER.current(bag)!=self:
			cancel_desktop_activity()
			return
		if _frame_size!=get_viewport().get_visible_rect().size:_frame()
		_note_left-=delta
		if _note_left<=0 and not _pad.message.is_empty():
			_pad.message=""
			_pad.queue_redraw()
		_sync_left-=delta
		if _sync_left<=0:_sync()
		if active and _focus.has("desktop"):_focus.desktop.tick(_view,delta)
		return
	if _scan_left>0:_scan_left-=delta
	elif _available:
		_scan_left=.37
		_find_near()
	if not _available or _near.is_empty():
		if is_processing_input():set_process_input(false)
		candidate=null
		for light in _focus.values():
			if light.visible:light.clear()
		return
	if bag._desktop:
		_aim_left-=delta
		if _aim_left<=0:
			_aim_left=.10
			_find_counter()
			set_process_input(is_instance_valid(candidate))
		if is_instance_valid(physical) and physical is RigidBody3D and is_instance_valid(physical.get_parent()) and physical.get_parent().has_meta("shop_counter") and (physical.is_in_group("shop_items") or physical.is_in_group("world_food")):
			_light("desktop").offer(physical)
		else:_reset("desktop")
	else:
		for side in _focus:
			if _xr_last.get(side,-1)!=Engine.get_physics_frames():
				_reset(side)
				_xr_ready.erase(side)
	for light in _focus.values():
		if light.visible:light.tick(_eye,delta)

## A free controller may point across the counter. A physical grip, a held
## tool or an open panel keeps priority. After tracking is lost, release first.
func point_xr(side:String,sample:Dictionary,pointer:Node3D,pressed:bool) -> bool:
	if bag._desktop or not _available or _near.is_empty() or bag.hand_busy(side) or bag.held.has(side) or bag._quick_open or bag.wrist.visible:return false
	if not sample.get("active",false) or float(sample.get("grip",0.))>.2:return false
	var aim: Transform3D=sample.get("aim",sample.get("pose",Transform3D.IDENTITY))
	if not aim.is_finite() or aim.basis.z.length_squared()<.7:return false
	if _eye.global_position.distance_squared_to(aim.origin)>2.25:return false
	var forward:=-aim.basis.z.normalized()
	var ray:=PhysicsRayQueryParameters3D.create(aim.origin,aim.origin+forward*RANGE,WORLD|MERCH)
	var hit:=_eye.get_world_3d().direct_space_state.intersect_ray(ray)
	var item:RigidBody3D=hit.get("collider") as RigidBody3D
	var entry:={}
	if is_instance_valid(item) and item.get_parent().has_meta("shop_counter"):
		var display:=item.get_parent() as Node3D
		var key:Variant=display._items.find_key(item)
		if key is String and SALE.available(display,key,item):
			entry=_measure(display,key)
	if entry.is_empty():
		# The whole tilted ticket is also a target, including under small
		# berries and quills. Never test past a wall or another item.
		var stop:float=aim.origin.distance_to(hit.position)+.069 if not hit.is_empty() else RANGE
		var tolerance:=.069
		for d in _near:
			if not is_instance_valid(d):continue
			if is_instance_valid(d.bell):
				var bell:Vector3=d.bell.global_position+Vector3.UP*.096
				if _ray_near(aim.origin,forward,bell)<.117 and aim.origin.distance_to(bell)<stop:
					pointer.aim(aim.origin,bell)
					if pressed:
						d.ring(_eye.global_position)
						bag._haptic(side)
						bag.hotbar.set_message(d.staff_name+" is serving" if d.serving() else "Point at an item and pull the trigger")
					return pressed
			for display:Node3D in d.displays:
				if not is_instance_valid(display):continue
				for key:String in display._items:
					var tag:=_ticket(display,key)
					if not is_instance_valid(tag) or not tag.is_visible_in_tree():continue
					var middle:=tag.global_position+tag.global_basis.y*.033
					var t:=_ray_near(aim.origin,forward,middle)
					if t>=tolerance or aim.origin.distance_to(middle)>stop:continue
					if not SALE.available(display,key,display._items[key]):continue
					entry=_measure(display,key)
					tolerance=t
					hit.position=middle
	if entry.is_empty():return false
	var other:="left" if side=="right" else "right"
	if _focus.has(other) and _focus[other].target==entry.body:
		if not pressed and _xr_last.get(other,-1)>=Engine.get_physics_frames()-1:return false
		_reset(other)
	var fx:=_light(side)
	var warm:bool=_xr_last.get(side,-1)>=Engine.get_physics_frames()-1 and fx.target==entry.body
	if not warm:_xr_ready.erase(side)
	_xr_last[side]=Engine.get_physics_frames()
	if float(sample.get("trigger",1.))<.3:_xr_ready[side]=entry.price
	fx.offer(entry.body,"%s   %s\nTrigger  ·  %s"%[entry.title,COIN.amount(entry.price),"Wardrobe" if entry.wardrobe else "Buy & pack"])
	pointer.aim(aim.origin,hit.position)
	if not pressed:return false
	if warm and _xr_ready.get(side,-1)==entry.price:
		_reset(side)
		var note:=SALE.order(bag,side,entry)
		bag.hotbar.set_message(entry.title+(" in wardrobe" if entry.wardrobe else " packed") if note.is_empty() else note,not note.is_empty())
	_xr_ready.erase(side)
	return true
