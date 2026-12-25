extends RefCounted
## Public survey identities. These names resolve to the same NavigationAnchor
## the map uses. There is no inferred object or private destination.
const PREFIX:="landmark:cantertown_"
const SITES:={
	"canterlot_castle":"royal","gala_ballroom":"gala","school_for_gifted_unicorns":"school",
	"canterlot_library":"library","joes_donuts":"donuts","little_hooves":"cafe",
	"canterlot_carousel":"boutique","tea_garden":"dining","canterlot_observatory":"dome",
	"museum_of_art_and_natural_history":"museum","concert_hall":"music","jewel_box":"gem",
	"hat_stand":"hat","last_star_inn":"inn","crown_watch":"guard",
	"canterlot_post_office":"post","canterlot_pet_shop":"pets","mane_salon":"salon",
	"sky_harbour":"airship","sundrop":"airliner","canterlot_station":"station",
	"crown_gate":"arch","sculpture_garden":"garden","great_hedge_maze":"labyrinth",
	"bell_pavilion":"pavilion","canterlot_orchard":"produce"
}
const OTHER:={
	"the_gala_ballroom":"gala_ballroom","joes_doughnuts":"joes_donuts","joes_donut_shop":"joes_donuts",
	"the_tea_garden":"tea_garden","the_last_star":"last_star_inn","the_last_star_inn":"last_star_inn",
	"the_hat_stand":"hat_stand","the_sculpture_garden":"sculpture_garden","the_great_hedge_maze":"great_hedge_maze",
	"sky_harbor":"sky_harbour","sundrop_airship":"sundrop","airship_sundrop":"sundrop",
	"canterlot_train_station":"canterlot_station","canterlot_railway_station":"canterlot_station",
	"canterlot_museum":"museum_of_art_and_natural_history","canterlot_concert_hall":"concert_hall",
	"canterlot_school_for_gifted_unicorns":"school_for_gifted_unicorns"
}
static var _matchers:={}
static var _split:RegEx


static func extend(base:Dictionary)->Dictionary:
	var result:=base.duplicate()
	for key:String in SITES:result[key]=PREFIX+str(SITES[key])
	result.make_read_only()
	return result


static func exact(text:String)->String:
	if text.length()>40 or text.strip_edges()!=text:return ""
	var key:=text.to_lower().replace("’","'").replace("joe's","joes").replace(" & "," and ").replace(" ","_")
	key=key.replace("cantertown_","canterlot_")
	if key in SITES:return key
	return OTHER.get(key,"")


## Return the longest complete public names in speech. Keep unrelated
## words for the existing outing reader, including names of other towns.
## Recognition supplies context only. It never issues a movement command.
static func mentions(words:String)->Dictionary:
	if _matchers.is_empty():
		for table:Dictionary in [SITES,OTHER]:
			for key:String in table:
				var first:=key.get_slice("_",0)
				if not _matchers.has(first):_matchers[first]=[]
				_matchers[first].append([key.split("_"),OTHER.get(key,key)])
		if _split==null:_split=RegEx.create_from_string("[^a-z0-9_]+")
	var plain:=words.to_lower().replace("’","'").replace("joe's","joes").replace("cantertown","canterlot").replace(" & "," and ")
	var tokens:=_split.sub(plain," ",true).split(" ",false)
	var found:=PackedStringArray()
	var remaining:=PackedStringArray()
	var i:=0
	while i<tokens.size():
		var end:=i
		var chosen:=""
		var token:=tokens[i]
		if token in SITES or token in OTHER:
			chosen=OTHER.get(token,token)
			end=i+1
		for pair:Array in _matchers.get(token,[]):
			var label:PackedStringArray=pair[0]
			if i+label.size()<=end or tokens.slice(i,i+label.size())!=label:continue
			end=i+label.size()
			chosen=pair[1]
		if end>i:
			if not found.has(chosen):found.append(chosen)
			remaining.append("_")
			i=end
		else:
			remaining.append(token)
			i+=1
	return {"names":found,"rest":" ".join(remaining) if not found.is_empty() else words}


## The full set is executable on a ticket. Only requested city places
## enter the model's card, even when many districts have been added.
static func relevant(allowed:Array,words:String)->PackedStringArray:
	var names:=PackedStringArray()
	var visible:PackedStringArray=mentions(words).names
	for key:String in allowed:
		if not key in SITES or visible.has(key):names.append(key)
	return names
