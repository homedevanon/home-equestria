extends "res://world/customization/thread/sheet.gd"
## U offers the same swap as taking a folded piece from a pocket.
## Only a rail has a storage address, saved looks or purchased suit colours.
signal mod_page
const DRESS:=preload("res://world/customization/thread/dress.gd")
const BODY:=preload("res://world/customization/anon_expressions.gd")
const TABS:=["Wearing","Briefcase","Hanging here","Outfits"]
const PAGES:=5
var site:=""
var tab:=0
var page:=0
var confirm:=-1
var visible_ids:={}
var when_confirmed:={}
var held_undo:RefCounted
## Clothes mods put their buttons on the older wardrobe page (clothing_view.gd). The customizer
## sets this when one of them did, so the page stays within reach of U.
var mods:=false


func enter(host:Node,address:String)->void:
	setup(host)
	site=address
	held_undo=host._item_use.dressing
	if not address.is_empty():
		var err:=RACK.new(store,profile,site).enter()
		if err!="":
			site=""
			note(err,true)
	store.changed.connect(refresh)
	profile.changed.connect(refresh)
	refresh()


func _look_title(value:Variant)->String:
	if not value is Dictionary:return "Empty"
	if value.is_empty():return "No pieces"
	var parts:=PackedStringArray()
	for slot:String in CUT.SLOTS:
		if not value.has(slot):continue
		var code:String=value[slot]
		if code.length()>8:parts.append("%s %s"%[slot,code.right(4).to_upper()])
		else:parts.append(code)
	return ", ".join(parts)


func _looks(rack:RefCounted)->void:
	fit_text("Saved at this wardrobe",Rect2(29,153,577,46),25,PAPER)
	for i in 3:
		var y:=204+i*122
		var look:Variant=rack.look(i)
		panel(Rect2(29,y,590,113),PANEL)
		fit_text("Outfit "+str(i+1),Rect2(45,y+6,157,49),23,GOLD)
		button("save"+str(i),Rect2(262,y+9,189,48),"Replace?" if confirm==i else "Save current",confirm==i)
		button("recall"+str(i),Rect2(461,y+9,144,48),"Wear",look is Dictionary,look is Dictionary,MINT)
		fit_text(_look_title(look),Rect2(46,y+61,550,41),20,LILAC,FONT.REGULAR)
	fit_text("Only pieces here or in your case can come back.",Rect2(30,572,589,43),21,LILAC,FONT.REGULAR)


func _items(rack:RefCounted)->void:
	var rows:Array=[rack.plan.wear.values(),rack.in_case(),rack.rack()][tab]
	if not tab:rows.sort_custom(func(a:String,b:String)->bool:return CUT.SLOTS.find(CUT.slot(a))<CUT.SLOTS.find(CUT.slot(b)))
	var pages:=maxi(1,ceili(rows.size()/float(PAGES)))
	page=clampi(page,0,pages-1)
	var showing:="  ·  %d of %d"%[page+1,pages] if pages>1 else ""
	fit_text(str(rows.size())+(" piece" if rows.size()==1 else " pieces")+showing,Rect2(30,150,363,53),22,LILAC)
	if pages>1:
		button("prev",Rect2(434,154,83,46),"‹",false,page>0,PINK,30)
		button("next",Rect2(529,154,89,46),"›",false,page+1<pages,PINK,30)
	if rows.is_empty():
		fit_text(["Nothing in these slots.","No spare clothes in your case.","No clothes hanging here yet."][tab],Rect2(39,242,561,53),25,PAPER,FONT.BOLD,true)
		fit_text(["Try the Briefcase tab.","Try a fitting at Carousel Boutique.","Use Hang to leave a piece here."][tab],Rect2(39,302,561,45),23,LILAC,FONT.REGULAR,true)
	for i in range(page*PAGES,mini((page+1)*PAGES,rows.size())):
		var item:String=rows[i]
		var style:=CUT.design(item)
		var y:=210+i%PAGES*75
		panel(Rect2(29,y,590,67),PANEL)
		panel(Rect2(41,y+11,46,45),Color(style.get("fabric","302e3c")),Color(style.get("trim","e2d4b9")),10,5)
		var label:=CUT.label(item)
		if item=="sew:shoes" and profile.footwear()=="sandals":label+=" (under sandals)"
		var local:=not site.is_empty()
		fit_text(label,Rect2(94,y+5,284 if local else 374,56),21,PAPER)
		var take:="take"+str(i)
		var move:="move"+str(i)
		visible_ids[take]=item
		visible_ids[move]=item
		if tab!=0:button(take,Rect2(384 if local else 481,y+9,102 if local else 124,49),"Wear",true,true,MINT)
		elif local:button(take,Rect2(384,y+9,102,49),"Hang")
		if local or tab==0:button(move,Rect2(497 if local else 481,y+9,108 if local else 124,49),"Pack" if tab!=1 else "Hang")
	if tab==0:
		if profile.owns(profile.WING_SANDALS):button("wings",Rect2(29,585,289,43),"Remove wing sandals" if profile.footwear()=="sandals" else "Wear wing sandals",profile.footwear()=="sandals")
		if profile.pony_items(profile.saved).has("wear:4cc-scarf:0"):button("scarf",Rect2(330,585,287,43),"Pack cup scarf")


