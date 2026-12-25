extends "res://world/cooking/book_art.gd"
## A wall chart and desk in the same town. Draw from surveyed landings.
## A pin only selects the normal map marker. No player motion or camera reset.
signal dismiss
const SURFACE:=preload("res://world/household/work_surface.gd")
const PLACES:=preload("res://world/ui/named_map_places.gd")
const NAMES:=preload("res://world/names/names.gd")
const NAVY:=Color("143550")
const WATER:=Color("285670")
const BRASS:=Color("f8c978")
const PER_PAGE:=8
const CHART:=Rect2(76,148,533,458)
var places:Array=[]
var atlas:Control
var directory:Node3D
var guest:Node
var index:=0
var zones:Dictionary={}
var coords:Array[Vector2]=[]
var hold:=""
var hover:=""
var note:=""
var scale_m:=1.
var middle:=Vector2.ZERO


static func open(ui:Node,spot:Node3D)->bool:
	if not is_instance_valid(ui) or not ui.is_inside_tree() or not is_instance_valid(spot):return false
	var world:Node=ui.get_parent().get("world_map")
	if not is_instance_valid(world) or not is_instance_valid(world.get("map")):return false
	var view:Control=world.map
	if not view.has_method("select_marker") or not view.has_method("update_ponies"):return false
	var rows:=PLACES.civic(spot)
	if rows.is_empty():return false
	var seen:={}
	for row:Dictionary in rows:
		if seen.has(row.id):return false
		seen[row.id]=true
	var card:Control=load("res://world/cantertown/venues/directory.gd").new()
	card.prepare(view,spot,ui,rows)
	return SURFACE.present(ui,spot,card)!=null


func prepare(view:Control,spot:Node3D,ui:Node,rows:Array)->void:
	atlas=view
	directory=spot
	guest=ui
	places=rows
	var bounds:=Rect2(_origin(),Vector2.ZERO)
	for row:Dictionary in places:
		row.label=NAMES.rename_text(row.name)
		bounds=bounds.expand(row.position)
	places.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.label.naturalnocasecmp_to(b.label)<0)
	middle=bounds.get_center()
	scale_m=minf((CHART.size.x-56.)/maxf(bounds.size.x,20.),(CHART.size.y-52.)/maxf(bounds.size.y,20.))
	for i:int in places.size():
		var row:Dictionary=places[i]
		if row.id==atlas.selected_id:index=i
		coords.append(_project(row.position))


func _origin()->Vector2:
	var pos:=directory.global_position
	return Vector2(pos.x,pos.z)


func _project(p:Vector2)->Vector2:
	return CHART.get_center()+(p-middle)*scale_m


func _commit()->void:
	if not is_instance_valid(directory) or directory.is_queued_for_deletion() or not is_instance_valid(guest) or not is_instance_valid(atlas):return
	var choice:Dictionary=places[index]
	var live:=PLACES.civic(directory).filter(func(row:Dictionary)->bool:return row.id==choice.id)
	if live.size()!=1 or not live[0].landing.is_equal_approx(choice.landing):
		note="Address changed. Reopen the directory."
		queue_redraw()
		return
	atlas.update_ponies(guest.camera,true)
	var current:Array=atlas.markers.filter(func(row:Dictionary)->bool:return row.id==choice.id)
	if current.size()!=1 or current[0].get("landing")!=choice.landing:
		note="That marker is unavailable."
		queue_redraw()
		return
	atlas.select_marker(choice.id)
	if atlas.selected_id==choice.id:
		if is_instance_valid(guest.get("hotbar")):guest.hotbar.set_message("Marked on your map · "+choice.label)
		dismiss.emit()


func request_exit()->void:dismiss.emit()


func _choose(n:int)->void:
	index=posmod(n,places.size())
	note=""
	queue_redraw()


func _page(step:int)->void:
	var total:=ceili(float(places.size())/PER_PAGE)
	var target:=posmod(floori(float(index)/PER_PAGE)+step,total)
	_choose(mini(target*PER_PAGE+index%PER_PAGE,places.size()-1))


func key(code:int)->void:
	match code:
		KEY_ESCAPE:request_exit()
		KEY_UP:_choose(index-1)
		KEY_DOWN:_choose(index+1)
		KEY_PAGEUP,KEY_LEFT:_page(-1)
		KEY_PAGEDOWN,KEY_RIGHT:_page(1)
		KEY_ENTER,KEY_KP_ENTER:_commit()


func _which(p:Vector2)->String:
	for tag:String in zones:
		if zones[tag].has_point(p):return tag
	if not CHART.has_point(p):return ""
	var best:=18.
	var closest:=""
	for i:int in coords.size():
		var gap:=p.distance_to(coords[i])
		if gap<best:
			closest=str(i)
			best=gap
	return closest


