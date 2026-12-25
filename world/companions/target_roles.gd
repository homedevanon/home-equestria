extends RefCounted
## Common capabilities of observed values. A join only forgets privileges.
## No cast, scene query, new handle or permission is created here. Both the
## source compiler and the independent program verifier use these rules.
const FOOD:=preload("res://world/food/food_catalog.gd")
const PROPS:=["furniture","landmark","instrument","piano","towel","bath","wheel"]
const PEOPLE:=["guest","person","pony","player"]
## Kinds of object that report a name of their own. Never a person.
const NAMED:=["station","animal","furniture","held_item","landmark"]
const PHYSICAL:=["physical","prop","object","thing","landmark","seat","seat_pair","door","stove","wheel",
	"instrument","bath","towel","book","copy","food","drink","furniture","held_item","surface",
	"plant","watering_can","water_source","animal","station","site","place","exit","item"]


static func observed(kind:String)->String:
	match kind:
		"chair":return "seat"
		"harp","piano":return "instrument"
	# Only the bound find schema may introduce a food name. The
	# selection retains its actual slug and the returned handle is food.
	if not spatial(kind) and kind!="event" and (FOOD.has(kind) or FOOD.has("food:"+kind.replace("_","-"))):return "food"
	return kind


## A named query or a broad survey may resolve to a registered
## interaction. The station owner still has to match the exact live
## object and its currently advertised action at dispatch.
static func interaction(role:String)->bool:
	return role in PROPS or role in ["prop","station","plant","watering_can","animal","choice","water_source","thing","object"]


static func spatial(kind:String)->bool:
	return kind in PEOPLE or kind in PHYSICAL


static func admits(role:String,actual:String)->bool:
	if role=="" or actual=="":return false
	if role==actual:return true
	if role=="person":return actual in PEOPLE
	if role=="prop":return actual!="choice" and interaction(actual)
	if role=="physical":return spatial(actual)
	return false


static func common(left:String,right:String)->String:
	if left==right or left=="nil":return right
	if right=="nil":return left
	if left in PEOPLE and right in PEOPLE:return "person"
	if spatial(left) and spatial(right):return "prop" if interaction(left) and interaction(right) else "physical"
	return ""
