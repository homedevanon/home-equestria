extends Node
## =====================================================================
##  Tease & Discomfort Shove
##  Pfad: res://mods/tease_shove/main.gd
##
##  Sagt Anon etwas, das Unbehagen oder Teasing ist, und das Pony
##  reagiert darauf stark (genervt, geniert, es wehrt sich), dann
##  schubst es ihn einen kurzen Schritt weg â€” im GefÃ¼hl wie der Buck
##  nach einem unwillkommenen Klaps, aber leicht: kein Umfallen.
##
##  STRENG LESEND: Diese Mod schreibt nie in Impressionen, Freundschaft
##  oder Romance. Was Anon sagt, bewertet weiterhin nur das Spiel.
## =====================================================================

const SOUNDS := preload("res://world/audio/interaction_sounds.gd")

# --------------------------------------------------------------- Tuning
const COOLDOWN_SECONDS := 120.0  # pro Pony: keine Dauer-Schubserei
const REACH := 5.0               # Pony muss so nah sein, sonst keine Reaktion
const PLAYER_LINE_FRESH := 120.0  # Anons letzte Zeile zÃ¤hlt so lange als Kontext
const LUNGE_SPEED := 2.4         # ihr kleiner Schritt in den Schubs hinein
const LUNGE_SECONDS := 0.28
const BUCK_ON_BIG_ANGER := false # true: echter receive_buck (Umfallen) bei Wut + Einbruch
const VERBOSE := false  # Debug: jede Auswertung loggen (im Spielbetrieb aus)
const HURT := ["sad"]   # verletzt statt wÃ¼tend: die dritte Reaktionsfamilie

# ------------------------------------- Shubser-Haeufigkeit (im Spiel umschaltbar)
const MODE_A_LOT := "a_lot"          # Get shoved a lot: Verhalten wie bisher
const MODE_NORMAL := "normal"        # Get shoved: ca. 30% weniger oft
const MODE_SOMETIMES := "sometimes"  # Get shoved sometimes: nur bei Beleidigung
const MODE_ORDER: Array[String] = [MODE_A_LOT, MODE_NORMAL, MODE_SOMETIMES]
const MODE_LABELS := {
	MODE_A_LOT: "Get shoved a lot",
	MODE_NORMAL: "Get shoved",
	MODE_SOMETIMES: "Get shoved sometimes",
}
const MODE_KEY := KEY_L              # Taste im Spiel (Tippen = naechster Modus)
const MODE_CONFIG := "user://tease_shove.cfg"
const SETTINGS_PAGE_PATH := "res://world/ui/settings_page.gd"

const ANGRY_PUSH := {  # echte VerÃ¤rgerung: krÃ¤ftiger, mit HÃ¼pfer
	"speed": 10.0, "seconds": 0.35, "lift": 1.4, "jolt": 0.06, "windup": 0.22,
}
const FLUSTER_PUSH := {  # verlegen/geniert: nur ein Stupser
	"speed": 8.0, "seconds": 0.30, "lift": 0.6, "jolt": 0.03, "windup": 0.40,
}

# ------------------------------------- Wonach die Mod Ausschau hÃ¤lt
const ANNOYED := ["annoyed", "angry"]
const FLUSTERED := ["shy", "surprised", "confused"]

const DISCOMFORT_THOUGHTS: Array[String] = [  # private Gedanken der Ponies
	"teas", "fluster", "embarrass", "blush", "uncomfortable", "annoy",
	"rude", "mean", "nerve", "cheeky", "bold", "too far", "crossed the line",
	"mock", "taunt", "offend", "insult", "creep", "boundaries", "personal space",
	"smug", "pushing his luck",
]
const PUSHBACK_PHRASES: Array[String] = [  # was Ponies sagen, wenn es zu viel ist
	"hey!", "watch it", "quit it", "stop it", "cut it out", "shut up",
	"stop that", "please stop", "enough", "that's enough", "do not talk to me",
	"not funny", "quit teasing", "stop teasing", "do not tease", "don't tease",
	"excuse me", "excuse you", "how dare", "you jerk", "you dork", "dummy", "idiot",
	"pervert", "lewd", "gross", "creepy", "personal space", "back off",
	"step back", "hands off", "take that back", "meanie",
]
const PLAYER_TEASES: Array[String] = [
	"blushing", "scaredy", "chicken", "short", "chubby",
	"flank", "butt", "plot", "kiss me", "dork", "nerd",
	"egghead", "slowpoke", "drama queen", "marshmallow", "moonbutt", "sunbutt",
	"party pooper", "blank flank",
	"ugly", "stupid", "dumb", "hideous", "useless", "liar", "loser",
]
const RD_ID := "rainbow_dash"
const RD_TRIGGERS: Array[String] = ["rainbow crash", "rainbowcrash", "rainbow-crash"]
const RD_REACH := 6.5

# --------------------------------------------------------------- Zustand
var _game: Node
var _player: Node                # Rig (desktop_player / xr_grounded_body)
var _director: Node
var _impressions: Node
var _cooldowns := {}             # pony id -> Sekunden Ã¼brig
var _last_reply := {}            # pony id -> {"text": String, "at": float}
var _pending: Dictionary = {}    # ausstehender Wind-up
var _shove: Dictionary = {}      # aktiver Schubs auf Anon
var _mode := MODE_A_LOT          # gewaehlte Haeufigkeit (H-Taste im Spiel)
var _hint_layer: CanvasLayer
var _hint_label: Label
var _toast_left := 0.0
var _injected_settings: Array = []
var _settings_switch_guard := false
var _mode_toggles: Array = []    # [{"mode": String, "toggle": CheckButton}]

