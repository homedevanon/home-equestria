extends "res://world/life/day/actions/pub_visit.gd"
## A game at one of the Public House tables, for a pony who said yes to it. The table keeps the
## game (`wants`, `chair_for`, `arrived`, `leave`); this only brings her there, keeps her in her
## seat while the table wants her, and lets her go. Her visit, if she was on one, goes on after.
var table: Node3D
var key := ""
var _told := false


static func step(game: String, phrase: String) -> Dictionary:
	return {"action":"pub_"+game,"handler":"pub_table","target":"house:pub","phrase":phrase,"reason":"for a game","minutes":60.,"hours":1.5,"table":game}


## Puts the step in front of the rest of her visit, or into her day when she has none here.
static func borrow(runner: Node, id: String, wanted: Dictionary) -> bool:
	if not is_instance_valid(runner) or not runner.can_inject(id,true): return false
	var card: Dictionary = runner.cards.get(id,{})
	var action: Variant = card.get("action")
	if action!=null and int(card.index)<card.steps.size() and str(card.steps[card.index].get("handler",""))=="pub_visit":
		var rest: Dictionary = card.steps[card.index].duplicate(true)
		rest.minutes = maxf(20.,float(rest.minutes)*(1.-clampf(action.seconds/maxf(1.,action._until),0.,1.)))
		rest.hours = 3.
		if not runner.inject_now(id,rest): return false
	return runner.inject_now(id,wanted)


func start(ctx: Dictionary) -> bool:
	pub = house(ctx.tree)
	key = str(ctx.step.get("table",""))
	table = pub.get_meta("tables",{}).get(key) if pub!=null else null
	if not is_instance_valid(table) or not table.wants(str(ctx.id)) or not str(ctx.nav.reserved_by).is_empty(): return false
	claim(ctx)
	if ctx.nav.command_owner!="day:"+str(ctx.id): return false
	phase = "rising"
	return true


func tick(ctx: Dictionary, delta: float) -> String:
	seconds += delta
	var id := str(ctx.id)
	if not is_instance_valid(pub) or not pub.is_inside_tree() or not is_instance_valid(table) or ctx.actor.get("_held")==true: return "failed"
	var seating := _seating(ctx)
	if seating==null: return "failed"
	if not table.wants(id) and phase!="leaving":
		phase = "leaving"
		_since = seconds
	match phase:
		"rising":
			if _up(ctx) and seating.phase(ctx.actor).is_empty():
				_tries += 1
				seat = table.chair_for(id)
				if not is_instance_valid(seat) or _tries>3 or not seating.sit(ctx.actor,40.,seat): return "failed"
				phase = "sitting"
				_since = seconds
			else: _rise_up(ctx)
		"sitting":
			var state: String = seating.phase(ctx.actor)
			if state=="seated":
				if not ctx.actor.posture_status().settled: return "running"
				phase = "playing"
				table.arrived(id)
			elif state.is_empty(): phase = "rising"
			elif seconds-_since>60.: return "failed"
		"playing":
			if seating.phase(ctx.actor)!="seated": return "failed"
		"leaving":
			if _up(ctx) or seconds-_since>10.: return "made"
			if not table.busy_with(id): _rise_up(ctx)
	return "running"


func _rise_up(ctx: Dictionary) -> void:
	if ctx.actor.get_meta("seated",false) or ctx.actor.posture_status().requested!="stand": ctx.actor.request_posture("stand")


func release(ctx: Dictionary) -> void:
	if is_instance_valid(table): table.leave(str(ctx.id))
	super.release(ctx)
