extends Node3D
## The tongue tool (hoof_actions.gd): what a lick shows and how she is told of it.
## - The tongue: Kiss intensity's tongue.glb (by devanon, bundled with the game; copied into this pack as
##   asset/tongue.glb, credited here, never loaded from the bundled mod), placed at the licked point and
##   lapping up along her coat by a plain bend of its four joints (as Kiss intensity's kiss_tongue.gd and Stallion Parts'
##   lick cursor pose it). Its look is the player's own tongue material when the body has one, else a plain pink.
## - The saliva strand: Kiss intensity's strand (breath_effects.gd `bridge`, by devanon), its code copied below (by way of
##   Stallion Parts 0.3.7's lick_strand.gd): once the tip comes off her, a thin wet tube from where it last touched her to
##   the tip, sagging and thinning as it stretches, gone past STRAND_SPAN or STRAND_SECONDS.
## - Soft lick sounds, unfplap's eight "Oral - Mouth" clips (OpenNSFW Sound Pack, CC BY 4.0; by way of Stallion
##   Parts), played at the point as Stallion Parts' lick act plays them (act_fx.gd stroke): one at random, never the same
##   twice running, quietly, on about three laps in four, with a pause between.
## - Her side is the game's own (hoof_actions.gd calls her boop and her pet path); only the words change: a contact
##   memory the game records for a lick (world_context.gd record, "boop" / "petting your <region>") says "licking your
##   nose" / "licking your <region>", and her contact turn's "booped your nose" / "petted your <region>" says "licked"
##   (prompt rules ahead of the mod's own, after the player's own edits, that match only a contact turn's own summary
##   and are in only while the turn the game builds is a licked pony's: _turn_of_lick). In such a turn the game's lines
##   on being petted and on nose boops go (PETTED_LINE, BOOP_LINE), nothing of ours in their place: how a lick feels is
##   hers to decide.
## - What she noticed (0.1.18): the game also adds "The player petted your <region>." / "The player booped your nose."
##   to her recent events (pony_awareness.gd sample, kept 20 s and shown in her prompt) for each lap. While the pony
##   being prompted was licked within EVENT_SECONDS they say "licked" (EVENT_RULES; a hoof stroke in those seconds
##   reads as a lick too). The game builds a prompt in the same call that starts a turn (a line he speaks to her from
##   idle), so the rules are put in by prompt_note, which the game calls for that pony while it builds her prompt
##   (director_prompts.gd _prompt_notes), and taken out there for any other pony (0.1.21).

const OVERRIDES := preload("res://world/ai/prompt_overrides.gd")
const TONGUE_GLB := "res://mods/pony_player_interactions/asset/tongue.glb"
const MOUTH_FILES := "res://mods/pony_player_interactions/asset/mouth_%02d.wav"
const MOUTH_COUNT := 8
const TONGUE_LENGTH := 0.072
const REST_TIP := Vector3(0.0, 0.002, -TONGUE_LENGTH)
## The tongue drawn this much bigger than the model (times the player's size), as Stallion Parts' lick act draws it.
const TONGUE_SCALE := 1.3
## How quickly the tongue shown follows where it should be (1/s), as the lick act's: a lap is barely softened, a jump
## (a new lap's turn, the crosshair moving, letting go) becomes a short glide, its tip and (0.1.21) its direction. Farther
## than TONGUE_SNAP x its size, turned more than about 80 degrees, or when it was hidden, it is put there at once.
const TONGUE_EASE := 25.0
const TONGUE_SNAP := 0.25
## The lick sounds as the lick act's at its default level: level (dB), pitch spread, the share of laps that sound, and the
## pause after one (s).
const SOUND_DB := -24.0
const SOUND_PITCH := Vector2(0.94, 1.06)
const SOUND_CHANCE := 0.75
const SOUND_GAP := Vector2(0.5, 1.4)
## A lick is kept for her contact turn this long at most (s): the game batches contact for up to 6 s and then waits for
## her to be free to answer (director_contacts.gd CONTACT_STALE 20 s).
const WORDS_SECONDS := 25.0
## A memory record this soon after a lick of the same pony is that lick's (s).
const RECORD_SECONDS := 1.5
## The strand (Kiss intensity's bridge).
const STRAND_RADIUS := 0.0013
const STRAND_SECONDS := 1.7
const STRAND_SPAN := 0.12
const STRAND_TOUCH := 0.004
const SECTORS := 5
const RINGS := 9
## Her contact turn as the game words it (director_contacts.gd _contact_summary), after the mark the game puts before
## it: the mark and that summary come together only in the request of that one turn, never in a history line, a memory
## or another prompt line. In it, a boop of her nose and a pet ("petted you", "petted your <regions>") are told as licks.
const TURN := "[Observed physical event, not spoken dialogue] Over the last %s seconds Anon %s"
const TURN_PATTERN := "\\[Observed physical event, not spoken dialogue\\] Over the last (\\d+) seconds Anon ([^.\\n]*?)"
const RULES := [["booped your nose", "licked your nose"], ["petted you", "licked you"]]
## The game's sentences after a boop and a petting in that turn (director_contacts.gd _contact_summary; an adult's: a
## filly is never licked), dropped from a licked one.
const PETTED_LINE := " Being petted feels nice and affectionate. You enjoy it unless you are deeply upset with Anon."
const BOOP_LINE := " Secretly, you love nose boops. Even if you pretend to protest, they leave you warm, giddy and flustered. A whole flurry of them flusters you far more than it annoys you."
const LICKED_BOOP_PATTERN := "\\[Observed physical event, not spoken dialogue\\] Over the last (\\d+) seconds Anon ([^\\n]*?licked[^\\n]*?) Secretly, you love nose boops\\. Even if you pretend to protest, they leave you warm, giddy and flustered\\. A whole flurry of them flusters you far more than it annoys you\\."
const LICKED_TURN_PATTERN := "\\[Observed physical event, not spoken dialogue\\] Over the last (\\d+) seconds Anon ([^\\n]*?licked[^\\n]*?) Being petted feels nice and affectionate\\. You enjoy it unless you are deeply upset with Anon\\."
## Her recent events as the game words them (pony_awareness.gd EVENT_LIFETIME 20 s), and how long after a lick of her
## they are said as licks (s).
const EVENT_RULES := [["The player petted your ", "The player licked your "], ["The player booped your nose.", "The player licked your nose."]]
const EVENT_SECONDS := 30.0