func _gui_input(event:InputEvent)->void:
	if event is InputEventMouseMotion:
		var over:=_which(event.position)
		if hover!=over:
			hover=over
			mouse_default_cursor_shape=CURSOR_POINTING_HAND if over!="" else CURSOR_ARROW
			queue_redraw()
		return
	if not event is InputEventMouseButton:return
	accept_event()
	if event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
		if event.pressed:_choose(index+(1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1))
		return
	if event.button_index!=MOUSE_BUTTON_LEFT:return
	var tag:=_which(event.position)
	if event.pressed:
		hold=tag
		return
	var fire:=tag!="" and tag==hold
	hold=""
	if not fire:return
	match tag:
		"close":request_exit()
		"pin":_commit()
		"next":_page(1)
		"prev":_page(-1)
		_:if tag.is_valid_int():_choose(tag.to_int())


func _button(tag:String,r:Rect2,text:String,major:=false)->void:
	zones[tag]=r
	_box(r,WATER if hover==tag else NAVY if major else IVORY,12,WATER,2)
	_center(text,r.get_center().x,r.get_center().y+8,r.size.x-14,23,STRONG,IVORY if hover==tag or major else NAVY)


func _draw()->void:
	if places.is_empty() or not is_instance_valid(directory):return
	zones.clear()
	_book()
	_center("Crown Watch",343,97,495,39,HEAD,NAVY)
	_center("The city from above",343,129,492,22,ITALIC,SUB)
	_box(CHART,NAVY,24,HONEY,3)
	var origin:=_project(_origin())
	for i:int in range(1,9):
		var fraction:=i*.111111
		draw_line(Vector2(CHART.position.x+16,CHART.position.y+CHART.size.y*fraction),Vector2(CHART.end.x-16,CHART.position.y+CHART.size.y*fraction),WATER,1.)
		draw_line(Vector2(CHART.position.x+CHART.size.x*fraction,CHART.position.y+14),Vector2(CHART.position.x+CHART.size.x*fraction,CHART.end.y-14),WATER,1.)
	var compass:=CHART.position+Vector2(39,55)
	_star(compass,16,BRASS)
	_center("N",compass.x,compass.y-20,30,19,STRONG,IVORY)
	for i:int in coords.size():
		_circle(coords[i],9.,NAVY)
		_circle(coords[i],6.,BRASS if hover==str(i) else Color("a1dcd6") if places[i].kind=="shop" else IVORY)
	var dest:=coords[index]
	if dest.distance_to(origin)>1.:draw_dashed_line(origin,dest,BRASS,2.8,7.,true,true)
	_star(origin,19.,BRASS)
	_circle(dest,8.,BRASS)
	draw_arc(dest,14.,.0,TAU,32,IVORY,3.,true)
	_star(Vector2(199,644),14.,HONEY)
	_word("You",Vector2(221,651),69,23,STRONG,NAVY)
	_circle(Vector2(327,644),7.,HONEY)
	draw_arc(Vector2(327,644),12.,.0,TAU,24,NAVY,2.,true)
	_word("Destination",Vector2(348,651),160,23,STRONG,NAVY)
	var row:Dictionary=places[index]
	var delta:Vector3=row.landing-directory.global_position
	var direction:=PLACES.bearing(Vector2(delta.x,delta.z))
	var rise:=roundi(delta.y)
	var slope:="same level" if absi(rise)<2 else "%d m %s"%[absi(rise),"higher" if rise>0 else "lower"]
	_center("%d m %s in a straight line · %s"%[roundi(Vector2(delta.x,delta.z).length()),direction,slope],343,685,504,21,BODY,SUB)
	_word("Public places",Vector2(689,104),352,35,HEAD,NAVY)
	_button("close",Rect2(1071,64,118,50),"Close")
	var page:=floori(float(index)/PER_PAGE)
	for i:int in range(page*PER_PAGE,mini((page+1)*PER_PAGE,places.size())):
		var label:String=places[i].label
		var area:=Rect2(684,135+49*(i%PER_PAGE),511,46)
		zones[str(i)]=area
		var chosen:=i==index
		if chosen or hover==str(i):_box(area,NAVY if chosen else Color("f6dfb9"),10)
		if chosen:_star(Vector2(705,area.position.y+24),11,BRASS)
		else:_circle(Vector2(705,area.position.y+24),4.,SUB)
		_word(label,Vector2(729,area.position.y+31),449,25,STRONG if chosen else BODY,IVORY if chosen else NAVY)
	_button("prev",Rect2(687,535,138,49),"Previous")
	_center("%d of %d"%[page+1,ceili(float(places.size())/PER_PAGE)],934,567,169,21,BODY,SUB)
	_button("next",Rect2(1049,535,140,49),"Next")
	_button("pin",Rect2(687,601,502,57),"Mark "+str(row.label)+" on my map",true)
	_center(note if note!="" else ("Arrows to browse · Enter to mark" if guest._desktop else "Point at a name and squeeze the trigger"),937,688,511,19,BODY,SUB if note=="" else BERRY)
