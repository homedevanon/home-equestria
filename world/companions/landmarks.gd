extends RefCounted
## Opt-in, read-only landmarks. Attach to a real, streamed position, never
## to a pooled light, display name or the player's personal map. No prompt,
## callback or inventory entry is read. Unloading the owner ends the sighting.
const GROUP:=&"companion_landmarks"
const LABEL:=&"perception_landmark"
const ALIASES:={"street_lamp":"streetlamp","lamppost":"streetlamp","lamp_post":"streetlamp",
	"streetlight":"streetlamp","street_light":"streetlamp"}


static func register(node:Node3D,kind:String)->void:
	if kind.is_empty() or kind.length()>40 or not kind.is_valid_ascii_identifier() or kind!=kind.to_lower():return
	node.set_meta(LABEL,kind)
	node.add_to_group(GROUP)


static func label(node:Node3D)->String:
	if not is_instance_valid(node) or not node.is_in_group(GROUP):return ""
	var value:Variant=node.get_meta(LABEL,"")
	if value is String and value.length()<=40 and value.is_valid_ascii_identifier() and value==value.to_lower():return value
	return ""
