extends RefCounted
## Mod hooks, API 1 (modding overhaul 2026-12-03, docs/MODDING.md). The Mods autoload
## (world/modding/mods.gd) owns one of these and passes its calls through; mods call only `Mods.<name>`.
## Why hooks: compat packs replaced whole game files, and every base fix to such a file needed a pack
## rebuild. Many packs also caught the same keys in _unhandled_input and failed without a word. With
## hooks a mod adds to a file instead of replacing it, and every refusal or override logs one line.
## Every registration carries the mod id that made it: log lines name it, and Mods._stop(id) removes it.

## The Mods autoload: the scene tree (voice_huds group) and the viewport (GUI focus) come from it.
var host: Node
## name -> [[mod_id, Callable], ...] in registration order.
var events := {}
## name -> [[mod_id, Callable, priority, serial], ...].
var filters := {}
## [[mod_id, input, Callable, priority, reason, serial], ...].
var claims: Array = []
## [[mod_id, Callable, priority, serial], ...].
var providers: Array = []
## owner instance id -> mod_id, for words owners set through claim_words().
var words_mods := {}
var _serial := 0
## Instance id of the last event route_input() saw: interactor.gd and mods.gd both route, and one
## key press must reach the claims only once (2026-12-03).
var _last_routed := 0
## "filter name|mod id" pairs whose "changed the value" line was printed (once per mod and filter).
var _filter_noted := {}


static func _log(text: String) -> void:
	print("[mods] hook " + text)

## Drops a callback whose object was freed, with one line (2026-12-03: a freed mod node must not
## stop the next callback from running).
static func _alive(callback: Callable, kind: String, name: String, mod_id: String) -> bool:
	if callback.is_valid(): return true
	_log("%s %s: %s callback is no longer valid; removed" % [kind, name, mod_id])
	return false


# --- Events -------------------------------------------------------------------------------------

func on_event(mod_id: String, name: String, callback: Callable) -> void:
	if not _alive(callback, "event", name, mod_id): return
	var list: Array = events.get(name, [])
	for item: Array in list:
		if item[0] == mod_id and item[1] == callback: return
	list.append([mod_id, callback])
	events[name] = list

func off_event(name: String, callback: Callable) -> void:
	if events.has(name): events[name] = (events[name] as Array).filter(func(item: Array) -> bool: return item[1] != callback)

func emit_event(name: String, args: Array = []) -> void:
	if not events.has(name): return
	for item: Array in (events[name] as Array).duplicate():
		if not _alive(item[1], "event", name, str(item[0])):
			(events[name] as Array).erase(item); continue
		(item[1] as Callable).callv(args)


# --- Filters ------------------------------------------------------------------------------------

func add_filter(mod_id: String, name: String, callback: Callable, priority := 0) -> void:
	if not _alive(callback, "filter", name, mod_id): return
	var list: Array = filters.get(name, [])
	list.append([mod_id, callback, priority, _next()])
	list.sort_custom(func(a: Array, b: Array) -> bool: return a[2] < b[2] or (a[2] == b[2] and a[3] < b[3]))
	filters[name] = list

func remove_filter(name: String, callback: Callable) -> void:
	if filters.has(name): filters[name] = (filters[name] as Array).filter(func(item: Array) -> bool: return item[1] != callback)

## Ascending priority: the last callback has the final say. A result of another type is refused,
## so one broken mod cannot hand the game a value it cannot use.
func filter(name: String, value: Variant, context: Dictionary = {}) -> Variant:
	if not filters.has(name): return value
	for item: Array in (filters[name] as Array).duplicate():
		var mod_id := str(item[0])
		if not _alive(item[1], "filter", name, mod_id):
			(filters[name] as Array).erase(item); continue
		var result: Variant = (item[1] as Callable).call(value, context)
		if typeof(result) != typeof(value):
			_log("filter %s: %s returned %s; kept %s" % [name, mod_id, type_string(typeof(result)), type_string(typeof(value))])
			continue
		if result != value and not _filter_noted.has(name + "|" + mod_id):
			_filter_noted[name + "|" + mod_id] = true
			_log("filter %s: %s changed the value (logged once per mod and filter)" % [name, mod_id])
		value = result
	return value


# --- Input router -------------------------------------------------------------------------------

## One claim per mod and input: a second claim replaces the first.
func claim_input(mod_id: String, input: String, callback: Callable, priority := 0, reason := "") -> void:
	if not _alive(callback, "input", input, mod_id): return
	release_input(mod_id, input)
	for item: Array in claims:
		if item[1] == input and item[0] != mod_id and item[3] == priority:
			_log("input %s: %s and %s both claim prio %d; %s is asked first" % [input, mod_id, item[0], priority, item[0]])
			break
	claims.append([mod_id, input, callback, priority, reason, _next()])

func release_input(mod_id: String, input: String) -> void:
	claims = claims.filter(func(item: Array) -> bool: return not (item[0] == mod_id and item[1] == input))

## Asks the claims for this press in descending priority; true when one took it. The caller calls
## set_input_as_handled(). Presses only, each event once, never while a text field has focus.
func route_input(event: InputEvent) -> bool:
	if claims.is_empty() or event == null: return false
	var key := event as InputEventKey
	var button := event as InputEventMouseButton
	if not ((key != null and key.pressed and not key.echo) or (button != null and button.pressed)): return false
	if event.get_instance_id() == _last_routed: return false
	_last_routed = event.get_instance_id()
	if host != null and host.is_inside_tree():
		var focus := host.get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit: return false
	var matching: Array = claims.filter(func(item: Array) -> bool: return _matches(str(item[1]), event))
	if matching.is_empty(): return false
	matching.sort_custom(func(a: Array, b: Array) -> bool: return a[3] > b[3] or (a[3] == b[3] and a[5] < b[5]))
	for i in matching.size():
		var item: Array = matching[i]
		if not _alive(item[2], "input", str(item[1]), str(item[0])):
			claims.erase(item); continue
		if not bool((item[2] as Callable).call(event)): continue
		var rest := PackedStringArray()
		for later: Array in matching.slice(i + 1): rest.append("%s (prio %d)" % [later[0], later[3]])
		if not rest.is_empty():
			_log("input %s: %s (prio %d, \"%s\") took it; not asked: %s" % [item[1], item[0], item[3], item[4], ", ".join(rest)])
		return true
	return false

