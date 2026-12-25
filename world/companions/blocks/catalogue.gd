extends RefCounted
## One authoring catalogue. A live ticket supplies the value domains of
## these slots, including any restrictions a venue, mod or turn imposed.
## A row is unavailable without its owning tool. Control flow is compiled
## to the same checked VM. No reflective lookup of a method or file name.
const VM:=preload("res://world/companions/program.gd")
# Human verb followed by positional slots ($name) and named slots
# (word:slot). Its key is the short spelling. A type after @ further
# restricts a handle or number in the existing game schema.
# [readable template, owner operation, return type, contract, example]
# These names could be personal or mod definitions before their native
# forms were added. A previous definition never gains the new effect.
# A single witnessed invitation can add just one of these verbs to
# a turn. None is registered on the general or saved-program menu.
const OPTIONAL_MODULES:={"show_boulder":"maud_frock"}
## Accepted by keyword and not advertised. An object's own name is
## ordinarily written as the kind.
const KEYWORDS:={"one":["called"],"all":["called"]}
const REQUEST_ONLY:=["give_ride","hug","rest_head","sit_lap","belly_rub","roll_over","lie_beside","switch_sides","help_dress"]
const ADDITIONS:=["struck","wielder","everyone","nearby","affect","relieve","launch","show_boulder","give_item","give_ride","meeting_partner","offer_copy","accept_copy","hand_back","collect_return","air_show","magic_show","send_letter","hug","rest_head","sit_lap","belly_rub","roll_over","lie_beside","switch_sides","help_dress","go_home","go_to_bed","wake_up","take_off","put_on","call_pony","send_pony","land","circle_over","hover","sit_down","lie_down","mark_position","fly_to","trick"]
const ACTIONS:={
	"struck":["who it struck","struck","person","wield","struck()"],
	"wielder":["who holds it","wielder","person","wield","wielder()"],
	"everyone":["everyone","everyone","person","wield","everyone()"],
	"nearby":["everyone nearby","nearby","list:person","wield","nearby()"],
	"affect":["affect $target@person with:effect for:hours","affect","","imagine","affect(struck(),with=hiccups)"],
	"relieve":["relieve $target@person of:effect","relieve","","imagine","relieve(struck())"],
	"launch":["launch $target@person speed:speed","launch","","impulse","launch(struck(),speed=12)"],
	"show_boulder":["show boulder","show_boulder","","personal","show_boulder()"],
	"magic_show":["magic show","magic_show","","stage","magic_show()"],
	"send_letter":["send letter $to","send_letter","","mail","send_letter(celeste)"],
	"give_ride":["give ride to:to via:via","give_ride","","passenger","give_ride(to=canterlot,via=back)"],
	"hug":["hug","hug","","contact","hug()"],
	"rest_head":["rest head","rest_head","","contact","rest_head()"],
	"sit_lap":["sit on lap","sit_lap","","contact","sit_lap()"],
	"belly_rub":["belly rub","belly_rub","","contact","belly_rub()"],
	"roll_over":["roll over","roll_over","","contact","roll_over()"],
	"lie_beside":["lie beside","lie_beside","","contact","lie_beside()"],
	"switch_sides":["switch sides","switch_sides","","contact","switch_sides()"],
	"help_dress":["help dress","help_dress","","contact","help_dress()"],
	"go_home":["go home","go_home","","walk","go_home()"],
	"go_to_bed":["go to bed in:bed","go_to_bed","","rest","go_to_bed(own)"],
	"wake_up":["wake up","wake_up","","posture","wake_up()"],
	"take_off":["take off $kind","take_off","","wear","take_off(scarf)"],
	"put_on":["put on $kind","put_on","","wear","put_on(scarf)"],
	"call_pony":["call pony $pony@pony","call_pony","","peer","call_pony(one(pony,awake))"],
	"send_pony":["send pony $pony@pony to:target@person","send_pony","","peer","send_pony(one(pony,awake),one(player))"],
	"sit_down":["sit down","sit_down","","posture","sit_down()"],
	"lie_down":["lie down","lie_down","","posture","lie_down()"],
	"mark_position":["mark position","mark_position","place","sense","mark_position()"],
	"fly_to":["fly to $target@place via:via","fly_to","","air","fly_to(place(market))"],
	"land":["land","land","","air","land()"],
	"circle_over":["circle over $target@physical","circle_over","","air","circle_over(one(player))"],
	"hover":["hover for:seconds","hover","","air","hover(2)"],
	"air_show":["air show $moves","air_show","","air","air_show([loop,backflip])"],
	"trick":["perform $move","trick","","air","trick(loop)"],
	"follow":["follow player on:side to:to via:via","follow","","walk","follow(left)"],
	"lead":["lead player to $target@place","lead","","walk","lead(place(cafe))"],
	"go":["walk to $target@physical","approach","","walk","go(gate)"],
	"step":["step $direction for:metres","step","","walk","step(back_left,1)"],
	"face":["face $target@physical","face","","glance","face(one(pony,awake))"],
	"wait":["wait for:seconds","wait","","stay","wait(15)"],
	"delay":["delay $seconds","delay","","timer","delay(2)"],
	"leave":["leave company","leave","","leave","leave()"],
	"regroup":["regroup","regroup","","walk","regroup()"],
	"hold":["hold open $target@door","hold_open","","door","hold(gate)"],
	"release":["release $target@releasable","release","","release","release(gate)"],
	"cross":["wait until player crosses $target@door for:seconds","wait_for","bool","cross","cross(gate,30)"],
	"until":["wait until $event on:target for:seconds","wait_for","bool","timer","until(awake,seconds=10)"],
	"watch":["watch $event for:seconds","watch_event","event","watch","watch(arrival,15)"],
	"survey":["look around for:kind within:within","survey","list:object","sense","survey(nearby)"],
	"one":["find nearest $kind where:where within:within near:near at:site@site side:side","find","one","sense","one(pony,awake)"],
	"all":["find all $kind where:where within:within near:near at:site@site side:side","find","list","sense","all(food,edible)"],
	"check":["inspect $target@object","inspect","report","sense","check(target)"],
	"who":["subject of $target@event","subject","person","sense","who(event)"],
	"place":["find place $place","find_place","place","sense","place(cafe)"],
	"exit":["find exit","find_exit","exit","sense","exit()"],
	"seat_members":["members of $target@seat_pair","seat_members","list:seat","sense","seat_members(pair)"],
	"seats":["find seats for:party near:near","find_seats","list:seat","sense","seats(2,home)"],
	"sit":["sit on $target@seat","sit","seat","seat","sit(chair)"],
	"stand":["stand","stand","","stand","stand()"],
	"surface":["find surface $kind for:fit near:near item:item@item mode:mode","find_surface","surface","measure","surface(table,cup)"],
	"meeting_partner":["find agreed person","meeting_partner","pony","location","meeting_partner()"],
	"offer_copy":["offer copy $item@copy to:pony@pony","offer_copy","","propose_loan","offer_copy(copy(),one(pony,awake))"],
	"accept_copy":["accept book from:pony@pony","accept_copy","","take_loan","accept_copy(one(pony,awake))"],
	"hand_back":["hand back $item@copy to:pony@pony","hand_back","","hand_over","hand_back(copy(),one(pony,awake))"],
	"collect_return":["collect return from:pony@pony","collect_return","","hand_over","collect_return(one(pony,awake))"],
	"copy":["find borrowed book","loan_copy","copy","loan","copy()"],
	"put":["put $item@copy on:target@surface","put_copy","","put","put(book,top)"],
	"take":["pick up $item@copy","take_copy","","take","take(book)"],
	"guests":["find awake guests","guests","list:guest","group","guests()"],
	"pantry":["inspect pantry","pantry","pantry","stock","pantry()"],
	"capacity":["capacity for $recipe mode:mode","capacity","number","stock","capacity(apple_fritter)"],
	"cook":["cook $recipe for:servings@whole group:group@group mode:mode","cook","batch","cook","cook(apple_fritter,2)"],
	"offer":["offer $batch@batch to:guest@person","offer_portion","","offer","offer(batch,guest)"],
	"available":["check guest $guest@person","eligible","bool","group","available(guest)"],
	"set_out":["set out $target@batch","set_out","","display","set_out(batch)"],
	"note":["note $status $count@whole","note","","note","note(shortage,1)"],
	"visit":["visit $activity","visit","","venue","visit(dine)"],
	"finish":["finish visit","finish_visit","","finish","finish()"],
	"agreed_site":["agreed site","agreed_site","site","location","agreed_site()"],
	"choices":["choices for $target@object","choices","list:choice","sense","choices(stall)"],
	"use":["use $target@object for:action with:with_item@object amount:amount@whole price:price@whole of:item","use","","apply","use(bed,water,can)"],
	"garden":["garden $job","garden","","job","garden(water)"],
	"eat":["eat $recipe","eat","","eat","eat(garden_toast)"],
	"answer":["answer $choice","answer","","invite","answer(yes)"],
	"join":["join company","join","","stay","join()"],
	"propose":["propose $activity","propose","","invite","propose(seat)"],
	"sip":["sip drink","sip","","drink","sip()"],
	"toast":["raise toast","toast","","drink","toast()"],
	"water":["drink water","water","","drink","water()"],
	"borrow_player":["borrow from player $target","borrow_player","","borrow","borrow_player(vase)"],
	"collect":["collect $item","collect","","collect","collect(vase)"],
	"find_item":["find item $type from:gift_from which:which","find_item","item","sense","find_item(vase)"],
	"find_surfaces":["find surfaces for $item near:near only:only","find_surfaces","list:surface","measure","find_surfaces(vase)"],
	"look":["look at $target","look","","glance","look(vase)"],
	"pack":["pack item","pack","","collect","pack()"],
	"display":["display $item on:target@surface face:face","place","","put","display(vase,top)"],
	"give_back":["return item","return","","return_item","give_back()"],
	"buy":["buy $item amount:amount","buy","bool","purchase","buy(egg)"],
	"give_item":["give item $item amount:amount to:to","give_item","bool","handover","give_item(cupcake,amount=1,to=player)"],
	"check_pantry":["check pantry","check_pantry","","stock","check_pantry()"],
	"find_stove":["find stove","find_stove","stove","sense","find_stove()"],
	"serve":["serve $recipe","serve","","serving","serve(garden_toast)"],
	"find_instrument":["find instrument kind:kind","find_instrument","instrument","sense","find_instrument(harp)"],
	"play":["play $target@instrument notes:notes pace:pace","play","","music","play(harp,[C,E,G])"],
	"quiet_time":["quiet time for:seconds","quiet_time","","quiet","quiet_time(30)"],
	"invite_tea":["invite for tea","invite_tea","","invite","invite_tea()"],
	"find_door":["find doorway","find_door","door","sense","find_door()"],
	"prepare_pan":["prepare pan $role","prepare_pan","","pan","prepare_pan(prep)"],
	"departure":["check departure","departure","","rail_info","departure()"],
	"travel":["travel to:to","travel","","rail","travel(mountain)"],
	"borrow_copy":["borrow book $target","borrow_copy","","borrow","borrow_copy(book)"],
	"close_book":["close book","close_book","","read","close_book()"],
	"find_book":["find book","find_book","copy","sense","find_book()"],
	"find_copy":["find matching book","find_copy","copy","sense","find_copy()"],
	"pass_turn":["pass turn","pass_turn","","read","pass_turn()"],
	"read":["read book","read","","read","read()"],
	"return_copy":["return book","return_copy","","return_item","return_copy()"],
	"share_book":["share book from:start","share_book","","read","share_book(here)"],
	"turn_page":["turn page $direction","turn_page","","read","turn_page(next)"],
	"adjust_clay":["adjust clay $part by:amount","adjust_clay","","clay","adjust_clay(neck,0.5)"],
	"find_wheel":["find wheel","find_wheel","wheel","sense","find_wheel()"],
	"fire":["fire clay","fire","","clay","fire()"],
	"shape":["shape clay $form finish:finish","shape","","clay","shape(bottle)"],
	"spin":["spin wheel pace:pace","spin","","clay","spin(steady)"],
	"swap":["swap roles","swap","","clay","swap()"],
	"bathe":["bathe for:seconds","bathe","","bath","bathe(25)"],
	"leave_bath":["leave bath","leave_bath","","bath","leave_bath()"],
	"stop_wash":["finish washing","stop_wash","","bath","stop_wash()"],
	"turn_around":["turn around","turn_around","","bath","turn_around()"],
	"wash":["wash part:part","wash","","bath","wash(mane)"]
}
# Shared execution contracts are attached to every instance, including
# the cancellation path. Costs count actual dispatches, never model calls.
const CONTRACTS:={
	"wield":["a figment in use, holder and target settled by the gesture","read","none_seen","forget handles"],
	"imagine":["a figment's own declared effect and an actual character","add or end one bounded story condition, never an action","none_seen,not_for_children,too_many,unavailable","keep conditions until their own end"],
	"impulse":["a loose body the figment struck","one engine-bounded push","unavailable,busy,no_space","let the body land"],
	"personal":["own object, free stance, listener nearby","display then stow the object","interrupted,target_changed,timeout,unavailable","stow only this gesture"],
	"rest":["own vacant bed, free actor","walk to bed and settle","busy,unavailable,did_not_arrive,permission_revoked","withdraw the matching bedtime request"],
	"wear":["one of your own wearable pieces","change one attached accessory","unavailable,missing_item,target_changed,no_fit","keep completed wardrobe changes"],
	"peer":["perceived, awake and available resident with access","ask to approach and wait for arrival","busy,asleep,unreachable,target_changed,out_of_sight","withdraw only the matching request and temporary room access"],
	"stage":["eligible performer, clear weather, free time window and no paid booking","announce public event once","unavailable","retain a published event"],
	"mail":["available writer, named recipient","write a scroll and send by fire","letter_not_sent,busy,unavailable","discard an unsent scroll"],
	"passenger":["one addressed passenger request, exact provider and destination, consent, available daylight or qualified friend","schedule a balloon round trip or board a consenting flyer","ride_unavailable,no_city_landing,not_friends,changed_rider,permission_revoked","cancel the same day step or land the actual passenger"],
	"contact":["matching addressed request, current speaker and physical owner","request one pose or embrace","permission_revoked,busy,declined","release through the same contact owner"],
	"posture":["free actor, suitable footing","change posture","busy,posture_changed,unavailable","stop own transition"],
	"air":["wings, free actor, clear outdoor route","fly and verify landing","no_flight,no_clear_flight_path,takeoff_indoors,figure_not_completed,did_not_arrive","land safely and abort remaining steps"],
	"sense":["local observation","read","none_seen,target_changed","forget handles"],
	"walk":["free navigator and reachable route","move","busy,unreachable,wrong_destination","stop own order"],
	"glance":["visible target","temporary gaze","target_changed","release gaze"],
	"stay":["company available","hold position","busy","end agreement"],
	"leave":["current company","end company","not_together","remain apart"],
	"timer":["live task","bounded wait","timeout,target_changed","end wait"],
	"watch":["own live perception","wait for one new event","timeout,unavailable","forget subscription"],
	"door":["reachable unclaimed door","approach if needed, hold latch","busy,unreachable,timeout","release latch"],
	"release":["same held door or just-played instrument","release latch or confirm instrument released","target_changed,busy","release own claim"],
	"cross":["same held door and player","observe actual passage","timeout,withdrawn,target_changed","release latch"],
	"seat":["actual available seat","sit","occupied,target_changed","cancel approach"],
	"stand":["own seat or free posture","stand","busy,posture_changed","release own request"],
	"measure":["observed support and access","read","too_narrow,occupied,unreachable","forget handle"],
	"propose_loan":["witnessed borrower, available copy and recipient","offer a temporary loan","busy,not_carried,out_of_reach","withdraw unaccepted offer"],
	"take_loan":["same witnessed offer and lender","receive the original copy","busy,permission_revoked,save_failed","retain one checkout"],
	"hand_over":["same lender and carried copy, agreed collection or voluntary return","transfer one original checkout","out_of_reach,no_space,target_changed,save_failed","retain one checkout"],
	"loan":["own active loan","read","missing_copy","keep loan"],
	"put":["borrowed copy, clear top, in reach","place same copy","occupied,target_changed,save_failed","retain sole recorded owner"],
	"take":["own placed copy, in reach","pick up same copy","out_of_reach,target_changed,save_failed","retain sole recorded owner"],
	"group":["shared room, awake and eligible","read","away,too_many,unavailable","forget roster"],
	"stock":["own kitchen available","read current supplies","away,unavailable","forget snapshot"],
	"cook":["free pan, current capacity and ingredients","debit once and own batch","busy,shortage,changed_group,save_failed","release pan, keep committed portions"],
	"offer":["own batch and present eligible guest","offer once without force","already_offered,unavailable,missing_serving","retain unaccepted food"],
	"display":["own batch and reachable support","make available","no_space,target_changed","keep committed food"],
	"note":["authorized future task","record silent outcome","save_failed","no retry"],
	"venue":["agreed visit and open service","delegate visit to venue","closed,busy","release booking"],
	"finish":["own visit","leave venue service","unavailable","retain exit"],
	"location":["current agreement with known address","read","permission_revoked,unavailable","forget address"],
	"apply":["matching station, tool, scope, actor and current choice","perform one public choice","unavailable,busy,out_of_reach,changed_price,save_failed","release temporary equipment and keep committed effects"],
	"job":["available job","work on physical target","occupied,target_changed","release work claim"],
	"invite":["live matching invitation or permitted proposal","answer or propose","declined,not_addressed","no inferred acceptance"],
	"drink":["eligible and in reach","use own drink","busy,unavailable,declined","retain committed servings"],
	"borrow":["owner permits the specific loan","borrow one item","no_space,target_changed,declined","keep one recorded owner"],
	"collect":["own accessible object","move own item","occupied,target_changed","retain ledger"],
	"return_item":["active loan","return the same copy","target_changed,save_failed","keep loan until commit"],
	"purchase":["stock, funds and market access","purchase the authorized quantity","no_space,save_failed,unavailable,out_of_stock","no payment retry"],
	"handover":["a purchased item and the agreed recipient in reach","hand over the specified portion","missing_item,out_of_reach,save_failed","keep undelivered items with the buyer"],
	"serving":["owned serving and permission","offer specific dish","missing_serving,declined","retain unclaimed dish"],
	"music":["available instrument, valid notes","play phrase","busy,interrupted","release instrument"],
	"quiet":["available companion","pause together","interrupted","end pause"],
	"pan":["agreed use of pan","prepare at cooker","busy,unavailable","release pan"],
	"rail_info":["accessible timetable","read","unavailable","forget departure"],
	"rail":["valid departure and party","hand over to train","missed,declined","release party claim"],
	"read":["exact book and applicable turn","participate in reading","busy,missing_copy","retain bookmark"],
	"clay":["agreed wheel and active work","participate at wheel","busy,target_changed","release wheel"],
	"bath":["agreed washing activity","use assigned station","declined,occupied","release wash hold"],
	"eat":["owned serving","eat one","missing_serving","retain ledger"]
}
const CONTROLS:={
	"if":["bool","then or else, unknown never grants permission","if ready { done }"],
	"each":["list","iterate at most eight items in order","each x in xs { face(x) }"],
	"repeat":["whole","at most eight iterations","repeat 2 { delay(1) }"],
	"break":["loop","leave this loop only","break"],
	"next":["loop","advance one iteration","next"],
	"let":["value","local binding","n=count(xs)"],
	"try":["block","handle unavailable resources without undoing committed work","try { go(s);sit(s) } else { next }"],
	"else":["operation","recoverable failure only","else ask"],
	"once":["window","authorized one-off task","once tomorrow_morning quietly"],
	"def":["typed inputs","local expansion, no recursion","def glance(p:pony) { face(p) }"],
	"return":["value","return from a custom block","return r.awake"],
	"done":["","end program","done"],
	"ask":["","stop for clarification","ask"],
	"stop":["","cancel this program","stop"]
}
const TERMS:={"total":1,"highest":1,"lowest":1,"reversed_list":1,"any_true":1,"all_true":1,"known":1,"count":1,"only":1,"at":2,"max":2,"min":2,"fact":1}
const PRECEDENCE:={"in":3,"or":1,"and":2,"==":3,"!=":3,">":3,"<":3,">=":3,"<=":3,"+":4,"-":4,"*":5,"/":5,"//":5,"%":5}
const TYPES:=["site","plant","station","animal","choice","watering_can","water_source","guest","pony","person","seat","door","place","event","surface","copy","book","food","batch","number","bool","report","pantry","recipe","object"]
const LIMIT:=8