func _draw()->void:
	if not is_instance_valid(client):return
	var local:=site!=""
	var rack:=RACK.new(store,profile,site)
	_frame("Wardrobe" if local else "Travel clothes","%d / %d hanging"%[rack.rack().size(),RACK.RAIL.CAPACITY] if local else "On the road","Live mirror")
	visible_ids.clear()
	button("model",Rect2(984,33,178,46),BODY.title(get_node("/root/Settings"))+"  ›",false,true,PINK,20)
	if mods:button("mods",Rect2(662,33,178,46),"Mod clothes",false,true,PINK,20)
	for i in (4 if local else 2):
		var pitch:=149 if local else 299
		button("tab"+str(i),Rect2(29+i*pitch,92,pitch-8,52),TABS[i],tab==i,true,PINK,21)
	if tab==3:_looks(rack)
	else:_items(rack)
	status_line("A swap hangs your old piece here." if local else "For storage, suit colours and outfits, use a wardrobe.")
	if local:button("palette",Rect2(29,679,296,52),"Suit colours",false,rack.plan.wear.get("shirt")=="sew:suit")
	elif held_undo.reversible(client):button("undo",Rect2(29,679,296,52),"Undo last change")
	button("exit",Rect2(337,679,280,52),"Done",true)


func _memory(rack:RefCounted,key:String,index:int,previous:int)->void:
	if key=="recall":
		var err:String=rack.recall(index)
		var text:="Wearing outfit "+str(index+1)+"."
		if not rack.missing.is_empty():text="Missing here · "+", ".join(rack.missing)+". Other slots restored."
		report(err,text)
		return
	if rack.look(index)!=null and (index!=previous or when_confirmed!=rack.plan.wear):
		confirm=index
		when_confirmed=rack.plan.wear.duplicate()
		note("Press Replace to save over outfit "+str(index+1)+".")
		return
	report(rack.remember(index),"Saved outfit "+str(index+1)+" here.")


func act(tag:String)->void:
	var last:=confirm
	confirm=-1
	var local:=site!=""
	var rack:=RACK.new(store,profile,site)
	if tag.begins_with("tab"):
		tab=clampi(int(tag.right(1)),0,3 if local else 1)
		page=0
		note("")
		return
	if tag in ["prev","next"]:
		page+=1 if tag=="next" else -1
		note("")
		return
	if tag=="model":
		BODY.flip(get_node("/root/Settings"))
		note("Old Anon. Clothes mods for the old body fit him." if BODY.title(get_node("/root/Settings"))=="Old Anon" else "New Anon.")
		return
	if tag=="mods" and mods:
		mod_page.emit()
		return
	if tag=="palette" and local and rack.plan.wear.get("shirt")=="sew:suit":
		palette.emit()
		return
	if tag=="undo" and not local:
		note("Previous clothes restored." if held_undo.undo(client) else "No room or the piece has moved.")
		return
	if tag=="scarf":
		report(profile.take_off_pony_item(store,"wear:4cc-scarf:0"),"Scarf packed.")
		return
	if tag=="wings":
		var on:bool=profile.footwear()!="sandals"
		if not profile.owns(profile.WING_SANDALS):return
		if profile.flight_model!=null and profile.flight_model.get("active")==true:
			note("Land before changing the wing sandals.",true)
		elif on and rack.plan.wear.has("shoes"):note("Pack or hang your dress shoes first.",true)
		elif profile.commit_wing_sandals(on):note("Wearing wing sandals." if on else "Wing sandals removed.")
		else:note("Could not change footwear.",true)
		return
	if local and tab==3:
		_memory(rack,"recall" if tag.begins_with("recall") else "save",int(tag.right(1)),last)
		return
	var item:String=visible_ids.get(tag,"")
	if item.is_empty():return
	var primary:=tag.begins_with("take")
	if tab==0:
		if local or not primary:report(rack.take_off(item,not primary),"Hanging here." if primary else "Packed in your case.")
	elif primary:
		var slot:=CUT.slot(item)
		var old:String=rack.plan.wear.get(slot,"")
		var error:String=rack.wear(item)
		if error=="" and not local:held_undo.remember(item,old)
		report(error,"Wearing "+CUT.label(item)+".")
	elif local:report(rack.transfer(item,tab==2),"Hanging here." if tab==1 else "Packed in your case.")
