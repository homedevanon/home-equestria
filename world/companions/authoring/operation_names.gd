extends RefCounted
## Deterministic public vocabulary. Older files and short calls keep
## working. Aliases never add an operation that is missing on a ticket.
const LONG:={"one":"find_nearest","all":"find_all","check":"inspect","surface":"find_surface","seats":"find_seats","go":"walk_to","place":"find_place","hold":"hold_open","until":"wait_until","cross":"wait_for_crossing","wait":"hold_position","leave":"end_company","exit":"find_exit"}


static func display(op:String,form:String,compact_names:bool)->String:
	if compact_names or form not in ["python","calls"]:return op
	return LONG.get(op,op)


static func canonical(name:String)->String:
	var op:Variant=LONG.find_key(name)
	return op if op is String else name
