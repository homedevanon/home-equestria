extends RefCounted
## An index into the catalogue for this conversation. Every entry below
## is an explanation to offer the writer, never a plan, grant or target.
## The same selection feeds each notation, including compact cards.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const TRIP:=preload("res://world/companions/outing_request.gd")
const API:=preload("res://world/companions/authoring/operation_names.gd")
const ANIMALS:=["animal","animals","rabbit","bunny","kitten","cat","cats","dog","dogs","puppy","pets","lizard","skink","alligator","gator"]
# Direct indices for bindings. Many unrelated operations take the same
# kinds of observations. Show how to get one without adding unrelated
# effects. Look up transitive producers in the *current* ticket only.
const SOURCES:={
	"place":"place","door":"find_door one","physical":"one","event":"watch one",
	"person":"one","pony":"one","object":"one","seat":"one seats",
	"seat_pair":"seats","instrument":"find_instrument","copy":"copy",
	"surface":"surface","batch":"cook","group":"guests","site":"agreed_site"
}
# Some required inputs have an opaque handle in the original owner
# schema or a more specific source than their general handle type.
const ACQUIRE:={
	"display":"find_item find_surfaces","collect":"find_item","find_surfaces":"find_item",
	"borrow_player":"one","look":"one","borrow_copy":"find_copy find_book",
	"fly_to":"place mark_position exit go","play":"find_instrument go",
	"circle_over":"one","choices":"one check","use":"one choices check",
	"offer":"guests cook","available":"guests","propose":"until",
	"cross":"hold release","hold":"find_door release","release":"find_door"
}
const TOPICS:=[
	[ANIMALS,"one all check choices use"],
	[["home","house","bed","nap","sleep","bedtime"],"go_home go_to_bed"],
	[["rise","wake","awaken","hooves","feet"],"wake_up stand"],
	[["dress","frock","clothing","wear","remove","accessory","outfit","scarf","socks","hat","glasses","goggles","clothes"],"take_off put_on"],
	[["call","summon","fetch","send"],"call_pony send_pony"],
	[["hover","hovering","float"],"hover land"],
	[["land","landing","descend","touchdown"],"land"],
	[["circle","circles","circling","orbit"],"circle_over"],
	[["mark","position","coordinates"],"mark_position"],
	[["lie","lying","lay","laying","rest"],"lie_down stand"],
	[["sit","sitting","ground","floor"],"sit_down stand"],
	[["stand","rise"],"stand"],
	[["fly","flies","flying","flight","flew","aerial","soar"],"fly_to"],
	[["acrobatics","airshow","trick","tricks","stunt","stunts","loop","backflip","rainboom","sonic","barrel","roll","flyby","dive","maneuver","maneuvers","backflips","loops","aerobatics","flip"],"trick air_show"],
	[["station","offerings","buy","actions","stall","choose","choice","choices","interact","activate","watering","tool","pump","purchase","ring","bell","machine","operate","press","workstation","work","function","capabilities"],"one all check choices use go"],
	[["look","surroundings","investigate","inspect","see","looked","objects","who","whose","notice","changed","holding","wearing","hand","furniture","things","owns","doing","nearby","discover","observe","hands","used","examine","compare","measure","closest"],"survey one all check"],
	[["door","gate","gatehouse","doorway","cross","opening","entrance","latch"],"one find_door go face hold cross release until"],
	[["exit","outside","outdoors"],"exit go join leave"],
	[["watch","arrive","arrives","arrival","knock","noise","hear","heard","enters","visitors","someone","leaves","sound","departure","entered","came"],"watch who face check one all"],
	[["seat","seats","stool","chair","chairs","sit","sitting","bench","occupied","spots","pair","seated"],"seats all one check go sit stand until"],
	[["shelf","surface","book","copy","window","sill","windowsill","table","sideboard","desk","cup","teacup","plate","counter","borrowed","fits","fit","top"],"surface check go copy put take"],
	[["cook","kitchen","flour","ingredients","food","fritter","porridge","toast","supper","breakfast","pancakes","recipe","portion","meal","bake","dish","serving"],"pantry capacity cook eat set_out"],
	[["pantry","kitchen","cupboard","ingredients","stock"],"pantry capacity check_pantry"],
	[["stove","pan","appliance","kitchen","cook"],"find_stove"],
	[["serve","portion","serving","plate"],"serve"],
	[["pan","stove","prep"],"prepare_pan"],
	[["eat","bite"],"eat"],
	[["face","look","see","point","pony","awake","sleepy","nearest","staring","eyes","sale","apples","food","snack","thing","sleeping"],"face one all check go"],
	[["lead","guide","shop","bookshop","bookstore","market","station","way","bakery","library","tour","destination","restaurant","spa","hayburger"],"place lead go"],
	[["dismissed","apart","goodbye","bye","regroup","catch","rejoin"],"leave regroup"],
	[["seconds","second","minute","delay","pause","moment"],"delay until"],
	[["step","pace","steps","move","scoot","aside","shift","metre","metres","meter","meters"],"step"],
	[["spa","treatment","dine","hooficure","restaurant","hayburger","lunch"],"visit finish"],
	[["farm","garden","fence","plant","water","watering","weed"],"garden"],
	[["boulder","rock","stone"],"show_boulder"],
	[["magic","fireworks","performance","stage"],"magic_show"],
	[["write","letter","scroll","post","celeste"],"send_letter"],
	[["play","playing","melody","harp","piano","instrument","music","song","tune"],"find_instrument play"],
	[["quiet","silence","silent","peace","quietly","silently"],"quiet_time"],
	[["pottery","glaze","kiln","clay","wheel","pot","ceramics"],"find_wheel spin shape adjust_clay fire swap"],
	[["loan","lend","accept","borrow","book","volume","copy","lender","borrower","borrowed","lent"],"copy one check offer_copy accept_copy hand_back collect_return"],
	[["loan","reading","read","book","bookmark","page","pages","volume","chapter"],"find_book find_copy borrow_copy read turn_page pass_turn close_book share_book return_copy"],
	[["train","railway","station","departure","timetable","express","railroad"],"departure travel"],
	[["vase","display","keepsake","shelf","shelves"],"find_item find_surfaces look collect display pack give_back"],
	[["vase","lend","borrow","borrowed","holding"],"one look borrow_player give_back"],
	[["cider","sip","toast","drink","mug","glass","water"],"sip toast water"],
	[["wash","bath","bathe","washing","brush","mane","shampoo","soak","tub"],"propose until wash stop_wash bathe leave_bath turn_around"]
]


