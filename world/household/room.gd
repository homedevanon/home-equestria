extends Node3D
## Installed only on the close, furnished shell. Every transform is relative to its own
## building. Calls from the two hands and the desktop carry the same point of contact.
const SHARED:=preload("res://world/household/shared_control.gd")
const SURFACE := preload("res://world/household/surfaces.gd")
const MOVE := preload("res://world/household/motion.gd")
const LABELS := preload("res://world/household/labels.gd")
const AUDIO := preload("res://world/audio/interaction_sounds.gd")
const GLASS := preload("res://world/household/hourglass.gd")
const MUSIC := preload("res://world/household/instrument.gd")
const WASH := preload("res://world/household/washroom.gd")
const CUPBOARDS := preload("res://world/household/cupboards.gd")
const WORKSHOP := preload("res://world/household/workshop.gd")
const TELESCOPE := preload("res://world/items/telescope_view.gd")
const SHELVES := preload("res://world/books/shelf_books.gd")
const OPENINGS := ["door","window","shutter","stair_drawer"]
const FAUCETS := ["sink","basin","lens_sink","cistern","bath","shower"]
const NEVER_RESTORE := ["bath","shower","sink","basin","lens_sink","cistern","wc","pottery","wardrobe","telescope","hob"]
var art: Node3D
var ui: Node
var addr: String
var doc: Dictionary
var rows := {}
var items := {}
var parts := {}
var _shelves:Array[String]=[]
var _progressive:=false
var _steps:Array[Callable]=[]
var _case_slots:Array[Callable]=[]
var _next:=0
var state := {}
var instruments := {}
var timers := {}
var drawers := {}
var light_groups := {}
var flash := {}
var wash := WASH.new()
var clock: Node
var shape: StaticBody3D
var pages: Node
var water_time := {}
var running := {}
var _last_clock := -1
var _elapsed:=.0
var _notice := ""
var _note_until:=0
var _note_key:=""
var _eyes: Array[Node3D]=[]
var _lights: Array[Node3D]=[]

func setup(home: Node3D, site: String, saved: Dictionary, inventory: Node=null, progressive:=false) -> void:
	begin(home,site,saved,inventory,progressive)
	while not build():pass

## The same work for an approach on foot: begin() once, then build() until it says true. Each call makes one fitting,
## in the order setup() always had. Nobody finds the room in its groups before it is whole.
func begin(home: Node3D, site: String, saved: Dictionary, inventory: Node=null, progressive:=false) -> void:
	set_process(false)
	_progressive=progressive
	art=home
	addr=site
	state=saved
	ui=inventory
	clock=get_node_or_null("/root/TimeOfDay")
	doc=art.get_meta("home")
	shape=SURFACE.shell(self,doc)
	for spec:Dictionary in doc.features:
		if doc.id=="09" and spec.group=="Light_0_3":spec.vertical=true
		rows[spec.group]=spec
		_steps.append(_fit.bind(spec))
	for id:String in doc.pieces:_steps.append(_hang.bind(id))
	for id:String in rows:_steps.append(_finish.bind(id))

func build()->bool:
	# Each slot has its own pickup body, collision, binding and outline.
	# Yield to the existing room budget after a handful. A real doorway
	# or save restore drains the very same list immediately.
	if not _case_slots.is_empty():
		for i in mini(6,_case_slots.size()):
			var install:Callable=_case_slots.pop_back()
			install.call()
		return false
	if _next<_steps.size():
		_steps[_next].call()
		_next+=1
		return false
	_steps.clear()
	_next=0
	_sync_windows()
	clock_tick()
	add_to_group("furnished_spaces")
	add_to_group("fixed_controls")
	_update_activity()
	return true

## Everything is made, only the last call of build() is left.
func nearly()->bool:
	return _case_slots.is_empty() and _next>=_steps.size()

## Show a house that was built out of sight. Each book slot hears that, and every shelf would lay out its batch again.
func reveal()->void:
	var shelves:Array[Node]=[]
	for body:Node in items.values():
		for child:Node in body.get_children():
			if child.is_in_group("book_shelves") and not child.has_meta(&"stock_pending"):shelves.append(child)
	for shelf:Node in shelves:shelf.set_meta(&"stock_pending",true)
	art.show()
	for shelf:Node in shelves:shelf.remove_meta(&"stock_pending")

func _fit(spec:Dictionary)->void:
	var id:String=spec.group
	var control:=SHARED.new() if art.has_meta("venue") and SHARED.supports(spec) else null
	items[id]=SURFACE.connect_piece(self,spec,control)
	parts[id]=[]

