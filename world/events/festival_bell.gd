extends Node3D
## Morning bell on the Town Hall porch. This fixed point belongs to the station
## registry. The brass ring moves under it without changing the target's identity.
const INPUT := preload("res://world/mechanics/stations/station_input.gd")
const SFX := preload("res://world/audio/interaction_sounds.gd")
const AUDIBLE := preload("res://world/ai/awareness_events/audible.gd")
const FACTS := preload("res://world/mechanics/facts.gd")
const CUE := "morning_bell"
const SOUND := {CUE: {"streams": [preload("res://world/audio/soundscape/bell.ogg")],
	"volume_db": -15.0, "pitch_min": 1.32, "pitch_max": 1.32, "distance": 31.0,
	"priority": 2, "cooldown": 2.0, "concurrency": 1, "spatial": true}}
var event_id: String
var calendar: Node
var model: Node3D
var pull: Node3D
var sun: Node3D
var braid: Node3D
var bell: Node3D
var ringing: Tween
var viewers: Dictionary = {} # Temporary day-action slots, keyed by vantage.
var _rest := Vector3.ZERO

func place(at: Node3D, schedule: Node, id: String) -> void:
	calendar = schedule
	event_id = id
	model = at
	bell = at.get_node_or_null("Bell")
	pull = at.get_node_or_null("Pull")
	sun = at.get_node_or_null("Sun")
	braid = at.get_node_or_null("Braid")
	if bell == null or pull == null or braid == null or sun == null: return
	_rest = pull.position
	position = _rest + Vector3.DOWN * .15
	at.add_child(self)
	add_to_group(INPUT.GROUP)
	add_to_group("festival_bells")
	SFX.register_catalogue(self, SOUND)

func active() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and is_visible_in_tree() \
		and is_instance_valid(calendar) and calendar.active(event_id) \
		and not model.get_parent().is_queued_for_deletion()

func available() -> bool:
	return active() and (ringing == null or not ringing.is_running())

func station_entries(_actor: String) -> Array:
	var ready_now := available()
	return [{"key": "morning_bell", "kind": "station", "point": global_position,
		"front": model.to_global(Vector3(1.08, .79, 7.66)),
		"facts": {"type": "bell", "available": ready_now,
			"state": "ready" if ready_now else "ringing" if active() else "closed"},
		"choices": [{"mode": "local", "action": "activate", "available": ready_now}]}]

func station_hint(ui: Node, side: String) -> Dictionary:
	var found := INPUT._shared(ui, side, self)
	if found.is_empty(): return {}
	var gesture := "Click" if side == "desktop" else "Grip"
	return {"target": self, "point": global_position, "outline": pull, "text": gesture + " · Ring the morning bell"}

func station_apply(actor: String, key: String, action: String) -> String:
	if actor.is_empty() or key != "morning_bell" or action != "activate" or not available():
		return "unavailable"
	# No new physics bodies, timers or frames for the idle decoration.
	ringing = create_tween()
	ringing.tween_method(_stroke, 0., 2.65, 2.65)
	SFX.play_at(self, CUE, bell.global_position)
	AUDIBLE.publish(self, "tower_bell", bell.global_position)
	if actor == "player":
		calendar._attend(calendar.row(event_id), calendar.today())
	else:
		FACTS.note(self, "attended", {"actor": actor, "ref": event_id, "place": "landmark:town_hall",
			"key": "bell:%s:%d:%s" % [event_id, calendar.today(), actor]},
			"I rang the morning bell at Town Hall for the Summer Sun Celebration.", [actor])
	return ""

func _stroke(t: float) -> void:
	var draw := .195 * sin(PI * minf(t / .54, 1.))
	pull.position = _rest + Vector3.DOWN * draw
	braid.scale.y = 1. + draw / (braid.position.y - _rest.y)
	bell.rotation.x = .455 * sin(13. * t) * exp(-1.23 * t) * (1. - smoothstep(1.95, 2.65, t))
	var phase := clampf(t / 2.52, 0., 1.)
	sun.rotation.z = 0. if phase >= 1. else -TAU * (1. - cos(phase * PI)) * .5
