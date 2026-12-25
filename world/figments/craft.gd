extends RefCounted
## What a figment does: when it goes off, the story effects it carries, and a small HoofScript program
## that ties them together. The program goes through the game's own compiler and checker with only the
## few operations below. It can name the figment's own effects and nothing else of the game.
const EFFECTS:=preload("res://world/figments/effects.gd")
const COMPILER:=preload("res://world/companions/blocks/compiler.gd")
const VM:=preload("res://world/companions/program.gd")
const CORRECTION:=preload("res://world/companions/authoring/correction.gd")
## A figment goes off when it is waved, used, or when somebody steps on it or touches it.
const TRIGGERS:=["wave","use","touch"]
## Longest time it shows its other drawing before it goes back by itself.
const BACK:=60.
const MOST:=4
const CODE:=900
const FACTS:=["hit","hit_player","hit_wielder","affected"]
## What this file itself refuses, said to the AI. The compiler's own errors are said by correction.gd.
const WRONG:={
	"unreadable":"\"does\" has to be an object with \"about\", \"on\", \"effects\" and \"code\".",
	"no trigger":"\"on\" has to be \"wave\", \"use\" or \"touch\".",
	"no description":"\"about\" has to be one short sentence.",
	"too many effects":"There are more than four effects.",
	"unreadable effect":"Each effect needs a name of plain letters and an object with \"text\".",
	"an effect without words":"An effect has no \"text\".",
	"no program":"\"code\" is empty or longer than 900 characters.",
	"a figment has its own trigger":"\"code\" cannot save a habit or wait for an event. \"on\" already says what sets it off."}
const RESULTS:={"struck":"handle","wielder":"handle","everyone":"handle","nearby":"list"}

static func menu_for(effects:Dictionary,extra:={})->Dictionary:
	var names:=effects.keys()
	var menu:={"struck":{},"wielder":{},"everyone":{},"nearby":{},"delay":{"seconds":Vector2(.1,30.)},"launch":{"target":"handle","speed":Vector2(2.,24.)}}
	if not names.is_empty():
		menu.affect={"target":"handle","effect":names,"?hours":Vector2(.1,EFFECTS.LONGEST)}
		menu.relieve={"target":"handle","?effect":names}
	menu.merge(extra)
	return menu

## {"does":{…}} checked and rebuilt from known fields only, or {"error":"…"} in plain words.
static func read(raw:Variant,known:={})->Dictionary:
	if not raw is Dictionary:return {"error":"unreadable"}
	var on:=str(raw.get("on",""))
	if on not in TRIGGERS:return {"error":"no trigger"}
	var about:=EFFECTS.plain(raw.get("about"),120)
	if about.is_empty():return {"error":"no description"}
	var effects:={}
	if raw.get("effects") is Dictionary:
		if raw.effects.size()>MOST:return {"error":"too many effects"}
		for name:Variant in raw.effects:
			var one:Variant=raw.effects[name]
			if not name is String or not VM.identifier(name) or not one is Dictionary:return {"error":"unreadable effect"}
			var text:=EFFECTS.plain(one.get("text"),EFFECTS.TEXT)
			if text.is_empty():return {"error":"an effect without words"}
			effects[name]={"text":text}
			effects[name].merge(lasts_of(one))
	var code:=str(raw.get("code","")).strip_edges()
	if code.is_empty() or code.to_utf8_buffer().size()>CODE:return {"error":"no program"}
	var does:={"about":about,"on":on,"effects":effects,"code":code,"back":back_of(raw.get("back",2.)),"looks":EFFECTS.plain(raw.get("looks",""),70)}
	var made:=build(does,known)
	if made.has("error"):return made
	return {"does":does,"program":made.program,"routines":made.routines}

## Seconds until it looks as before. 0 means it stays until it is set off again.
static func back_of(raw:Variant)->float:
	return clampf(float(raw),0.,BACK) if (raw is float or raw is int) and is_finite(raw) else 2.

static func lasts_of(one:Dictionary)->Dictionary:
	if one.get("until") in ["morning","undone"]:return {"until":one.until}
	var hours:Variant=one.get("hours",1.)
	return {"hours":clampf(float(hours),.1,EFFECTS.LONGEST) if (hours is float or hours is int) and is_finite(hours) else 1.}

## Compiled anew each time from its source, never trusted from a file.
static func build(does:Dictionary,known:={})->Dictionary:
	var compiler:=COMPILER.new()
	var program:Dictionary=compiler.compile(does.code,menu_for(does.effects),FACTS,RESULTS,known)
	if program.is_empty():return {"error":compiler.error if not compiler.error.is_empty() else "invalid_decision","where":compiler.where}
	if program.has("save") or program.has("on") or program.has("once"):return {"error":"a figment has its own trigger"}
	return {"program":program,"routines":compiler.proposals}

## What was wrong with a function read() refused: "told" for the AI, with the line when it is known,
## "why" for the player, and "same" to know the mistake again when it comes back.
static func trouble(made:Dictionary,raw:Variant)->Dictionary:
	var error:=str(made.error)
	if WRONG.has(error):return {"told":WRONG[error],"why":WRONG[error],"same":error}
	var at:Dictionary=made.get("where",{})
	var report:={"reason":error,"original":str(raw.get("code","")).strip_edges() if raw is Dictionary else "","where":at,"form":"calls"}
	var told:=CORRECTION.describe(report)
	var why:=CORRECTION.notice(report)
	if "Ctrl+Home" in why:why="The game cannot read this program (%s)."%error.replace("_"," ")
	if told.begins_with("Line "):why+="\n"+told.get_slice("\n",0)
	return {"told":told,"why":why,"same":"%s/%s/%s/%s"%[error,at.get("call",""),at.get("word",""),at.get("slot","")]}
