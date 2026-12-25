extends RefCounted
## A place that stands in the open sky, like Cloudsdale. Its owner joins the group and answers
## sky_weight(position): 1 on its streets, 0 on the land below. The light profile, the wind bed and
## the insects of the land ask here. Nobody in the group means every answer is 0.
const GROUP:=&"sky_places"

static func weight(node:Node,at:Vector3)->float:
	if not node.is_inside_tree() or not at.is_finite():return 0.
	var best:=0.
	for place:Node in node.get_tree().get_nodes_in_group(GROUP):best=maxf(best,float(place.call("sky_weight",at)))
	return best