var game: Node
## The player's avatar (its tongue material).
var body: Node3D
## For tests and debugging.
var laps := 0
var records_reworded := 0
var strand_frames := 0
var last_record := ""

var _model: Node3D
var _skeleton: Skeleton3D
var _joints := PackedInt32Array()
var _axes: Array[Basis] = []
var _ok := false
var _sound: AudioStreamPlayer3D
var _clips: Array[AudioStreamWAV] = []
var _last_clip := -1
var _gap := 0.0
var _tip_shown := Vector3.INF
var _curl_shown := 0.0
var _aim_shown := Vector3.ZERO
var _up_shown := Vector3.ZERO
var _licked := {}
## Pony id -> when she was last licked (s), for her recent events.
var _licked_at := {}
var _rules: Array = []
var _in := false
var _context: Object
var _tube := MeshInstance3D.new()
var _ribbon := ImmediateMesh.new()
var _wet := StandardMaterial3D.new()
var _strand_age := -1.0
var _armed := false
var _anchor_local := Vector3.INF
var _her: Node3D


func _ready() -> void:
	top_level = true
	visible = false
	add_to_group("pony_prompt_notes")
	for rule: Array in RULES:
		_rules.append([str(rule[0]), TURN + str(rule[1]), RegEx.create_from_string(TURN_PATTERN + str(rule[0]))])
	_rules.append([BOOP_LINE, TURN, RegEx.create_from_string(LICKED_BOOP_PATTERN)])
	_rules.append([PETTED_LINE, TURN, RegEx.create_from_string(LICKED_TURN_PATTERN)])
	for rule: Array in EVENT_RULES:
		_rules.append([str(rule[0]), str(rule[1]), null])
	_ok = _build()
	_wet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_wet.cull_mode = BaseMaterial3D.CULL_DISABLED
	_wet.albedo_color = Color(0.88, 0.95, 1.0, 0.72)
	_wet.roughness = 0.12
	_wet.metallic_specular = 0.8
	_tube.mesh = _ribbon
	_tube.top_level = true
	_tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tube)
	_tube.global_transform = Transform3D.IDENTITY
	_sound = AudioStreamPlayer3D.new()
	_sound.volume_db = SOUND_DB
	# As the lick act's mouth sounds fall off with distance (act_fx.gd).
	_sound.unit_size = 1.0
	_sound.max_distance = 8.0
	_sound.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	add_child(_sound)
	for i in range(1, MOUTH_COUNT + 1):
		var path := MOUTH_FILES % i
		var bytes := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
		var clip := AudioStreamWAV.load_from_buffer(bytes) if not bytes.is_empty() else null
		if clip != null:
			_clips.append(clip)
	_hook_records()


