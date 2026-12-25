extends RefCounted
## A ticket carries the cut and a compact style. An outfit stores only
## the serial. Never recover the ticket from a saved outfit reference.
const PREFIX := "sew:"
const STOCK := {"sew:suit":"shirt","sew:pants":"trousers","sew:shoes":"shoes"}
const SLOTS := ["shirt","coat","trousers","shoes","hat"]
const CUTS := ["shirt","vest","cap"]
const LABELS := {"suit":"Suit jacket, shirt & tie","pants":"Suit trousers","shoes":"Dress shoes","shirt":"Day shirt","vest":"Quilted vest","cap":"Propeller cap"}
const PATTERNS := ["Plain","Deck stripes","Check","Dots","Import"]
const SIZES := [.25,.35,.5,.707,1.,1.414,2.,2.828,4.]
const PRICE := 50
const STAMP := 24
const DIGITS := "0123456789abcdef"


static func defaults(cut:="shirt")->Dictionary:
	return {"cut":cut,"fabric":"256b7d","trim":"ffe3a8","print":1,"scale":4,"angle":0,"x":8,"y":8,"tile":true,"image":""}


static func hex_text(s:Variant,n:int)->bool:
	if not s is String or s.length()!=n:return false
	for c:String in s:
		if c not in DIGITS:return false
	return true


static func _number(x:Variant,limit:int)->bool:
	return (x is int or x is float) and is_finite(float(x)) and x>=0 and x<limit and x==int(x)


static func accepts(style:Dictionary)->bool:
	if style.get("cut") not in CUTS or not hex_text(style.get("fabric"),6) or not hex_text(style.get("trim"),6):return false
	if not _number(style.get("print"),PATTERNS.size()) or not _number(style.get("scale"),SIZES.size()):return false
	if not _number(style.get("angle"),24) or not _number(style.get("x"),17) or not _number(style.get("y"),17):return false
	if not style.get("tile") is bool:return false
	return hex_text(style.get("image"),STAMP) if style.print==4 else style.get("image","")==""


static func make(style:Dictionary)->String:
	if not accepts(style):return ""
	var bytes:=PackedByteArray([CUTS.find(style.cut),style.print,style.scale,style.angle,style.x,style.y,int(style.tile)])
	var tag:=Crypto.new().generate_random_bytes(10).hex_encode()
	var picture:String=":"+style.image if style.print==4 else ""
	return PREFIX+tag+":"+bytes.hex_encode()+style.fabric+style.trim+picture


static func valid(item:Variant)->bool:
	if not item is String or not item.begins_with(PREFIX):return false
	if STOCK.has(item):return true
	if item.length() not in [51,52+STAMP]:return false
	var fields:PackedStringArray=item.split(":")
	if fields.size() not in [3,4] or not hex_text(fields[1],20) or not hex_text(fields[2],26):return false
	if fields.size()==4 and not hex_text(fields[3],STAMP):return false
	var b:=fields[2].hex_decode()
	return b[0]<CUTS.size() and b[1]<PATTERNS.size() and b[2]<SIZES.size() and b[3]<24 and b[4]<=16 and b[5]<=16 and b[6]<=1 and (b[1]==4)==(fields.size()==4)


static func serial(item:String)->String:
	return item.get_slice(":",1) if valid(item) else ""


static func cut(item:String)->String:
	if not valid(item):return ""
	if item in STOCK:return item.get_slice(":",1)
	return CUTS[item.get_slice(":",2).left(2).hex_to_int()]


static func slot(item:String)->String:
	if STOCK.has(item):return STOCK[item]
	return str({"vest":"coat","cap":"hat","shirt":"shirt"}.get(cut(item),""))


static func design(item:String)->Dictionary:
	if not valid(item) or item in STOCK:return {}
	var packed:=item.get_slice(":",2)
	var b:=packed.hex_decode()
	return {"cut":CUTS[b[0]],"print":b[1],"scale":b[2],"angle":b[3],"x":b[4],"y":b[5],"tile":b[6]==1,
		"fabric":packed.substr(14,6),"trim":packed.substr(20,6),"image":item.get_slice(":",3)}


static func label(item:String)->String:
	var kind:=cut(item)
	if kind.is_empty():return ""
	if item in STOCK:return LABELS[kind]
	var style:=design(item)
	var finish:String="print" if style.print==4 else str(PATTERNS[style.print]).to_lower()
	return "%s · %s %s"%[LABELS[kind],finish,serial(item).right(4).to_upper()]


static func definition(item:String)->Dictionary:
	if not valid(item):return {}
	var text:="Part of your original wardrobe. Put it on or hang it up." if item in STOCK else "Tailored for Anon. Hold it against your chest or use it to put it on. A gift stays with its recipient."
	return {"name":label(item),"stack":1,"description":text,"price_bits":0 if item in STOCK else PRICE,"garment":true}


static func compatible(worn:Dictionary)->bool:
	return not worn.has("coat") or cut(str(worn.get("shirt","")))=="shirt"
