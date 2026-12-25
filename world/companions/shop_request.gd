extends RefCounted
## Interpret ordinary speech as a proposed scope only. No mutation, targeting
## a stock slot, executing dialogue or charging anyone happens here.
const TRIP:=preload("res://world/companions/outing_request.gd")
const PRICE:=preload("res://world/companions/spoken_price.gd")
const STOCK:=preload("res://world/companions/provisions.gd")
const FOOD:=preload("res://world/food/food_catalog.gd")
const WORLD:=preload("res://world/food/food_world.gd")
const MARKET:=preload("res://world/mechanics/market/market.gd")
const RETAIL:=preload("res://world/shop/shop_world.gd")
const ITEMS:=preload("res://world/shop/shop_items.gd")
const SKY:=preload("res://world/cloudsdale/stock.gd")
const RANGE_METRES:=24.
const NUMBERS:=["zero","one","two","three","four","five","six","seven","eight"]
const UNIT:=r"(?:one|two|three|four|five|six|seven|eight|[1-8])"
const GOODS:=r"(?:buy|purchase|get|fetch|pick up|bring|order|grab|collect)"
const RECEIVER:=r"(?:give|bring|hand|pass|deliver|drop off|share)"
const PAIR:=r"\b(?:for (?:each of us|both of us|us both|you and me|me and you|the two of us)|one (?:each|apiece)|each for us|one for me and one for you|one for you and one for me)\b"
const LIMIT:=r"\bfor (?:up to |at most |no more than )?([1-9][0-9]{0,3}) bits?(?: total)?\b"
const REFUSE:=r"\b(?:not|never|don't|do not|won't|can't|without|instead|except|unless|either|or|yesterday|pretend|imagine|heard|said|says|told|asked|asking|story|quote|someone|everypony|everyone|friends|split|refund|pay|payment|owe|debt|my bits|my money|my purse|my wallet|your money back|with my|from my|use my|i'll pay|on me|free|later|tomorrow|every|repeat|if|when|until|whenever|after|before|provided|assuming|minus|owe|charge|borrow|use my|steal|stolen|maybe|would have|too expensive|everybody)\b"
static var _forms:={}
static var _places:={}
static var _keys:Array[String]=[]
static var _ids:={}
static var _width:=1
static var _sky:=false

## The spoken name and the short program key must both lead to one
## catalogue item. Store only public names. No personal shelves or books.
static func _register(code:String,product:String,display:String,place:String,forms:Array)->void:
	if code.is_empty():return
	if _ids.has(code) and _ids[code]!=product:
		_ids[code]=""
		_keys.erase(code)
		return
	if not _ids.has(code):
		_ids[code]=product
		_keys.append(code)
		_places[code]={}
	_places[code][display]=place
	for form:String in forms:
		var name:=" ".join(form.to_lower().replace("’","'").replace("-"," ").split(" ",false))
		if name.is_empty() or name.length()>76 or name.get_slice_count(" ")>12:continue
		_width=maxi(_width,name.get_slice_count(" "))
		if not _forms.has(name):_forms[name]=code
		elif _forms[name]!=code:_forms[name]=""


static func _carried()->void:
	for spec:Dictionary in RETAIL.PLACEMENTS+RETAIL.COUNTERS+SKY.goods():
		if not spec.has("pickup") or not spec.pickup.has("place"):continue
		for item:String in spec.items:
			# A counter that only serves the player must not take a friend's errand.
			if str(spec.id).begins_with(SKY.PREFIX) and not MARKET.ITEM_CATALOG.has_tag(item,"sellable"):continue
			if not ITEMS.sellable(item) or ITEMS.wardrobe_only(item) or ITEMS.pony_wear(item) or not ITEMS.extras(item).is_empty():continue
			var meta:=ITEMS.definition(item)
			if meta.is_empty() or ITEMS.price_bits(item)<1:continue
			var term:=str(meta.name)
			var words:=[term]
			var code:=item.trim_prefix("goods:").replace("-","_")
			if item.begins_with("goods:paper-"):
				words.append("sheet of "+term)
				words.append("sheets of "+term)
			if code.length()>55 or not code.is_valid_identifier():continue
			_register(code,item,spec.id,spec.pickup.place,words)