func _build() -> bool:
	if not FileAccess.file_exists(TONGUE_GLB): return false
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(TONGUE_GLB), "", state) != OK: return false
	_model = doc.generate_scene(state) as Node3D
	if _model == null: return false
	add_child(_model)
	var rigs := _model.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty(): return false
	_skeleton = rigs[0] as Skeleton3D
	var look := _material()
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = look
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in 4:
		var joint := _skeleton.find_bone("Tongue%d" % i)
		if joint < 0: return false
		_joints.append(joint)
		_axes.append(_skeleton.get_bone_global_rest(joint).basis.orthonormalized().inverse())
	return true


## The player's own tongue material when the body has one, else a plain pink.
func _material() -> Material:
	if is_instance_valid(body):
		for mesh: MeshInstance3D in body.find_children("Tongue*", "MeshInstance3D", true, false):
			var look := mesh.get_active_material(0)
			if look != null: return look
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color("d9668a")
	plain.roughness = 0.55
	return plain


## The tongue's tip at `tip` (world), pointing along `aim` (into her), its top toward `up`, at the player's size `s`,
## bent by `curl` (0 straight, 1 curled up at the tip).
func show_at(tip: Vector3, aim: Vector3, up: Vector3, s: float, curl: float) -> void:
	if not _ok: return
	var size := s * TONGUE_SCALE
	aim = aim.normalized()
	up = up.normalized()
	if not visible or not _tip_shown.is_finite() or _tip_shown.distance_to(tip) > TONGUE_SNAP * size \
			or _aim_shown.dot(aim) < 0.2 or _up_shown.dot(up) < 0.2:
		_tip_shown = tip
		_curl_shown = curl
		_aim_shown = aim
		_up_shown = up
	else:
		var k := 1.0 - exp(-TONGUE_EASE * get_process_delta_time())
		_tip_shown = _tip_shown.lerp(tip, k)
		_curl_shown = lerpf(_curl_shown, curl, k)
		_aim_shown = _aim_shown.lerp(aim, k).normalized()
		_up_shown = _up_shown.lerp(up, k).normalized()
	var side := _up_shown.cross(-_aim_shown)
	if side.length_squared() < 1e-6: return
	side = side.normalized()
	var frame := Basis(side, -_aim_shown.cross(side).normalized(), -_aim_shown).scaled(Vector3.ONE * size)
	global_transform = Transform3D(frame, _tip_shown - frame * REST_TIP)
	for i in _joints.size():
		var share := float(i + 1) / 4.0
		var bend := Quaternion(_axes[i].x, deg_to_rad(38.0 * _curl_shown) * share)
		var rest := _skeleton.get_bone_rest(_joints[i]).basis.get_rotation_quaternion()
		_skeleton.set_bone_pose_rotation(_joints[i], rest * bend)
	visible = true


func hide_tongue() -> void:
	visible = false
	_tip_shown = Vector3.INF


## A lap at `at`: its sound, on about three laps in four and not inside the pause after the last (see SOUND_*);
## `sure`: a sound whatever the chance (a nose lick's one lap).
func lap_sound(at: Vector3, sure := false) -> void:
	laps += 1
	if _clips.size() < 2 or not is_instance_valid(_sound): return
	if not sure and (_gap > 0.0 or randf() > SOUND_CHANCE): return
	var pick := randi() % _clips.size()
	if pick == _last_clip:
		pick = (pick + 1 + randi() % (_clips.size() - 1)) % _clips.size()
	_last_clip = pick
	_gap = randf_range(SOUND_GAP.x, SOUND_GAP.y)
	_sound.stream = _clips[pick]
	_sound.global_position = at
	_sound.pitch_scale = randf_range(SOUND_PITCH.x, SOUND_PITCH.y)
	_sound.play()


# The strand.

func strand_clear() -> void:
	_ribbon.clear_surfaces()
	_strand_age = -1.0
	_armed = false