var _player_line := ""
var _player_line_at := -1.0e9
var _last_seen_raw := ""
var _poll_clock := 0.0
var _stammer := RegEx.new()
var _tags := RegEx.new()
var _face_tag := RegEx.new()
var _scan_best: Node3D
var _scan_best_d := INF
var _scan_walked := 0
var _scan_hits := 0

func _ready() -> void:
	process_physics_priority = 95  # nach dem Spieler-Body integrieren (dessen move_and_slide lief schon)
	_stammer.compile("(?i)\\b([a-z])-\\1[a-z]+\\b")
	_tags.compile("\\[[^\\]]*\\]")
	_face_tag.compile("(?i)\\[face:([a-z_]+)\\]")
	_mode = _load_mode()
	_build_hint()
	Mods.on_node(SETTINGS_PAGE_PATH, _on_settings_page)
	Mods.world_ready.connect(_on_world_ready)
	Mods.world_closed.connect(_on_world_closed)
	Mods.player_ready.connect(_on_player_ready)
	if is_instance_valid(Mods.game):  # Mod wurde mitten in einer Welt gestartet
		_on_world_ready(Mods.game)
		var p: Variant = Mods.game.get("player")
		if p is Node: _on_player_ready(p)

func _exit_tree() -> void:
	_clear_injected_settings()
	_disconnect_signals()
	if Mods.world_ready.is_connected(_on_world_ready): Mods.world_ready.disconnect(_on_world_ready)
	if Mods.world_closed.is_connected(_on_world_closed): Mods.world_closed.disconnect(_on_world_closed)
	if Mods.player_ready.is_connected(_on_player_ready): Mods.player_ready.disconnect(_on_player_ready)

# ------------------------------------------------------ Spiel-Verkabelung
func _on_world_ready(game: Node) -> void:
	_game = game
	_bind_director()

func _on_world_closed(_game: Node) -> void:
	_disconnect_signals()
	_game = null; _player = null; _director = null; _impressions = null
	_last_reply.clear(); _pending = {}; _shove = {}; _cooldowns.clear()
	_player_line = ""; _last_seen_raw = ""

func _on_player_ready(player: Node) -> void:
	_player = player
	_toast("Tease & Shove: press H - %s" % str(MODE_LABELS[_mode]), 6.0)

func _bind_director() -> void:
	if is_instance_valid(_director) or not is_instance_valid(_game): return
	var d: Variant = _game.get("director")
	if not (d is Node and is_instance_valid(d)): return
	_director = d
	if _director.has_signal("reply") and not _director.reply.is_connected(_on_reply):
		_director.reply.connect(_on_reply)
	if _director.has_signal("transcript") and not _director.transcript.is_connected(_on_transcript):
		_director.transcript.connect(_on_transcript)

func _bind_impressions() -> void:
	if is_instance_valid(_impressions): return
	var src: Variant = _director.get("world_context") if is_instance_valid(_director) else null
	if not (src is Node and is_instance_valid(src)) and is_instance_valid(_game):
		src = _game.get("world_context")
	if not (src is Node and is_instance_valid(src)): return
	var imp: Variant = src.get("impressions")
	if imp is Node and is_instance_valid(imp) and imp.has_signal("changed"):
		_impressions = imp
		if not imp.changed.is_connected(_on_impression_changed):
			imp.changed.connect(_on_impression_changed)

func _disconnect_signals() -> void:
	if is_instance_valid(_director):
		if _director.has_signal("reply") and _director.reply.is_connected(_on_reply):
			_director.reply.disconnect(_on_reply)
		if _director.has_signal("transcript") and _director.transcript.is_connected(_on_transcript):
			_director.transcript.disconnect(_on_transcript)
	if is_instance_valid(_impressions) and _impressions.has_signal("changed") \
			and _impressions.changed.is_connected(_on_impression_changed):
		_impressions.changed.disconnect(_on_impression_changed)

# ------------------------------------------------------ Erkennung
func _process(delta: float) -> void:
	_tick_toast(delta)
	_poll_clock += delta
	if _poll_clock < 0.4: return
	_poll_clock = 0.0
	if not is_instance_valid(_director): _bind_director()
	if not is_instance_valid(_impressions): _bind_impressions()
	# Anons letzte Zeile auch abgreifen, falls kein Signal kam (z. B. Tippen)
	if is_instance_valid(_director):
		var raw := str(_director.get("_player_text")).strip_edges()
		if not raw.is_empty() and raw != _last_seen_raw:
			_last_seen_raw = raw
			_on_transcript(raw)

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey): return
	var k := event as InputEventKey
	if not k.pressed or k.echo: return
	if k.physical_keycode != MODE_KEY: return
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return  # Chat/Textfeld: nicht umschalten
	_set_mode(_next_mode())
	var vp := get_viewport()
	if vp != null: vp.set_input_as_handled()

func _physics_process(delta: float) -> void:
	_tick_cooldowns(delta)
	_step_pending(delta)
	_step_shove(delta)

func _on_transcript(text: String) -> void:
	var clean := _strip_tags(text).to_lower().strip_edges()
	if clean.is_empty(): return
	if clean == _player_line and _now() - _player_line_at < 10.0: return
	_player_line = clean
	_player_line_at = _now()
	if VERBOSE: print("[tease_shove] Anon sagt: %s" % clean.substr(0, 80))
	if _contains_any(clean, RD_TRIGGERS):
		_trigger_rainbow_crash()

func _on_reply(pid: String, text: String) -> void:
	if VERBOSE: print("[tease_shove] reply-Signal von %s (%d Zeichen)" % [pid, text.length()])
	if pid.is_empty() or text.is_empty(): return
	_last_reply[pid] = {"text": text, "at": _now()}
	_evaluate(pid)

