extends RefCounted
## Only finite collections of public values. These helpers receive data
## after expression validation, never an object or a method name to call.

static func valid(kind:String)->bool:return kind=="list" or kind.begins_with("seq_")


static func element(kind:String)->String:
	if kind=="list":return "handle"
	return kind.trim_prefix("seq_") if valid(kind) else ""


static func integer(value:Variant)->bool:
	return (value is int or value is float) and is_finite(value) and absf(value)<=1000000 and value==floor(value)


static func index(size:int,value:Variant)->int:
	if not integer(value):return -1
	var n:=int(value)
	if n<0:n+=size
	return n if n>=0 and n<size else -1


static func _edge(value:Variant,n:int,reverse:bool,first:bool)->int:
	if value==null:
		if reverse:return n-1 if first else -1
		return 0 if first else n
	var x:=int(value)
	if x<0:x+=n
	return clampi(x,-1,n-1) if reverse else clampi(x,0,n)


static func portion(items:Array,bounds:Array)->Variant:
	if bounds.size()!=3:return null
	for bound:Variant in bounds:
		if bound!=null and not integer(bound):return null
	var step:int=int(bounds[2]) if bounds[2]!=null else 1
	if step==0:return null
	var start:=_edge(bounds[0],items.size(),step<0,true)
	var end:=_edge(bounds[1],items.size(),step<0,false)
	var result:=[]
	for i in range(start,end,step):result.append(items[i])
	return result


const SCALARS:=["number","bool","name","recipe","report","pantry","nil"]


static func container(item:String)->String:
	if item=="handle":return "list"
	return "seq_"+item if item in SCALARS else ""


static func mutate(items:Array,method:String,value:Variant,maximum:int)->Dictionary:
	# Native lists are bounded to the same limit as query results.
	# Check the entire operation before changing either operand.
	match method:
		"append":
			if items.size()>=maximum:return {"reason":"limit"}
			if value is Array:return {"reason":"bad_value"}
			items.append(value)
		"extend":
			if not value is Array:return {"reason":"bad_value"}
			if value.size()+items.size()>maximum:return {"reason":"limit"}
			items.append_array(value.duplicate())
		"pop":
			var i:=index(items.size(),value)
			if i<0:return {"reason":"index_out_of_range"}
			return {"result":items.pop_at(i)}
		"remove":
			if not items.has(value):return {"reason":"missing_value"}
			items.erase(value)
		"reverse":items.reverse()
		"clear":items.clear()
		"sort":items.sort()
		_:return {"reason":"invalid_decision"}
	return {}