## Each frame of a lick: the tip, her surface point under it and its outward normal, her body (the anchor rides it) and
## the player's size.
func strand_step(delta: float, tip: Vector3, at: Vector3, n: Vector3, her: Node3D, s: float) -> void:
	# From the tongue's tip as it is drawn (eased, see TONGUE_EASE).
	if visible and _tip_shown.is_finite(): tip = _tip_shown
	if not is_instance_valid(her):
		strand_clear()
		return
	var off := (tip - at).dot(n)
	if off < STRAND_TOUCH * s:
		_her = her
		_anchor_local = her.global_transform.affine_inverse() * (tip - n * off)
		_armed = true
		_strand_age = -1.0
		_ribbon.clear_surfaces()
		return
	if _armed and _strand_age < 0.0:
		_strand_age = 0.0
	if _strand_age < 0.0 or not _anchor_local.is_finite() or not is_instance_valid(_her):
		return
	_strand_age += delta
	if not _bridge(_her.global_transform * _anchor_local, tip, _strand_age, s):
		_strand_age = -1.0
		_armed = false
		_ribbon.clear_surfaces()


## Kiss intensity's bridge, its span by the player's size.
func _bridge(lip: Vector3, other: Vector3, a: float, s: float) -> bool:
	_ribbon.clear_surfaces()
	var span := other - lip
	var length := span.length()
	if a < 0.0 or a >= STRAND_SECONDS or length > STRAND_SPAN * s:
		return false
	if length < 0.007:
		return true
	var width := STRAND_RADIUS * clampf(0.03 / length, 0.5, 1.3) * (1.0 - smoothstep(STRAND_SECONDS * 0.55, STRAND_SECONDS, a))
	var sag := minf(0.006, length * 0.22) * smoothstep(0.2, 1.2, a)
	var axis := span / length
	var across := axis.cross(Vector3.UP)
	if across.length_squared() < 0.001:
		across = axis.cross(Vector3.RIGHT)
	across = across.normalized()
	var normal := across.cross(axis).normalized()
	for sector: int in SECTORS:
		_ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _wet)
		for i: int in RINGS:
			var t := float(i) / float(RINGS - 1)
			var center := lip.lerp(other, t) - Vector3.UP * (4.0 * t * (1.0 - t) * sag)
			var radius := width * (1.0 + 1.1 * pow(absf(2.0 * t - 1.0), 5.0))
			for edge: int in 2:
				var angle := TAU * float(sector + edge) / float(SECTORS)
				var radial := across * cos(angle) + normal * sin(angle)
				_ribbon.surface_set_normal(radial)
				_ribbon.surface_add_vertex(center + radial * radius)
		_ribbon.surface_end()
	strand_frames += 1
	return true


# Her words.

## A lick of `her` landed now ("nose" or the coat region): her memory record and her contact turn say lick.
func licked(her: Node3D, what: String) -> void:
	var id := _id_of(her)
	if id.is_empty(): return
	_licked[id] = {"at": Time.get_ticks_msec() / 1000.0, "what": what}
	_licked_at[id] = Time.get_ticks_msec() / 1000.0


## Her character id (the conversation director's), "" when she has none.
func _id_of(her: Node3D) -> String:
	var director: Variant = game.get("director") if is_instance_valid(game) and "director" in game else null
	var characters: Variant = (director as Object).get("characters") if director is Object and is_instance_valid(director) else null
	if not (characters is Dictionary): return ""
	for id: Variant in characters:
		var entry: Variant = (characters as Dictionary)[id]
		if entry is Dictionary and (entry as Dictionary).get("node") == her: return str(id)
	return ""


func _hook_records() -> void:
	var context: Variant = game.get("world_context") if is_instance_valid(game) and "world_context" in game else null
	if not (context is Object) or not is_instance_valid(context) or not (context as Object).has_signal("event_recorded"): return
	_context = context
	if not _context.is_connected("event_recorded", _on_record): _context.connect("event_recorded", _on_record)


## The game's touch memory ("The player made contact with you: boop." or "The player made contact with you: petting
## your neck.") for a lick just now: the same record, its words changed in place (the record is the game's; only its
## text).
func _on_record(event: Dictionary) -> void:
	if str(event.get("kind", "")) != "physical_contact": return
	var text := str(event.get("text", ""))
	var now := Time.get_ticks_msec() / 1000.0
	for who: Variant in event.get("witnesses", []):
		var mark: Variant = _licked.get(str(who))
		if not (mark is Dictionary) or now - float((mark as Dictionary).at) > RECORD_SECONDS: continue
		var fixed := text
		if fixed.contains("contact with you: boop."): fixed = fixed.replace("contact with you: boop.", "contact with you: licking your nose.")
		elif fixed.contains("contact with you: petting your "): fixed = fixed.replace("contact with you: petting your ", "contact with you: licking your ")
		if fixed == text: return
		var events: Variant = (_context.get("state") as Dictionary).get("events") if _context.get("state") is Dictionary else null
		if not (events is Array): return
		for i in range((events as Array).size() - 1, maxi(-1, (events as Array).size() - 8), -1):
			var stored: Variant = (events as Array)[i]
			if stored is Dictionary and str((stored as Dictionary).get("id")) == str(event.get("id")):
				(stored as Dictionary)["text"] = fixed
				records_reworded += 1
				last_record = fixed
				print("[pony_player_interactions] lick remembered as: %s" % fixed)
				return
		return


