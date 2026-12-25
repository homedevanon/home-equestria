extends "res://world/customization/thread/sheet.gd"
## A preview is just a design and one normalized image. Only a paid
## receipt can supply a garment. The order is never put on the player
## to preview it.
const STATION:=preload("res://world/customization/thread/station.gd")
const LEDGER:=preload("res://world/mechanics/ledger.gd")
const SFX:=preload("res://world/audio/interaction_sounds.gd")
const COLOURS:=[
	"f8ebcf","ffe3a8","e8b064","e16a36","bb4151","872e52","4f2843","412128","905235","cc8773","eda8b4","fbcee2",
	"ed637f","d4479c","8f4f91","814ea4","ad94d4","6a66cd","435490","184865","256b7d","35889d","93cfdc","b2e3cd",
	"6abcae","19877c","316944","89af53","d3d884","e6ca54","795843","343041","202332","56667b","b0abba","fff9ef"]
const PER_PAGE:=6
var style:={}
var recent:={}
var textile:={}
var thread:="fabric"
var drawer:=false
var catalog:Array[Dictionary]=[]
var page:=0
var paid:=false
var busy:=false
var desktop:=false


func enter(host:Node,cut:String,prior:Dictionary)->void:
	setup(host)
	desktop=host._desktop
	recent=prior.duplicate()
	style=CUT.defaults(cut)
	if cut=="cap":
		style.fabric="bb4151"
		style.trim="e8b064"
		style.print=0
	elif cut=="vest":
		style.fabric="872e52"
		style.trim="e8b064"
		style.print=0
	preview()


func picture()->Texture2D:
	return textile.get("texture") if style.print==4 else null


func preview()->void:
	fitted.emit()
	refresh()


func _drawer()->void:
	button("back",Rect2(32,96,133,51),"‹  Back")
	button("reload",Rect2(174,96,144,51),"Refresh")
	if desktop:button("browse",Rect2(327,96,291,51),"Browse this computer",true)
	if catalog.is_empty():
		fit_text("Bring your own print",Rect2(33,232,575,61),35,PAPER,FONT.HEADING,true)
		fit_text("PNG or JPEG   ·   up to 12 MiB and 16 megapixels",Rect2(29,297,587,44),21,LILAC,FONT.REGULAR,true)
		fit_text("In VR, put pictures in the user data folder",Rect2(29,366,587,42),22,PAPER,FONT.REGULAR,true)
		fit_text("under tailoring, then choose Refresh.",Rect2(29,407,587,44),22,PAPER,FONT.REGULAR,true)
		return
	for i in range(page*PER_PAGE,mini((page+1)*PER_PAGE,catalog.size())):
		button("file"+str(i),Rect2(32,163+61*(i%PER_PAGE),585,52),catalog[i].label)
	button("prev",Rect2(32,558,151,53),"‹  Previous",false,page>0)
	button("next",Rect2(465,558,151,53),"Next  ›",false,(page+1)*PER_PAGE<catalog.size())
	fit_text("Page %d of %d"%[page+1,ceili(catalog.size()/float(PER_PAGE))],Rect2(195,558,256,53),23,GOLD,FONT.BOLD,true)


func _part(key:String,x:int,y:int,title:String)->void:
	var rect:=Rect2(x,y,180,45)
	button(key,rect,"     "+title,thread==key)
	panel(Rect2(x+12,y+8,29,29),Color(style[key]),PAPER,8,2)


func _control(key:String,x:int,y:int,description:String,enabled:bool)->void:
	button(key+"-",Rect2(x,y,55,48),"−",false,enabled,LILAC,32)
	fit_text(description,Rect2(x+57,y,174,48),21,PAPER if enabled else FONT.FAINT,FONT.BOLD,true)
	button(key+"+",Rect2(x+234,y,55,48),"+",false,enabled,LILAC,30)


func _order()->void:
	for i in CUT.CUTS.size():
		var cut:String=CUT.CUTS[i]
		button(cut,Rect2(29+199*i,87,191,51),CUT.LABELS[cut],cut==style.cut)
	_part("fabric",29,151,"Cloth")
	_part("trim",219,151,"Trim")
	button("repeat",Rect2(409,151,209,45),"Last order",false,not recent.is_empty())
	for i in COLOURS.size():
		var r:=Rect2(30+i%12*49,208+i/12*46,43,40)
		choice(r,Color(COLOURS[i]),COLOURS[i]==style[thread])
		targets["sw"+str(i)]=r
	var base:=[0,97,238,338,433,597]
	for i in CUT.PATTERNS.size():
		var text:String="Picture…" if i==4 else CUT.PATTERNS[i]
		button("print"+str(i),Rect2(29+base[i],355,base[i+1]-base[i]-7,48),text,i==style.print,true,MINT,20)
	var pattern:bool=style.print>0
	_control("scale",29,415,"Size   %d%%"%roundi(CUT.SIZES[style.scale]*100.),pattern)
	_control("angle",329,415,"Turn   %d°"%(style.angle*15),pattern)
	_control("x",29,475,"Across   %+d"%(style.x-8),pattern)
	_control("y",329,475,"Down   %+d"%(style.y-8),pattern)
	if style.print==4:
		button("tile",Rect2(29,536,188,48),"Tile",style.tile)
		button("one",Rect2(228,536,191,48),"Single print",not style.tile)
	else:
		fit_text("A picture can tile or sit on the front.",Rect2(29,535,392,49),21,LILAC,FONT.REGULAR)
	button("reset",Rect2(429,536,189,48),"Centre",false,pattern)
	var tip:="Each piece costs %d bits. Ready now."%CUT.PRICE
	if style.cut=="vest":tip="Worn over a day shirt. Display shirt sold separately."
	elif style.cut=="cap":tip="The print sits on the coloured cap panels."
	elif style.print==4:tip="Tiles cross seams. A single print stays on the front."
	fit_text(tip,Rect2(30,586,592,43),21,LILAC,FONT.REGULAR)


