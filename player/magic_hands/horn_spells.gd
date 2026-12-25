extends RefCounted
## Non-persistent state on the player's existing horn controller. Only this
## player action can start a spell. Never borrow a companion's magic.
const FIRE := preload("res://player/magic_hands/fire_cast.gd")
var glow:OmniLight3D
var spark:Node3D
var ready_at:=0

func cast(owner:Node,key:String)->String:
	var rig:=owner.rig as Node3D
	if not is_instance_valid(rig) or not rig.is_inside_tree() or rig.get("controls_locked")==true or owner.get_tree().paused:return "Magic is paused."
	var camera:=owner._camera() as Camera3D
	if not is_instance_valid(camera) or not camera.is_inside_tree():return "No view to aim from."
	var magic:=owner.form.magic() as Node
	if not is_instance_valid(magic):return "You need a unicorn horn."
	if key=="release":
		if not owner._hold.holding():return "Nothing is lifted."
		owner._release(false)
		return "Set down."
	if key=="dark":
		if not is_instance_valid(glow):return "Your horn light is off."
		glow.queue_free()
		glow=null
		return "Light out."
	if Time.get_ticks_msec()<ready_at:return "Give your horn a moment."
	ready_at=Time.get_ticks_msec()+320
	if key=="lift":
		if owner._hold.holding():return "Set it down first."
		owner._lift()
		return "Lifted. Say Cast release to lower it." if owner._hold.holding() else "Aim at a loose object or a willing pony."
	if key=="sparkle":return "Sparkles!" if magic.sparkle() else "No horn light."
	if not key in ["light","fireball"]:return ""
	if key=="fireball" and is_instance_valid(spark) and not spark.landed:return "Already in flight."
	if not magic.cast(.61):return "No horn light."
	if key=="light":
		if not is_instance_valid(glow):
			glow=OmniLight3D.new()
			glow.name="ReadingLight"
			glow.light_color=Color("ffe8b7").lerp(magic.color,.15)
			glow.light_energy=1.48
			glow.omni_range=6.8
			glow.shadow_enabled=false
			glow.position=Vector3(0,.18,-.23)
			camera.add_child(glow)
		return "Horn light on. Say Cast douse to turn it off."
	var origin:Vector3=magic.tip_world()
	if not origin.is_finite():return "No clear aim."
	var axis:Vector3=-camera.global_basis.z
	var skip:Array[RID]=[]
	for body:Variant in [rig,owner.form.avatar]:
		if body is CollisionObject3D:skip.append(body.get_rid())
	var query:=PhysicsRayQueryParameters3D.create(camera.global_position,camera.global_position+axis*18.,1,skip)
	var wall:=camera.get_world_3d().direct_space_state.intersect_ray(query)
	var aim:Vector3=wall.get("position",query.to)
	if (aim-origin).dot(axis)<.21:return "Too close. Take a step back."
	# Don't spawn beyond a surface when the player is leaning into a wall.
	var clear:=PhysicsRayQueryParameters3D.create(query.from,origin,1,skip)
	if not camera.get_world_3d().direct_space_state.intersect_ray(clear).is_empty():return "No space at the horn."
	var shot:=FIRE.new()
	shot.name="Fireball"
	owner.add_child(shot)
	if not shot.start(origin,aim-origin,skip):
		shot.queue_free()
		return "No space at the horn."
	spark=shot
	return "Fireball!"

func stop()->void:
	if is_instance_valid(glow):glow.queue_free()
	glow=null