func _on_impression_changed(id: String) -> void:
	# Die Impression landet oft erst mit dem Commit (nach der Zeile):
	# genau dann ist der Moment fÃ¼r die Reaktion â€” zweiter Versuch.
	if not _last_reply.has(id): return
	if _now() - float(_last_reply[id]["at"]) > 20.0: return
	_evaluate(id)

func _evaluate(pid: String) -> void:
	var row: Variant = _last_reply.get(pid)
	if row == null or not (row is Dictionary): return
	var pony := _pony_by_id(pid)
	if pony == null:
		if VERBOSE: print("[tease_shove] %s: Pony-Node nicht gefunden" % pid)
		return
	var dist := _horizontal(pony.global_position, _feet())
	if _cooldown(pid):
		if VERBOSE: print("[tease_shove] %s: Cooldown (%.0f s Ã¼brig) - ausgelassen" % [pid, float(_cooldowns.get(pid, 0.0))])
		return
	if dist > REACH:
		if VERBOSE: print("[tease_shove] %s: %.1f m entfernt (> %.0f m) - zu weit weg" % [pid, dist, REACH])
		return
	var imp := _impression_for(pid)
	var reply_raw := str(row["text"])
	var reply := _strip_tags(reply_raw).to_lower()
	var mood := str(imp.get("mood", "")).to_lower()
	var thought := str(imp.get("thought", "")).to_lower()
	var friend_delta := _as_int(imp.get("friendship"))
	var romance_delta := _as_int(imp.get("romance"))
	var face := _face_from_text(reply_raw)
	if face.is_empty(): face = mood
	var fresh := _now() - _player_line_at <= PLAYER_LINE_FRESH
	var tease := fresh and _contains_any(_player_line, PLAYER_TEASES)
	if _mode == MODE_SOMETIMES and not tease:
		if VERBOSE: print("[tease_shove] %s: Modus 'Get shoved sometimes' - nur Beleidigungen loesen aus" % pid)
		return
	var pushback := _contains_any(reply, PUSHBACK_PHRASES)
	var thought_bad := _contains_any(thought, DISCOMFORT_THOUGHTS)
	var stammer := _stammer.search(reply) != null
	var blush := _blushing(pony)
	var annoyed := mood in ANNOYED or face in ANNOYED
	var geniert := mood in FLUSTERED or face in FLUSTERED
	var hurt := mood in HURT or face in HURT
	var amuesiert: bool = mood == "amused" or face == "amused"   # lacht, aber es sticht
	var strong := _mode == MODE_A_LOT
	var delta_bad := friend_delta <= -2 or romance_delta <= -2
	if VERBOSE:
		print("[tease_shove] %s: dist=%.1f mood=%s face=%s df=%d dr=%d tease=%s pushback=%s stotter=%s rotze=%s" % [
			pid, dist, mood, face, friend_delta, romance_delta, tease, pushback, stammer, blush])
		print("[tease_shove] %s: sagt: %s" % [pid, reply.substr(0, 110)])
		if not thought.is_empty():
			print("[tease_shove] %s: denkt: %s" % [pid, thought.substr(0, 140)])
	var heavy := false
	var why := ""
	if tease and not strong:
		# Teasing landet immer - die Reaktion der Pony setzt nur die Schaerfe.
		heavy = annoyed
		why = "Teasing - Reaktion: %s" % ("genervt" if annoyed else ("beruehrt" if (geniert or hurt or blush) else "gelassen"))
	elif annoyed and (strong or tease or pushback or thought_bad):
		heavy = true; why = "starke Reaktion: %s" % (mood if not mood.is_empty() else face)
	elif geniert and (tease or blush or thought_bad or (strong and stammer)):
		why = "vom Teasing erwischt"
	elif hurt and (tease or blush or thought_bad or (strong and stammer)):
		why = "verletzt vom Teasing"
	elif strong and amuesiert and (friend_delta <= -1 or romance_delta <= -1):
		why = "lacht, aber es hat gestochen"
	elif pushback and (tease or thought_bad):
		why = "sie wehrt sich"
	elif delta_bad and (thought_bad or pushback or tease):
		heavy = true; why = "Einbruch (%d/%d) mit Unbehagen" % [friend_delta, romance_delta]
	elif delta_bad:
		why = "Einbruch (%d/%d)" % [friend_delta, romance_delta]
	if why.is_empty():
		if VERBOSE: print("[tease_shove] %s: keine Schwelle erreicht" % pid)
		return
	_try_shove(pony, pid, heavy, why)

# ------------------------------------------------------ AusfÃ¼hrung
func _trigger_rainbow_crash() -> void:
	# Easter Egg: "Rainbow Crash" ist ein garantiertes Teasing.
	var pony := _pony_by_id(RD_ID)
	if pony == null:
		if VERBOSE: print("[tease_shove] Rainbow Crash: Rainbow Dash nicht im Spiel")
		return
	if not is_instance_valid(_player):
		if VERBOSE: print("[tease_shove] Rainbow Crash: kein Spieler-Body - kein Schubs moeglich")
		return
	var cam := get_viewport().get_camera_3d()
	if VERBOSE and cam != null:
		# Diagnose: Kamera (echter Kopf), Rig (Parkplatz) und _feet (Mod-Referenz).
		print("[tease_shove] Rainbow Crash: Kamera=%s rig=%s feet=%s (%s)" % [
			_vec(cam.global_position), _vec((_player as Node3D).global_position),
			_vec(_feet()), _describe(_player)])
	var dist := _horizontal(pony.global_position, _feet())
	if dist > RD_REACH:
		if VERBOSE: print("[tease_shove] Rainbow Crash: RD %.1f m entfernt (> %.1f m) - kein Trigger (anon=%s rd=%s)" % [
			dist, RD_REACH, _vec(_feet()), _vec(pony.global_position)])
		return
	_try_shove(pony, RD_ID, true, "Rainbow Crash â€” Rainbow Dash' alte Wunde")

