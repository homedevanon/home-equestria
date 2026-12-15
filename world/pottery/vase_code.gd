extends RefCounted
## A slot holds the whole wheel profile plus an immutable underglaze reference.
## Two saves of the same pot can point at different stages of the painting.
const COLOURS:=[Color("fff0d7"),Color("d98160"),Color("67c1b6"),Color("8465a0"),Color("ed96a4"),Color("335781"),Color("f3c15d")]
const GROUND:=["Porcelain","Terracotta","Celadon","Heather","Rose","Midnight","Buttercup"]
const DIMS:=Vector2i(432,234)
const SAMPLES:=[
	[.12,.85,.17,.32,.49,3],
	[.40,.21,.00,.09,.91,0],
	[.93,.79,.86,.88,.08,2],
	[.37,.46,.33,.99,.63,4],
	[.93,.98,.00,.05,.19,5]]
const NAMES:=["Plum","Bottle","Rice jar","Tulip","Fig"]
const H:=.312

static func valid(id:String)->bool:
	if not id.begins_with("vase:") or id.length() not in [34,59]:return false
	var fields:=id.split(":")
	if fields.size() not in [3,4] or fields[1].length()!=12 or fields[2].length()!=16:return false
	if fields.size()==4 and fields[3].length()!=24:return false
	for i in range(1,fields.size()):
		for code in fields[i]:
			if code not in "0123456789abcdef":return false
	return fields[1].right(2).hex_to_int()<COLOURS.size()

static func fresh(values:Array)->String:
	var bytes:=PackedByteArray()
	for k in range(5):bytes.append(clampi(roundi(float(values[k])*255.),0,255))
	bytes.append(clampi(int(values[5]),0,COLOURS.size()-1))
	return "vase:"+bytes.hex_encode()+":"+Crypto.new().generate_random_bytes(8).hex_encode()

static func shape(id:String)->Array:
	if not valid(id):return SAMPLES[0].duplicate()
	var b:=id.get_slice(":",1).hex_decode()
	return [b[0]/255.,b[1]/255.,b[2]/255.,b[3]/255.,b[4]/255.,int(b[5])]

static func glaze(id:String)->String:
	if not valid(id):return ""
	return id.get_slice(":",3)

static func height(profile:Array)->float:
	return H*lerpf(.64,1.244,float(profile[4]))

static func description(id:String)->Dictionary:
	var values:=shape(id)
	var title:String=GROUND[values[5]]+" vase"
	if not glaze(id).is_empty():title="Painted vase"
	return {"name":title,"description":"Thrown by hand at Rainwell Court. Hold it at an easel to paint it or set it out at home.","stack":1,"pottery":true}

static func digest(data:PackedByteArray)->String:
	var hash0:=HashingContext.new()
	hash0.start(HashingContext.HASH_SHA256)
	hash0.update(data)
	return hash0.finish().hex_encode().left(24)

