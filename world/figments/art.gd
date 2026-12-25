extends RefCounted
## Pictures and letters of the drawing menu, made from art_data.gd once and kept.
const DATA:=preload("res://world/figments/art_data.gd")
const INK:=Color("3b2a33")
const LETTER:=9
static var _made:={}

static func word(name:String,frame:int)->ImageTexture:
	var key:=name+str(frame)
	if _made.has(key):return _made[key]
	var row:Dictionary=DATA.WORDS[name][frame]
	var bits:=Marshalls.base64_to_raw(row.bits)
	var picture:=Image.create_empty(row.w,row.h,false,Image.FORMAT_RGBA8)
	for i:int in int(row.w)*int(row.h):
		if bits[i>>3]&(128>>(i&7)):picture.set_pixel(i%int(row.w),i/int(row.w),INK)
	_made[key]=ImageTexture.create_from_image(picture)
	return _made[key]

static func frames(name:String)->int:return DATA.SPRITES[name].size()

static func picture(name:String,frame:=0,main:=Color("ff4b4b"),big:=1)->Image:
	var rows:PackedStringArray=str(DATA.SPRITES[name][frame%frames(name)]).split("/")
	var made:=Image.create_empty(rows[0].length(),rows.size(),false,Image.FORMAT_RGBA8)
	var face:=Color.WHITE if main.get_luminance()<.12 else Color(DATA.PALETTE["k"])
	for y:int in rows.size():
		for x:int in rows[y].length():
			var letter:=rows[y][x]
			if letter==".":continue
			var tone:=Color(DATA.PALETTE[letter])
			if name in ["blob","happy","sleepy"]:
				match letter:
					"c":tone=main
					"l":tone=main.lerp(Color.WHITE,.7)
					"d":tone=main.darkened(.2)
					"p":tone=main.lerp(Color("ff82a0"),.45)
					"k":tone=face
			elif name=="pencil" and letter=="c":tone=main
			made.set_pixel(x,y,tone)
	if big>1:made.resize(made.get_width()*big,made.get_height()*big,Image.INTERPOLATE_NEAREST)
	return made

static func sprite(name:String,frame:=0,main:=Color("ff4b4b"))->ImageTexture:
	var key:=name+str(frame%frames(name))+main.to_html()
	if not _made.has(key):_made[key]=ImageTexture.create_from_image(picture(name,frame,main))
	return _made[key]

## A font of fixed pixels. Letters it lacks come from the game's reading font.
static func font()->FontFile:
	if _made.has("font"):return _made["font"]
	var made:=FontFile.new()
	var size:=Vector2i(LETTER,0)
	made.antialiasing=TextServer.FONT_ANTIALIASING_NONE
	made.hinting=TextServer.HINTING_NONE
	made.subpixel_positioning=TextServer.SUBPIXEL_POSITIONING_DISABLED
	made.fixed_size=LETTER
	made.set_cache_ascent(0,LETTER,8.)
	made.set_cache_descent(0,LETTER,3.)
	var sheet:=Image.create_empty(512,16,false,Image.FORMAT_RGBA8)
	var at:=1
	for letter:String in DATA.GLYPHS:
		var rows:PackedStringArray=str(DATA.GLYPHS[letter]).split("/")
		var wide:=1
		for row:String in rows:wide=maxi(wide,row.length())
		for y:int in rows.size():
			for x:int in rows[y].length():
				if rows[y][x]=="#":sheet.set_pixel(at+x,1+y,Color.WHITE)
		var code:=letter.unicode_at(0)
		made.set_glyph_advance(0,LETTER,code,Vector2(wide+1,0))
		made.set_glyph_offset(0,size,code,Vector2(0,-7))
		made.set_glyph_size(0,size,code,Vector2(wide,9))
		made.set_glyph_uv_rect(0,size,code,Rect2(at,1,wide,9))
		made.set_glyph_texture_idx(0,size,code,0)
		at+=wide+2
	made.set_texture_image(0,size,0,sheet)
	made.fallbacks=[preload("res://world/books/fonts/AtkinsonHyperlegible-Regular.ttf")]
	_made["font"]=made
	return made

## A picture made smaller that keeps its thin lines: where the middle of a patch is empty, whatever is
## drawn in the patch counts.
static func small(picture_:Image,wide:int)->Image:
	var made:=Image.create_empty(wide,wide,false,Image.FORMAT_RGBA8)
	var step:=picture_.get_width()/float(wide)
	for y:int in wide:
		for x:int in wide:
			var from:=Vector2i(int(x*step),int(y*step))
			var to:=Vector2i(maxi(from.x+1,int((x+1)*step)),maxi(from.y+1,int((y+1)*step)))
			var tone:=picture_.get_pixelv((from+to)/2)
			if tone.a<.5:
				for j:int in range(from.y,to.y):
					for i:int in range(from.x,to.x):
						if tone.a<.5:tone=picture_.get_pixel(i,j)
			if tone.a>=.5:made.set_pixel(x,y,tone)
	return made

# ---- small parts every screen of the menu uses ----

static func label(where:Rect2,wrap:=false)->Label:
	var made:=Label.new()
	made.position=where.position
	made.size=where.size
	made.clip_text=true
	made.text_overrun_behavior=TextServer.OVERRUN_TRIM_CHAR
	made.mouse_filter=Control.MOUSE_FILTER_IGNORE
	made.add_theme_font_override("font",font())
	made.add_theme_font_size_override("font_size",LETTER)
	made.add_theme_color_override("font_color",INK)
	made.add_theme_constant_override("line_spacing",0)
	if wrap:made.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	return made

## A line or a box one can write in, without any looks of its own.
static func writing(made:Control,where:Rect2,hint:String)->Control:
	made.position=where.position
	made.size=where.size
	made.set("placeholder_text",hint)
	made.set("caret_blink",true)
	made.set("context_menu_enabled",false)
	made.add_theme_font_override("font",font())
	made.add_theme_font_size_override("font_size",LETTER)
	made.add_theme_constant_override("minimum_character_width",0)
	made.add_theme_constant_override("line_spacing",1)
	for state:String in ["normal","focus","read_only"]:made.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	for row:Array in [["font_color",INK],["caret_color",Color("22b14c")],["font_placeholder_color",Color("a8966a")],["selection_color",Color("ffd23f")],["font_selected_color",INK],["background_color",Color.TRANSPARENT]]:
		made.add_theme_color_override(row[0],row[1])
	return made
