extends "res://world/cooking/book_art.gd"
## One spread of illustrated recipes and a service page. Native game photographs,
## ingredient quantities and stock hints are identical for both input devices.
signal dismiss
signal cooked(id:String)
const RECIPES:=preload("res://world/cooking/cooking_recipes.gd")
const STORE:=preload("res://world/inventory/exchange.gd")
const PANTRY:=preload("res://world/cooking/pantry.gd")
const FOOD:=preload("res://world/food/food_catalog.gd")
const PANEL:=preload("res://world/household/work_surface.gd")
const AUDIO:=preload("res://world/audio/interaction_sounds.gd")
const MOTION:=preload("res://world/household/motion.gd")
const PAGES:=["Breakfast","All day"]
const TINT:={"pace":Color("157665"),"wings":Color("595286"),"charm":Color("a24257")}
const WASH:={"pace":Color("d7ecdc"),"wings":Color("e1def5"),"charm":Color("f7dcd3")}
var ui:Node
var stove:Node3D
var metal:Array=[]
var selected:=0
var tab:=0
var chosen:Dictionary
var hit:={}
var hover:=""
var down:=""
var staged:=false
var pantry_only:=false
var prices:Array[Dictionary]=[]
var tallies:={}
var balance:=0
var total_missing:=0
var pinned:=""
var progress:=0.
var stirring:=false
var finished:=false
var tip:=""
var message:=""
var cooking_sound:=0

static func open(ui0:Node,origin:Node3D,pieces:Array=[],check_only:=false)->bool:
	if not is_instance_valid(ui0) or not origin or not origin.is_inside_tree():return false
	if ui0.has_node("WorkSurface"):return false
	var page:=load("res://world/cooking/book.gd").new() as Control
	page.set("ui",ui0)
	page.set("stove",origin)
	page.set("metal",pieces)
	page.set("pantry_only",check_only)
	return PANEL.present(ui0,origin,page)!=null

func mounted()->void:
	size=Vector2(1280,800)
	pinned=PANTRY.pinned(ui)
	var index:=0
	if not pinned.is_empty():
		for i in RECIPES.BOOK.size():
			if RECIPES.RECIPES[RECIPES.BOOK[i]].id==pinned:index=i
	select(index)
	ui.inventory.changed.connect(refresh)
	mouse_exited.connect(func()->void:hover="";down="";queue_redraw())
	set_process(false)
	AUDIO.play_at(stove,"page")

func leaving()->void:
	if is_instance_valid(ui) and ui.inventory.changed.is_connected(refresh):ui.inventory.changed.disconnect(refresh)
	_heat(false)
	set_process(false)
	stirring=false

func animating()->bool:return stirring

func photo_slug(id:String)->String:return FOOD.slug(id)

func refresh()->void:
	if not is_instance_valid(ui):return
	tallies.clear()
	for i in RECIPES.BOOK.size():
		var r:Dictionary=RECIPES.RECIPES[RECIPES.BOOK[i]]
		var missing:=0
		var amounts:={}
		for item:String in r.inputs:amounts[item]=int(amounts.get(item,0))+1
		for item:String in amounts:missing+=maxi(0,int(amounts[item])-STORE.have(ui.inventory,item))
		tallies[i]=missing
	prices=PANTRY.count(ui,chosen)
	balance=0
	total_missing=0
	for part:Dictionary in prices:
		balance+=int(part.cost)
		total_missing+=int(part.left)
	pinned=PANTRY.pinned(ui)
	queue_redraw()

func select(index:int)->void:
	if stirring:return
	selected=posmod(index,RECIPES.BOOK.size())
	tab=floori(selected/6.)
	finished=false
	progress=.0
	message=""
	chosen=RECIPES.RECIPES[RECIPES.BOOK[selected]]
	tip=chosen.tip
	refresh()

func _region(k:String,r:Rect2)->Color:
	hit[k]=r
	return Color(.86,.46,.24,.19) if k==down else (Color(1.,.83,.53,.326) if k==hover else Color.TRANSPARENT)

