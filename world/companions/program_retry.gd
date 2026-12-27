extends RefCounted
## A pony's HoofScript failed and the player may ask her again (Anon, 24 December 2026).
##
## Two kinds of failure come here. The game refused the program in her reply: nobody heard it, and the
## next request carries her own script, the exact error and its line (authoring/correction.gd). Or the
## player heard her, and then the world stopped the program (a locked door, sold out): the next request
## says what happened and she may plan anew. Her own "no" is an answer and is never asked again.
##
## A retry is the same request: the same words and the same ticket (decisions.gd pledge, reopen). When a
## permission has changed since then there is no retry. What a first program already did or paid for is
## taken off the ticket.
##
## Settings "ai/hoofscript_retry": "off" leaves the old one-line note, "ask" (default) offers Try again,
## "auto" asks by itself. Each try is one more request on the player's key: automatic tries are counted,
## at most MOST with the first, end when the same error comes back, and Stop ends them at once.
## The message is drawn by the interface from `state`. It is never saved, logged or sent.
signal changed

const CORRECTION := preload("res://world/companions/authoring/correction.gd")
const CONFIG := preload("res://world/ai/ai_config.gd")
const KEY := "ai/hoofscript_retry"
const MODES := ["off", "ask", "auto"]
const MOST := 5
## Seconds an automatic plan waits for a quiet moment, seconds out of earshot that count as walking
## away, seconds an open message lasts when the interface never closes it, and between two looks.
const QUIET := 20.0
const AWAY := 4.0
const HELD := 300.0
const LOOK := 0.25
## Talk stays free of failure messages (Anon, 27 December 2026): in "ask" the message and its Try again are
## only for the player's own out-of-character directions. A plan that fails in a conversation goes to
## the log and the inspector. "auto" still shows its count and Stop, because each try costs a request.
## false brings back the message for every failure (24 December 2026).
const QUIET_TALK := true
const RUNNING := 4
## Her decision, the player's, or a permission that ended. Not a failure to try again.
const FINAL := ["", "ok", "valid", "done", "ask", "later", "quiet", "decline", "declined", "no_agreement", "not_addressed",
	"left", "cancelled", "withdrawn", "superseded", "stale", "permission_revoked", "timed_out", "unloaded_actor", "actor_changed",
	"world_changed", "disabled", "retired", "revision_not_requested", "library_full", "trial_incomplete", "save_failed",
	"receipt_pending", "already_done", "carrying"]
## Her program gave up after an obstacle. The obstacle is the reason then.
const GAVE_UP := ["ask", "later", "quiet"]
## Looking, moving and posing may be planned again after they worked once. Anything else that worked
## (a purchase, a gift, a meal, an answer, a mod's action) was allowed once and is used up.
const AGAIN := ["find", "find_seats", "find_place", "find_door", "find_exit", "find_item", "find_copy", "find_book",
	"find_surface", "find_surfaces", "find_stove", "find_instrument", "find_wheel", "inspect", "survey", "choices", "check_pantry",
	"pantry", "capacity", "guests", "eligible", "seat_members", "subject", "watch_event", "mark_position", "departure", "loan_copy",
	"approach", "face", "step", "follow", "regroup", "lead", "wait", "wait_for", "delay", "sit", "sit_down", "stand", "lie_down",
	"turn_around", "hold_open", "release", "go_home", "fly_to", "land", "circle_over", "hover", "trick", "air_show"]

## Empty when there is nothing to show, else {"id": pony, "notice": short text for the player without
## any draft text, "phase": "failed" | "trying" | "stopped" | "world", "try": which try, "most": the
## limit or 0, "can_retry": bool, "serial": entry in program_debug or 0}.
var state := {}
var host: Node
## The request the message is about. Empty when there is none.
var _row := {}
## One of its tries is with the model.
var _flying := false
## An automatic plan waits for a quiet moment.
var _queued := false
## A failure waits for the end of the director's _fail.
var _due := false
var _wait := 0.0
var _look := 0.0
## nonce -> request whose program was accepted and can still fail in the world. New words do not end
## these: a pony on an errand may fail long after the talk went on.
var _started := {}


func _init(director: Node = null) -> void:
	host = director


## Read through the tree, so the file also compiles in --script tests (slop_check.gd).
static func mode() -> String:
	var loop := Engine.get_main_loop()
	var settings: Node = (loop as SceneTree).root.get_node_or_null("Settings") if loop is SceneTree else null
	var value: Variant = settings.call("get_value", KEY) if settings != null else null
	return str(value) if value in MODES else "ask"


## A failure of the running turn, or of `to` a direction's recipient, stays off the screen.
static func hushed(direction: bool) -> bool:
	return QUIET_TALK and not direction and mode() != "auto"


# --- what the player presses -------------------------------------------------------------------------

## Try again, as often as the player likes. False when it cannot be asked now.
func again() -> bool:
	if _row.is_empty() or _flying or _queued or not state.get("can_retry", false): return false
	_row.by_hand = true
	if _ask(true): return true
	if not _row.is_empty(): _publish(str(state.get("phase", "failed")))
	return false