static func intersects(subjects:Array,terms:PackedStringArray)->bool:
	for label:String in subjects:
		if label in terms:return true
	return false


static func tokens(words:String)->PackedStringArray:
	var text:=words.to_lower()
	for c:String in ".,!?'’–-:/()\"\n\t":text=text.replace(c," ")
	var terms:=text.split(" ",false)
	# "Your pet" requests the animal reference. A request to pet a
	# friend or directions to a pet shop should not expand this card.
	if "pet" in terms:
		for i in range(1,terms.size()):
			if terms[i]!="pet" or terms[i-1] not in ["my","your","his","her","our","their","s","a","the","that","this","which"]:continue
			if i+1<terms.size() and terms[i+1] in ["shop","bowl","food","name","store","bed","peeve"]:continue
			terms.append("pets")
			break
	for word:String in terms.duplicate():
		if word.length()>4 and word.ends_with("s"):terms.append(word.trim_suffix("s"))
		if word.length()>4 and word.ends_with("ies"):terms.append(word.trim_suffix("ies")+"y")
		if word.length()>5 and word.ends_with("ing"):
			terms.append(word.trim_suffix("ing"))
			terms.append(word.trim_suffix("ing")+"e")
		if word.length()>5 and word.ends_with("ed"):
			terms.append(word.trim_suffix("ed"))
			terms.append(word.trim_suffix("d"))
	return terms


static func explicit(terms:PackedStringArray)->bool:
	for term:String in terms:
		if term.contains("_") and C.ACTIONS.has(API.canonical(term)):return true
	return false


static func _names(support:Dictionary,terms:PackedStringArray,wanted:Array)->void:
	for name:String in support:
		# Names retain their exact spelling even when the argument or
		# operation under discussion is new to the topic list.
		var spec:Dictionary=support[name]
		var public_name:=API.display(name,"python",false)
		if (public_name.contains("_") and public_name in terms) or (name.contains("_") and name in terms):
			wanted.append(name)
		elif name in terms and name in ["join","visit","serve","eat","sit","wait","step","follow","delay","survey","play","regroup","stand","wash","read","lead","land","check","release","propose","swap"]:wanted.append(name)
		if spec.owner.contains("_") and spec.owner in terms:wanted.append(name)
	if not support.has("trick"):return
	var moves:Variant=support.trick.slots.move.domain
	var hits:=0
	if moves is Array:
		for move:String in moves:
			if move=="circle" and intersects(["around","over","orbit","me"],terms):continue
			if move in terms or move.contains("_") and (" "+" ".join(terms)+" ").contains(" "+move.replace("_"," ")+" "):
				wanted.append("trick")
				hits+=1
	if hits>1:wanted.append("air_show")


