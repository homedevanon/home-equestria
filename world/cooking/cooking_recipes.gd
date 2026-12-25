extends RefCounted
## Portions use the same canonical identities as shops, held food and harvested produce.
const RECIPES: Array[Dictionary] = [
	{"id": "carrot_pancakes", "name": "Carrot pancakes", "inputs": ["food:flour", "food:egg", "food:butter", "carrot"], "output": "food:sweet-carrot-pancakes", "seconds": 20.0,
		"effect":"pace", "hours":24.0, "tip":"Flip once when the little bubbles pop."},
	{"id": "vegetable_noodles", "name": "Garden noodles", "inputs": ["food:flour", "carrot", "food:mushroom", "food:spices"], "output": "food:spicy-flat-noodle-soup", "seconds": 25.0,
		"effect":"pace", "hours":24.0, "tip":"Let the noodles curl around the spoon."},
	{"id": "apricot_crepes", "name": "Apricot crêpes", "inputs": ["food:flour", "food:egg", "food:apricot", "food:strawberry"], "output": "food:apricot-crepes", "seconds": 16.0,
		"effect":"charm", "hours":8.0, "tip":"Fold twice and tuck a berry underneath."},
	{"id": "pear_porridge", "name": "Pear porridge", "inputs": ["food:orchard-pear", "food:oats", "food:butter", "food:spices"], "output": "food:pear-porridge", "seconds": 12.0,
		"effect":"pace", "hours":24.0, "tip":"Fan the pear slices over warm oats."},
	{"id": "garden_toast", "name": "Garden toast", "inputs": ["food:bread-loaf", "food:mushroom", "food:egg", "food:butter"], "output": "food:garden-toast", "seconds": 14.0,
		"effect":"wings", "hours":6.0, "tip":"Toast the edges. Keep the yolk soft."},
	{"id": "meadow_omelette", "name": "Meadow omelette", "inputs": ["food:egg", "food:spices", "carrot", "food:mushroom"], "output": "food:meadow-omelette", "seconds": 14.0,
		"effect":"wings", "hours":6.0, "tip":"Leave room on top for a little heart."},
	{"id": "orchard_cup", "name": "Orchard cup", "inputs": ["food:orchard-pear", "food:apricot", "food:strawberry", "food:banana"], "output": "food:orchard-cup", "seconds": 10.0,
		"effect":"charm", "hours":8.0, "tip":"Save the reddest berry for the top."},
	{"id": "apple_pie", "name": "Apple pie", "inputs": ["apple", "food:flour", "food:butter", "food:spices"], "output": "food:apple-pie", "seconds": 24.0,
		"effect":"charm", "hours":8.0, "tip":"A pinch of spice goes under the crust."},
	{"id": "banana_muffin", "name": "Banana muffin", "inputs": ["food:banana", "food:oats", "food:flour", "food:egg"], "output": "food:banana-nut-muffin", "seconds": 17.0,
		"effect":"pace", "hours":24.0, "tip":"Use a soft banana with freckles."},
	{"id": "apple_fritter", "name": "Apple fritter", "inputs": ["apple", "food:egg", "food:flour", "food:butter"], "output": "food:apple-fritter", "seconds": 15.0,
		"effect":"pace", "hours":24.0, "tip":"Warm the apple until the edges catch."},
	{"id": "cinnamon_roll", "name": "Cinnamon roll", "inputs": ["food:flour", "food:egg", "food:butter", "food:spices"], "output": "food:cinnamon-roll", "seconds": 18.0,
		"effect":"wings", "hours":6.0, "tip":"Roll from the long side for more swirls."},
	{"id": "berry_cake", "name": "Berry cupcake", "inputs": ["food:strawberry", "food:flour", "food:butter", "food:egg"], "output": "food:strawberry-cinnamon-cilantro-cupcake", "seconds": 21.0,
		"effect":"charm", "hours":8.0, "tip":"Cool the cake before adding the berry."},
]

static func candidates(ids: Array[String]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if ids.size() > 4: return result
	for recipe: Dictionary in RECIPES:
		var remaining: Array = recipe.inputs.duplicate()
		var fits := true
		for id: String in ids:
			var index := remaining.find(id)
			if index < 0:
				fits = false
				break
			remaining.remove_at(index)
		if fits: result.append(recipe)
	return result

static func complete(ids: Array[String]) -> Dictionary:
	for recipe: Dictionary in candidates(ids):
		if recipe.inputs.size() == ids.size(): return recipe
	return {}

static func ingredient(id: String) -> bool:
	for recipe: Dictionary in RECIPES:
		if id in recipe.inputs: return true
	return false

## Breakfast first, then the pantry and bakery page. Old recipe IDs stay in their original slots.
const BOOK := [2,0,3,4,5,6,7,8,9,10,11,1]
const EFFECT := {"pace":"Quick step", "wings":"Flight", "charm":"Charisma"}
const NAMES := {"carrot":"Carrot","apple":"Apple","oats":"Oats","egg":"Egg","mushroom":"Mushroom","flour":"Flour",
	"butter":"Butter","spices":"Spices","strawberry":"Strawberry","banana":"Banana","apricot":"Apricot","orchard-pear":"Pear","bread-loaf":"Bread"}
static func named(key: String) -> Dictionary:
	for r: Dictionary in RECIPES:
		if r.id==key or r.output==key: return r
	return {}

## Old day plans and mods can carry the previous display title.
## Reuse the same stable recipe ID as the cookbook and both kitchens.
const EARLIER_TITLES:={"vegetable noodle soup":"vegetable_noodles"}


static func for_plan(value:String)->Dictionary:
	var title_key:=value.strip_edges().to_lower()
	if title_key.is_empty():return {}
	var row:=named(EARLIER_TITLES.get(title_key,title_key))
	if not row.is_empty():return row
	for recipe:Dictionary in RECIPES:
		if str(recipe.name).to_lower()==title_key:return recipe
	return {}


static func title(id: String) -> String:
	var slug:=id.trim_prefix("food:")
	return str(NAMES.get(slug,slug.capitalize()))

static func where(id: String) -> String:
	match id.trim_prefix("food:"):
		"flour","butter","egg","mushroom","spices": return "Cooking stall"
		"oats": return "Feed stall"
		"banana": return "Banana crate"
		"bread-loaf": return "Market bakery"
		_: return "Produce stall"

static func benefit(recipe: Dictionary) -> String:
	if recipe.is_empty(): return ""
	return "%s  ·  %d h"%[EFFECT[recipe.effect],int(recipe.hours)]