## Stop, at once: the request is hung up and its answer is ignored.
func stop() -> void:
	if state.get("phase", "") != "trying": return
	var sent := _flying
	_flying = false
	_queued = false
	if sent and is_instance_valid(host) and host.state == "thinking" and host._turn_id == int(_row.turn): host.interrupt()
	_row.by_hand = true
	_publish("stopped")


## The message was closed or timed out. A try that is already paid for may still answer, but none
## follows it where the player cannot see the count.
func dismiss() -> void:
	if not _flying:
		clear()
		return
	_row.hidden = true
	_show({})


# --- what the director reports -----------------------------------------------------------------------

## The game refused the program in `draft`. True when an automatic try is on its way in this same turn;
## otherwise the director ends the turn and settle() shows the message.
func refused(draft: String, report: Dictionary) -> bool:
	var tried := _mine()
	_flying = false
	if not tried: _row = _begin()
	if _row.is_empty() or _row.hidden or mode() == "off" or hushed(not _row.to.is_empty()):
		clear()
		return false
	var ticket: Dictionary = _row.held.ticket
	_row.note = CORRECTION.request(report, draft, false, ticket.has("interface"))
	_row.blocked = str(_row.note).is_empty()
	_row.notice = CORRECTION.notice(report)
	_row.serial = host.program_debug.serial_of(ticket.epoch, ticket.nonce)
	_row.fresh = false
	_row.phase = "failed"
	_due = true
	if _goes_on(_signature(report)) and _ask(false):
		_due = false
		return true
	return false


## The director ended a turn. When it was one of the tries, `why` is the reason (no connection, no
## answer), and it can be asked again by hand.
func settle(why: String) -> void:
	if _flying:
		_flying = false
		if _row.hidden:
			clear()
			return
		_row.phase = "failed" if _row.by_hand else "stopped"
		_row.notice = why.left(90)
		_due = true
	if not _due: return
	_due = false
	_publish(str(_row.phase))
	# The message says it already. Without one on screen the note stays in the status line.
	if not changed.get_connections().is_empty() and is_instance_valid(host.hud): host.hud.set_state(host.speech.state, "")


## Her reply passed. With a program it may still fail in the world, so the request is kept for that.
func accepted(report: Dictionary, with_program: bool) -> void:
	var row := _row if _mine() else _begin()
	_flying = false
	clear()
	if row.is_empty() or not with_program: return
	row.report = report
	_started[int(row.held.ticket.nonce)] = row
	while _started.size() > RUNNING: _started.erase(_started.keys()[0])


## An accepted program ended in the world, or never started (run is null). True when the message tells
## the player. After a payment it does not say enough: the old note still tells who holds the goods.
func ended(nonce: int, reason: String, run: RefCounted = null) -> bool:
	var row: Dictionary = _started.get(nonce, {})
	_started.erase(nonce)
	if row.is_empty() or row.hidden or _flying or _queued or mode() == "off": return false
	var ticket: Dictionary = row.held.ticket
	var used := PackedStringArray()
	var steps: Array = []
	var paid := false
	if run != null:
		# A price or an invitation nobody answered, and a request in the first notation, which has its own
		# repair (decisions.gd after).
		if run.waiting_price or not run.one_shot: return false
		if reason in GAVE_UP and run.vm.recoveries > 0 and run.vm.last_reason not in ["ok", "timeout"]: reason = run.vm.last_reason
		if reason == "timeout" and run.invitation != 0: return false
		steps = run.trail
		paid = run.spent or run.order.has("paid") or run.order.get("collect", false)
	if reason in FINAL: return false
	if hushed(not row.to.is_empty()):
		host.companion_brain.service.quietly(row.id, "plan", reason)
		return false
	for step: Array in steps:
		if step[1] != "ok" or step[0] in AGAIN: continue
		if step[0] not in used: used.append(step[0])
		ticket.get("tools", {}).erase(step[0])
		if step[0] == "answer": ticket.erase("offer")
	# The run took the ticket's place when it started (sessions.gd submit). Its own number, never the
	# current one: whatever the player withdrew or changed since then must keep this request closed.
	if run != null: ticket.rev = run.revision
	_row = row
	_row.note = CORRECTION.world(row.report, steps, reason, used, ticket.has("interface"))
	_row.notice = CORRECTION.notice({}, reason)
	_row.serial = host.program_debug.serial_of(ticket.epoch, ticket.nonce)
	# Paid is paid: nothing here may buy a second time or guess what happens to the goods.
	_row.blocked = paid
	_row.fresh = true
	_row.phase = "world"
	_row.near = _hears()
	_row.away = 0.0
	_row.age = 0.0
	_due = false
	if _goes_on(_signature({"reason": reason, "where": {"call": run.last_op if run != null else ""}})):
		_queued = true
		_wait = QUIET
		_publish("trying")
	else: _publish(str(_row.phase))
	return not paid


## The turn of a try ended with nothing said: interrupted, or she may not act any more.
func dropped() -> void:
	if _flying: clear()


## New words from the player, a pony who is gone: the open retry is over.
func clear() -> void:
	_row = {}
	_flying = false
	_queued = false
	_due = false
	_show({})


