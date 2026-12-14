extends "res://world/shop/shop_items.gd"
## The Changeling Amulet as an item (amulet.gd): known to the catalogue so it can sit in Anon's hands and briefcase and be
## held up to a princess, but on no shelf: it is never sold, and only Celestia herself hands it out.
## (The game's own functions call its own has(), so every function the item passes through answers for it here.)

const _GF_ITEM := "wear:changeling-amulet:0"
static var _gf_icon: Texture2D


static func has(id: String) -> bool:
	return id == _GF_ITEM or super(id)


static func definition(id: String) -> Dictionary:
	if id == _GF_ITEM:
		return {"name": "The Changeling Amulet", "description": "A bronze triangle pendant set with emeralds, on a fine chain: Princess Celestia's own. Hold it up to Celestia to give it back to her; no other pony will take it.", "stack": 1, "price_bits": 0, "shop": false}
	return super(id)


static func kind(id: String) -> String:
	return "wear" if id == _GF_ITEM else super(id)


static func form_note(id: String, owned: bool = false) -> String:
	return "Princess Celestia's own · only she will take it" if id == _GF_ITEM else super(id, owned)


static func scene(id: String) -> PackedScene:
	if id != _GF_ITEM: return super(id)
	if not _scenes.has(id):
		var visual: Node3D = VISUAL.new()
		visual.name = "ShopItem"
		visual.item_id = id
		var packed := PackedScene.new()
		var result := packed.pack(visual)
		visual.free()
		if result != OK: return null
		_scenes[id] = packed
	return _scenes[id]


static func icon(id: String) -> Texture2D:
	if id != _GF_ITEM: return super(id)
	if _gf_icon == null:
		var bronze := Color("b0743a"); var dark := Color("4a2c17"); var gem := Color("2fa35c")
		var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		image.fill(Color(0, 0, 0, 0))
		var a := Vector2(10, 18); var b := Vector2(54, 18); var c := Vector2(32, 50)
		for y in 64:
			for x in 64:
				var p := Vector2(x + 0.5, y + 0.5)
				var s1 := _gf_side(a, b, p); var s2 := _gf_side(b, c, p); var s3 := _gf_side(c, a, p)
				var inside := (s1 >= 0.0 and s2 >= 0.0 and s3 >= 0.0) or (s1 <= 0.0 and s2 <= 0.0 and s3 <= 0.0)
				if inside:
					var edge := minf(minf(_gf_dist(a, b, p), _gf_dist(b, c, p)), _gf_dist(c, a, p))
					image.set_pixel(x, y, bronze if edge < 5.0 else dark)
				for g: Vector2 in [a, b, Vector2(32, 57)]:
					if p.distance_to(g) < 4.5: image.set_pixel(x, y, gem)
		_gf_icon = ImageTexture.create_from_image(image)
	return _gf_icon


static func _gf_side(a: Vector2, b: Vector2, p: Vector2) -> float:
	return (b - a).cross(p - a)


static func _gf_dist(a: Vector2, b: Vector2, p: Vector2) -> float:
	return Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p)