static func _eligible(name:String,spec:Dictionary,t:Dictionary)->bool:
	var frame:Dictionary=t.get("walk",{})
	var mode:String=frame.get("kind","")
	if name=="invite_tea":return frame.get("plans",false)
	if name=="buy" and (t.get("order",{}).get("collect",false) or not t.has("spending") and not t.has("order")):return false
	if name=="give_item" and not t.has("order"):return false
	if mode=="inquiry" and spec.owner not in TRIP.SENSE:return false
	if mode=="glance" and spec.owner not in TRIP.SENSE+["face"]:return false
	return name not in C.REQUEST_ONLY


static func _expand(wanted:Array,support:Dictionary,t:Dictionary)->Array:
	var selected:={}
	var i:=0
	while i<wanted.size():
		var name:String=wanted[i]
		i+=1
		if selected.has(name) or not support.has(name):continue
		var spec:Dictionary=support[name]
		if not _eligible(name,spec,t):continue
		selected[name]=true
		if t.has("booking"):continue
		if ACQUIRE.has(name):
			wanted.append_array(ACQUIRE[name].split(" "))
			continue
		for field:Dictionary in spec.slots.values():
			if not field.required or not SOURCES.has(field.type):continue
			# Walking to an already bound place, instrument, exit or
			# door needs no generic search. This is only a reference.
			if name=="go" and (selected.has("one") or intersects(["place","exit","find_door","find_instrument","seats","surface"],PackedStringArray(wanted))):continue
			wanted.append_array(SOURCES[field.type].split(" "))
	var chosen:=[]
	for name:String in support:
		if selected.has(name):chosen.append(name)
	return chosen