## Another world or the end of this one. Nothing of it can fail later either.
func forget() -> void:
	_started.clear()
	clear()


## Called by the director each frame. It costs one comparison while no message is open.
func tick(delta: float) -> void:
	if _row.is_empty(): return
	_look -= delta
	if _look > 0.0: return
	_look = LOOK
	if _flying and (host._turn_id != int(_row.turn) or host.state != "thinking"):
		clear()   # The turn went on without a word to this file.
		return
	var hears := _hears()
	_row.near = _row.near or hears
	_row.away = 0.0 if hears else float(_row.away) + LOOK
	if _row.near and float(_row.away) >= AWAY:
		if _flying: host.interrupt()
		clear()
		return
	if _flying: return
	_row.age = float(_row.age) + LOOK
	if float(_row.age) >= HELD or not host.companion_brain.service.renewable(_row.held.ticket):
		clear()
		return
	if not _queued:
		_publish(str(state.get("phase", _row.phase)))   # can_retry follows her being in earshot.
		return
	_wait -= LOOK
	if _wait > 0.0 and not _idle(): return
	_queued = false
	if _idle() and _ask(true): return
	_row.by_hand = true
	_publish(str(_row.phase))


# --- asking ------------------------------------------------------------------------------------------

## This turn is one of the tries.
func _mine() -> bool:
	return _flying and not _row.is_empty() and int(_row.turn) == int(host._turn_id)


## The request of the running turn, from what the director sent (_program_sent).
func _begin() -> Dictionary:
	var sent: Dictionary = host._program_sent
	var held: Dictionary = sent.get("pledge", {})
	if held.is_empty(): return {}
	var id: String = held.ticket.id
	var node: Variant = host.characters.get(id, {}).get("node")
	if not is_instance_valid(node): return {}
	return {"id": id, "body": (node as Node).get_instance_id(), "held": held, "prompt": sent.prompt, "messages": sent.messages,
		"limits": sent.limits, "text": host._player_text, "to": host._direction_recipient if host._direction_turn == host._turn_id else {},
		"turn": host._turn_id, "try": 1, "seen": [], "by_hand": false, "hidden": false, "blocked": false, "near": true, "away": 0.0, "age": 0.0,
		"fresh": false, "phase": "failed", "note": "", "notice": "", "serial": 0, "report": {}}


## The same mistake at the same place. Line numbers move, so they do not count.
static func _signature(report: Dictionary) -> String:
	var at: Dictionary = report.get("where", {}) if report.get("where") is Dictionary else {}
	return "%s/%s/%s/%s" % [report.get("reason", ""), at.get("call", ""), at.get("word", ""), at.get("slot", "")]


## Automatic and allowed one more. Otherwise the message says why it ended.
func _goes_on(error: String) -> bool:
	var same: bool = error in _row.seen
	if not same: _row.seen.append(error)
	if mode() != "auto" or _row.by_hand or _row.blocked: return false
	if not same and int(_row.try) < MOST: return true
	_row.phase = "stopped"
	_row.notice = ("The same problem came back. " if same else "%d tries didn't work. " % MOST) + str(_row.notice)
	return false


func _hears() -> bool:
	var node: Variant = host.characters.get(_row.id, {}).get("node")
	return is_instance_valid(node) and (node as Node).get_instance_id() == int(_row.body) and (node as Node).is_inside_tree() \
		and is_instance_valid(host.player_head) and host.awareness.can_hear(node, host.player_head, host._earshot(_row.id))


func _idle() -> bool:
	return host.state == "idle" and not host.floor_held() and not (is_instance_valid(host.speech) and host.speech.get("state") == "hearing")


func _can_ask() -> bool:
	if _row.is_empty() or _row.blocked or host.companion_brain == null or not CONFIG.ai_enabled(host.config): return false
	return _hears() and host.companion_brain.service.renewable(_row.held.ticket)


## One more request. In a turn of its own, or in the running one when her refused reply is just in.
func _ask(own_turn: bool) -> bool:
	if not _can_ask() or host.floor_held(): return false
	var row := _row
	if own_turn:
		# Like new words, the player's own press goes before whatever is being said.
		if host.state != "idle": host.interrupt()
		host.begin_program_try(row.id, row.text, row.to)
	if not host.companion_brain.reopen(row.held):
		if own_turn: host._finish_silence()
		return false
	_row = row
	_row.turn = host._turn_id
	_row.try = int(row.try) + 1
	_row.age = 0.0
	_flying = true
	_publish("trying")
	host.send_program_try(row.prompt, row.messages, row.limits, row.note, row.fresh)
	return true


# --- showing -----------------------------------------------------------------------------------------

func _publish(phase: String) -> void:
	_show({"id": _row.id, "notice": _row.notice, "phase": phase, "try": int(_row.try) + (1 if _queued else 0),
		"most": MOST if mode() == "auto" and not _row.by_hand else 0, "can_retry": phase != "trying" and _can_ask(), "serial": _row.serial})


func _show(next: Dictionary) -> void:
	if state == next: return
	state = next
	changed.emit()