func _vec(v: Vector3) -> String:
	return "(%.1f, %.1f, %.1f)" % [v.x, v.y, v.z]

func _try_shove(pony: CharacterBody3D, pid: String, heavy: bool, why: String) -> void:
	if _cooldown(pid): return
	if not _pending.is_empty() or not _shove.is_empty(): return
	if pony.has_method("is_held") and pony.is_held(): return  # wird gerade getragen
	if bool(pony.get("sleeping")): return                      # schlÃ¤ft friedlich
	_cooldowns[pid] = _cooldown_seconds()

	var spec: Dictionary = ANGRY_PUSH if heavy else FLUSTER_PUSH
	# Reaktion zuerst â€” rein visuell, kein Score-Reporter:
	var expr: Variant = pony.get("expressions")
	if not heavy and expr is RefCounted and expr.has_method("fluster"):
		expr.call("fluster", 3.5, true)
	var boop: Variant = pony.get("boop_node")
	if not heavy and boop is Node and (boop as Node).has_method("sustain_blush"):
		(boop as Node).call("sustain_blush", 0.9)
	if pony.has_method("gesture"):
		pony.call("gesture", "hoofraise")   # VorfuÃŸ hoch: "Ich zÃ¤hl bis drei."
	if pony.has_method("face_direction"):
		var to_anon := _feet() - pony.global_position
		to_anon.y = 0.0
		if to_anon.length_squared() > 0.01:
			pony.call("face_direction", to_anon.normalized())
	var posture: Variant = pony.get("posture")
	if posture is RefCounted and bool(posture.call("active")):
		pony.call("request_posture", "stand")   # erst auf die Hufen, dann Schubs
	_vocal(pony, heavy)
	_pending = {
		"pony": pony, "pid": pid, "heavy": heavy,
		"left": float(spec.windup), "timeout": 3.0,
	}
	print("[tease_shove] %s holt aus (%s)" % [pid, why])

func _step_pending(delta: float) -> void:
	if _pending.is_empty(): return
	var pony: Variant = _pending.pony
	if not (pony is CharacterBody3D and is_instance_valid(pony)):
		if VERBOSE: print("[tease_shove] Windup verworfen: Pony-Node verschwunden")
		_pending = {}; return
	var posture: Variant = (pony as CharacterBody3D).get("posture")
	var sitzend: bool = posture is RefCounted and bool(posture.call("active"))
	_pending.timeout -= delta
	var expired: bool = float(_pending.timeout) <= 0.0
	if not expired:
		var dist_now := _horizontal((pony as CharacterBody3D).global_position, _feet())
		if dist_now > REACH + 1.0:
			if VERBOSE: print("[tease_shove] %s: Windup verworfen - Anon %.1f m entfernt (> %.0f m)" % [str(_pending.pid), dist_now, REACH + 1.0])
			_pending = {}; return
		if pony.has_method("is_held") and pony.is_held():
			if VERBOSE: print("[tease_shove] %s: Windup verworfen - wird gerade getragen" % str(_pending.pid))
			_pending = {}; return
		if sitzend:
			if not bool(_pending.get("sit_logged", false)):
				_pending.sit_logged = true
				if VERBOSE: print("[tease_shove] %s: sitzt noch - warte auf Stand (Rest %.1f s)" % [str(_pending.pid), _pending.timeout])
			return   # verzoegert, nicht abbrechen
		if not _player_can_be_shoved():
			return   # temporaerer Guard, Logspam ersparen
		_pending.left -= delta
		if _pending.left > 0.0: return
	# Ausfuehrung - beim Timeout auch von der sitzenden Pony:
	var heavy := bool(_pending.heavy)
	var pid := str(_pending.pid)
	_pending = {}
	if expired and sitzend:
		if not _player_can_be_shoved():
			if VERBOSE: print("[tease_shove] %s: Windup verworfen - Timeout und Anon gerade nicht schubsbar" % pid)
			return
		print("[tease_shove] %s: schubst trotzdem (sitzt noch, aber 3 s Wartezeit reichen)" % pid)
	_execute_shove(pony as CharacterBody3D, pid, heavy)

func _execute_shove(pony: CharacterBody3D, pid: String, heavy: bool) -> void:
	var body := _motion_body()
	if body == null:
		if VERBOSE: print("[tease_shove] ABBRUCH: kein Bewegungs-Koerper (player=%s use_xr=%s)" % [
			_describe(_player), str(get_viewport().use_xr)])
		return
	var spec: Dictionary = ANGRY_PUSH if heavy else FLUSTER_PUSH
	var push := body.global_position - pony.global_position
	push.y = 0.0
	if push.length_squared() < 0.001:
		push = -body.global_basis.z; push.y = 0.0
	push = push.normalized()
	var seat: Variant = _player.get("seat")
	if seat != null and _player.has_method("stand_up"):
		_player.call("stand_up")
	if pony.has_method("face_direction"): pony.call("face_direction", push)
	if pony.has_method("lunge"): pony.call("lunge", push * LUNGE_SPEED, LUNGE_SECONDS)
	SOUNDS.play_at(pony, "prop_impact", body.global_position + Vector3.UP * 0.9)
	_haptic()
	if BUCK_ON_BIG_ANGER and heavy and _player.has_method("receive_buck"):
		_player.call("receive_buck", push * 6.0 + Vector3.UP * 2.5)
		print("[tease_shove] %s setzt Anon mit vollem Buck hin" % pid)
		return
	var vp := get_viewport()
	var vr: bool = vp != null and vp.use_xr
	var origin: XROrigin3D = null
	if vr:
		origin = _xr_origin_for(_player)
	_shove = {
		"body": body, "dir": push, "speed": float(spec.speed),
		"left": float(spec.seconds), "span": float(spec.seconds), "jolt": float(spec.jolt),
		"from": body.global_position,   # Telemetrie: Startposition
	}
	# Der HÃ¼pfer (lift) nur auf dem Desktop â€” in VR wuerde ein Y-Ruck am Kopf ziehen.
	if float(spec.lift) > 0.0 and origin == null:
		body.velocity.y = maxf(body.velocity.y, float(spec.lift))
	_flinch(float(spec.jolt))
	if VERBOSE:
		print("[tease_shove] Ausfuehrung: use_xr=%s body=%s motion_body=%s origin=%s" % [
			str(vr), _describe(body), str(_player.has_method("motion_body")),
			"ja" if origin != null else "nein"])
	print("[tease_shove] %s schubst Anon weg (~%.1f m)" % [pid, float(spec.speed) * float(spec.seconds) / 3.0])

