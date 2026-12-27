extends CanvasLayer
## Desktop and VR keyboard developer commands. No process loop, provider calls or work while closed.
const CATALOGUE := preload("res://world/population/pony_population_config.gd")
const NAMES := preload("res://world/names/names.gd")
const PLACEMENT := preload("res://world/navigation/roster_placement.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const OWNER := preload("res://player/desktop_action_owner.gd")
const DEV := preload("res://world/dev_tools.gd")
const CITY_PATH := "res://world/cloudsdale/city.gd"
const DIRECTORY := preload("res://world/navigation/place_directory.gd")
const HELP := "look [show|realism] — switch the visual style\nspawn <pony id or name> — bring that pony nearby (spawn alone lists every id)\nbits [amount] — add that many bits (no amount: set balance to 999999)\nnoclip — fly through walls and ground (again: walk)\nfly — fly with collisions (again: walk)\nunstuck — stand on the ground where you are\nhome — back to the Horseville spawn\ntime <hour> — set the clock (0–24, e.g. time 7.5)\nshow [tomorrow] — Trixie puts on a stage show at the schoolhouse now (or tomorrow at 17:00)\nseason <spring|summer|autumn|winter|next> — change the season now\nweather <kind|next> — change the weather now (weather alone: next kind)\nlightning — a lightning strike\ntextures — texture lab: try pack textures on the grass, mountains and snow live\ncompany — inspect outings and movement owners\nhelp — show commands\nclear — clear output\nclose — close console"
var game: Node
var player_body: Node
var field: LineEdit
var output: RichTextLabel
var _mouse_before := Input.MOUSE_MODE_CAPTURED
var _lock_owned := false
var _busy := false
var _loading_path := ""
var _catalogue: Dictionary = {}
var spatial: Node3D
var panel: PanelContainer

func setup(host: Node) -> void:
	game = host; layer = 120
	player_body = game.player.get_node_or_null("Body") if game.xr_active else game.player
	panel = PanelContainer.new(); panel.position = Vector2(24, 24); panel.size = Vector2(700, 360)
	panel.theme = preload("res://world/ui/readable_text_theme.gd").make()
	var style := StyleBoxFlat.new(); style.bg_color = Color(.055, .065, .08, .94); style.set_corner_radius_all(8)
	for edge in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]: style.set_content_margin(edge, 14)
	panel.add_theme_stylebox_override("panel", style); add_child(panel)
	var column := VBoxContainer.new(); panel.add_child(column)
	var title := Label.new(); title.text = "Debug console · ` or Esc to close"; column.add_child(title)
	title.add_theme_font_size_override("font_size",24 if game.xr_active else 18)
	output = RichTextLabel.new(); output.custom_minimum_size = Vector2(660, 260)
	output.scroll_following = true; output.bbcode_enabled = false; column.add_child(output)
	output.add_theme_font_size_override("normal_font_size",22 if game.xr_active else 16)
	field = LineEdit.new(); field.placeholder_text = "help / spawn bluefast / bits"; field.max_length = 160
	field.add_theme_font_size_override("font_size",24 if game.xr_active else 18)
	field.text_submitted.connect(_submit); column.add_child(field)
	if game.xr_active:
		spatial = preload("res://world/ui/spatial_menu_panel.gd").new()
		game._find_camera(game.player).add_child(spatial)
		spatial.position = Vector3(0, -.12, -1.15)
		panel.reparent(spatial.content); panel.position = Vector2(70, 230)
		panel.size = Vector2(760, 380)
		spatial.hide()
	visible = false; _write(HELP)
	# Settings > Debug runs commands here (world/ui/settings_page.gd _build_debug).
	var settings := get_node_or_null("/root/Settings")
	if settings != null: settings.set("debug_console", self)

func _input(event: InputEvent) -> void:
	if not event is InputEventKey: return
	if spatial != null and visible and event.physical_keycode not in [KEY_QUOTELEFT, KEY_ESCAPE]:
		spatial.send_key(event); get_viewport().set_input_as_handled(); return
	if not event.pressed or event.echo: return
	# Made in every build; it answers only while the developer tools are on (world/dev_tools.gd).
	if not visible and not DEV.enabled(): return
	if event.physical_keycode == KEY_QUOTELEFT:
		if visible: close()
		else:
			if not is_instance_valid(player_body): return
			if get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is TextEdit: return
			if player_body.controls_locked:
				if game.xr_active: return
				var activity := OWNER.current(game.get("inventory"))
				if activity == null or not activity.has_method("owns_control_lock") or not activity.owns_control_lock(): return
			if not game.xr_active: OWNER.cancel_current(game.get("inventory"))
			if player_body.controls_locked: return
			_mouse_before = Input.mouse_mode
			_lock_owned = true; player_body.controls_locked = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE; visible = true
			if spatial != null: spatial.show(); spatial.refresh()
			field.grab_focus()
		get_viewport().set_input_as_handled()
	elif visible and event.physical_keycode == KEY_ESCAPE:
		close(); get_viewport().set_input_as_handled()

