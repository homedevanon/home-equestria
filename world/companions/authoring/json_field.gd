extends RefCounted
## The engine JSON reader can collapse duplicate keys. Check structural
## ambiguity and depth first, including the nested argument dictionaries.
const MAX_BYTES:=9216
const MAX_DEPTH:=24
var error:=""


func _fail(why:String)->Variant:
	error=why
	return null


func decode(text:String,provider_envelope:=false)->Variant:
	if error!="" or text.is_empty() or text.to_utf8_buffer().size()>(131072 if provider_envelope else MAX_BYTES):return _fail("empty_or_oversize")
	var scopes:=[]
	var i:=0
	var parts:=0
	while i<text.length():
		var c:=text[i]
		i+=1
		if c in " \t\n\r":continue
		parts+=1
		if parts>(24576 if provider_envelope else 4096):return _fail("json_limit")
		if c=='"':
			var begin:=i
			var escape:=false
			while i<text.length() and text[i]!='"':
				if text[i]=="\\":
					escape=true
					i+=1
				elif text.unicode_at(i)<32:return _fail("literal_control")
				i+=1
			if i>=text.length():return _fail("unclosed_string")
			var end:=i
			i+=1
			while i<text.length() and text[i] in " \t\n\r":i+=1
			if i==text.length() or text[i]!=":":continue
			if escape or scopes.is_empty() or scopes[-1].kind!="{":return _fail("encoded_key")
			var key:=text.substr(begin,end-begin)
			var folded:=key.to_lower()
			if folded.is_empty() or folded.length()>(128 if provider_envelope else 48) or folded in scopes[-1].names:return _fail("duplicate_or_invalid_key")
			scopes[-1].names[folded]=true
		elif c in ["[","{"]:
			if scopes.size()>=(MAX_DEPTH+8 if provider_envelope else MAX_DEPTH):return _fail("json_depth")
			scopes.append({"kind":c,"names":{}})
		elif c in ["]","}"]:
			if scopes.is_empty() or scopes.pop_back().kind!=("[" if c=="]" else "{"):return _fail("unbalanced_json")
		elif c=="/":return _fail("json_comment")
	if not scopes.is_empty():return _fail("unbalanced_json")
	var parser:=JSON.new()
	if parser.parse(text)!=OK:return _fail("invalid_json")
	if not parser.data is Dictionary and not parser.data is Array:return _fail("expected_object_or_list")
	return parser.data