# Each mobile child is authored in house space. Set its rest pose after parenting to the fitting.
func _hang(id:String)->void:
	var source:Dictionary=doc.pieces[id]
	var owner_id:String=source.get("parent",id)
	if not items.has(owner_id):return
	var m:=art.get_node_or_null(NodePath(id)) as MeshInstance3D
	if m!=null:
		var rule:=MOVE.connect_visual(items[owner_id],m,source)
		parts[owner_id].append(rule)

func _finish(id:String)->void:
	_install(id)
	CUPBOARDS.install(self,id)
	WORKSHOP.installed(self,id)
	if items[id] is SHARED:items[id].install(self,id)

func bind_inventory(inventory: Node) -> void:
	if ui == inventory: return
	ui = inventory
	for instrument: Node in instruments.values(): instrument.bind_inventory(inventory)
	for scope: Node in _eyes: scope.inventory = inventory

func _install(id:String) -> void:
	var o:Dictionary=rows[id]
	var body:StaticBody3D=items[id]
	var action:String=o.action
	if action in NEVER_RESTORE:state.erase(id)
	if action in OPENINGS:
		if active(id):MOVE.opening(body,o,true,false)
		if action=="window":
			for part:Dictionary in parts[id]:
				if part.kind=="pane":
					part.node.set_instance_shader_parameter("sash_axis",Vector2(cos(o.angle),-sin(o.angle)))
					_lights.append(part.node)
	elif action in ["lamp","pendant","lamp_table"]:
		if action=="pendant" and not light_groups.has(int(o.level)):light_groups[int(o.level)]=[]
		if action=="pendant":light_groups[int(o.level)].append(id)
		_switch_light(id,active(id),false)
	elif action=="clock":
		var glass:=GLASS.install(body,parts[id])
		if glass:timers[id]=glass
	elif action in ["piano","harp"]:
		var player:=MUSIC.new()
		player.name="Strings" if action=="harp" else "Upright"
		body.add_child(player)
		player.setup(body,action,parts[id],ui)
		instruments[id]=player
	elif action=="post_slot" and art.has_meta("venue"):
		preload("res://world/letters/courier/post_slot.gd").install(body,o.get("slot"))
	elif action=="telescope":
		var scope:=TELESCOPE.new()
		scope.name="OpticalView"
		var direction:=Vector3(.095,.362,-.927).normalized()
		scope.transform=Transform3D(Basis.looking_at(direction,Vector3.UP),Vector3(0,.839,0)-direction*.424)
		scope.inventory=ui
		body.add_child(scope)
		_eyes.append(scope)
	elif action in ["bookcase","book_bins"]:
		if _progressive:_shelves.append(id)
		else:_bind_books(id)
	elif action=="orrery" and active(id):running[id]=true
	elif action=="drape" and active(id):_curtain(id,true,false)
	elif action in ["fruit","herb"] and int(state.get(id,-1))==day():
		set_pickable(id,false)
	elif active(id): MOVE.parts(parts[id],true,false)
	if o.has("reading"):
		var stand:=Vector3(o.reading[0],o.reading[1],o.reading[2])
		SHELVES.stack(body,Transform3D(Basis(Vector3.UP,.075),stand),addr+":"+id+":desk",3,Vector3(.191,.041,.241))
	if action in ["book_bins","pot_shelf","blanket_chest"] or o.get("privacy",false):
		var latch:=SURFACE.body(self,"Latch_"+id,SURFACE.TOUCH,body.transform)
		latch.set_meta("fixture_id",id)
		if o.get("privacy",false):
			SURFACE.box(latch,Vector3(-float(o.width)*.337,1.135,float(o.depth)*.469),Vector3(.344,.96,.089))
		else:
			SURFACE.box(latch,Vector3(0,.196,float(o.depth)*.5),Vector3(float(o.width)*.866,.189,.121))
			if action=="pot_shelf" or action=="book_bins":
				SURFACE.box(latch,Vector3(-float(o.width)*.259,float(o.height)+.076,-.04),Vector3(.441*float(o.width),.192,.331))

