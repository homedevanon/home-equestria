extends RefCounted
## Input boundary for the player's spoken incantation and explicit /cast command.
## Deliberately outside handle_text, the letter reader and all character prompts.
const GUIDE := "Cast light, douse, lift, release, sparkle or fireball"
const WORDS := {
	"light":"light","a light":"light","lantern":"light","horn light":"light",
	"lights out":"dark","douse":"dark","extinguish":"dark",
	"lift":"lift","levitate":"lift","telekinesis":"lift",
	"release":"release","let go":"release","lower":"release",
	"sparkle":"sparkle","sparkles":"sparkle",
	"fireball":"fireball","fire ball":"fireball","a fireball":"fireball","a fire ball":"fireball"
}

static func parse(raw: String,spoken: bool)->String:
	if raw.length()>54 or raw.contains("\n") or raw.contains("\r"):return ""
	var line:=" ".join(raw.to_lower().strip_edges().split(" ",false))
	if spoken:
		if not line.begins_with("cast "):return ""
		line=line.trim_prefix("cast ")
	else:
		if line=="/cast":return "help"
		if not line.begins_with("/cast "):return ""
		line=line.trim_prefix("/cast ")
	line=line.trim_suffix("!").trim_suffix(".")
	return WORDS.get(line,"" if spoken else "help")

static func route(host: Node,raw: String,spoken: bool)->bool:
	var key:=parse(raw,spoken)
	if key.is_empty() or not is_instance_valid(host) or not host.is_inside_tree():return false
	var source:=host.get_tree().get_first_node_in_group("player_spell_source")
	if spoken and not is_instance_valid(source):return false
	var message:=GUIDE if key=="help" else "You need a unicorn horn."
	if is_instance_valid(source) and key!="help":message=source.cast_spell(key)
	if spoken and is_instance_valid(host.get("speech")):host.speech.set_muted(false)
	# Leave a conversation subtitle alone during typed play.
	var ui:=host.get("hud") as Node
	if is_instance_valid(ui) and host.get("state")=="idle":
		var mic:=host.get("speech") as Node
		var state:=str(mic.get("state")) if is_instance_valid(mic) else "off"
		ui.set_state(state,message)
		var keep:WeakRef=weakref(ui)
		host.get_tree().create_timer(3.).timeout.connect(func()->void:
			var hud:=keep.get_ref() as Node
			if is_instance_valid(hud) and hud.get("detail")==message and hud.get("state")==state:
				hud.set_state(state,""))
	return true
