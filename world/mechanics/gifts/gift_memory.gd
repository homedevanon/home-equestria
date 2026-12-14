extends RefCounted
## A few discoveries per resident inside the existing gift log. Facts still own the full history.
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const LIMIT := 6
const HOBBIES := ["book","cozy","art","sporty","plant","apple","sweet","magic","fruit","regional","gem","farm_food"]
const WORDS := {
	"book":"books", "sweet":"sweets", "plant":"flowers and plants", "apple":"apples",
	"tea":"tea", "art":"art", "cozy":"cosy things", "magic":"magical things",
	"fabric":"soft fabrics", "party":"party treats", "fashion":"fashion",
	"photo":"photographs", "sporty":"sports gear", "fruit":"fresh fruit", "fish":"fish",
	"regional":"local dishes", "home_good":"home comforts", "stationery":"stationery",
	"animal_feed":"animal treats", "farm_food":"farm produce", "gem":"gems",
	"plantable":"garden plants", "cider":"cider", "meal":"home cooking",
	"apple_food":"apple treats", "drink":"drinks",
}

static func personal(defaults: Dictionary, who: String) -> Dictionary:
	# A repeatable favourite for residents without a hand-written list. Never changes
	# their inventory, signature gifts, or the likes and dislikes they already had.
	var row:=defaults.duplicate(true)
	row.love.append(HOBBIES[("favourite/"+who).hash()%HOBBIES.size()])
	return row

static func recent(logbook: Variant, who: String) -> Array[Dictionary]:
	var out:Array[Dictionary]=[]
	if not logbook is Dictionary:return out
	var record:Variant=logbook.get(who)
	if not record is Dictionary or not record.get("recent") is Array:return out
	for entry: Variant in record.recent:
		if not entry is Dictionary or not entry.get("id") is String:continue
		if entry.id.is_empty() or not (entry.get("taste") is float or entry.get("taste") is int):continue
		out.append({"id":str(entry.id),"taste":clampi(int(entry.taste),-1,2),"tag":str(entry.get("tag",""))})
		if out.size()==LIMIT:break
	return out

static func remember(book: Dictionary, who: String, id: String, day: int, count: int, like: int, preferences: Dictionary) -> void:
	var history:=recent(book,who)
	var category:=""
	var tags:=CATALOG.tags(id)
	var field: String=["dislike","","like","love"][like+1]
	for key: String in preferences.get(field,[]):
		if key in tags and WORDS.has(key):
			category=key
			break
	# A repeated title or preference moves up instead of pushing out other discoveries.
	for i in range(history.size()-1,-1,-1):
		if history[i].id==id or (category!="" and history[i].tag==category):
			history.remove_at(i)
	history.push_front({"id":id,"taste":like,"tag":category})
	if history.size()>LIMIT:history.resize(LIMIT)
	var previous:Variant=book.get(who)
	var row:Dictionary=previous.duplicate() if previous is Dictionary else {}
	row.merge({"day":day,"count":count,"recent":history},true)
	book[who]=row

static func label(id: String) -> String:
	if not CATALOG.has(id):return "A keepsake"
	return str(CATALOG.definition(id).get("name","A keepsake")).strip_edges()

static func preference(entry: Dictionary) -> String:
	var subject:String=WORDS.get(entry.tag,"")
	if subject.is_empty():subject=label(str(entry.id))
	return ["Doesn’t care for ","Received ","Likes ","Loves "][int(entry.taste)+1]+subject

static func known(history: Array[Dictionary], id: String) -> String:
	var tags:=CATALOG.tags(id)
	for entry in history:
		if int(entry.taste)!=0 and (entry.id==id or (entry.tag!="" and entry.tag in tags)):
			return preference(entry)
	return ""