func _title()->void:
	_apple(Vector2(112,95),22.,Color("cc5257"))
	_word("The Little Kitchen",Vector2(153,110),395,39,HEAD,INK)
	_branch(Vector2(539,119),.68,1.)
	_posy(Vector2(535,102),9.,Color("eca862"))
	_star(Vector2(559,78),6.,HONEY)
	for j in 2:
		var rect:=Rect2(88+256*j,142,246,48)
		var tint0:=_region("page"+str(j),rect)
		var mark:=tab==j
		if mark:
			_box(Rect2(rect.position+Vector2(0,3),rect.size),Color("15554b"),21)
			_box(rect,HERB,21)
			draw_dashed_line(rect.position+Vector2(22,41),rect.position+Vector2(rect.size.x-22,41),Color("95c5a0"),1.,5.)
		else:_box(rect,Color("f4dfbd"),21,Color("e1c398"),1)
		_box(rect,tint0,21)
		_center(PAGES[j],rect.get_center().x,173,209,22,STRONG,IVORY if mark else SUB)

func _card(i:int)->void:
	var r:Dictionary=RECIPES.RECIPES[RECIPES.BOOK[i]]
	var j:=i%6
	var x:=86+(j%3)*177
	var y:=213+floori(j/3.)*189
	var rect:=Rect2(x,y,165,174)
	var active:=selected==i
	var shade:=_region(str(i),rect)
	_box(Rect2(rect.position+Vector2(0,5),rect.size),Color("b5785136"),20)
	_box(rect,IVORY if not active else Color("ffedcc"),19,HONEY if active else Color("ead4b5"),3 if active else 1)
	_box(rect,shade,19)
	var p:=Vector2(x+82.5,y+60)
	_oval(p,59.,48.,[Color("ffecd4"),Color("f7e7db"),Color("e5efda"),Color("ece4f1")][i%4],-.26)
	if active:
		_star(p+Vector2(53,-34),6.4)
		_star(p+Vector2(-59,11),4.8)
	_photo(photo_slug(r.output),p,104. if active else 99.)
	_center(r.name,p.x,y+133.,151.,18,STRONG,INK)
	var missing:int=tallies.get(i,0)
	if not missing:
		_check(Vector2(p.x-28,y+154),LEAF,.746)
		_center("Ready",p.x+8,y+159,72,16,STRONG,LEAF)
	else:
		for k in 4:
			_circle(Vector2(p.x+(k-1.5)*13,y+154),4.19,HERB if k<4-missing else Color("e1c8ac"))
	if pinned==r.id:
		_polygon([Vector2(x+14,y+1),Vector2(x+38,y+1),Vector2(x+38,y+40),Vector2(x+26,y+32),Vector2(x+14,y+40)],BERRY)
		_heart(Vector2(x+26,y+17),7.1,IVORY)

func _foot()->void:
	var n:=0
	for t:int in tallies.values():
		if t==0:n+=1
	draw_line(Vector2(105,614),Vector2(581,614),RULE,1.5,true)
	_circle(Vector2(116,651),18.,MINT)
	_check(Vector2(116,651),HERB,1.036)
	_word("%d of 12 ready"%n,Vector2(149,658),221,20,STRONG,LEAF)
	var flag:=PANTRY.pinned(ui)
	var text:=("Find a ready dish" if n else "Fewest to buy") if flag.is_empty() else "My shopping list"
	var r:=Rect2(359,629,237,44)
	_box(r,Color("f4dfbd"),19)
	_box(r,_region("memo",r),19)
	_center(text,r.get_center().x,657,217,18,STRONG,SUB)
	var life:=PANTRY.needs(ui)
	var active:Array=life.active_meals() if life and life.has_method("active_meals") else []
	if active.is_empty():_center("I" if tab==0 else "III",344,692,70,15,HEAD,PENCIL)
	else:_center("   ·   ".join(active),344,696,508,15,STRONG,LEAF)

