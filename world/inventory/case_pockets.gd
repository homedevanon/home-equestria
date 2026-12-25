extends RefCounted
## Five physical pockets share the five wrist indices. Only the visible tray
## needs miniatures. Its meshes have no physics, tools, readers or save tokens.
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const STYLE := preload("res://world/ui/menu_style.gd")
const COUNT := 5
const PITCH := .119
const CENTER := .067
var _model: Node3D
var _store: RefCounted
var _ids := PackedStringArray()
var _pins: Array[Node3D] = []
var _pieces: Array[Node3D] = []
var _marks: Array[Label3D] = []
var active := false
var _focus := -1
var _redraw: Callable

func _init(model: Node3D, inventory: RefCounted, draw: Callable) -> void:
	_model = model
	_store = inventory
	_redraw = draw
	for i in COUNT:
		var anchor := model.get_node("Pocket%d"%i) as Node3D
		_pins.append(anchor)
		_ids.append("")
		var piece := Node3D.new()
		anchor.add_child(piece)
		_pieces.append(piece)
		var number := Label3D.new()
		number.double_sided = false
		number.font = STYLE.BOLD
		number.text = str(i+1)
		number.font_size = 56
		number.outline_size = 0
		number.pixel_size = .00038
		number.modulate = STYLE.CREAM
		number.position = Vector3(0,.0277,.0983)
		number.rotation.x = -.848
		number.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		anchor.add_child(number)
		_marks.append(number)
		anchor.hide()
	inventory.changed.connect(sync)

func reveal(show: bool) -> void:
	if show==active: return
	active = show
	for pin in _pins: pin.visible = active
	if active: sync()
	else: focus(-1,true)

func sync() -> void:
	if not active: return
	for index in COUNT:
		var id := str(_store.slots[index].get("id",""))
		if id==_ids[index]: continue
		_ids[index]=id
		_piece(index)
	_redraw.call()

func _piece(index: int) -> void:
	var parent := _pieces[index]
	for child in parent.get_children(): child.free()
	var id := _ids[index]
	if id.is_empty(): return
	if not (CATALOG.is_book(id) or CATALOG.is_letter(id) or CATALOG.is_art(id)) and _miniature(id,parent): return
	# Dynamic pictures, letters and scripted/modded items use their catalogue
	# illustration on the cushion. Never register a second physical tool.
	var texture := CATALOG.icon(id)
	if texture==null: return
	var paper := Sprite3D.new()
	paper.texture = texture
	paper.pixel_size = .096/float(maxi(texture.get_width(),texture.get_height()))
	paper.position = Vector3(0,.046,0)
	paper.rotation.x = -.46
	paper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(paper)

func icon_ready(id: String) -> void:
	if not active: return
	for i in COUNT:
		if _ids[i]==id:
			_piece(i)
			_redraw.call()

func _miniature(id: String, parent: Node3D) -> bool:
	var scene := CATALOG.scene(id)
	if scene==null: return false
	# Inspect static meshes outside the scene tree. _ready and gameplay logic
	# must never run in the tray, even when a mod supplies its own item scene.
	var item := scene.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED) as Node3D
	if item==null: return false
	if CATALOG.SEWN.valid(id) and item.has_method("fit"):
		item.call("fit",id)
	var leaves := item.find_children("*","MeshInstance3D",true,false)
	if item is MeshInstance3D: leaves.push_back(item)
	var copies: Array[MeshInstance3D] = []
	var bounds := AABB()
	var surfaces := 0
	for part: MeshInstance3D in leaves:
		if part.mesh==null or part.skin!=null: continue
		var local := Transform3D.IDENTITY
		var at: Node = part
		var hidden := false
		while at!=null:
			if at is Node3D:
				if not at.visible: hidden=true
				local=at.transform*local
			at=at.get_parent()
		if hidden: continue
		surfaces+=part.mesh.get_surface_count()
		if surfaces>7: break
		var stamp := MeshInstance3D.new()
		stamp.mesh = part.mesh
		stamp.material_override = part.material_override
		for s in part.get_surface_override_material_count():
			stamp.set_surface_override_material(s,part.get_surface_override_material(s))
		stamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stamp.transform = local
		var box := local*part.get_aabb()
		bounds = bounds.merge(box) if not copies.is_empty() else box
		copies.append(stamp)
	item.free()
	if surfaces>7 or copies.is_empty() or not bounds.is_finite() or bounds.size.length()<.0001:
		for piece in copies: piece.free()
		return false
	var spin := Basis(Vector3.UP,-.28)
	if bounds.size.y<bounds.size.z*.45: spin = Basis(Vector3.RIGHT,.47)*spin
	var box := Transform3D(spin,Vector3.ZERO)*bounds
	var scale := 1./maxf(box.size.x/.097,maxf(box.size.y/.092,box.size.z/.154))
	var centre := box.get_center()
	centre.y=box.position.y
	var placement := Transform3D(spin.scaled(Vector3.ONE*scale),Vector3(0,.002,0)-centre*scale)
	for piece in copies:
		piece.transform=placement*piece.transform
		parent.add_child(piece)
	return true

func focus(index: int, immediate := false) -> void:
	if index<0 or index>=COUNT or not active: index=-1
	if index==_focus: return
	var old := _focus
	_focus=index
	for i in [old,index]:
		if i<0: continue
		var piece := _pieces[i]
		_marks[i].modulate = STYLE.BUTTER if i==index else STYLE.CREAM
		var end := .022 if i==index else 0.
		if piece.has_meta("lift"): (piece.get_meta("lift") as Tween).kill()
		if immediate or STYLE.still() or _ids[i].is_empty(): piece.position.y=end
		else:
			var lift := piece.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			piece.set_meta("lift",lift)
			lift.tween_method(_height.bind(piece),piece.position.y,end,.12)
	_redraw.call()

func _height(y: float, piece: Node3D) -> void:
	piece.position.y=y
	_redraw.call()

func at(world: Vector3) -> int:
	if not active or not world.is_finite(): return -1
	var p := _model.to_local(world)
	if absf(p.z)>.143 or p.y<.004 or p.y>.166: return -1
	var i := roundi(p.x/PITCH)+2
	return i if i>=0 and i<COUNT else -1

## Letting go well above the tray stows normally. Reaching down into a
## numbered pocket deliberately chooses that space, just like its lid tile.
func drop_at(world: Vector3) -> int:
	var index := at(world)
	if index<0: return -1
	var p := _model.to_local(world)
	return index if p.y<.056 or p.z>.076 else -1

func center(i: int) -> Vector3:
	return _model.to_global(Vector3(PITCH*(i-2),CENTER,0.))

func hit(origin: Vector3, direction: Vector3) -> Vector3:
	if not active: return Vector3.INF
	var normal := _model.global_basis.y.normalized()
	var denominator := direction.dot(normal)
	if denominator>=-.0001: return Vector3.INF
	var distance := (center(2)-origin).dot(normal)/denominator
	if distance<0. or distance>3.8: return Vector3.INF
	var impact := origin+direction*distance
	return impact if at(impact)>=0 else Vector3.INF
