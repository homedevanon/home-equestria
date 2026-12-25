extends Node
## What ponies and maps know about the way up to Cloudsdale. The clouds hold Anon and everypony with
## wings, so a friend can fly him there and the balloon can take him to the harbour. Without these
## words the ponies know the city from their stories only and tell him that he cannot go.
## Child of the released city (city.gd), also while its zone is not loaded. Without one nothing asks.
const SKY:=preload("res://world/cloudsdale/sky_day.gd")
const FORM:=preload("res://world/life/player_form.gd")
const DUTY:="res://world/life/day/actions/fly_balloon.gd"
const CHART:="res://world/vehicles/balloon/cruise_chart.gd"
const CARRIERS:=&"companion_air_carriers"
const CLOUD:=1<<18
const TOPIC:=["cloudsdale","clouds dale","city in the clouds","city in the sky"]
## Up there he asks for the way home in these words.
const HOMEWARD:=r"\b(?:home|down|back|leave|return|ponyville|horseville|valley|town|ground)\b"
## Kept in the world's own state: who may bring it up by herself, and on which day.
const NEWS:="cloudsdale_news"
var _homeward:=RegEx.create_from_string(HOMEWARD)


func _ready()->void:
	add_to_group("pony_prompt_notes")


## {"back": somepony can carry him, "pilot": who flies him to the harbour in the balloon, or ""}
func ways_up()->Dictionary:
	var pilot:=""
	if ResourceLoader.exists(DUTY) and not load(CHART).call("harbour",self).is_empty():
		var pilots:Array=(load(DUTY) as Script).get_script_constant_map().get("RIDE_PILOTS",[])
		if not pilots.is_empty():pilot=str(pilots[0])
	return {"back":get_tree().get_nodes_in_group(CARRIERS).size()==1,"pilot":pilot}


static func _called(id:String)->String:
	return id.replace("_"," ").capitalize()


## The ways that do not need this pony.
func other_ways(id:String)->String:
	var ways:=ways_up()
	var out:=PackedStringArray()
	if ways.back:out.append("A friend with wings can fly him up on her back.")
	if ways.pilot!="" and ways.pilot!=id:out.append(_called(ways.pilot)+" takes him to its harbour in the balloon by day in fair weather, if he asks her.")
	return " ".join(out)


func _winged(id:String)->bool:
	var people:=get_tree().get_first_node_in_group("pony_populations")
	var actor:Variant=people.live.get(id,{}).get("actor") if people!=null else null
	return is_instance_valid(actor) and int(actor.get("floor_mask"))&CLOUD!=0


## As an earth pony or a unicorn he sinks through the clouds like anypony without wings.
func _too_heavy()->bool:
	var form:=FORM.active(get_tree())
	return FORM.is_pony(form) and form.get("race","")!="pegasus"


## Group pony_prompt_notes. One note, and only when the talk is about it.
func prompt_note(id:String)->String:
	var talk:=get_tree().get_first_node_in_group("conversation_director")
	if talk==null:return ""
	var said:=str(talk.get("_player_text")).to_lower()
	if said.is_empty():return ""
	var eye:=get_viewport().get_camera_3d()
	var above:=eye!=null and SKY.aloft(eye.global_position)
	var asked:=TOPIC.any(func(word:String)->bool:return said.contains(word))
	if above:
		_forget_news(talk)
		if not asked and _homeward.search(said)==null:return ""
		return "- The way down from Cloudsdale for Anon: the bell at the harbour calls somepony who flies him to the valley, day and night. A friend with wings can carry him too if he says \"fly me home\". The balloon he came with waits at the harbour for a while."
	if not asked:return _news(talk,id)
	var line:="- About Cloudsdale: it stands on the clouds north-west of town, about 850 metres up. "
	line+="Its clouds hold only ponies with wings. Anon has none now, so he can visit the stone landing at the harbour and look, not walk the streets." if _too_heavy() else "Its clouds hold Anon and everypony with wings, nopony else. He can go there."
	var ways:=ways_up()
	if ways.pilot==id:line+=" You can take him to its harbour in your balloon, by day in fair weather: he only has to say \"take me to Cloudsdale\". You stay in the basket up there."
	elif not _winged(id):line+=" You have no wings, so you cannot go with him."
	elif ways.back:line+=" You can fly him up yourself once you two are friends: he only has to say \"fly me to Cloudsdale\"."
	var others:=other_ways(id)
	if others!="":line+=" "+others
	elif not ways.back and ways.pilot=="":line+=" He needs wings of his own to get there."
	return line+" A bell at the harbour calls a ride home."


## Anon may not know that he can go. The first pony who could take him, or who lives up there, may
## bring it up on one day. Never again in this world, and not once he has been there.
func _news(talk:Node,id:String)->String:
	var story:Variant=talk.get("world_context")
	var clock:=get_node_or_null("/root/TimeOfDay")
	if not is_instance_valid(story) or clock==null or not story.get("state") is Dictionary or str(story.get("world_id")).is_empty():return ""
	var state:Dictionary=story.state
	var today:=int(clock.get("day"))
	var row:Variant=state.get(NEWS)
	if _too_heavy() or row is Dictionary and (row.get("id")!=id or int(row.get("day",-1))!=today):return ""
	var ways:=ways_up()
	if ways.pilot!=id and not (_winged(id) and (ways.back or ways.pilot!="")):return ""
	if not row is Dictionary:state[NEWS]={"id":id,"day":today}
	return "- If it suits the talk, you may mention once that Anon can visit Cloudsdale: its clouds hold him. "+("You could take him to its harbour in the balloon by day in fair weather, if he asks." if ways.pilot==id else other_ways(id))


func _forget_news(talk:Node)->void:
	var story:Variant=talk.get("world_context")
	if is_instance_valid(story) and story.get("state") is Dictionary and not str(story.get("world_id")).is_empty() and not story.state.has(NEWS):
		story.state[NEWS]={"id":"","day":-1}


## The same for the maps, about the marker of the city seen from the land.
func map_words(names:Script)->String:
	var ways:=ways_up()
	var out:=PackedStringArray()
	if ways.back:out.append("a pegasus friend to fly you up")
	if ways.pilot!="":out.append(str(names.call("display_name",ways.pilot,_called(ways.pilot)))+" for the balloon")
	return "Ask "+" or ".join(out) if not out.is_empty() else ""