func _heading()->void:
	var r:=Rect2(1171,55,44,44)
	_box(r,ROSE,22)
	_box(r,_region("exit",r),22)
	for dir in [-1.,1.]:
		draw_line(r.get_center()-Vector2(7.5,dir*7.5),r.get_center()+Vector2(7.5,dir*7.5),BERRY,3.2,true)
	_center(chosen.name,927,106,420,36,HEAD,INK)
	# Hand-stitched round kitchen cloth and a pair of leafy sprigs.
	var p:=Vector2(929,224)
	_oval(p+Vector2(0,12),154,65,Color("bb805a25"))
	_oval(p+Vector2(0,7),149,66,Color("efcba0"))
	_oval(p+Vector2(0,7),146,62,Color("fff9e7"))
	for j in 48:
		var t:=float(j)*TAU/48.
		var t1:=t+TAU/96.
		draw_line(p+Vector2(cos(t)*139.,sin(t)*56.+7.),p+Vector2(cos(t1)*139.,sin(t1)*56.+7.),Color("e5b779"),1.77,true)
	var loc:=photo_slug(chosen.output)
	var lift:=.0
	if stirring:lift=sin(progress*TAU*3.36)*3.74
	_photo(loc,p+Vector2(0,-11.+lift),191. if loc in ["orchard-cup","strawberry-cinnamon-cilantro-cupcake","banana-nut-muffin"] else 223.,false)
	_branch(Vector2(1058,271),.819,1.)
	_branch(Vector2(797,244),.829,-1.)
	_star(Vector2(791,158),8.0)
	_star(Vector2(807,139),4.0)
	_star(Vector2(1063,179),7.)
	var benefit:=RECIPES.benefit(chosen)
	var bg:=Rect2(818,306,226,37)
	_box(bg,WASH[chosen.effect],19)
	var emblem:Color=TINT[chosen.effect]
	var at:=Vector2(845,324)
	match chosen.effect:
		"charm":_heart(at,10.9,emblem)
		"pace":
			for v in [-1,1]:
				_oval(at+Vector2(4*v,-2*v),3.14,5.071,emblem,.5)
				_circle(at+Vector2(4*v-2.,-2*v+5),2.4,emblem)
		"wings":
			for j in range(3):_sprout(at+Vector2(-6,6),Vector2(16-j*4,-5-j*5),emblem,3.97)
	_center(benefit,944,331,172,19,STRONG,emblem)
	_center(tip,928,369,487,17,ITALIC,SUB)