## Whether the contact turn the game builds next, or is building now, is a licked pony's: the game is on her turn (its
## request, or a redo of it), or it is free and every pony with contact waiting has been licked (director_contacts.gd
## takes one waiting pony at a time, and only while free). Once her turn is over, her lick is forgotten.
func _turn_of_lick() -> bool:
	var director: Variant = game.get("director") if is_instance_valid(game) and "director" in game else null
	if _licked.is_empty() or not (director is Object) or not is_instance_valid(director): return false
	var waiting: Variant = (director as Object).get("_contact_log")
	if not (waiting is Dictionary): return false
	if str((director as Object).get("state")) != "idle":
		var id := str((director as Object).get("_current"))
		if not _licked.has(id): return false
		(_licked[id] as Dictionary)["told"] = true
		return true
	for id: Variant in _licked.keys():
		if (_licked[id] as Dictionary).get("told", false) and not (waiting as Dictionary).has(id): _licked.erase(id)
	if (waiting as Dictionary).is_empty(): return false
	for id: Variant in waiting:
		if not _licked.has(str(id)): return false
	return true


## The game asks each "pony_prompt_notes" node for a pony's note while it builds her prompt, before the request is made
## (director_prompts.gd _prompt_notes): the moment that says whose prompt it is. The rules go in for a pony licked
## within EVENT_SECONDS (or with her touch turn waiting) and out for any other; no note is added here. _process takes
## them out once the game is idle or prompting another pony.
func prompt_note(id: String) -> String:
	if _licked_at.has(id) or _licked.has(id): _install()
	elif _in: _uninstall()
	return ""


## Whether the pony the game is prompting now was licked within EVENT_SECONDS (her recent events still hold the lick).
func _events_of_lick() -> bool:
	var director: Variant = game.get("director") if is_instance_valid(game) and "director" in game else null
	if _licked_at.is_empty() or not (director is Object) or not is_instance_valid(director): return false
	if str((director as Object).get("state")) == "idle": return false
	return _licked_at.has(str((director as Object).get("_current")))


## Ahead of the mod's own rules (prompt_words.gd), after the player's own edits.
func _install() -> void:
	OVERRIDES.overrides()
	_in = true
	var list: Array = OVERRIDES._rules
	if list.has(_rules[0]): return
	var at := list.size()
	var words := get_node_or_null("../PromptWords")
	var theirs: Variant = words.get("_rules") if words != null else null
	if theirs is Array and not (theirs as Array).is_empty():
		var first := list.find((theirs as Array)[0])
		if first >= 0: at = first
	for i in _rules.size():
		list.insert(at + i, _rules[i])


func _uninstall() -> void:
	_in = false
	var list: Array = OVERRIDES._rules
	for rule: Array in _rules:
		while list.has(rule): list.erase(rule)


func _process(delta: float) -> void:
	_gap = maxf(_gap - delta, 0.0)
	if _licked.is_empty() and _licked_at.is_empty() and not _in: return
	var now := Time.get_ticks_msec() / 1000.0
	for id: Variant in _licked.keys():
		if now - float((_licked[id] as Dictionary).at) > WORDS_SECONDS: _licked.erase(id)
	for id: Variant in _licked_at.keys():
		if now - float(_licked_at[id]) > EVENT_SECONDS: _licked_at.erase(id)
	# Put in only by prompt_note, as a licked pony's prompt is built; taken out once the game is idle or prompting another
	# pony, so no other prompt (another pony's, a filly's, an ambient line) gets them. _turn_of_lick is still asked each
	# frame: it forgets a lick once her turn has told it.
	var wanted := _turn_of_lick() or _events_of_lick()
	var director: Variant = game.get("director") if is_instance_valid(game) and "director" in game else null
	var idle := not (director is Object) or not is_instance_valid(director) or str((director as Object).get("state")) == "idle"
	if _in and (idle or not wanted): _uninstall()
	elif _in: _install()


func _exit_tree() -> void:
	_uninstall()
	if _context != null and is_instance_valid(_context) and _context.is_connected("event_recorded", _on_record):
		_context.disconnect("event_recorded", _on_record)