static func _learn()->void:
	var sky:=SKY.town()!=null
	if not _forms.is_empty() and sky==_sky:return
	if sky!=_sky:
		for known:Variant in [_forms,_places,_keys,_ids]:known.clear()
		_width=1
		_sky=sky
	# This is the public menu, never the current stock or an unseen object.
	for spec:Dictionary in WORLD.PLACEMENTS+WORLD.COUNTERS+SKY.food():
		if spec.get("free",false) or not spec.get("for_sale",true):continue
		var menu:Array=spec.get("menu",WORLD.DISPLAY.PRESETS.get(spec.get("preset",""),[]))
		for slug:String in menu:
			var product:=MARKET.ITEM_CATALOG.canonical("food:"+slug)
			if not FOOD.has(product) or FOOD.retired(product) or FOOD.price_bits(product)<1:continue
			var entry:=FOOD.definition(product)
			if entry.get("drink",false) or slug in ["sweet-apple-acres-cider"]:continue
			var code:=slug.replace("-","_")
			var forms:=[]
			for term:String in [slug,str(entry.name)]+entry.get("request_names",[]):
				var word:=term.to_lower().replace("-"," ").strip_edges()
				var plural:=word+"s"
				if word.ends_with("y") and not word.ends_with("ey"):plural=word.left(-1)+"ies"
				if word.ends_with("ch") or word.ends_with("sh") or word.ends_with("s"):plural=word+"es"
				forms.append_array([word,plural])
			_register(code,product,spec.id,str(spec.get("place","")),forms)
	_carried()


static func products()->Array:
	_learn()
	return _keys.duplicate()+BINDINGS


static func _number(s:String)->int:
	return 1 if s in ["a","an","it"] else (int(s) if s.is_valid_int() else NUMBERS.find(s))


static func _product(s:String)->Dictionary:
	_learn()
	var words:=s.split(" ",false,_width)
	for width in range(mini(_width,words.size()),0,-1):
		var phrase:=" ".join(words.slice(0,width)).trim_suffix(",")
		if not phrase in _forms:continue
		var item:String=_forms[phrase]
		if item.is_empty():return {}
		var id:String=_ids.get(item,"")
		if id.is_empty():return {}
		return {"item":item,"product":id,"rest":s.substr(phrase.length()).strip_edges()}
	return {}


## The author only sees the one selected binding. The checked order
## holds the exact edition ID and price. A title is never program text.
static var _title_index:={}
static var _edition_revision:=-1
const BINDINGS:=["requested_book","requested_scroll"]
static func _heading(s:String)->String:
	return " ".join(s.to_lower().replace("’","'").replace("-"," ").split(" ",false)).strip_edges().trim_suffix(".").trim_suffix("!").trim_suffix("?")


static func _index_editions()->void:
	if _edition_revision==ITEMS.BOOKS.revision and not _title_index.is_empty():return
	_title_index.clear()
	for rolls in [false,true]:
		for item:String in ITEMS.BOOKS.public_editions(rolls):
			var row:=ITEMS.BOOKS.book(item)
			var title:=_heading(str(row.get("title","")))
			if title.is_empty():continue
			_title_index[title]="" if _title_index.has(title) else item
	_edition_revision=ITEMS.BOOKS.revision


static func _edition(s:String,collect:=false)->Dictionary:
	var prefix:=TRIP._rx(r"^(?:cop(?:y|ies) of |(?:(?:fic|story|book|scroll)s? (?:called|of|titled|named) ))").search(s)
	if prefix==null:return {}
	var raw:=s.substr(prefix.get_end()).strip_edges()
	if raw.is_empty():return {}
	_index_editions()
	var title:=""
	var rest:=""
	if raw[0] in ['"','“']:
		var close:=raw.find('"' if raw[0]=='"' else '”',1)
		if close<2:return {}
		title=_heading(raw.substr(1,close-1))
		rest=raw.substr(close+1).strip_edges()
	else:
		# Match the full longest registered title. The remaining words
		# still pass through the usual venue, amount and recipient checks.
		for end in range(raw.length(),0,-1):
			if end<raw.length() and raw[end] not in [" ",","]:continue
			var candidate:=_heading(raw.left(end))
			if _title_index.has(candidate):
				title=candidate
				rest=raw.substr(end).strip_edges()
				break
		if title.is_empty() and collect:title=_heading(raw)
	var product:String=_title_index.get(title,"")
	if product=="" and collect and not _title_index.has(title):
		for i in 6:
			var old:=ITEMS.BOOKS.item_id(ITEMS.BOOKS.HOUSE_FIRST_ID+i)
			if _heading(str(ITEMS.BOOKS.book(old).get("title","")))==title:product=old
	if product.is_empty():return {}
	if not collect and not ITEMS.BOOKS.in_print(product):return {}
	var roll:=ITEMS.BOOKS.is_scroll(product)
	if not prefix.get_string().begins_with("cop") and prefix.get_string().begins_with("scroll")!=roll:return {}
	return {"product":product,"item":BINDINGS[int(roll)],"rest":rest,"edition":true}