## `input`: an InputMap action, "key:<KEY name without KEY_>" (physical keycode), or
## "mouse:left" / "mouse:right" / "mouse:middle".
static func _matches(input: String, event: InputEvent) -> bool:
	if input.begins_with("key:"):
		var key := event as InputEventKey
		if key == null: return false
		var code: Key = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		return code != KEY_NONE and code == OS.find_keycode_from_string(input.substr(4))
	if input.begins_with("mouse:"):
		var button := event as InputEventMouseButton
		if button == null: return false
		var wanted: int = {"left": MOUSE_BUTTON_LEFT, "right": MOUSE_BUTTON_RIGHT, "middle": MOUSE_BUTTON_MIDDLE}.get(input.substr(6), -1)
		return button.button_index == wanted
	return InputMap.has_action(input) and event.is_action(input)


# --- Use providers ------------------------------------------------------------------------------

func add_use_provider(mod_id: String, provider: Callable, priority := 0) -> void:
	if not _alive(provider, "use", "provider", mod_id): return
	remove_use_provider(provider)
	providers.append([mod_id, provider, priority, _next()])
	providers.sort_custom(func(a: Array, b: Array) -> bool: return a[2] > b[2] or (a[2] == b[2] and a[3] < b[3]))

func remove_use_provider(provider: Callable) -> void:
	providers = providers.filter(func(item: Array) -> bool: return item[1] != provider)

## Descending priority; the first provider that returns true takes the use (E or left click).
func use_in_view(ctx: Dictionary) -> bool:
	for item: Array in providers.duplicate():
		var mod_id := str(item[0])
		if not _alive(item[1], "use", "provider", mod_id):
			providers.erase(item); continue
		if not bool((item[1] as Callable).call(ctx)): continue
		_log("use: %s (prio %d) took the use; the game's own action did not run" % [mod_id, item[2]])
		emit_event("interact.used", [mod_id, ctx])
		return true
	return false


# --- Words owner (captions) ---------------------------------------------------------------------

func _huds() -> Array[Node]:
	if host == null or not host.is_inside_tree(): return []
	return host.get_tree().get_nodes_in_group("voice_huds")

## One owner at a time: board games' table view showed its own words while the HUD showed the same
## line again (voice_hud.gd words_owner, 2026-12-03). An owner set directly on the HUD counts too.
func claim_words(mod_id: String, owner: Object, reason := "") -> bool:
	var huds := _huds().filter(func(hud: Node) -> bool: return "words_owner" in hud)
	for hud: Node in huds:
		var current: Variant = hud.get("words_owner")
		if current is Object and is_instance_valid(current) and current != owner:
			_log("words: %s refused (%s): held by %s" % [mod_id, reason, _holder(current)])
			return false
	if not huds.is_empty() and huds.all(func(hud: Node) -> bool: return hud.get("words_owner") == owner): return true
	for hud: Node in huds: hud.set("words_owner", owner)
	if owner != null: words_mods[owner.get_instance_id()] = mod_id
	_log("words: %s shows the spoken words now (%s)" % [mod_id, reason])
	return true

func release_words(_mod_id: String, owner: Object) -> void:
	for hud: Node in _huds():
		if "words_owner" in hud and hud.get("words_owner") == owner: hud.set("words_owner", null)
	if owner != null: words_mods.erase(owner.get_instance_id())

func _holder(current: Object) -> String:
	if words_mods.has(current.get_instance_id()): return str(words_mods[current.get_instance_id()])
	var script := current.get_script() as Script
	return script.resource_path.get_file() if script != null and not script.resource_path.is_empty() else current.get_class()


# --- Stopping a mod -----------------------------------------------------------------------------

## Mods._stop(id): every registration the mod made goes with it, words it owns are given back.
func remove_mod(mod_id: String) -> void:
	for name: String in events: events[name] = (events[name] as Array).filter(func(item: Array) -> bool: return item[0] != mod_id)
	for name: String in filters: filters[name] = (filters[name] as Array).filter(func(item: Array) -> bool: return item[0] != mod_id)
	claims = claims.filter(func(item: Array) -> bool: return item[0] != mod_id)
	providers = providers.filter(func(item: Array) -> bool: return item[0] != mod_id)
	for id: int in words_mods.keys():
		if words_mods[id] != mod_id: continue
		var owner := instance_from_id(id)
		for hud: Node in _huds():
			if "words_owner" in hud and is_instance_valid(hud.get("words_owner")) and hud.get("words_owner") == owner: hud.set("words_owner", null)
		words_mods.erase(id)

## How many registrations a mod holds (tests, Mods screen).
func count_of(mod_id: String) -> int:
	var n := 0
	for name: String in events: n += (events[name] as Array).filter(func(item: Array) -> bool: return item[0] == mod_id).size()
	for name: String in filters: n += (filters[name] as Array).filter(func(item: Array) -> bool: return item[0] == mod_id).size()
	n += claims.filter(func(item: Array) -> bool: return item[0] == mod_id).size()
	n += providers.filter(func(item: Array) -> bool: return item[0] == mod_id).size()
	return n + words_mods.values().count(mod_id)

func _next() -> int:
	_serial += 1
	return _serial
