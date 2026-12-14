extends "res://mods/idle_life/idle_pose.gd"
## devanon patch 1.0.4 for Idle Life 1.5.1 (modChad; 1.0.0 to 1.0.3 were for 1.0.0 to 1.5.0, same fix). The author's pack is
## unchanged: this extends its idle_pose.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd)
## and loads only with exactly 1.5.1.
## The deep stretch stays inside pony_joint_limits (dev 2026-10-14: every pose writer stays inside the
## pony joint limits, rotations only). Its reach (idles.gd FREE_REACH) let her forelegs swing past
## their limits to reach the ground; here the stretch tips her only as far as her legs reach within
## them, through its own tip_trim, as the light stretch already does. Wing roots carry no limits, so
## the wing stretch and preening are unchanged.
## 1.0.3: Idle Life 1.5.0 also turns bones past the limits on purpose for its new idles (idles.gd
## FREE_BONES and FREE_NECK: the tippy-taps, the mood reactions, the hoof forelock sweep, the hat,
## the ear scratch, grazing). Those are left as their author made them (dev 2026-10-26: an animation
## that looks good may go past the limits); only the deep stretch is held, as before.


func _turn(sk: Skeleton3D, bone: int, axis: Vector3, angle: float, free := false) -> void:
	super(sk, bone, axis, angle, free and not idle in IDLES.FREE_REACH)
