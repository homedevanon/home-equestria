extends "res://mods/flowing_manes/main.gd"
## devanon patch 1.1.0 for Flowing Manes 1.0.1 (modChad). The author's pack is unchanged: this extends
## its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd) and loads only with
## exactly 1.0.1.
## 1.0.1 took in the earlier patch's shader warm-up, and stops driving a princess once her flow has
## faded out (one last push at amount 0, then nothing). Her tail sway modifier stays active on her
## skeleton though it writes nothing at 0, and an active modifier keeps the game from resting a far
## pony's rig (pony_locomotion.gd _update_rig_rates). Here the last push switches it off, and the
## first push as she fades back in switches it on.


func _drive(pony: Node3D, row: Dictionary) -> void:
	var faded := float(row.amount) <= 0.0
	var sway: Variant = row.sway
	if is_instance_valid(sway) and (sway as SkeletonModifier3D).active == faded:
		(sway as SkeletonModifier3D).active = not faded
	super(pony, row)


## A re-dress while she is faded out makes a new sway, active as made: one more push rests it too.
func _apply(pony: Node3D) -> void:
	super(pony)
	(_ponies[pony] as Dictionary)["parked"] = false
