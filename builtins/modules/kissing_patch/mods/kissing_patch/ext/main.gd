extends "res://mods/kissing/main.gd"
## devanon patch 1.1.0 for Kissing 1.2.18 (modChad). The author's pack is unchanged: this extends
## its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd) and loads only with
## exactly 1.2.18. Kiss Intensity extends main.gd after this (it mounts later), so its own
## overrides sit on top of this one. (Kissing_patch 1.0.x was the idle fix for 1.2.9 to 1.2.11,
## merged into Kissing 1.2.13 as idle.gd.)
## Idle cost (CPU profile 2026-12-07, 49 ponies, town square, fast CPU): _hook_ponies() took about
## 10 us of every physics tick. It walked the kisser's whole list of ponies on every tick to find
## one not yet hooked, and once every pony is hooked there is none. Now the list is walked only
## when it or _hooked has changed since the last walk that left nopony to hook: the same Array,
## equal element by element to the copy taken then (one native compare), and _hooked the same
## size. A new pony is always a new element, so she is hooked on the same tick as before. A pony
## with no physical_reaction signal is never hooked; while one is in the list, every tick walks
## it, as before.

## Set false to walk the list on every tick, as the author's _hook_ponies() does (A/B).
const PATCH_HOOK_SKIP := true

var _patch_hook_list: Variant = null   # the kisser's ponies Array of the last walk, or null
var _patch_hook_copy: Variant = null   # its elements then
var _patch_hook_count := -1            # _hooked.size() then


func _hook_ponies() -> void:
	if not PATCH_HOOK_SKIP:
		super()
		return
	var ponies: Variant = _kisser.get(&"ponies")
	if ponies is Array and _patch_hook_list is Array and _patch_hook_count == _hooked.size() \
			and is_same(ponies, _patch_hook_list) and ponies == _patch_hook_copy:
		return
	_patch_hook_list = null
	super()
	if not ponies is Array: return
	for pony: Variant in ponies:
		if is_instance_valid(pony) and not _hooked.has(pony): return
	_patch_hook_list = ponies
	_patch_hook_copy = (ponies as Array).duplicate()
	_patch_hook_count = _hooked.size()