static func select(t:Dictionary,terms:PackedStringArray,service:Node,support:Dictionary)->Array:
	var walk:String=t.get("walk",{}).get("kind","")
	# A commitment is already a narrow, individually checked signature set.
	if t.has("booking"):
		var delayed:=[]
		for name:String in support:
			if name not in ["one","all","check"] or t.booking.get("scope")=="garden":delayed.append(name)
		return _expand(delayed,support,t)
	if walk=="guide" and t.walk.has("purpose") and not t.has("order"):
		return _expand(["place","lead"],support,t)
	var wanted:=[]
	if t.get("order",{}).get("collect",false):wanted.append("give_item")
	elif t.has("order"):wanted.append_array(["buy","give_item","place"])
	for group:Array in TOPICS:
		if intersects(group[0],terms):wanted.append_array(group[1].split(" "))
	_names(support,terms,wanted)
	if t.get("walk",{}).get("plans",false):wanted.append("invite_tea")
	if ("take" in terms and "off" in terms or "put" in terms and "on" in terms) and not intersects(["book","copy","table","shelf","counter","sill","floor","sideboard"],terms):wanted.append_array(["put_on","take_off"])
	if walk=="guide":wanted.append_array(["place","lead"])
	if walk=="glance":wanted.append_array(["one","check","face"])
	if intersects(["stay","keep","wait","stand","walk"],terms) and intersects(["right","left","beside","side","behind"],terms):wanted.append("follow")
	if walk=="along" or intersects(["along","together","join","follow","trail","come","coming","behind","wanna","company"],terms) or "walk" in terms and intersects(["left","right","with","beside","me"],terms) or "side" in terms and "stay" in terms:wanted.append_array(["follow","wait"])
	if intersects(["along","together","join"],terms):wanted.append("join")
	if intersects(["stand","stay","put","stop","wait","waits","pause","until","beside","second","seconds","there","here","waited","hold","remain"],terms):wanted.append("wait")
	if intersects(["go","walk","reach","approach","near","toward","beside"],terms):wanted.append("go")
	if intersects(["out","exit","outside","air"],terms) and intersects(["get","go","let","head","first","outside","exit","way"],terms):wanted.append_array(["exit","join","go","wait"])
	if intersects(["around","changed","inspect","survey","investigate","holding","wear","wearing","hand"],terms):wanted.append_array(["survey","one","all","check"])
	if intersects(["furniture","surfaces","furnishings"],terms):wanted.append("surface")
	if intersects(["guests","household"],terms):wanted.append_array(["guests","available","survey"])
	if intersects(["end","back","stop","away","routine","cancel","off","leave"],terms) or service.paired(t.id):wanted.append("leave")
	if intersects(["visible","pony","chair","table","seat","apple","nearest","item","look"],terms):wanted.append_array(["one","all","check"])
	if "buy" in terms and t.has("spending"):wanted.append("buy")
	if intersects(["use","apply"],terms):wanted.append_array(["choices","use"])
	if intersects(["release","through","cross","latch"],terms) or "hold" in terms and intersects(["gate","door","open","entrance"],terms):wanted.append_array(["hold","release","cross","go","one","find_door"])
	if intersects(["until","when","arrive","wait"],terms):wanted.append("until")
	if t.tools.has("answer"):wanted.append_array(["answer","follow"])
	if intersects(["pair","spots","members","two","both","adjacent","together"],terms) and "seats" in wanted:wanted.append("seat_members")
	if intersects(["invite","invitation","ask","ask_me"],terms) and intersects(["me","us","join"],terms):wanted.append("propose")
	if "bed" in terms and "out" in terms:wanted.append("wake_up")
	if "hooves" in terms and "back" in terms:wanted.append("stand")
	if intersects(["check","enough","anything","can","could"],terms) and "cook" in terms:wanted.append("check_pantry")
	if "who" in terms and intersects(["came","arrive","entered","left","heard","made"],terms):wanted.append_array(["who","watch"])
	if "return" in terms and intersects(["to","here","us","me","group","company"],terms):wanted.append("regroup")
	if intersects(["pony","friend","her","him","them"],terms) and intersects(["come","approach","here","over","walk","bring","ask"],terms):wanted.append_array(["call_pony","send_pony"])
	if "back" in terms and intersects(["come","catch","together","regroup"],terms):wanted.append("regroup")
	if "air" in terms and intersects(["by","sky","flight","via","show"],terms):
		if "show" in terms:wanted.append_array(["air_show","trick"])
		else:wanted.append("fly_to")
	if "down" in terms and intersects(["come","ground","touch"],terms):wanted.append("land")
	if "sky" in terms and intersects(["to","through"],terms):wanted.append_array(["fly_to","place"])
	if "away" in terms and "put" in terms:wanted.append("pack")
	if "back" in terms and "borrow" in terms:wanted.append("give_back")
	if "held" in terms or "holding" in terms:wanted.append("look")
	if "library" in terms and not intersects(["fly","air","lead","walk","go"],terms):wanted.append_array(["find_book","find_copy","return_copy","borrow_copy","read"])
	# A raised glass and a slice of toast have unrelated prerequisites.
	# Include the consent path only if the current ticket can offer it.
	var recipe:=intersects(["breakfast","bread","garden","cook","eat","bake","fritter","recipe","supper","plate","butter","portion"],terms)
	var glasses:=intersects(["mug","glass","cider","cheers","raise","drink"],terms)
	var round_request:=("toast" in terms and (glasses or not recipe)) or glasses and intersects(["raise","share","together","cheers"],terms)
	var ask_round:bool=round_request and support.has("toast") and not service.agreed(t.id,"drink")
	var can_ask:bool=support.has("propose") and "drink" in t.tools.get("propose",{}).get("activity",[])
	if ask_round and can_ask:wanted.append("propose")
	var focused:=[]
	var book:=intersects(["book","copy","volume","page","library","chapter"],terms)
	var library:bool="library" in terms or "shelf" in terms
	var trade:=("check" in terms and "out" in terms and book) or intersects(["lend","lent","loan","borrow","offer","accept","return","collect","back","checked","owner"],terms)
	var reading:=intersects(["read","reading","close","shut","open","turn","page","pages","flip","share","volume","chapter","bookmark"],terms)
	var furniture:=intersects(["fit","surface","sill","shelf","table","counter","sideboard","put","pick","take","display","move","place","window","windowsill","desk","width","clearance","measure"],terms)
	var dish:=intersects(["cook","eat","prepare","serve","bake","make","breakfast","supper","meal","food","dish","plate","portion","kitchen","pancake","fritter","toast"],terms)
	var stock:=intersects(["ingredients","pantry","flour","stock","enough","butter","egg","how","check","kitchen","recipe"],terms)
	for key:String in wanted:
		if key in focused:continue
		if key=="toast" and (not round_request or ask_round and not can_ask):continue
		if key in ["sip","water"] and recipe and not glasses and not intersects(["sip","water"],terms):continue
		if key in ["cook","check_pantry","set_out","capacity","pantry"] and round_request and not recipe and not stock:continue
		if (key.contains("_") and key in terms) or (API.LONG.has(key) and API.LONG[key] in terms):
			focused.append(key)
			continue
		if key=="go" and "follow" in wanted and not intersects(["to","near","toward","go","approach","there","exit","reach"],terms):continue
		if key=="lead" and walk!="guide" and not intersects(["guide","lead","way","show","tour","ahead"],terms):continue
		if key=="check" and not intersects(["inspect","observe","see","examine","compare","what","who","how","where","whose","is","holding","wearing","measure","which","nearest","survey","find","nearby","around","changed","look","seated","check","free"],terms):continue
		if key=="check" and stock and not intersects(["one","all","survey","watch","choices"],PackedStringArray(wanted)):continue
		if key in ["put","take","surface"] and (book and not furniture or dish and not furniture and not book):continue
		if key in ["close_book","pass_turn","read","share_book","turn_page"] and not reading:continue
		if key in ["borrow_copy","return_copy"] and not (library or trade):continue
		if key in ["find_copy","find_book"] and not (library or reading or "copy" in terms or "find" in terms or "another" in terms):continue
		if key in ["hand_back","collect_return","accept_copy","offer_copy"] and (not trade or library and not intersects(["lend","friend","pony","her","him","us","you","offer","accept"],terms) or not book and not intersects(["lent","loan","lender","lend"],terms)):continue
		if key in ["look","borrow_player","pack","find_item","display","collect","find_surfaces","give_back"] and book and not intersects(["vase","keepsake","gift","held","holding"],terms):continue
		if key=="trick" and book and not intersects(["flight","fly","aerial","loop","backflip","trick"],terms):continue
		if key=="regroup" and book and not intersects(["come","catch","regroup","together"],terms):continue
		if key in ["pantry","capacity"] and not stock and not intersects(["how","count","portions","quantity","servings","enough","ingredients","can","able"],terms):continue
		if key in ["cook","set_out"] and not intersects(["cook","prepare","bake","make","set","out","kitchen","recipe","fritter","pancakes","breakfast","food","hungry","toast","supper"],terms):continue
		if key=="eat" and not intersects(["eat","consume","hungry","bite","food","finish"],terms):continue
		if key=="prepare_pan" and not intersects(["pan","prep","help","together","stove"],terms):continue
		if key=="wake_up" and not intersects(["wake","awaken","bed","sleep","get"],terms):continue
		if key=="leave" and not service.paired(t.id) and not intersects(["cancel","apart","return","stop","dismissed","end","leave"],terms):continue
		if key=="face" and walk!="glance" and not intersects(["look","see","face","point","glance","watch","eyes","toward","stare","turn","gaze"],terms):continue
		if key in ["hold","cross","release"] and not intersects(["hold","keep","open","shut","close","cross","through","release","latch","gate","hands","hooves","let"],terms):continue
		if key in ["watch","who"] and not intersects(["noise","sound","knock","heard","arrival","arrive","arrives","leaves","visitors","watch","hear","enters","someone","entered","came","listen"],terms):continue
		if key=="until" and "propose" not in wanted and not intersects(["until","free","when","whoever","waiting","after","event","arrive","arrived","gets","occupied"],terms):continue
		if key in ["stand"] and not intersects(["stand","rise","up","hooves"],terms):continue
		if key in ["take","copy","put"] and not intersects(["put","place","carry","take","move","pick","back","borrowed","copy","off","book","checked","volume"],terms):continue
		if key in ["call_pony","send_pony"] and intersects(["letter","scroll","mail"],terms) and "pony" not in terms:continue
		if key in ["put_on","take_off"] and intersects(["show","performance","flight","fly","air"],terms) and not intersects(["wear","clothing","glasses","hat","scarf","accessory","outfit","frock","dress"],terms):continue
		if key=="air_show" and not intersects(["air_show","acrobatics","tricks","stunts","airshow","sequence","aerobatics","and","then","show","twice","series","combo"],terms):continue
		if key=="fly_to" and "circle_over" in wanted and not intersects(["to","return","then","after","before","via","and"],terms):continue
		if key=="magic_show" and not intersects(["magic","fireworks","performance","stage","magic_show"],terms):continue
		if key in ["visit","finish"] and "fly_to" in wanted and not intersects(["dine","eat","finish","visit"],terms):continue
		if key=="garden" and not intersects(["plant","garden","watering","farm","fence","weed"],terms):continue
		focused.append(key)
	if dish and not (round_request and not recipe) and not support.has("cook") and "cook" in wanted:focused.append_array(["pantry","capacity"])
	var chosen:=_expand(focused,support,t)
	if chosen.is_empty() and not t.get("walk",{}).get("plans",false):
		var default_keys:=["survey","one","check","follow","wait"]
		chosen=_expand(default_keys,support,t)
	return chosen