func close() -> void:
	if not visible: return
	if is_instance_valid(field) and field.is_inside_tree(): field.release_focus()
	visible = false
	if spatial != null: spatial.hide()
	if _lock_owned and is_instance_valid(player_body): player_body.controls_locked = false
	_lock_owned = false; Input.mouse_mode = _mouse_before

func _exit_tree() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings != null and settings.get("debug_console") == self: settings.set("debug_console", null)
	if visible: close()
	if is_instance_valid(spatial): spatial.queue_free()
	# Release the threaded request even if the world closes during a summon.
	if not _loading_path.is_empty():
		var status := ResourceLoader.load_threaded_get_status(_loading_path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
			ResourceLoader.load_threaded_get(_loading_path)
		_loading_path = ""

func _write(text: String) -> void:
	# Bound retained UI text even during long debug sessions.
	if output.text.length() > 12000: output.text = output.text.right(8000)
	output.append_text(text + "\n")
	if spatial != null: spatial.refresh()

## An open settings menu closes first (the texture lab takes the mouse and the controls itself).
func _close_settings() -> void:
	var menu_script: Script = load("res://world/ui/settings_menu.gd")
	for node in get_tree().root.find_children("*", "Node3D", true, false):
		if node.get_script() == menu_script and node.has_method("close"): node.call("close")

## "Dr. Whooves", "dr whooves" and drwhooves are the same key.
static func name_key(value: String) -> String:
	return value.to_lower().replace(" ", "").replace("_", "").replace("-", "").replace(".", "").replace("'", "").strip_edges()

func resolve_pony(value: String) -> String:
	if _catalogue.is_empty(): _catalogue = CATALOGUE.catalogue()
	var key := name_key(value)
	for id: String in _catalogue:
		if key == name_key(id) or key == name_key(CATALOGUE.pony_name(id)) or key == name_key(NAMES.display_name(id, id)): return id
	return ""

## Every spawnable pony id, sorted (e.g. drwhooves for Dr Hooves).
func pony_ids() -> Array:
	if _catalogue.is_empty(): _catalogue = CATALOGUE.catalogue()
	var ids: Array = _catalogue.keys()
	ids.sort()
	return ids

## Every spawnable pony as the key of the name the player sees (bluefast for Blue Fast), sorted.
func shown_pony_keys() -> Array:
	var keys: Array = []
	for id: String in pony_ids(): keys.append(name_key(NAMES.display_name(id, id)))
	keys.sort()
	return keys

## Up to three ids closest to a name that matched none: containing it first, then by letter pairs.
func nearest_ponies(value: String) -> Array:
	var key := name_key(value)
	if key.is_empty(): return []
	var scored: Array = []
	for id: String in pony_ids():
		var best := 0.0
		for candidate: String in [name_key(id), name_key(CATALOGUE.pony_name(id)), name_key(NAMES.display_name(id, id))]:
			var score := 2.0 if candidate.contains(key) or key.contains(candidate) else key.similarity(candidate)
			best = maxf(best, score)
		if best >= 0.4: scored.append([best, id])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or (a[0] == b[0] and str(a[1]) < str(b[1])))
	return scored.slice(0, 3).map(func(item: Array) -> String: return str(item[1]))

func _submit(line: String) -> void:
	field.clear()
	if _busy: _write("A spawn is still loading."); return
	var text := line.strip_edges()
	if text.is_empty(): return
	_write("> " + text)
	var reply := await execute(text)
	if not is_inside_tree(): return
	_write(reply)
	if visible: field.grab_focus()