func _draw()->void:
	if not is_instance_valid(client):return
	_frame("Carousel Boutique","%s bits"%str(store.bits),"Choose a print" if drawer else "Fitting   ·   "+str(CUT.LABELS[style.cut]))
	if drawer:_drawer()
	else:_order()
	status_line("Choose a file to see it on the garment." if drawer else "Keep it in your briefcase or wear it out.")
	button("exit",Rect2(29,677,133,54),"Cancel")
	if drawer:return
	button("pack",Rect2(173,677,217,54),"Buy & pack · %d"%CUT.PRICE,true,true,GOLD)
	button("wear",Rect2(401,677,217,54),"Buy & wear · %d"%CUT.PRICE,true,true,PINK)


func _load_drawer()->void:
	catalog=SW.options(client,style.cut)
	page=0
	drawer=true
	note("")


func select_file(path:String)->void:
	if not drawer or paid or busy:return
	var selected:=SW.import_print(path)
	if selected.error!="":
		note(selected.error,true)
		return
	textile=selected
	style.image=textile.image
	style.print=4
	style.tile=false
	drawer=false
	_center()
	note("Single print. Check its edges before buying.")
	preview()


func _again()->void:
	if not CUT.accepts(recent):return
	if recent.print==4:
		var image:=SW.texture(recent.image)
		if image==null:
			note("That picture is missing. Choose it again.",true)
			return
		textile={"image":recent.image,"texture":image}
	style=recent.duplicate()
	preview()


func _store_print()->bool:
	if style.print!=4:return true
	if textile.get("image")!=style.image:return false
	if textile.has("bytes"):return SW.preserve(textile)
	return not SW._read(SW.source(style.image),style.image).is_empty()


func _purchase(wear:bool)->void:
	if busy or paid or drawer or not client.customizer.approves(self):return
	busy=true
	var rack:=RACK.new(store,profile)
	var item:=CUT.make(style)
	var previous:String=rack.plan.wear.get(CUT.slot(item),"")
	var error:String=rack.purchase(item,wear,_store_print)
	if error!="":
		busy=false
		note(error,true)
		return
	paid=true
	if wear:client._item_use.dressing.remember(item,previous)
	LEDGER.note_sale(client,CUT.PRICE,STATION.SHOP,"tailoring:"+str(style.cut))
	SFX.play_purchase(client)
	client.customizer.last_order=style.duplicate()
	client.hotbar.set_message(("Wearing " if wear else "Packed ")+CUT.label(item)+" · %d bits paid."%CUT.PRICE)
	finish.emit()


func _center()->void:
	style.scale=3 if style.print==4 and style.cut=="shirt" else 4
	style.x=8
	style.y=8
	style.angle=0


func act(tag:String)->void:
	if busy or paid:return
	message=""
	issue=false
	if drawer:
		if tag=="browse" and desktop:browse.emit()
		elif tag=="back":drawer=false
		elif tag=="reload":_load_drawer()
		elif tag=="next":page+=1
		elif tag=="prev":page-=1
		elif tag.begins_with("file"):
			var n:=tag.trim_prefix("file").to_int()
			if n>=0 and n<catalog.size():select_file(catalog[n].path)
		page=clampi(page,0,maxi(0,(catalog.size()-1)/PER_PAGE))
		refresh()
		return
	if tag in ["pack","wear"]:_purchase(tag=="wear");return
	if tag=="repeat":_again();return
	if tag in ["fabric","trim"]:thread=tag;refresh();return
	if tag in CUT.CUTS:style.cut=tag
	elif tag.begins_with("sw"):style[thread]=COLOURS[tag.trim_prefix("sw").to_int()]
	elif tag.begins_with("print"):
		var p:=tag.right(1).to_int()
		if p==4:
			_load_drawer()
			return
		style.print=p
		style.image=""
	elif tag=="reset":_center()
	elif tag in ["one","tile"]:style.tile=tag=="tile"
	else:
		var key:=tag.left(-1)
		var step:=1 if tag.ends_with("+") else -1
		if key=="angle":style.angle=posmod(style.angle+step,24)
		elif key in ["scale","x","y"]:style[key]=clampi(style[key]+step,0,8 if key=="scale" else 16)
	preview()
