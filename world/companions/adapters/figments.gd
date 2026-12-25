extends "res://world/companions/adapter.gd"
## Holds the story conditions that figments put on characters (world/figments/effects.gd) for the
## running world: they reach talk and decisions as context and travel with the save. No resident gets
## an operation from here. Only a figment in use adds or ends one (world/figments/spell.gd).
const EFFECTS := preload("res://world/figments/effects.gd")
var effects := EFFECTS.new(_hours)


func _hours() -> float:
	return service.day()*24.+service.hour() if is_instance_valid(service) and service.is_inside_tree() else 0.


## Who a body in the world is, for a figment: {"id","name","young"}. Empty for a thing or a stranger
## without an identity, so nothing is ever put on a wrong character.
func subject(id: String) -> Dictionary:
	var actor: Node3D = service.actor(id)
	if actor == null: return {}
	var who: Variant = actor.get("identity")
	var young: bool = who == null or bool(who.get("filly"))
	return {"id":id,"name":preload("res://world/names/names.gd").identity_name(id,id.capitalize()),"young":young}


func frame(id: String) -> String:
	var parts: PackedStringArray = []
	var who := subject(id)
	for part: String in [effects.frame(id,who.get("young",true)),effects.frame(EFFECTS.PLAYER)]:
		if not part.is_empty(): parts.append(part)
	return "\n".join(parts)


func observe(id: String, _actor: Node3D, _view: RefCounted) -> String: return effects.brief(id)
func checkpoint() -> Dictionary: return effects.checkpoint()
func restore(raw: Dictionary) -> void: effects.restore(raw)