func _bind_books(id:String)->void:
	var o:Dictionary=rows[id]
	var body:Node3D=items[id]
	var dy:=float(o.height)+.014
	var prefix:=addr+":"+id
	var pose:=Transform3D(Basis.IDENTITY,Vector3(-float(o.width)*.27,dy,.0))
	var size:=Vector3(.167,.042,.239)
	if o.has("shelf"):
		if not _progressive and not art.visible:
			SHELVES.plan_cabinet(body,o.shelf,prefix,_case_slots)
			_case_slots.append(SHELVES.stack.bind(body,pose,prefix,2,size))
			_case_slots.reverse()
			return
		SHELVES.cabinet(body,o.shelf,prefix)
	SHELVES.stack(body,pose,prefix,2,size)


func has_pending_books()->bool:
	return not _shelves.is_empty()


## Only the far approach opts into staged loading. Allocate complete
## cases in order, with stable keys. A close arrival needs every slot now.
func stock_pending(immediate:bool)->bool:
	if _shelves.is_empty():return false
	while not _shelves.is_empty():
		_bind_books(_shelves.pop_front())
		if not immediate:break
	return true


func day()->int:
	return int(clock.day) if is_instance_valid(clock) else 0

func active(id:String) -> bool:
	if rows[id].has("recital") and items[id] is SHARED:return is_instance_valid(items[id].concert)
	return bool(state.get(id,rows[id].action in ["lamp","pendant","lamp_table"]))

func _toggle(id:String)->bool:
	var next:=not active(id)
	state[id]=next
	return next

func prompt(id:String,point:Vector3,handle:="")->String:
	if not rows.has(id):return ""
	if has_meta("company_wash"):
		var wash_action: Node=get_meta("company_wash")
		if is_instance_valid(wash_action) and wash_action.accepts(items[id]):return wash_action.label(items[id])
	if rows[id].has("recital") and items[id] is SHARED:return items[id].title()
	if _note_key==id and Time.get_ticks_msec()<_note_until:return _notice
	var o:Dictionary=rows[id]
	if timers.has(id):return timers[id].prompt()
	if o.has("shelf"):return ""
	if o.has("reading") and items[id].to_local(point).x<-.102*float(o.width):return ""
	var pull:=CUPBOARDS.find(self,id,point,handle)
	if not pull.is_empty():return CUPBOARDS.prompt(self,pull)
	if o.action=="pot_shelf":return LABELS.text(o,WORKSHOP.DISPLAY.placed(self,id))
	if o.get("privacy",false):return "Draw back the curtain" if active(id) else "Close the curtain"
	if o.action in ["fruit","herb"] and int(state.get(id,-1))==day():return ""
	return LABELS.text(o,active(id))

func notice(id:String,message:String) -> void:
	_note_key=id
	_notice=message
	_note_until=Time.get_ticks_msec()+3050
	if is_instance_valid(ui) and is_instance_valid(ui.get("hotbar")):ui.hotbar.set_message(message)

func outline(id:String) -> Node:
	for part:Dictionary in parts.get(id,[]):
		if part.get("kind") not in ["motion","pane"]:return part.node
	for part:Dictionary in parts.get(id,[]):
		if part.node.visible:return part.node
	return null

func _opening(key:String)->bool:
	var o:Dictionary=rows[key]
	var on:=not active(key)
	var ids:=[key]
	if o.action=="door" and absf(o.side)==2.:
		var other:=key.left(-1)+str(1-int(o.leaf))
		if rows.has(other):ids.append(other)
	if not on:
		for k:String in ids:
			if not MOVE.safe_close(items[k],rows[k]):
				notice(key,"Give it a little more room.")
				return true
	for k:String in ids:
		state[k]=on
		MOVE.opening(items[k],rows[k],on,true)
	return true

func _curtain(key:String,on:bool,live:bool)->void:
	for k:String in rows:
		var o:Dictionary=rows[k]
		if o.action!="drape" or rows[key].level!=o.level or rows[key].index!=o.index:continue
		state[k]=on
		for m:Dictionary in parts[k]:
			var t:=MOVE.pose(m.rest,Vector3.ZERO,Vector3.UP,0.,Vector3(2.34 if on else 1.,1.,1.))
			MOVE.play(m.node,t,.399 if live else 0.)
	if live:AUDIO.play_at(items[key],"stow")