static func read(id:String,words:String,profile:Dictionary={})->Dictionary:
	if words.length()>400:return {}
	var line:=" ".join(words.to_lower().strip_edges().replace("’","'").split(" ",false))
	if not TRIP._has(line,r"\b"+GOODS+r"\b"):return {}
	var addressed:=TRIP._label(line,id,profile)
	if addressed!="":line=addressed
	line=TRIP._rx(r"[.!?]+$").sub(line,"")
	line=TRIP._rx(r"^(?:(?:hey|please|now|just)[, ]+|(?:can|could|would|will) you |i(?:'d like| need| want) you to )+").sub(line,"")
	var match_buy:=TRIP._rx(r"(?:^|,\s*(?:then |and )?|\b(?:then|and) )("+GOODS+r") (?:(me|us) )?(an? |"+UNIT+r" )").search(line)
	if match_buy==null:return {}
	var before:=line.left(match_buy.get_start()).strip_edges()
	# A route may precede an order. A story or a second assignment cannot.
	if before.length()>80:return {}
	var raw:=line.substr(match_buy.get_end()).replace("-"," ")
	var amount:=_number(match_buy.get_string(3).strip_edges())
	if amount<1 or amount>8:return {}
	var product:=_edition(raw)
	if product.is_empty():product=_product(raw)
	if product.is_empty():return {}
	var rest:String=product.rest
	# Do not interpret instructions, prices or venues inside a real title.
	if product.has("edition"):line=line.left(match_buy.get_end())+"edition "+rest
	if TRIP._has(line,REFUSE) or TRIP._has(line,r"[-+]\s*[0-9]") or TRIP._has(line,r"[\x22\x60“”‘;\n]|\.\s+[a-z]|[?!]\s+\w|(?:^| )'|'(?: |$)"):return {}
	var cap:=0
	if TRIP._has(rest,r"\bbits?\b"):
		rest=PRICE.normalize(rest)
		var cost:=TRIP._rx(LIMIT).search(rest)
		if cost==null or TRIP._has(rest,r"\bbits?(?: total)? (?:each|per|extra|apiece|plus|or)\b"):return {}
		cap=int(cost.get_string(1))
		rest=TRIP._rx(LIMIT).sub(rest," ")
	# A named shop must actually advertise this product. Strip a
	# complete address only, not a partial match inside a longer name.
	var venue:=TRIP._place(before+" "+rest)
	if venue=="ambiguous":return {}
	if venue=="" and (before!="" or match_buy.get_string(1) not in ["buy","purchase","order"]):return {}
	if venue!="":
		if not TRIP.LABELS.has(venue):return {}
		var label:String=TRIP.LABELS[venue]
		if before!="" and not TRIP._has(before,r"^(?:fly|go|run|walk|head|trot|travel|pop|ride|dash)(?: over| down| up| out)? (?:to|by) (?:the )?(?:"+label+r")$"):return {}
		rest=TRIP._rx(r"\b(?:at|from|in) (?:the )?(?:"+label+r")").sub(rest," ")
	var displays:Array[String]=[]
	var places:Dictionary=SKY.bookshops({RETAIL.PRINT.KEY:"bookshop"}) if product.has("edition") else _places[product.item]
	for key:String in places:
		if venue=="" or places[key]==venue:displays.append(key)
	if displays.is_empty():return {}
	var share:=0
	var party:=match_buy.get_string(2)
	var pairs:=TRIP._rx(PAIR).search_all(rest)
	if pairs.size()>1:return {}
	var pair:String=pairs[0].get_string() if not pairs.is_empty() else ""
	if pair=="" and party=="us" and TRIP._has(rest,r"\beach\b"):pair="each"
	if pair!="":
		if party=="me" or (amount!=1 and not (amount==2 and pair.begins_with("one "))):return {}
		if pair.begins_with("one ") and amount!=2:return {}
		amount=2
		share=1
		rest=rest.replace(pair," ")
	elif party=="us":return {}
	elif party=="me":share=amount
	elif TRIP._has(rest,r"\bfor me\b"):
		share=amount
		rest=TRIP._rx(r"\bfor me\b").sub(rest," ")
	var portions:=TRIP._rx(r"\b"+RECEIVER+r" (?:(?:back )?me ("+UNIT+r"|it)|("+UNIT+r"|it) (?:back )?to me)\b").search_all(rest)
	if portions.size()>1:return {}
	if portions.size()==1:
		var which:String=portions[0].get_string(1)+portions[0].get_string(2)
		if which=="it" and amount!=1:return {}
		var part:=_number(which)
		if part<=0 or part>amount or (share!=0 and share!=part):return {}
		share=part
		rest=rest.erase(portions[0].get_start(),portions[0].get_end()-portions[0].get_start())
	if share==0:return {}
	# Every part of the purchase clause must be understood. The
	# independent movement and performance clauses stay with the author.
	rest=TRIP._rx(r"\b(?:and|then|please)\b|,").sub(rest,"\n",true)
	for raw_clause:String in rest.split("\n",false):
		var clause:=raw_clause.strip_edges()
		if clause=="":continue
		if not TRIP._has(clause,r"^(?:do|go|fly|walk|head|return|perform|try|look|stop|wait|check|inspect|visit|mark|show|come|leave)(?: |$)"):return {}
		if TRIP._has(clause,r"\b(?:"+UNIT+"|"+GOODS+"|"+RECEIVER+r"|[0-9]+|anyone|anybody|both|another|someone|them|him|her|their|more|also|extra|with|except|himself|herself|to the|for the)\b"):return {}
		var tokens:=clause.split(" ",false)
		for i in range(tokens.size()):
			if not _product(" ".join(tokens.slice(i,i+_width))).is_empty():return {}
	# Only the household food owner can retain a personal portion.
	var merchandise:=not FOOD.has(product.product)
	if merchandise and share!=amount:return {}
	var price:=ITEMS.price_bits(product.product) if merchandise else FOOD.price_bits(product.product)
	if price<=0:return {}
	var total:=price*amount
	return {"item":product.item,"product":product.product,"amount":amount,"share":share,"limit":cap,"price":price,
		"estimate":total,"requires":preload("res://world/companions/errand_report.gd").requirements(before,line),"place":venue,"displays":displays,"receipt":preload("res://world/companions/transactions.gd").key()}

