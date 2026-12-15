extends RefCounted
## In-game hours, including a night skipped by the wake picker. Eating a second serving
## refreshes the same bonus. No effect multiplies itself, or changes a purchased item.
const RECIPES:=preload("res://world/cooking/cooking_recipes.gd")
const PACE:=1.20
const LIMITS:={"pace":24.,"wings":6.,"charm":8.}
var until:={}
var memo:=""
var actor:Node
var last_pace:=1.
var last_wings:=false

func ate(id:String,now:float) -> String:
	var recipe:=RECIPES.named(id)
	if recipe.is_empty() or recipe.output!=id:return ""
	until[recipe.effect]=now+float(recipe.hours)
	return RECIPES.benefit(recipe)

func active(effect:String,now:float) -> bool:
	return float(until.get(effect,-1.))>now

func update(player:Node,now:float)->void:
	var pace:=PACE if active("pace",now) else 1.
	var wings:=active("wings",now)
	if not is_instance_valid(player):return
	if player!=actor or pace!=last_pace or wings!=last_wings:
		if actor!=player and is_instance_valid(actor) and actor.has_method("set_meal_effects"):actor.set_meal_effects(1.,false)
		if player.has_method("set_meal_effects"):player.set_meal_effects(pace,wings)
		actor=player
		last_pace=pace
		last_wings=wings

func snapshot(now:float)->Dictionary:
	var duration:={}
	for key:String in LIMITS:
		if active(key,now):duration[key]=minf(float(until[key])-now,float(LIMITS[key]))
	var record:={"remaining":duration}
	if not memo.is_empty():record["list"]=memo
	return record

func restore(doc:Variant,now:float)->void:
	until.clear()
	memo=""
	if not doc is Dictionary:return
	var spans:Variant=doc.get("remaining",{})
	if spans is Dictionary:
		for key:String in LIMITS:
			var n:Variant=spans.get(key,.0)
			if (n is float or n is int) and is_finite(float(n)) and n>0.:until[key]=now+minf(float(n),float(LIMITS[key]))
	if doc.get("list") is String and not RECIPES.named(doc.list).is_empty():memo=str(RECIPES.named(doc.list).id)

static func charm(tree:SceneTree)->String:
	if not tree:return ""
	var service:=tree.get_first_node_in_group("player_needs")
	if not service or not service.has_method("meal_active") or not service.meal_active("charm"):return ""
	return "- The player is especially personable for a few hours. Give friendly jokes and well-meant suggestions a little extra consideration. Keep your own judgement, loyalties and boundaries. Leave the effect unmentioned."

