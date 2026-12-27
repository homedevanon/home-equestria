extends RefCounted
## A shared folded card on the surface. Long names get a second line.
const STOCK := preload("res://world/shop/stalls/ticket.res")
const FADE := preload("res://world/food/food_mesh_merge.gd")
const TYPE := preload("res://world/ui/fonts/CelestiaMediumRedux.ttf")

static func mount(display: Node3D, at: Transform3D, words: String, typeface: Font, food := false) -> MeshInstance3D:
	var card := MeshInstance3D.new()
	card.name = "FoodPriceCard" if food else "ShopPriceCard"
	card.mesh = STOCK
	card.top_level = true
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var label := Label3D.new()
	label.name = "PriceLabel"
	label.font = typeface
	label.rotation.x = -PI / 3.
	label.position = Vector3(0,.0286,.0015)
	label.pixel_size = .0005
	label.font_size = 37
	label.width = 403.
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.outline_size = 0
	label.modulate = Color("4d2744")
	card.add_child(label)
	display.add_child(card)
	card.global_transform = at
	write(label,words)
	FADE.fade_out_far(card,.245)
	FADE.fade_out_far(label,.13)
	# At 900p and a normal 75-degree view the largest 19.5mm type
	# is below a pixel at 12m. Leave the folded card and goods in place.
	if not preload("res://world/perf/try_switch.gd").off("ticket_range"):
		label.visibility_range_end = 13.
		label.visibility_range_end_margin = 2.
		if label.has_meta(&"far_cap_own_end"): label.set_meta(&"far_cap_own_end", 13.)
	return card

## The measured customer place nearest along the counter to an item at `x`.
static func before(queue: Array[Vector3], x: float) -> Vector3:
	var best := queue[0]
	for place: Vector3 in queue:
		if absf(place.x-x) < absf(best.x-x): best = place
	return best

static func write(label: Label3D, words: String) -> void:
	var biggest := 0
	var lines:=words.split("\n")
	for line in lines: biggest=maxi(biggest,line.length())
	label.font_size = 27 if biggest>22 or lines.size()>2 else 32 if biggest>16 else 39
	label.text = words