## Identify a paid portion in this actor's custody. A previous grant
## never travels with the parcel. Only a fresh request from the recipient
## can release it, and a repeated purchase request cannot spend again.
static func reserved(records:Dictionary,id:String,product:Dictionary)->Dictionary:
	var packages:Variant=STOCK.read(records,id).get("parcels",{})
	if not packages is Dictionary:return {"error":"invalid_parcel"}
	var found:={}
	for key:Variant in packages:
		var row:Variant=packages[key]
		if not row is Dictionary or row.get("product")!=product.product:continue
		var count:Variant=row.get("count")
		if not key is String or key.length()!=24 or not key.is_valid_hex_number(false) or not found.is_empty():return {"error":"unknown_parcel"}
		if not (count is int or count is float) or count<1 or count>8 or count!=int(count):return {"error":"invalid_parcel"}
		if row.get("recipient")!="player" or not row.get("seller") is String:return {"error":"invalid_parcel"}
		found={"receipt":key,"product":row.product,"item":product.item,"share":int(count),"collect":true,"limit":0}
	return found


static func _collection(records:Dictionary,id:String,words:String,profile:Dictionary)->Dictionary:
	if words.length()>140:return {}
	var line:=words.strip_edges().to_lower().replace("’","'")
	var addressed:=TRIP._label(line,id,profile)
	if addressed!="":line=addressed
	var m:=TRIP._rx(r"^(?:(?:can|could|will|would) you )?(?:please )?(?:give|pass|hand|bring) me my (?:("+UNIT+r") )?([^\n\r]+?)(?:,? please)?[.!?]*$").search(line)
	if m==null:return {}
	var raw:=m.get_string(2).replace("-"," ")
	var product:=_edition(raw,true)
	if product.is_empty():product=_product(raw)
	if product.is_empty() or product.rest!="":return {}
	var parcel:=reserved(records,id,product)
	if not parcel.has("receipt"):return {}
	var count:=_number(m.get_string(1)) if m.get_string(1)!="" else 1
	if count!=parcel.share:return {}
	return parcel