func _switch_light(key:String,on:bool,live:=true) -> void:
	var place:Node3D=items[key]
	var fixture:OmniLight3D=place.get_node_or_null("Bulb")
	if not fixture and DisplayServer.get_name()!="headless":
		fixture=OmniLight3D.new()
		fixture.name="Bulb"
		fixture.omni_range=3.68 if rows[key].action=="pendant" else 1.85
		fixture.position=Vector3(0,.997,.0) if rows[key].action=="lamp_table" else Vector3(0,-.193,.0)
		fixture.light_color=Color("ffcf91")
		fixture.light_energy=.99 if rows[key].action=="pendant" else .56
		fixture.set_meta("indoor_lamp_fade",true)
		fixture.distance_fade_enabled=true
		fixture.distance_fade_begin=5.7
		fixture.distance_fade_length=3.
		fixture.shadow_enabled=false
		place.add_child(fixture)
	if fixture:fixture.visible=on
	for m:Dictionary in parts[key]:
		m.node.set_instance_shader_parameter("lamps",1. if on else .0)
	if live:
		_sync_windows()
		AUDIO.play_at(place,"select")

func _sync_windows()->void:
	for level:int in light_groups:
		var lit:=false
		for id:String in light_groups[level]:
			if active(id):
				lit=true
				break
		for key:String in rows:
			var o:Dictionary=rows[key]
			if int(o.get("level",-1))==level and o.action in ["window","door"]:
				for p:Dictionary in parts[key]:p.node.set_instance_shader_parameter("lamps",1. if lit else 0.)

func _wash(key:String,kind:String)->bool:
	if items[key].has_meta("drinking"):return false
	var on:=not active(key)
	if kind in ["shower","bath"]:
		if on:
			if wash.session!="":_wash(wash.session,rows[wash.session].action)
			if not wash.start(key,items[key],ui,kind=="bath"):
				notice(key,"Step closer to the open side.")
				return true
		else:wash.stop()
	state[key]=on
	MOVE.parts(parts[key],on,true,"liquid")
	if kind=="bath":MOVE.parts(parts[key],on,true,"bathe")
	if kind=="bath" and not on:
		MOVE.water(items[key],true,"step")
	else:MOVE.water(items[key],on,kind)
	if on:
		water_time[key]=3.58 if kind=="bath" else 58.
	else:water_time.erase(key)
	_update_activity()
	return true

func set_pickable(key:String,on:bool)->void:
	var piece:StaticBody3D=items[key]
	piece.visible=on
	piece.collision_layer=SURFACE.TOUCH if on else 0

func _inventory(day_key:String,id:String,title:String,hide:=false)->bool:
	if not is_instance_valid(ui) or ui.get("inventory")==null:return false
	if int(state.get(day_key,-1))==day():
		notice(day_key,"Come back tomorrow.")
		return true
	var slot:=int(ui.inventory.grant(id,1))
	if slot<0:
		notice(day_key,"Make room in your case first.")
		return true
	state[day_key]=day()
	if hide:set_pickable(day_key,false)
	AUDIO.play_at(items[day_key],"stow")
	notice(day_key,title+" packed.")
	return true