func _step_shove(delta: float) -> void:
	if _shove.is_empty(): return
	var body: Variant = _shove.body
	if not (body is CharacterBody3D and is_instance_valid(body)):
		_shove = {}; return
	var left := maxf(0.0, float(_shove.left) - delta)
	_shove.left = left
	var t := left / maxf(0.0001, float(_shove.span))
	var v := float(_shove.speed) * t * t
	var dir: Vector3 = _shove.dir
	var cb := body as CharacterBody3D
	var vp := get_viewport()
	var vr: bool = vp != null and vp.use_xr
	var origin: XROrigin3D = null
	if vr:
		origin = _xr_origin_for(_player)
	if origin != null:
		# VR-WEG: Play-Space pro Frame verschieben â€” der XR-Body folgt der
		# Origin von selbst (sein _tracked-Verweis). Kein body.velocity:
		# das wuerde gegen den Tracking-Sync ankÃ¤mpfen und ausgelÃ¶scht.
		origin.global_position += dir * (v * delta)
	else:
		if vr and not bool(_shove.get("origin_warned", false)):
			_shove.origin_warned = true
			print("[tease_shove] VR ohne XROrigin gefunden - Fallback Body-Velocity (wirkt evtl. nicht)")
		cb.velocity = Vector3(dir.x * v, cb.velocity.y, dir.z * v)
		cb.move_and_slide()
	var jolt := float(_shove.jolt)
	if jolt > 0.0 and is_instance_valid(_player) and "_pitch" in _player:
		_player.set("_pitch", clampf(float(_player.get("_pitch")) - (jolt / float(_shove.span)) * delta, -1.4, 1.4))
	if left <= 0.0:
		# Telemetrie: Wie weit ist der Body WIRKLICH gefahren?
		var moved := _horizontal(cb.global_position, _shove.from)
		var weg := "VR/XROrigin" if origin != null else "Body-Velocity"
		print("[tease_shove] Schubs-Ende (%s): Body hat %.2f m zurueckgelegt" % [weg, moved])
		_shove = {}

func _xr_origin_for(player: Node) -> XROrigin3D:
	# Findet die XROrigin, die der XR-Body verfolgt. Quelle 1 ist der
	# vom Spiel selbst gepflegte _tracked-Verweis (Schluessel = Node-Name).
	if player == null: return null
	var tracked: Variant = player.get("_tracked")
	if tracked is Dictionary:
		var o: Variant = (tracked as Dictionary).get("XROrigin")
		if o is XROrigin3D and is_instance_valid(o as XROrigin3D):
			return o as XROrigin3D
		for key in (tracked as Dictionary):
			var val: Variant = (tracked as Dictionary)[key]
			if val is XROrigin3D and is_instance_valid(val as XROrigin3D):
				return val as XROrigin3D
	if player is Node:
		var found: Node = (player as Node).find_child("XROrigin", true, false)
		if found is XROrigin3D:
			return found as XROrigin3D
	# Notfall: die einzige XROrigin3D im Baum (nur im VR-Lauf erreichbar).
	for n in get_tree().root.find_children("*", "XROrigin3D", true, false):
		if n is XROrigin3D and is_instance_valid(n):
			return n as XROrigin3D
	return null

func _describe(v: Variant) -> String:
	if v == null or not (v is Object): return str(v)
	var o := v as Object
	if not is_instance_valid(o): return "(freigegeben)"
	var s: Script = o.get_script()
	return ("%s/%s" % [o.get_class(), s.resource_path]) if s != null else o.get_class()

# ------------------------------------------------------ Guards & Helfer
func _player_can_be_shoved() -> bool:
	if not is_instance_valid(_player): return false
	var locked: Variant = _player.get("controls_locked")
	if locked != null and bool(locked): return false
	var flying: Variant = _player.get("flying")
	if flying != null and bool(flying): return false
	var kd: Variant = _player.get("knockdown")
	if kd is RefCounted and bool((kd as RefCounted).get("active")): return false
	if is_instance_valid(_game):
		if bool(_game.get("player_sleeping")): return false
		var dream: Variant = _game.get("luna_dream")
		if dream is Node and bool((dream as Node).get("active")): return false
	return not _on_balloon()

func _on_balloon() -> bool:
	if not is_instance_valid(_game): return false
	var balloon: Variant = _game.get("balloon")
	if not (balloon is Node3D and is_instance_valid(balloon)): return false
	if not (balloon as Node3D).has_method("holds_player"): return false
	if bool((balloon as Node3D).call("holds_player", _player)): return true
	var mb := _motion_body()
	return mb != null and bool((balloon as Node3D).call("holds_player", mb))