## A proposal names the product but confers no right to spend. In
## particular a private direction can only refer to the immediately
## preceding, live, spoken request by the same player to this actor.
var last:={}


func remember(service:Node,t:Dictionary,text:String,profile:Dictionary)->void:
	last={}
	if not is_instance_valid(service.player()) or not service.allowed("kitchen") or not service.allowed("stations") or t.has("offer"):return
	if t.get("walk",{}).get("kind") in ["story","other","report","inquiry","glance","farewell","cancel"]:return
	var request:=read(t.id,text,profile)
	if request.is_empty():
		var parcel:=_collection(service.transfers.records,t.id,text,profile)
		if not parcel.is_empty():t.order=parcel
		return
	if not reserved(service.transfers.records,t.id,request).is_empty():
		t.erase("spending")
		t.pending_parcel=request.item
		return
	# A known destination supplies an address, never the contents of a
	# remote display. Navigation and checkout still acquire fresh targets.
	var pony:Node3D=t.actor.get_ref()
	request=SKY.order(pony,request)
	if request.is_empty():return
	if request.place!="" and not request.has("counter"):
		var address:=TRIP.DIRECTORY.address(pony,request.place)
		if not address.is_empty():
			request.distance=roundi(pony.global_position.distance_to(address.front))
	# Only the bounded original request selects the later vocabulary.
	# A private direction and the character's speech are never carried.
	request.topic=text
	t.customer=weakref(service.player())
	last={"customer":t.customer,"id":t.id,"epoch":t.epoch,"turn":t.turn,"actor":t.actor,"rev":t.rev,"order":request.duplicate(true),"until":service.now+120.}
	t.order=request


func previous(service:Node,t:Dictionary,text:String)->void:
	var source:=last
	last={}
	if not is_instance_valid(service.player()) or not service.allowed("kitchen") or not service.allowed("stations") or t.has("offer"):return
	if source.get("id")!=t.id or source.epoch!=t.epoch or source.turn+1!=t.turn or source.rev!=t.rev:return
	if source.actor.get_ref()!=t.actor.get_ref() or service.now>=source.until:return
	var direct:=text.split("\n",false,1)
	if direct.is_empty() or not TRIP._has(direct[0].to_lower(),r"\b(?:agree|accept|say yes|carry out|comply|do (?:it|that|what))\b"):return
	if source.customer==null or source.customer.get_ref()!=service.player():return
	t.customer=source.customer
	t.order=source.order
	# No consent or old spending limit crosses a private message.
	t.order.limit=0


static func bind_order(t:Dictionary,menu:Dictionary)->void:
	if not t.has("order"):return
	var proposal:Dictionary=t.order
	t.erase("spending")
	if proposal.get("collect",false):menu.erase("buy")
	else:menu.buy={"item":[proposal.item],"amount":[proposal.amount]}
	menu.give_item={"item":[proposal.item],"amount":[proposal.share],"to":["player"]}


static func instructions(row:Dictionary)->String:
	if row.get("collect",false):
		return "You already have "+str(row.share)+" × "+row.item+" paid for and set aside for the player. If agreeing, give_item hands it over within reach. No new purchase."
	var line:="If accepting, submit the full program with your spoken reply. "
	if row.has("counter"):line+="The nearest counter with it is the "+str(row.stall)+" of Cloudsdale, about "+str(row.counter)+" m from you. "
	if row.has("distance"):line+="Public destination '"+row.place+"' is about "+str(row.distance)+" m away. "
	line+="Travel is separate. buy requires a counter within "+str(int(RANGE_METRES))+" m before the call. "
	line+="Requested item '"+row.item+"', buy "+str(row.amount)+", give_item "+str(row.share)+" to 'player'. You keep the rest. "
	line+="buy returns a Boolean. It walks to a nearby counter, checks stock and price, pays from your purse and steps outside. No search through walls. A paid delivery needs a separate give_item near the player. "
	if row.limit==0:
		line+="Ask in your spoken acceptance whether you may spend "+str(row.estimate)+" bits total from your purse. Ask only that one question, at the end. The program waits for the player's spoken confirmation before starting."
	elif row.get("after_price",false):line+="You asked about cost. The player agreed to your limit of "+str(row.limit)+" bits total from your purse. You haven't begun. Include your full program now if you agree."
	else:line+="Limit "+str(row.limit)+" bits total. Don't ask for another confirmation."
	return line