func use_control(key:String,inventory:Node,side:String,point:Vector3,handle:="")->bool:
	if not rows.has(key) or not point.is_finite():return false
	if is_instance_valid(inventory):ui=inventory
	var o:Dictionary=rows[key]
	var action:String=o.action
	var body:StaticBody3D=items[key]
	var pieces:Array=parts[key]
	var drawer:=CUPBOARDS.find(self,key,point,handle)
	if not drawer.is_empty():
		CUPBOARDS.use(self,key,drawer)
		return true
	if action in OPENINGS:return _opening(key)
	if body is SHARED:return body.move_control(true)
	if has_meta("company_wash"):
		var wash_action: Node=get_meta("company_wash")
		if is_instance_valid(wash_action) and wash_action.accepts(body):return wash_action.use(body)
	if action in FAUCETS:return _wash(key,action)
	if o.get("privacy",false):
		MOVE.parts(pieces,_toggle(key),true,"private")
		AUDIO.play_at(body,"stow")
		return true
	match action:
		"drape":_curtain(key,not active(key),true)
		"lamp","pendant","lamp_table":_switch_light(key,_toggle(key))
		"clock":
			if timers.has(key) and not timers[key].turn():return true
			clock_tick()
			if clock:notice(key,clock.time_string())
			AUDIO.play_at(body,"select")
		"wc":
			if Time.get_ticks_msec()<int(flash.get(key,0)):return true
			flash[key]=Time.get_ticks_msec()+2770
			MOVE.parts(pieces,true,true,"lid")
			MOVE.flush(body,pieces)
			var timer:=body.create_tween()
			timer.tween_interval(2.52)
			timer.tween_callback(func()->void:MOVE.parts(pieces,false,true,"lid"))
		"towel":
			if wash.session!="":_wash(wash.session,rows[wash.session].action)
			AUDIO.play_at(body,"stow")
			notice(key,"Warm and dry.")
		"hearth","fridge","counter","loom","wardrobe":
			var on:=_toggle(key)
			MOVE.parts(pieces,on)
			AUDIO.play_at(body,"burner" if action=="hearth" else "cover")
			if action=="wardrobe" and on:
				preload("res://world/customization/thread/station.gd").request(ui,body,point,addr+"."+key)
		"pottery":
			return bool(load("res://world/pottery/kiln.gd").open(ui,body,true,"",pieces))
		"glaze":
			var kiln:Script=load("res://world/pottery/kiln.gd")
			var vessels:Array=kiln.options(ui)
			if vessels.is_empty():
				notice(key,"Throw your first vase on the wheel.")
				return true
			return bool(kiln.open(ui,body,false,vessels.front()))
		"hob","recipe_book","pantry","baking","sample":
			var heat_parts:=pieces
			var origin:=body
			if action!="pantry" and action!="hob":
				for k:String in rows:
					if rows[k].action=="hob" and int(rows[k].level)==int(o.level):
						heat_parts=parts[k]
						origin=items[k]
						break
			return bool(load("res://world/cooking/book.gd").open(ui,origin,heat_parts,action=="pantry"))
		"fruit":return _inventory(key,"food:orchard-pear" if o.crop=="Pears" else "food:apricot","Pear" if o.crop=="Pears" else "Apricot",true)
		"herb":return _inventory(key,"food:spices","Fresh herbs",true)
		"directory":
			if preload("res://world/cantertown/venues/directory.gd").open(ui,body):return true
			notice(key,"The map is unavailable.")
			return false
		"post_slot":
			notice(key,"Bring a finished letter and aim at the brass opening.")
			return true
		"letters":return _inventory(key,"goods:paper-cream","Writing paper")
		"harp","piano":return instruments[key].use(ui,side,point)
		"telescope":
			var view:=body.get_node("OpticalView")
			if view.looking():view.stop()
			elif is_instance_valid(ui) and ui.get("camera") and side=="desktop":view.start(ui.camera)
			else:notice(key,"Lean into the eyepiece.")
		"orrery":switch_orrery(key)
		_:return WORKSHOP.use_fitting(self,key,ui,side,point)
	return true

func switch_orrery(key:String)->void:
	if _toggle(key):running[key]=true
	else:running.erase(key)
	AUDIO.play_at(items[key],"select")
	_update_activity()


func clock_tick() -> void:
	if not clock:return
	var current:=int(clock.hours*60)
	if _last_clock==current:return
	_last_clock=current
	if parts.has("Breakfast_clock"):MOVE.clock(clock.hours,parts.Breakfast_clock)
	for id:String in rows:
		if rows[id].action in ["fruit","herb"] and int(state.get(id,-1))!=day():set_pickable(id,true)
		if rows[id].action in ["plant","trellis"] and state.has("water/"+id) and int(state["water/"+id])!=day():
			state.erase("water/"+id)
			WORKSHOP._grow(self,id,false)

func _update_activity()->void:
	set_process(not running.is_empty() or not water_time.is_empty() or not wash.session.is_empty())

func _process(delta:float)->void:
	for id:String in running:
		for part:Dictionary in parts[id]:
			if part.get("action")=="orbit":part.node.rotate_y(TAU*delta/float(part.cycle))
	for key:String in water_time.keys():
		water_time[key]-=delta
		if water_time[key]>.0:continue
		if rows[key].action=="bath":
			water_time.erase(key)
			MOVE.water(items[key],true,"soak")
			MOVE.parts(parts[key],false,true,"liquid")
		else:_wash(key,rows[key].action)
	if wash.finished():_wash(wash.session,rows[wash.session].action)
	_update_activity()

func busy()->bool:
	if not wash.session.is_empty():return true
	for activity in ["company_wheel","company_music","company_wash"]:
		if has_meta(activity): return true
	if is_instance_valid(ui) and ui.has_node("WorkSurface"):
		var source:Node=ui.get_node("WorkSurface").source
		if is_instance_valid(source) and is_ancestor_of(source):return true
	for instrument:Node in instruments.values():
		if instrument.music_mode:return true
	for scope:Node in _eyes:
		if scope.looking():return true
	for seat:Node in find_children("*","Node3D",true,false):
		if seat.has_meta("occupant") and is_instance_valid(seat.get_meta("occupant")):return true
	return false

func _exit_tree()->void:
	wash.stop()
	for key:String in rows:
		if rows[key].action in NEVER_RESTORE:state.erase(key)