func execute(text: String) -> String:
	var command := text.get_slice(" ", 0).to_lower()
	var argument := text.substr(command.length()).strip_edges()
	match command:
		"help": return HELP + "\nPonies: " + ", ".join(shown_pony_keys())
		"company":
			var local: Node = game.get("companions") if is_instance_valid(game) else null
			return local.describe() if is_instance_valid(local) else "No current outings."
		"clear": output.clear(); return ""
		"close", "exit": close(); return ""
		"bits":
			if not argument.is_empty() and not argument.is_valid_int(): return "Usage: bits [amount]"
			if not is_instance_valid(game.inventory): return "Inventory is not ready."
			var wallet: RefCounted = game.inventory.inventory
			if wallet == null: return "Inventory is not ready."
			if not argument.is_empty():
				var amount := argument.to_int()
				var added: bool = amount == 0 or (wallet.credit_bits(amount) if amount > 0 else wallet.debit_bits(-amount))
				return ("Balance: %d" % int(wallet.bits)) if added else "Could not update balance: " + str(wallet.last_error)
			var difference: int = 999999 - int(wallet.bits)
			var ok: bool = difference == 0 or (wallet.credit_bits(difference) if difference > 0 else wallet.debit_bits(-difference))
			return "Balance: 999999" if ok else "Could not update balance: " + str(wallet.last_error)
		"noclip", "fly":
			return _fly(command == "noclip")
		"unstuck":
			var at := _body_position()
			if not at.is_finite(): return "No player body."
			var ground := WorldTerrain.instance.height_at(at) if WorldTerrain.instance != null else NAN
			if not is_finite(ground): return _place(game.spawn.global_position, "Back at the spawn (no ground found here).")
			return _place(Vector3(at.x, ground + 0.5, at.z), "On the ground.")
		"home":
			return _place(game.spawn.global_position, "Back at the Horseville spawn.")
		"textures":
			if game.xr_active: return "The texture lab is desktop only."
			close(); _close_settings()
			(load("res://world/debug/texture_lab.gd") as GDScript).open_for(game)
			return "Texture lab open (Esc closes it)."
		"season":
			var weather: Node = game.get_node_or_null("Weather")
			var state: Node = get_tree().get_first_node_in_group("season_state")
			if weather == null or state == null: return "Seasons are not running."
			var names: Array = ["spring", "summer", "autumn", "winter"]
			var want := argument.to_lower()
			if want == "fall": want = "autumn"
			var steps := 1 if want in ["", "next"] else posmod(names.find(want) - int(state.call("season_index")), 4)
			if want not in ["", "next"] and want not in names: return "Usage: season spring|summer|autumn|winter|next"
			return "Season: " + str(weather.call("step_season", steps))
		"look":
			var want := argument.to_lower()
			var now := str(Settings.get_value("video/visual_style"))
			if want in ["", "next"]: want = "realism" if now == "show" else "show"
			want = {"a": "show", "b": "realism"}.get(want, want)
			if want not in ["show", "realism"]: return "Usage: look show|realism (look alone switches)"
			Settings.set_value("video/visual_style", want)
			return "Visual style: " + ("Show Style" if want == "show" else "Realism Style")
		"weather":
			var weather: Node = game.get_node_or_null("Weather")
			if weather == null: return "Weather is not running."
			var kinds: Array = (weather.get_script() as GDScript).KINDS.keys()
			var want := argument.to_lower()
			if want in ["", "next"]: want = kinds[posmod(kinds.find(str(weather.get("kind"))) + 1, kinds.size())]
			if want not in kinds: return "Usage: weather <kind>. Kinds: " + ", ".join(kinds)
			weather.call("force", want, true)
			return "Weather: " + want
		"lightning":
			var weather: Node = game.get_node_or_null("Weather")
			if weather == null: return "Weather is not running."
			weather.call("strike"); return "Lightning."
		"time":
			if not argument.is_valid_float(): return "Usage: time <hour>, e.g. time 7.5"
			var hour := float(argument)
			if hour < 0.0 or hour > 24.0: return "Hours run from 0 to 24."
			var clock := get_node_or_null("/root/TimeOfDay")
			if clock == null: return "The clock is not running."
			clock.set("hours", fmod(hour, 24.0))
			return "Time: " + str(clock.call("time_string"))
		"show":
			var runtime: Node = game.get_node_or_null("TrixieShow")
			if runtime == null: return "The show runtime is not loaded."
			if argument.to_lower() == "tomorrow": return runtime.force_next_day()
			if runtime.active(): return "A show is already on."
			return "Trixie is on her way to the schoolhouse stage." if runtime.start(true) else "Trixie cannot perform right now."
		"spawn":
			if argument.is_empty(): return "Spawnable ponies (spaces or underscores both work):\n" + ", ".join(shown_pony_keys())
			var id := resolve_pony(argument)
			if id.is_empty():
				var near := nearest_ponies(argument)
				if near.is_empty(): return "Unknown pony. Type spawn on its own for every id."
				return "Unknown pony. Did you mean %s? (spawn on its own lists every id)" % " or ".join(near.map(func(pony_id: String) -> String: return "spawn " + pony_id))
			_busy = true
			var result := await _spawn(id)
			_busy = false
			return result
	return "Unknown command. Type help."

