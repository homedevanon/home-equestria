extends RefCounted
## Value check shared by the world context and file readers that restrict access to one world.

static func valid_id(id:String)->bool:
	if id.is_empty() or id.length()>64:return false
	for c in id:
		if not c in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-":return false
	return true
