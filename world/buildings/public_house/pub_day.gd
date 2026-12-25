extends RefCounted
## Who drops in at the Public House, added to a finished day card. It has its own dice, so every
## other step of every card stays exactly as it was rolled, and nothing is moved or dropped to make
## room. A few ponies come by on an afternoon, more in the evening, and most stay home.
const REGION := "horseville"
const YOUNG := preload("res://world/population/pony_population_config.gd").FILLIES
const TARGET := "house:pub"
## About this many of the town's adults set out in one evening or afternoon; the room seats about ten.
const EVENING := 8.
const AFTERNOON := 2.
const FOND := {"berry_punch":.62}


static func chance(id: String, info: Dictionary, crowd: float) -> float:
	var homes: Dictionary = info.get("residences",{})
	var adults := 0
	for other: String in homes:
		if homes[other]==REGION and other not in YOUNG: adults += 1
	var usual := clampf(crowd/maxf(1.,adults),0.,.4)
	return maxf(usual,float(FOND.get(id,0.))) if crowd==EVENING else usual


static func local(id: String, day: int, info: Dictionary, card: Array) -> Array:
	if info.get("region","")!=REGION or id in YOUNG or info.get("filly",false): return card
	var bed := float(info.get("bed",21.5))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("pub/%s/%d"%[id,day])
	var evening := rng.randf()<chance(id,info,EVENING)
	var afternoon := rng.randf()<chance(id,info,AFTERNOON)
	# Most of the town turns in soon after sundown, so her evening out is counted back from bed.
	var late := rng.randf_range(minf(18.2,bed-2.3),minf(20.4,bed-1.45))
	var early := rng.randf_range(13.,15.6)
	var length := rng.randf_range(50.,95.)
	var game := rng.randf()<.3
	var hour := late if evening else early if afternoon else -1.
	if hour<float(info.get("wake",7.))+.5 or hour>bed-1.4: return card
	length = minf(length,(bed-.4-hour)*60.)
	for step: Dictionary in card:
		if step.get("target","")==TARGET: return card
		# Meetings, shifts and routines keep the whole of their time.
		if (step.get("fixed",false) or step.get("routine",false)) and hour<maxf(float(step.until),float(step.get("end",0.))) and hour+1.5>float(step.start): return card
	var out := card.duplicate()
	out.append({"action":"pub_darts" if game else "pub_visit","handler":"pub_visit","target":TARGET,"item":"",
		"reason":"","posture":"sit","minutes":length,"start":hour,"until":minf(hour+1.5,bed-.8),"night":false,"pub_bed":bed,
		"phrase":"play darts at the Public House" if game else "have a drink at the Public House"})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.start)<float(b.start))
	return out
