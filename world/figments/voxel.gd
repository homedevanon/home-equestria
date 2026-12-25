extends RefCounted
## A drawing made solid. The picture is laid out in small square blocks, the longest side ACROSS of
## them, and stands THICK blocks deep. Only the faces that can be seen are built. The origin is the
## point where a hand holds it, the front looks along +Z and up is up.
const ACROSS:=48
const THICK:=3
## How much of a block has to be drawn on for it to be there. Low, so that thin lines stay whole.
const COVER:=.25
## Longest side in metres when nobody said how big it is, and what fits in a hand.
const USUAL:=.3
const SMALL:=.06
const BIG:=1.2

## The blocks of a picture: {"image","origin" (its corner on the page, in pixels),"step" (page pixels
## to a block)}, or {} for an empty page.
static func blocks(picture:Image)->Dictionary:
	var used:=picture.get_used_rect()
	if not used.has_area():return {}
	var step:=maxf(1.,maxi(used.size.x,used.size.y)/float(ACROSS))
	var wide:=Vector2i((Vector2(used.size)/step).ceil()).max(Vector2i.ONE)
	var made:=Image.create_empty(wide.x,wide.y,false,Image.FORMAT_RGBA8)
	for y:int in wide.y:
		for x:int in wide.x:
			var from:=Vector2i((Vector2(x,y)*step).floor())
			var to:=Vector2i((Vector2(x+1,y+1)*step).floor()).max(from+Vector2i.ONE).min(used.size)
			var seen:={}
			var full:=0
			for j:int in range(from.y,to.y):
				for i:int in range(from.x,to.x):
					var tone:=picture.get_pixel(used.position.x+i,used.position.y+j)
					if tone.a<.5:continue
					tone.a=1.
					full+=1
					seen[tone]=int(seen.get(tone,0))+1
			if full<=0 or full<COVER*(to.x-from.x)*(to.y-from.y):continue
			var best:Color=seen.keys()[0]
			for tone:Color in seen:
				if seen[tone]>seen[best]:best=tone
			made.set_pixel(x,y,best)
	return {"image":made,"origin":Vector2(used.position),"step":step} if made.get_used_rect().has_area() else {}

## {"mesh","bounds"}. grip is on the page in pixels, or INF for the middle. size_cm as it was drawn,
## or zero. frame is the step and place of the first drawing, so that the one going off fits it.
static func build(picture:Image,grip:=Vector2.INF,size_cm:=Vector2.ZERO,frame:={})->Dictionary:
	var laid:=blocks(picture)
	if laid.is_empty():return {}
	var image:Image=laid.image
	var wide:=image.get_size()
	var step:float=laid.step
	var pixel:float=frame.get("pixel",0.)
	if pixel<=0.:
		var longest:=maxf(size_cm.x,size_cm.y)*.01
		pixel=clampf(longest if longest>0. else USUAL,SMALL,BIG)/(maxi(wide.x,wide.y)*step)
	if frame.has("hold"):grip=frame.hold
	elif not grip.is_finite():grip=laid.origin+Vector2(wide)*step*.5
	# A hand holds something that is there, not the air beside it.
	else:grip=grip.clamp(laid.origin,laid.origin+Vector2(wide)*step)
	var a:=step*pixel
	var deep:float=frame.get("deep",THICK*a*.5)
	var corner:Vector2=(laid.origin-grip)*pixel
	var spots:=PackedVector3Array()
	var ways:=PackedVector3Array()
	var tones:=PackedColorArray()
	var dots:=PackedVector2Array()
	var order:=PackedInt32Array()
	var solid:=func(x:int,y:int)->bool:return x>=0 and y>=0 and x<wide.x and y<wide.y and image.get_pixel(x,y).a>.5
	# Corners go clockwise as seen from outside.
	var face:=func(p:Vector3,q:Vector3,r:Vector3,s:Vector3,way:Vector3,shade:Color,dot:Vector2)->void:
		var n:=spots.size()
		spots.append_array([p,q,r,s])
		ways.append_array([way,way,way,way])
		tones.append_array([shade,shade,shade,shade])
		dots.append_array([dot,dot,dot,dot])
		order.append_array([n,n+1,n+2,n,n+2,n+3])
	for y:int in wide.y:
		for x:int in wide.x:
			if not solid.call(x,y):continue
			# Every other block a touch darker, so that one can see they are blocks.
			var tone:=Color.WHITE.darkened(.045 if (x+y)%2==1 else 0.)
			var edge:=tone.darkened(.14)
			var dot:=(Vector2(x,y)+Vector2.ONE*.5)/Vector2(wide)
			var l:=corner.x+x*a
			var r:=l+a
			var t:=-(corner.y+y*a)
			var b:=t-a
			face.call(Vector3(l,t,deep),Vector3(r,t,deep),Vector3(r,b,deep),Vector3(l,b,deep),Vector3.BACK,tone,dot)
			face.call(Vector3(r,t,-deep),Vector3(l,t,-deep),Vector3(l,b,-deep),Vector3(r,b,-deep),Vector3.FORWARD,tone,dot)
			for z:int in THICK:
				var near:=deep-z*a if not frame.has("deep") else deep-z*deep*2./THICK
				var far:=near-(a if not frame.has("deep") else deep*2./THICK)
				if not solid.call(x-1,y):face.call(Vector3(l,t,far),Vector3(l,t,near),Vector3(l,b,near),Vector3(l,b,far),Vector3.LEFT,edge,dot)
				if not solid.call(x+1,y):face.call(Vector3(r,t,near),Vector3(r,t,far),Vector3(r,b,far),Vector3(r,b,near),Vector3.RIGHT,edge,dot)
				if not solid.call(x,y-1):face.call(Vector3(l,t,far),Vector3(r,t,far),Vector3(r,t,near),Vector3(l,t,near),Vector3.UP,edge,dot)
				if not solid.call(x,y+1):face.call(Vector3(l,b,near),Vector3(r,b,near),Vector3(r,b,far),Vector3(l,b,far),Vector3.DOWN,edge,dot)
	var parts:=[]
	parts.resize(Mesh.ARRAY_MAX)
	parts[Mesh.ARRAY_VERTEX]=spots
	parts[Mesh.ARRAY_NORMAL]=ways
	parts[Mesh.ARRAY_COLOR]=tones
	parts[Mesh.ARRAY_TEX_UV]=dots
	parts[Mesh.ARRAY_INDEX]=order
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,parts)
	mesh.surface_set_material(0,_paint(image))
	return {"mesh":mesh,"bounds":mesh.get_aabb(),"frame":{"pixel":pixel,"hold":grip,"deep":deep},"faces":order.size()/6}

## The crayon colours stay the crayon colours in the shade, as on the player's paintings (art_item.gd).
static func _paint(image:Image)->StandardMaterial3D:
	var made:=StandardMaterial3D.new()
	made.albedo_texture=ImageTexture.create_from_image(image)
	made.texture_filter=BaseMaterial3D.TEXTURE_FILTER_NEAREST
	made.emission_enabled=true
	made.emission=Color.WHITE
	made.emission_operator=BaseMaterial3D.EMISSION_OP_MULTIPLY
	made.emission_texture=made.albedo_texture
	made.emission_energy_multiplier=.4
	made.vertex_color_use_as_albedo=true
	made.vertex_color_is_srgb=true
	made.roughness=.95
	made.metallic_specular=.15
	return made
