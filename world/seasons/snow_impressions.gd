extends RefCounted
## Eight metres around the viewer get a second R8 channel for boot heels and
## hoof rims. The 48 m map remains responsible for grass, NPCs and snow play.
## Only allocate it on a High trail, and never upload while nobody moves.
const SIZE := 256
const SPAN := 8.0
const TEXEL := SPAN / SIZE
const WINDOW_STEP := 1.0
var image: Image
var texture: ImageTexture
var origin := Vector2.ZERO
var dirty := false
var uploads := 0

func _init(eye: Vector3) -> void:
	image = Image.create(SIZE,SIZE,false,Image.FORMAT_R8)
	origin = _corner(eye)
	texture = ImageTexture.create_from_image(image)

func _corner(eye: Vector3) -> Vector2:
	return Vector2(eye.x,eye.z).snapped(Vector2.ONE * WINDOW_STEP) - Vector2.ONE * SPAN * .5

func rect() -> Vector4:
	return Vector4(origin.x, origin.y, SPAN, SPAN)

func scroll(eye: Vector3) -> bool:
	var corner := _corner(eye)
	if corner == origin: return false
	var move := Vector2i(((corner-origin)/TEXEL).round())
	origin = corner
	var next := Image.create(SIZE,SIZE,false,Image.FORMAT_R8)
	if absi(move.x) < SIZE and absi(move.y) < SIZE:
		next.blit_rect(image,Rect2i(0,0,SIZE,SIZE),-move)
	image = next
	dirty = true
	return true

## Draw in the travel basis. A split sole and heel leave an instep. The
## rounded hoof compresses snow around the rim and leaves a shallow frog.
func press(at: Vector2, direction: Vector2, boot: bool, side: float) -> void:
	var c := (at-origin) / TEXEL
	var pad := 6 if boot else 4
	if c.x < -pad or c.y < -pad or c.x >= SIZE+pad or c.y >= SIZE+pad: return
	var across := Vector2(-direction.y, direction.x) * side
	for y in range(maxi(0,int(c.y)-pad),mini(SIZE,int(c.y)+pad+1)):
		for x in range(maxi(0,int(c.x)-pad),mini(SIZE,int(c.x)+pad+1)):
			var d := (Vector2(x+.5,y+.5)-c) * TEXEL
			var u := d.dot(across)
			var v := d.dot(direction)
			var value: float
			if boot:
				var toe := Vector2((u + v*.06)/.071,(v-.054)/.094).length()
				var heel := Vector2(u/.061,(v+.088)/.056).length()
				value = 1. - smoothstep(.78,1.19,minf(toe,heel))
				if v > -.01 and v < .10: value *= .87+.13*cos(v*164.)
			else:
				var oval := Vector2(u/.087,(v-.006)/.091).length()
				var rim := smoothstep(.23,.76,oval)
				value = (1.-smoothstep(.81,1.18,oval)) * (.48+.52*rim)
				if v < -.024 and absf(u) < .035: value *= .4
			if value > image.get_pixel(x,y).r: image.set_pixel(x,y,Color(value,0,0))
	dirty = true

func refill(retained: float) -> void:
	if retained <= .0: image.fill(Color.BLACK)
	else: image.adjust_bcs(retained,1.,1.)
	dirty = true

func publish() -> void:
	if not dirty: return
	texture.update(image)
	dirty = false
	uploads += 1