## The older wire format names owners directly. Use the same dependency
## graph for it and for an independently budgeted quiet decision.
const INTERESTS:={
	"quiet":["face","watch","who","delay"],
	"friend_arrived":["face","watch","who","seats","go"],
	"free_morning":["pantry","capacity","cook","eat","set_out","go"],
	"home_arrival":["exit","surface","go","seats","sit"],
	"shift_end":["go","go_home","seats","sit","leave"],
	"after_trip":["place","exit","go","stand"],
	"book_found":["copy","find_book","find_copy","surface","go","read"],
}


## Use the same saved example that the resident will see. Discover
## the referenced operations from instructions, never from prose or
## the contents of a note. The actual menu bounds every suggestion.
static func _review(rows:Variant,owners:Dictionary,depth:=0)->void:
	if depth>C.VM.MAX_DEPTH or not rows is Array:return
	for row:Variant in rows.slice(0,C.VM.MAX_NODES):
		if not row is Dictionary:continue
		if C.VM.identifier(row.get("tool")):owners[row.tool]=true
		for slot:String in ["then","else","do","fail"]:
			if row.get(slot) is Array:_review(row[slot],owners,depth+1)


static func _related(t:Dictionary,ops:Dictionary,wanted:Array,service:Node)->void:
	if not t.has("reviewing"):return
	var used:={}
	_review(t.reviewing.get("steps"),used)
	var domains:={}
	for name:String in ops:
		var owner:String=ops[name].owner
		if owner not in used:continue
		wanted.append(name)
		var handler:Variant=service.handlers.get(owner)
		if handler!=null:domains[handler]=true
	# Show relevant ways to obtain inputs and renewed agreement when
	# reviewing a familiar activity, including extension adapters.
	for handler:RefCounted in domains:
		if not handler.invitations(t.id,t.actor.get_ref()).is_empty():wanted.append("propose")
	for name:String in ops:
		var info:Dictionary=ops[name]
		if info.owner in used or not service.handlers.get(info.owner) in domains:continue
		if not info.effects in ["read","read current supplies"]:continue
		if wanted.size()>=22:break
		wanted.append(name)
		if name.begins_with("find_") and info.out!="" and info.out!="list":wanted.append("go")