# Lists keep their element type across a function call. No wildcard
# collection or nested list can stand in for a checked handle or quantity.
static func signature_type(kind:Variant)->bool:
	if not kind is String:return false
	if kind in TYPES:return true
	return kind.begins_with("list:") and kind.trim_prefix("list:") in TYPES and kind.trim_prefix("list:") not in ["report","pantry"]


static func type_label(kind:String)->String:
	return "list["+kind.trim_prefix("list:")+"]" if kind.begins_with("list:") else kind


static func describe(name:String,menu:Dictionary)->Dictionary:
	if not ACTIONS.has(name):return {}
	var spec:Array=ACTIONS[name]
	var owner:String=spec[1]
	if not menu.has(owner) or not menu[owner] is Dictionary:return {}
	var rules:Dictionary=menu[owner]
	var words:=PackedStringArray()
	var slots:={}
	for token:String in spec[0].split(" "):
		if not token.contains(":") and not token.begins_with("$"):
			words.append(token)
			continue
		var prefix:="" if token.begins_with("$") else token.get_slice(":",0)
		var code:=token.substr(1) if prefix=="" else token.get_slice(":",1)
		var key:=code.get_slice("@",0)
		var subtype:=code.get_slice("@",1) if code.contains("@") else ""
		var domain:Variant=rules.get(key,rules.get("?"+key))
		var required:=rules.has(key) or prefix==""
		if name=="surface" and key=="kind":required=false
		if name in ["cross","release"] and key=="target":
			domain="handle"
			required=true
		if domain==null:
			if required:return {}
			continue
		slots[key]={"prefix":prefix,"type":subtype,"required":required,"domain":domain}
	var needs:Array=[owner]
	if name=="hold":needs.append("approach")
	if name=="cross" and "crossed" not in rules.get("event",[]):return {}
	for tool:String in needs:
		if not menu.has(tool):return {}
	var tag:String=spec[3]
	var c:Array=CONTRACTS[tag]
	return {"op":name,"words":words,"slots":slots,"out":spec[2],"owner":owner,"needs":needs,
		"preconditions":c[0],"effects":c[1],"failures":c[2].split(","),"cancel":c[3],"cost":needs.size(),"example":spec[4]}


## A function of the game, on this ticket or not.
static func known(name:String)->bool:
	return ACTIONS.has(name) or ACTIONS.values().any(func(row:Array)->bool:return row[1]==name)


static func list(menu:Dictionary)->Dictionary:
	var out:={}
	for k:String in ACTIONS:
		var row:=describe(k,menu)
		if not row.is_empty():out[k]=row
	return out
