extends "res://mods/dance_mod/main.gd"
## devanon patch 1.0.2 for Dance Mod 2.1.1 (Anon; the 2026-11-08 update of Pony Dances); bundled_mods.json
## lists it beside Dance Mod 2.1.1 (order 111). The author's pack is unchanged and
## every dance, song and pose stays as he made it: this extends his main.gd (mod.json "patches" and
## "extends", world/modding/mod_loader.gd) and loads only with exactly 2.1.1.
## - No world loaded (title screen, loading): 2.1.1 searched the whole scene tree for the player on
##   every physics tick (about 2.5 ms a tick in a 5000-node tree). Nothing runs now until a world is
##   loaded (Mods.game), and in a world without the player yet it looks once a second.
## - On desktop 2.1.1 searched the whole scene tree for VR controllers every 2 seconds, for good; the
##   search now runs only in VR.
## - Y is a letter while a text field has the keyboard (the chat box, the console): 2.1.1 polled it,
##   so typing a word with a "y" started or stopped a dance. (The game itself also hides typed keys
##   from mods since 2026-11-19, world/ui/typing_guard.gd; this stays for a game with that off.)
## 1.0.1 (2026-11-19 thread: "once it finished, controls completely locked other than menu and I
## had to quit"): 2.1.1 saved the player's controls lock as the dance began and wrote that value
## back as it ended. Begun while the chat box held the lock (typing "y" in 0.3.1 did exactly that),
## it saved "locked"; the chat let go while she danced; the end of the dance locked him again, with
## nothing left to unlock him. Now:
## - While she dances the dance holds the lock itself: if whoever held it before lets go, the dance
##   takes it over, so its end unlocks him.
## - At the end it never locks him again: a lock someone else still holds stays theirs.
## - A menu that remembers the lock and puts it back when it closes (pause, saves, settings) is
##   waited for: the dance lets go only once it has closed (the music can end while paused).
## - No dance starts while he types or while the game is paused.

const PATCH_SEARCH_EVERY := 1.0
var _patch_next_search := 0.0
var _patch_leaving := false


func _physics_process(delta: float) -> void:
	# 2.1.1's _process only moves her tail while she dances; it is off the rest of the time.
	if is_processing() != _dancing: set_process(_dancing)
	if not _dancing and not is_instance_valid(_player):
		if not is_instance_valid(Mods.game):
			return
		var now := Time.get_ticks_msec() / 1000.0
		if now < _patch_next_search:
			return
		_patch_next_search = now + PATCH_SEARCH_EVERY
	super(delta)
	# Whoever held the lock before the dance let go (the chat box closing writes "unlocked"): the
	# dance holds it now, and its end gives it back unlocked.
	if _dancing and _locked_by_us and is_instance_valid(_player) and _player.get("controls_locked") == false:
		_player.set("controls_locked", true)
		_lock_was = false


func _exit_tree() -> void:
	_patch_leaving = true
	super()


func _toggle() -> void:
	if not _dancing and (_patch_typing() or get_tree().paused):
		return
	super()


## 2.1.1 wrote back the lock it found as the dance began. A lock found held stays as it is now
## (its holder still has it, or has already put back its own value). While a menu that put the lock
## on over the dance is open, nothing is released: it puts the dance's lock back when it closes, and
## 2.1.1 calls this every physics tick after a dance, so the release follows on the next one.
func _release_lock() -> void:
	if not _locked_by_us or not is_instance_valid(_player):
		super()
		return
	if not _patch_leaving and _patch_menu_open():
		return
	if _lock_was:
		_lock_was = bool(_player.get("controls_locked"))
	super()


## The game's menus that remember the controls lock and restore it on close (pause_menu.gd,
## save_menu.gd, settings_menu.gd); the pause menu also stops the world.
func _patch_menu_open() -> bool:
	if get_tree().paused:
		return true
	var pause := get_tree().get_first_node_in_group("pause_menu")
	if pause != null and pause.get("opened") == true:
		return true
	var game: Variant = Mods.game
	if is_instance_valid(game):
		for key: String in ["save_menu", "settings_menu"]:
			var menu: Variant = (game as Node).get(key)
			if is_instance_valid(menu) and (menu as Object).get("opened") == true:
				return true
	return false


func _refs() -> void:
	if not _xr():
		# The controller scan below waits 2 s after the last one: always "just scanned" on desktop.
		_scan_at = Time.get_ticks_msec() / 1000.0
	super()


func _check_input(delta: float) -> void:
	if _patch_typing():
		if Input.is_key_pressed(KEY_Y):
			# Typed, not pressed: the release (or a long hold) must not toggle or open the menu.
			_hold = maxf(_hold, 0.001)
			_consumed = true
		return
	super(delta)


func _patch_typing() -> bool:
	var viewport := get_viewport()
	var focus: Control = viewport.gui_get_focus_owner() if viewport != null else null
	if focus is LineEdit or focus is TextEdit:
		return true
	return is_instance_valid(_player) and _player.has_meta("chat_typing") and _player.get_meta("chat_typing") == true