func _line(index:int,part:Dictionary)->void:
	var x:=689+246*(index%2)
	var y:=433+floori(index/2.)*68
	var missing:bool=part.left>0
	if missing:_box(Rect2(x,y,234,61),Color("fae3cd"),15)
	else:_box(Rect2(x,y,234,61),Color("e9efd9"),15)
	_photo(photo_slug(part.id),Vector2(x+31,y+30),49.,false)
	_word(part.name,Vector2(x+63,y+25),114,18,STRONG,INK)
	var detail:String=str(part.shop)
	if missing and part.cost>0: detail+="  ·  %d b"%part.cost
	_word(detail if missing else "In your case",Vector2(x+63,y+47),163,15,BODY,SUB if missing else LEAF)
	if missing:
		_word("%d/%d"%[part.have,part.qty],Vector2(x+164,y+26),55,17,STRONG,BERRY,HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_circle(Vector2(x+211,y+20),10.,HERB)
		_check(Vector2(x+211,y+20),IVORY,.785)

func _button(key0:String,x:float,w:float,caption:String,background:Color,fg:Color,edge:Color)->void:
	var r:=Rect2(x,607,w,61)
	var shade:=_region(key0,r)
	_box(Rect2(x,612,w,61),edge,24)
	_box(r,background,24)
	_box(r,shade,24)
	_center(caption,r.get_center().x,645,w-28,22,STRONG,fg)

func _recipe()->void:
	var marked:bool=pinned==chosen.id
	var enough:=total_missing==0
	_word("Ingredients",Vector2(691,411),184,23,HEAD,INK)
	var cost:="All packed" if enough else ("%d bits to buy"%balance if balance>0 else "Collect at the market")
	_word(cost,Vector2(920,410),247,18,STRONG,LEAF if enough else SUB,HORIZONTAL_ALIGNMENT_RIGHT)
	draw_line(Vector2(692,419),Vector2(1165,419),RULE,1.36,true)
	for j in prices.size():_line(j,prices[j])
	var label:=message
	if label.is_empty():
		if pantry_only:label="Finish at the stove."
		elif enough:label="Makes one serving  ·  Keeps in your case"
		elif marked:label="Look for your list at the market stalls."
		else:label="Pin this list to see what you need at the stalls."
	_center(label,930,589,474,17,STRONG,LEAF if marked or enough else SUB)
	if stirring:
		_box(Rect2(694,614,472,45),MAPLE,19)
		_box(Rect2(694,614,maxf(40.,472.*progress),45),HERB,19)
		_center("Almost there…" if progress>.67 else "Cooking…",930,643,388,20,STRONG,IVORY if progress>.654 else INK)
	else:
		_button("pin",690,209,"Unpin list" if marked else "Pin list",ROSE if marked else Color("f7dfb4"),BERRY if marked else SUB,Color("d4a774"))
		if pantry_only:_button("exit2",917,251,"Done",HERB,IVORY,LEAF)
		elif finished:_button("exit2",917,251,"Enjoy!",HERB,IVORY,LEAF)
		elif enough:_button("cook",917,251,"Cook this",HERB,IVORY,LEAF)
		else:_button("missing",917,251,"Need "+str(total_missing)+" more",Color("ecdbc2"),Color("8c6658"),Color("d4b695"))
	_center("II" if tab==0 else "IV",932,692,70,15,HEAD,PENCIL)

func _draw()->void:
	if chosen.is_empty():return
	hit.clear()
	_book()
	_title()
	for i in range(tab*6,tab*6+6):_card(i)
	_foot()
	_heading()
	_recipe()

func pick(p:Vector2) -> String:
	for k:String in hit:
		if (hit[k] as Rect2).has_point(p):return k
	return ""

func _gui_input(event:InputEvent)->void:
	if event is InputEventMouseMotion:
		var k:=pick(event.position)
		if k!=hover:
			hover=k
			mouse_default_cursor_shape=CURSOR_POINTING_HAND if k!="" and k!="missing" else CURSOR_ARROW
			queue_redraw()
	if not event is InputEventMouseButton:return
	accept_event()
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if not stirring:_change(6*(1-tab))
		return
	if event.button_index!=MOUSE_BUTTON_LEFT:return
	if event.pressed:down=pick(event.position)
	else:
		var k:=pick(event.position)
		if not down.is_empty() and k==down:activate(k)
		down=""
	queue_redraw()

func key(code:int)->void:
	if stirring:return
	match code:
		KEY_LEFT,KEY_A:_change(selected-1)
		KEY_RIGHT,KEY_D:_change(selected+1)
		KEY_UP,KEY_W:_change(selected-3)
		KEY_DOWN,KEY_S:_change(selected+3)
		KEY_TAB:_change(6*(1-tab))
		KEY_ENTER,KEY_SPACE:activate("exit2" if finished or pantry_only else "cook")
		KEY_P:activate("pin")

func _change(i:int)->void:
	if stirring:return
	AUDIO.play_at(stove,"page" if int(i/6.)!=tab else "select")
	select(i)

func activate(action:String)->void:
	if action in ["exit","exit2"]:
		dismiss.emit()
		return
	if stirring:return
	if action.is_valid_int():_change(int(action))
	elif action.begins_with("page"):_change(6*action.right(1).to_int())
	elif action=="memo":
		if not pinned.is_empty():
			for i in RECIPES.BOOK.size():
				if RECIPES.RECIPES[RECIPES.BOOK[i]].id==pinned:
					_change(i)
					break
		else:
			# Cycle the recipes closest to completion in book order.
			var fewest:int=tallies.values().min()
			for step in range(1,tallies.size()+1):
				var i:=posmod(selected+step,tallies.size())
				if tallies[i]==fewest:
					_change(i)
					break
	elif action=="pin":
		PANTRY.pin(ui,"" if pinned==chosen.id else chosen.id)
		AUDIO.play_at(stove,"stow")
		message=""
		refresh()
	elif action=="cook" and not pantry_only and not finished:
		var plan:=STORE.prepare(ui.inventory,chosen.inputs,chosen.output)
		if plan.has("error"):
			message=plan.error
			refresh()
			return
		stirring=true
		progress=0.
		message=""
		set_process(true)
		_heat(true)
		queue_redraw()

func _heat(on:bool)->void:
	if not is_instance_valid(stove):return
	if not metal.is_empty():MOTION.parts(metal,on,true,"fire")
	if not pantry_only and stove.has_method("recipe_heat"):stove.recipe_heat(on)
	if on:
		AUDIO.play_at(stove,"prop_cook_toggle")
		cooking_sound=AUDIO.start_loop(stove,"prop_simmer_loop" if chosen.id in ["vegetable_noodles","pear_porridge"] else "prop_sizzle_loop")
	elif cooking_sound:
		AUDIO.stop_loop(stove,cooking_sound)
		cooking_sound=0

func _process(delta:float)->void:
	if not stirring:return
	if not is_instance_valid(stove) or not is_instance_valid(ui):
		dismiss.emit()
		return
	progress+=delta/2.14
	queue_redraw()
	if progress<1.:return
	_heat(false)
	stirring=false
	set_process(false)
	var result:=PANTRY.cook(ui,chosen,stove)
	if result.has("error"):message=result.error
	else:
		AUDIO.play_at(stove,"prop_cook_finish")
		finished=true
		message=chosen.name+" packed. Eat to enjoy the benefit."
		cooked.emit(chosen.output)
	refresh()