func _motion_body() -> CharacterBody3D:
	if not is_instance_valid(_player): return null
	if _player.has_method("motion_body"):
		var mb: Variant = _player.call("motion_body")
		if mb is CharacterBody3D and is_instance_valid(mb): return mb
	var rig := _player as CharacterBody3D
	if rig != null: return rig
	# VR-Fallback (xr-kit): der Physik-Body lebt als Kind unter dem Rig-Node.
	for c in (_player as Node).find_children("*", "CharacterBody3D", true, false):
		if c is CharacterBody3D and is_instance_valid(c):
			return c as CharacterBody3D
	return null

func _haptic() -> void:
	var vp := get_viewport()
	if vp == null or not vp.use_xr: return
	for node in get_tree().root.find_children("*", "XRController3D", true, false):
		if node is XRController3D and is_instance_valid(node):
			(node as XRController3D).trigger_haptic_pulse("haptic", 0.0, 0.7, 0.12, 0.0)

func _vocal(pony: CharacterBody3D, heavy: bool) -> void:
	if not pony.has_method("vocal"): return
	var voc: Variant = pony.call("vocal")
	if not (voc is Node and (voc as Node).has_method("play")): return
	var id := _pony_id(pony)
	if id.is_empty(): return
	# "m": kurzes Grunzen (nur Adult-Ponies), "laugh": Kichern â€” das Spiel filtert Fillies selbst.
	(voc as Node).call("play", id, "m" if heavy else "laugh", pony, -18.0 if heavy else -24.0)

func _pony_by_id(pid: String) -> CharacterBody3D:
	var direkt := _director_node(pid)
	if direkt != null and _horizontal((direkt as Node3D).global_position, _feet()) <= REACH + 1.0:
		return direkt  # Normalfall: Director-Node nah = die sichtbare Pony
	# Director-Node weit oder fehlt: ganze Baum-Suche nach der sichtbaren
	# Instanz (Haus-Interiors koennen Residents fuehren, die weder im
	# Director noch in sim_ponies registriert sind).
	_scan_best = direkt as Node3D
	_scan_best_d = INF if direkt == null else _horizontal((direkt as Node3D).global_position, _feet())
	_scan_walked = 0
	_scan_hits = 0
	_scan_instances(get_tree().root, pid)
	if VERBOSE and _scan_hits > 0:
		print("[tease_shove] Instanz-Suche %s: %d Treffer, beste %.1f m (%s)" % [
			pid, _scan_hits, _scan_best_d, _describe(_scan_best)])
	if _scan_best is CharacterBody3D:
		return _scan_best as CharacterBody3D
	return null

func _director_node(pid: String) -> CharacterBody3D:
	if is_instance_valid(_director):
		var chars: Variant = _director.get("characters")
		if chars is Dictionary:
			var row: Variant = (chars as Dictionary).get(pid)
			if row is Dictionary:
				var node: Variant = row.get("node")
				if node is CharacterBody3D and is_instance_valid(node):
					return node
	return null

func _scan_instances(n: Node, pid: String) -> void:
	_scan_walked += 1
	if _scan_walked > 25000: return
	if n is Node3D and is_instance_valid(n):
		var ident: Variant = n.get("identity")
		if ident != null and str(ident.get("id")) == pid:
			_scan_hits += 1
			var d := _horizontal((n as Node3D).global_position, _feet())
			if d < _scan_best_d:
				_scan_best_d = d
				_scan_best = n as Node3D
				if VERBOSE:
					var par := n.get_parent()
					print("[tease_shove]   Instanz #%d: %.1f m (%s, parent='%s')" % [
						_scan_hits, d, _describe(n), str(par.name) if par != null else "(root)"])
	for c in n.get_children():
		_scan_instances(c, pid)
		if _scan_walked > 25000: return

func _impression_for(pid: String) -> Dictionary:
	if is_instance_valid(_director):
		var p: Variant = _director.get("_pending_impression")
		if p is Dictionary and not (p as Dictionary).is_empty():
			return p
	if is_instance_valid(_impressions):
		var notes: Variant = _impressions.get("notes")
		if notes is Dictionary:
			var e: Variant = (notes as Dictionary).get(pid)
			if e is Dictionary: return e
	return {}

func _blushing(pony: CharacterBody3D) -> bool:
	var boop: Variant = pony.get("boop_node")
	if not (boop is Node): return false
	var amount: Variant = (boop as Node).get("blush_amount")
	return amount != null and float(amount) > 0.15

func _pony_id(pony: Node3D) -> String:
	var ident: Variant = pony.get("identity")
	return "" if ident == null else str(ident.get("id"))

# ------------------------------------- Haeufigkeit: Modus, Speichern, Anzeige
func _cooldown_seconds() -> float:
	match _mode:
		MODE_NORMAL:
			return COOLDOWN_SECONDS / 0.7  # ca. 30% weniger Schuebe (1/0.7 laengere Pause)
		_:
			return COOLDOWN_SECONDS

func _next_mode() -> String:
	var i := MODE_ORDER.find(_mode)
	return MODE_ORDER[(i + 1) % MODE_ORDER.size()]

func _set_mode(mode: String) -> void:
	if not MODE_ORDER.has(mode): return
	_mode = mode
	_save_mode()
	_refresh_mode_toggles()
	_toast("Tease & Shove: %s" % str(MODE_LABELS[mode]), 4.0)
	if VERBOSE: print("[tease_shove] Modus: %s" % str(MODE_LABELS[mode]))

func _load_mode() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(MODE_CONFIG) == OK:
		var v := str(cfg.get_value("shove", "mode", MODE_A_LOT))
		if MODE_ORDER.has(v): return v
	return MODE_A_LOT

func _save_mode() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("shove", "mode", _mode)
	cfg.save(MODE_CONFIG)