## Debug flight on the desktop rig (player/desktop_player.gd \\ and Shift+\\); VR flies without noclip.
func _fly(through: bool) -> String:
	if not is_instance_valid(player_body) or not "flying" in player_body: return "No player body."
	if "noclip" in player_body:
		var on: bool = not (player_body.flying and player_body.noclip == through)
		player_body.flying = on; player_body.noclip = on and through
	else:
		if through: return "Noclip is desktop only; try fly."
		player_body.flying = not player_body.flying
	if not player_body.flying and "velocity" in player_body: player_body.velocity = Vector3.ZERO
	if not player_body.flying: return "Walking."
	return "Noclip on: Space up, Ctrl down, Shift faster." if through else "Flying: Space up, Ctrl down, Shift faster."


func _body_position() -> Vector3:
	return (player_body as Node3D).global_position if is_instance_valid(player_body) and player_body is Node3D else Vector3(NAN, NAN, NAN)


func _place(at: Vector3, reply: String) -> String:
	if not is_instance_valid(player_body) or not player_body is Node3D: return "No player body."
	at = _in_the_clouds(_above_ground(at), reply)
	if player_body.has_method("teleport"): player_body.teleport(at)
	else:
		if player_body.get("seat") != null and is_instance_valid(player_body.get("seat")) and player_body.has_method("stand_up"): player_body.stand_up()
		(player_body as Node3D).global_position = at
		if "velocity" in player_body: player_body.velocity = Vector3.ZERO
	_hold_aloft(at)
	return reply


## Whoever asks for a place in Cloudsdale by name was sent to the land hundreds of metres below
## it: the ground there is looked up on the lowland's map. A named place, or a pony, up here keeps
## its own height, and a balloon on the harbour pad is stepped round.
func _in_the_clouds(at: Vector3, reply: String) -> Vector3:
	var city: Node3D = (load(CITY_PATH) as GDScript).of(self)
	if city == null: return at
	var low: float = city.data.root.y
	var found := at if at.y > low else Vector3.INF
	if reply.begins_with("At ") and not found.is_finite():
		for entry: Dictionary in DIRECTORY.entries(get_tree()):
			if reply != "At %s." % str(entry.label): continue
			var place: Vector3 = DIRECTORY.resolve(get_tree(), str(entry.id))
			if place.is_finite() and place.y > low and Vector2(place.x - at.x, place.z - at.z).length() < 1.0:
				found = place + Vector3.UP * 0.1
				break
	elif reply.begins_with("Next to ") and not found.is_finite():
		for pony: Variant in game.mares:
			if not is_instance_valid(pony) or pony.global_position.y < low or Vector2(pony.global_position.x - at.x, pony.global_position.z - at.z).length() > 4.0: continue
			found = Vector3(at.x, pony.global_position.y + 0.1, at.z)
			if city.floor_at(found) == "": found = pony.global_position + Vector3.UP * 0.1
	if not found.is_finite(): return at
	var quay: Node = city.part("quay")
	return quay.foothold(found) if quay != null else found


## Cloudsdale's floor streams in after the arrival, and Anon fell through the place where
## it would be. He hovers there until the city is ready, as on the headset map.
func _hold_aloft(at: Vector3) -> void:
	if not "flying" in player_body or player_body.flying: return
	var zone := ZoneManager.zone_contains(at, true)
	if zone == "" or ZoneManager.is_ready(zone) or not bool(ZoneManager._defs[zone].get("flight_only", false)): return
	var body := player_body as Node3D
	ZoneManager.prioritize_zone(zone)
	player_body.flying = true
	var until := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < until and not ZoneManager.is_ready(zone):
		if not await SHUTDOWN.physics_frame(self) or not is_instance_valid(body): return
		# Another command, or Anon himself, has taken over.
		if not player_body.flying or body.global_position.distance_to(at) > 30.0: break
	if str(ZoneManager.get("_priority_zone")) == zone: ZoneManager.prioritize_zone("")
	if not ZoneManager.is_ready(zone) or not player_body.flying or body.global_position.distance_to(at) > 30.0: return
	# The solver sees the new floor on its next step.
	for i in 2:
		if not await SHUTDOWN.physics_frame(self) or not is_instance_valid(body): return
	# The harbour knows its free places once every collider has been tried.
	var city: Node3D = (load(CITY_PATH) as GDScript).of(self)
	while city != null and Time.get_ticks_msec() < until and not city.settled():
		if not await SHUTDOWN.physics_frame(self) or not is_instance_valid(body) or not player_body.flying: return
	player_body.flying = false
	if player_body.has_method("teleport"): player_body.teleport(_in_the_clouds(at, ""))