static func documented(t:Dictionary,words:String,service:Node,event:Dictionary={})->Dictionary:
	var menu:Dictionary=t.tools
	if t.has("touch"):return menu.duplicate()
	if t.get("walk",{}).get("kind") in ["story","other","farewell","report"]:return {}
	var ops:=C.list(menu)
	var terms:=tokens(words)
	var keys:=[]
	if event.is_empty():keys=select(t,terms,service,ops)
	else:
		var topic:String=event.event
		var wanted:=["survey","one","check"]
		if event.get("retries",0)>0:
			var last:String=str(event.get("last",""))
			for key:String in ops:
				if ops[key].owner==last:wanted.append(key)
			if topic in ["occupied","no_seats"]:wanted.append_array(["seats","until","sit"])
			if topic in ["too_narrow","no_space"]:wanted.append("surface")
			if topic in ["unreachable","no_door"]:wanted.append_array(["find_door","exit"])
			wanted.append_array(["go","wait","delay"])
		else:
			wanted.append_array(INTERESTS.get(topic,[]))
			_related(t,ops,wanted,service)
		keys=_expand(wanted,ops,t)
	var subset:={}
	for key:String in keys:
		var owner:String=ops[key].owner
		subset[owner]=menu[owner]
	# Tools registered for the old wire by an extension have no entry
	# in the block index. Keep those supplied by the current context.
	for owner:String in menu:
		if not C.known(owner):subset[owner]=menu[owner]
	if subset.is_empty() and not event.is_empty() and menu.has("find"):subset.find=menu.find
	return subset