func _build_hint() -> void:
	if _hint_layer != null: return
	_hint_layer = CanvasLayer.new()
	_hint_layer.layer = 100
	add_child(_hint_layer)
	_hint_label = Label.new()
	_hint_label.anchor_left = 0.0
	_hint_label.anchor_right = 1.0
	_hint_label.anchor_top = 1.0
	_hint_label.anchor_bottom = 1.0
	_hint_label.offset_top = -160.0
	_hint_label.offset_bottom = -96.0
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 20)
	_hint_label.add_theme_color_override("font_color", Color(1.0, 0.95, 1.0))
	_hint_label.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.12, 0.95))
	_hint_label.add_theme_constant_override("outline_size", 6)
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.visible = false
	_hint_layer.add_child(_hint_label)

func _toast(text: String, seconds: float) -> void:
	if _hint_label == null: _build_hint()
	_hint_label.text = text
	_hint_label.visible = true
	_toast_left = seconds

func _tick_toast(delta: float) -> void:
	if _toast_left <= 0.0: return
	_toast_left -= delta
	if _toast_left <= 0.0:
		_toast_left = 0.0
		if _hint_label != null: _hint_label.visible = false

# ------------------------------------- Mods-Menue: eigene Seite in Settings
func _on_settings_page(page: Node) -> void:
	if not is_instance_valid(page) or page.has_meta("tease_tab") or page.has_meta("tease_pending"):
		return
	page.set_meta("tease_pending", true)
	_inject_settings_page.call_deferred(page)


func _inject_settings_page(page: Node) -> void:
	for attempt: int in 10:
		if not is_instance_valid(page):
			return
		if page.has_meta("tease_tab"):
			page.remove_meta("tease_pending")
			return
		var side_scroll: Variant = page.get("_side_scroll")
		var content: Variant = page.get("_content")
		var tabs: Variant = page.get("_tabs")
		var scroll: Variant = page.get("_scroll")
		var title: Variant = page.get("_tab_title")
		var icon: Variant = page.get("_tab_icon")
		if side_scroll is ScrollContainer and content is VBoxContainer and tabs is Array \
				and scroll is ScrollContainer and title is Label and icon is Control:
			page.remove_meta("tease_pending")
			_inject_settings_page_now(page)
			return
		await get_tree().process_frame
	if is_instance_valid(page):
		page.remove_meta("tease_pending")


func _inject_settings_page_now(page: Node) -> void:
	if not is_instance_valid(page) or page.has_meta("tease_tab"):
		return
	var side_scroll: Variant = page.get("_side_scroll")
	var content: Variant = page.get("_content")
	var tabs: Variant = page.get("_tabs")
	var title: Variant = page.get("_tab_title")
	var icon: Variant = page.get("_tab_icon")
	if not (side_scroll is ScrollContainer and content is VBoxContainer and tabs is Array \
			and title is Label and icon is Control):
		return
	if not page.has_method("_button") or not page.has_method("_redraw"):
		return
	if (side_scroll as ScrollContainer).get_child_count() == 0:
		return
	var side: Variant = (side_scroll as ScrollContainer).get_child(0)
	if not side is VBoxContainer:
		return
	var font_size := int(page.get("font_size"))
	if font_size <= 0:
		font_size = 20
	var button: Button = page.call("_button", side, "Tease & Shove",
		Callable(self, "_show_settings_tab").bind(page))
	button.theme_type_variation = "Tab"
	button.toggle_mode = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(0, font_size * 2.05)
	button.add_theme_font_size_override("font_size", font_size - 2)
	button.expand_icon = false
	if page.has_method("_icon_texture"):
		button.icon = page.call("_icon_texture", "gem")
	var ui := VBoxContainer.new()
	ui.name = "TeaseShoveSettings"
	ui.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ui.add_theme_constant_override("separation", 10)
	ui.visible = false
	(content as VBoxContainer).add_child(ui)
	var heading := Label.new()
	heading.text = "Tease & Shove"
	heading.add_theme_font_size_override("font_size", font_size + 6)
	ui.add_child(heading)
	var note := Label.new()
	note.text = "How often ponies shove you. The choice is saved and applies immediately - you can also press H in game to cycle."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", font_size - 4)
	note.modulate = Color(1.0, 1.0, 1.0, 0.72)
	ui.add_child(note)
	for mode: String in MODE_ORDER:
		_add_mode_toggle(ui, mode, font_size)
	for tab: Variant in tabs:
		if tab is Button:
			(tab as Button).pressed.connect(_hide_settings_tab.bind(page))
	for key: String in ["_scroll", "provider", "prompts", "feedback_notes", "controls_map"]:
		var native_page: Variant = page.get(key)
		if native_page is CanvasItem:
			(native_page as CanvasItem).visibility_changed.connect(_native_settings_shown.bind(page))
	page.set_meta("tease_tab", true)
	page.set_meta("tease_ui", ui)
	page.set_meta("tease_button", button)
	_injected_settings.append({"page": page, "button": button, "ui": ui})

# === ts-settings continued ===
func _show_settings_tab(page: Node) -> void:
	if not is_instance_valid(page):
		return
	var ui: Variant = page.get_meta("tease_ui")
	var button: Variant = page.get_meta("tease_button")
	if not ui is Control or not button is Button:
		return
	_settings_switch_guard = true
	_set_native_settings_visible(page, false)
	(ui as Control).visible = true
	var title: Variant = page.get("_tab_title")
	if title is Label:
		(title as Label).text = "Tease & Shove"
	var icon: Variant = page.get("_tab_icon")
	if icon is Control:
		(icon as Control).set("kind", "gem")
	var tabs: Variant = page.get("_tabs")
	if tabs is Array:
		for tab: Variant in tabs:
			if tab is Button:
				(tab as Button).set_pressed_no_signal(false)
	(button as Button).set_pressed_no_signal(true)
	page.call("_redraw")
	_settings_switch_guard = false


