extends RefCounted
## Binary half-metre footprint raster. Store only occupied 64 m pages.
## One contiguous window preserves the original bilinear edge at page seams.
const PAGE := 128
const SPAN := 6 * PAGE
var size: Vector2i
var pages := {}

func _init(dimensions: Vector2i) -> void:
	size=dimensions

func mark(start: int, last: int, row: int) -> void:
	var key := Vector2i(start/PAGE,row/PAGE)
	while start<=last:
		var end := mini((key.x+1)*PAGE-1,last)
		var image: Image = pages.get(key)
		if not image:
			image = Image.create_empty(PAGE,PAGE,false,Image.FORMAT_R8)
			pages[key]=image
		image.fill_rect(Rect2i(start%PAGE,row%PAGE,end-start+1,1),Color(1,0,0))
		start=end+1
		key.x+=1

func window(centre: Vector2) -> Rect2i:
	# Max distance from the snapped centre is 32 m in each axis.
	# The remaining 160 m covers the 125 m outer ring, including its fade.
	var origin := Vector2i((centre/PAGE).round())*PAGE-Vector2i.ONE*(SPAN/2)
	return Rect2i(origin,Vector2i.ONE*SPAN).intersection(Rect2i(Vector2i.ZERO,size))

func read(rect: Rect2i) -> Image:
	if not rect.has_area(): return null
	var image: Image
	var start := rect.position/PAGE
	var limit := (rect.end-Vector2i.ONE)/PAGE
	for z in range(start.y,limit.y+1):
		for x in range(start.x,limit.x+1):
			var key := Vector2i(x,z)
			var page: Image = pages.get(key)
			if not page: continue
			if not image: image=Image.create_empty(rect.size.x,rect.size.y,false,Image.FORMAT_R8)
			var offset := key*PAGE
			var patch := Rect2i(offset,Vector2i.ONE*PAGE).intersection(rect)
			image.blit_rect(page,Rect2i(patch.position-offset,patch.size),patch.position-rect.position)
	return image

## Only offline inspection needs a complete raster.
func image() -> Image:
	var result := read(Rect2i(Vector2i.ZERO,size))
	return result if result else Image.create_empty(size.x,size.y,false,Image.FORMAT_R8)