func _spawn(id: String) -> String:
	var population: Node = game.population
	if not is_instance_valid(population): return "Population is not ready."
	if population._spawning == id or population.visiting.has(id): return "That pony is already spawning or on a visit."
	var camera: Camera3D = game._find_camera(game.player)
	if camera == null: return "Player camera is not ready."
	var forward := -camera.global_basis.z; forward.y = 0
	if forward.length_squared() < .01: forward = Vector3.FORWARD
	var wanted := camera.global_position + forward.normalized() * 3.0
	wanted.y = game.player.global_position.y + .2
	var existing: Node3D
	for actor: Node3D in game.mares:
		if is_instance_valid(actor) and actor.identity != null and actor.identity.id == id: existing = actor; break
	var region: String = str(WorldLayout.nearest(wanted).get("id", "horseville"))
	var navigation: Node = game._resident_service(region, wanted)
	if navigation == null: return "No loaded navigation near you."
	if not navigation.ready_for_paths: return "Ground navigation is still loading; try again shortly."
	if is_instance_valid(existing):
		var nav: Node = existing.get_node_or_null("Navigator")
		if nav != null and not str(nav.reserved_by).is_empty(): return "That pony is currently needed by an active encounter."
		var home: Node3D = preload("res://world/buildings/house_lookup.gd").at(get_tree(), wanted)
		var point := PLACEMENT.support(existing.get_world_3d().direct_space_state, wanted, existing.profile, home, [existing.get_rid()])
		if not point.is_finite(): return "No safe clear floor in front of you. Try facing an open spot."
		if nav != null: nav.stay(); nav._native_clear(); nav._service = navigation
		existing.reset_motion(Transform3D(existing.global_basis, point))
		existing.set_meta("navigation_region", region)
		_register_resident(id, existing, region)
		return "Brought " + NAMES.display_name(id, CATALOGUE.pony_name(id)) + " nearby."
	var path: String = _catalogue[id]
	if ResourceLoader.load_threaded_request(path, "PackedScene") != OK: return "Could not load that pony."
	_loading_path = path
	population.visiting[id] = true
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if not await SHUTDOWN.seconds(self, .05):
				if is_instance_valid(population): population.visiting.erase(id)
				return "Spawn cancelled."
	if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_LOADED:
		_loading_path = ""
		population.visiting.erase(id)
		return "Could not load that pony."
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	_loading_path = ""
	var actor: Node3D
	if packed != null:
		actor = await game._spawn_resident(id, str(population.config.assignments.get(id, region)), wanted, packed, region, self)
	if not is_instance_valid(population): return "Spawn cancelled."
	population.visiting.erase(id)
	if not is_instance_valid(actor): return "Could not find safe nearby ground for that pony."
	_register_resident(id, actor, region)
	return "Spawned " + NAMES.display_name(id, CATALOGUE.pony_name(id)) + "."

func _register_resident(id: String, actor: Node3D, region: String) -> void:
	# Home assignment stays intact; current physical location belongs to the visit.
	game.population.live[id] = {"actor":actor, "region":str(game.population.config.assignments.get(id, region))}
	if not is_instance_valid(game.life): return
	game.life.detach(id)
	game.life._sync_roster()
	if game.life.core.state.residents.has(id): game.life.core.state.residents[id].region = region
	game.life.attach(id, actor, true)

## A far place is named before its land is loaded, so its height was a guess: read
## that land first. Loaded ground needs no help; a cellar or a tunnel stays below it.
## The survey gives most regions no height at all, so a region is entered on its own
## ground; a bridge, a floor or an authored high arrival keeps the height it came with.
static func _above_ground(at: Vector3) -> Vector3:
	var land := WorldTerrain.instance
	if not is_instance_valid(land) or is_finite(land.height_at(at)): return at
	land.focus(at)
	var h := land.height_at(at)
	if not is_finite(h): return at
	at.y = maxf(at.y, h + 0.5)
	for r: Dictionary in WorldLayout.regions():
		if r.has("spawn_height"): continue
		if WorldLayout.spawn(str(r.id)).distance_to(Vector2(at.x, at.z)) < 1.0: at.y = h + 0.5
	return at