func _hide_settings_tab(page: Node) -> void:
	if _settings_switch_guard or not is_instance_valid(page):
		return
	var ui: Variant = page.get_meta("tease_ui")
	var button: Variant = page.get_meta("tease_button")
	if ui is Control:
		(ui as Control).visible = false
	if button is Button:
		(button as Button).set_pressed_no_signal(false)


func _native_settings_shown(page: Node) -> void:
	if _settings_switch_guard or not is_instance_valid(page):
		return
	var ui: Variant = page.get_meta("tease_ui")
	if not ui is Control or not (ui as Control).visible:
		return
	for key: String in ["_scroll", "provider", "prompts", "feedback_notes", "controls_map"]:
		var native_page: Variant = page.get(key)
		if native_page is CanvasItem and (native_page as CanvasItem).visible:
			_hide_settings_tab(page)
			return


func _set_native_settings_visible(page: Node, value: bool) -> void:
	for key: String in ["_scroll", "provider", "prompts", "feedback_notes", "controls_map"]:
		var native_page: Variant = page.get(key)
		if native_page is CanvasItem:
			(native_page as CanvasItem).visible = value


func _clear_injected_settings() -> void:
	for entry: Dictionary in _injected_settings:
		var page: Variant = entry.get("page")
		if page is Node and is_instance_valid(page):
			var ui: Variant = page.get_meta("tease_ui")
			if ui is Control and is_instance_valid(ui):
				(ui as Control).queue_free()
			var button: Variant = page.get_meta("tease_button")
			if button is Button and is_instance_valid(button):
				(button as Button).queue_free()
			page.remove_meta("tease_tab")
			page.remove_meta("tease_ui")
			page.remove_meta("tease_button")
	_injected_settings.clear()

func _add_mode_toggle(list: VBoxContainer, mode: String, font_size: int) -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 2)
	list.add_child(block)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	block.add_child(row)
	var label := Label.new()
	label.text = str(MODE_LABELS[mode])
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	row.add_child(label)
	var toggle := CheckButton.new()
	toggle.button_pressed = _mode == mode
	toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(toggle)
	var help := Label.new()
	help.text = _mode_help(mode)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", font_size - 5)
	help.modulate = Color(1.0, 1.0, 1.0, 0.72)
	block.add_child(help)
	_mode_toggles.append({"mode": mode, "toggle": toggle})
	toggle.toggled.connect(func(on: bool) -> void:
		if on:
			_set_mode(mode)
		else:
			toggle.set_pressed_no_signal(_mode == mode)  # der aktive Modus bleibt an
	)


func _refresh_mode_toggles() -> void:
	for row: Dictionary in _mode_toggles:
		var t: Variant = row.get("toggle")
		if t is CheckButton and is_instance_valid(t):
			(t as CheckButton).set_pressed_no_signal(_mode == str(row.get("mode")))


func _mode_help(mode: String) -> String:
	match mode:
		MODE_A_LOT:
			return "Every trigger works like before: mood reactions, blushing, pushback lines and relationship drops can all end in a shove. 2 minute cooldown per pony."
		MODE_NORMAL:
			return "Teasing always lands a shove - even if she reacts calm. Unprovoked triggers are softened: a longer cooldown per pony, stammering alone no longer triggers, amused teasing is ignored and a plain annoyed reaction needs a visible cause."
		MODE_SOMETIMES:
			return "Only a real insult triggers a shove - for example calling Rainbow Dash Rainbow Crash. Normal conversations never end in a shove."
	return ""

func _cooldown(pid: String) -> bool:
	return _cooldowns.has(pid) and float(_cooldowns[pid]) > 0.0

func _tick_cooldowns(delta: float) -> void:
	if _cooldowns.is_empty(): return
	for pid in _cooldowns.keys():
		var left := float(_cooldowns[pid]) - delta
		if left <= 0.0: _cooldowns.erase(pid)
		else: _cooldowns[pid] = left

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _feet() -> Vector3:
	# In VR ist der KOPF die Wahrheit: Das Rig-Node (xr-kit xr_player.gd,
	# ein Node3D) bleibt am Spawn stehen, waehrend die Kamera mit dem
	# Tracking wandert â€” Positions-Diagnose 2026-11-02: rig=(122,-14.8,-120)
	# vs. Kamera=(426,61,-209). Daher: VR -> Kamera, sonst -> Rig.
	var vp := get_viewport()
	if vp != null and vp.use_xr:
		var cam := vp.get_camera_3d()
		if cam != null and is_instance_valid(cam):
			return cam.global_position
	if is_instance_valid(_player):
		return (_player as Node3D).global_position
	return Vector3.INF

func _horizontal(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _flinch(jolt: float) -> void:
	if jolt <= 0.0 or not is_instance_valid(_player): return
	if not "_pitch" in _player: return  # nur Desktop-Kamera; der VR-Kopf folgt dem Hals
	_player.set("_pitch", clampf(float(_player.get("_pitch")) + jolt, -1.4, 1.4))

func _face_from_text(reply_raw: String) -> String:
	var m := _face_tag.search(reply_raw)
	return m.get_string(1).to_lower() if m != null else ""

func _strip_tags(text: String) -> String:
	return _tags.sub(text, "", true).strip_edges()

static func _contains_any(hay: String, needles: Array) -> bool:
	if hay.is_empty(): return false
	for n in needles:
		if hay.contains(str(n)): return true
	return false

static func _as_int(value: Variant) -> int:
	return int(value) if value is int or value is float else 0