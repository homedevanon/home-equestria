extends RefCounted
## Old Persian cuneiform (Unicode 103A0–103DF). Approximate the sounds of
## English in the available sign inventory. This is a reversible display
## choice. No replacement text is ever written to a story or a save file.
const ODDS := 500
const FIRST := 0x103a0
const SINGLE := {"a":0,"b":18,"c":3,"d":13,"e":1,"f":19,"g":5,"h":35,
	"i":1,"j":9,"k":3,"l":30,"m":22,"n":20,"o":2,"p":17,"q":3,
	"r":28,"s":31,"t":11,"u":2,"v":26,"w":26,"y":25,"z":32}
const PAIRS := {"sh":33,"ch":8,"th":16,"ph":19,"ck":3,"kh":7,"wh":26,"ee":1,"oo":2}
const DIGITS := ["zero","one","two","three","four","five","six","seven","eight","nine"]
const FOLD := {"à":"a","á":"a","ä":"a","â":"a","é":"e","è":"e","ë":"e","í":"i","ï":"i","ó":"o","ö":"o","ú":"u","ü":"u","ñ":"n","ç":"c"}
const WITH_U := {"k":4,"g":6,"t":12,"d":15,"n":21,"m":24,"r":29}
const WITH_I := {"j":10,"d":14,"m":23,"v":27}

static func rare(world: String,id: int) -> bool:
	return draw(world,id)==1

static func draw(world: String,id: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("papyrus/1/%s/%d" % [world,id]).sha256_buffer().decode_s64(0)
	return rng.randi_range(1,ODDS)

static func render(source: String) -> String:
	var s := source.to_lower()
	var result := PackedStringArray()
	var i := 0
	while i < s.length():
		var c: String = FOLD.get(s[i],s[i])
		var pair := s.substr(i,2)
		var after := s[i+1] if i+1<s.length() else ""
		if PAIRS.has(pair):
			result.append(String.chr(FIRST+int(PAIRS[pair])))
			i += 2
			continue
		if c=="x":
			result.append(String.chr(FIRST+3)+String.chr(FIRST+31))
		elif SINGLE.has(c):
			var sign_id := int(SINGLE[c])
			if c=="c" and after in ["i","e","y"]: sign_id = 31
			elif after in ["o","u"] and WITH_U.has(c): sign_id = int(WITH_U[c])
			elif after in ["i","e"] and WITH_I.has(c): sign_id = int(WITH_I[c])
			result.append(String.chr(FIRST+sign_id))
		elif c.is_valid_int():
			result.append(render(DIGITS[int(c)]))
		elif c==" ":
			if i>0 and SINGLE.has(s[i-1]): result.append(String.chr(0x103d0))
			result.append(" ")
		elif c not in ["’","'","‘","“","”","\""]:
			result.append(String.chr(0x103d0))
		i += 1
	return "".join(result)
