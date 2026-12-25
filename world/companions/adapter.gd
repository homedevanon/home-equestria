extends RefCounted
## Only trusted game or mod code implements adapters. No string from the
## model is used as a method, property name, resource name or world position.
const VIEW := preload("res://world/companions/observations.gd")
var service: Node
var game: Node

func bind(owner: Node) -> void:
	service = owner
	game = service.game

func tools() -> Dictionary: return {}
## Additional tools declare the type of result they can bind. The
## kitchen can also return a read-only pantry snapshot.
## Omit commands which only change the world.
func results() -> Dictionary: return {}
## The response is validated against this exact menu. Domain implementations
## may narrow their registered enums to choices the actor can see today.
func available(_id: String, _actor: Node3D, _personal: bool) -> Dictionary: return tools()
func invitations(_id: String, _actor: Node3D) -> Array: return []
## A preview carries the identity of a physical object or activity. The
## same choice must still be available at the instant of confirmation.
func choices(_id: String, _actor: Node3D) -> Dictionary: return {}
func choose(_id: String, _verb: String) -> bool: return false
## Controls that can act on an already running activity. The owning
## adapter names the exact session. No authority persists across loads.
func control_tokens(_id:String)->Dictionary:return {}
func occupied(_id: String) -> bool: return false
func predicates() -> Array: return []
func facts(_id: String, _actor: Node3D) -> Dictionary: return {}
func observe(_id: String, _actor: Node3D, _view: RefCounted) -> String: return ""
func start(_run: RefCounted, _op: Dictionary) -> Dictionary: return fail("unavailable")
func poll(_run: RefCounted, _op: Dictionary) -> Dictionary: return fail("unavailable")
func cancel(_run: RefCounted, _op: Dictionary) -> void: pass
func settled(_run: RefCounted, _result: String) -> void: pass
func release(_id: String, _actor: Node3D, _reason: String) -> void: pass
func end_activity(_id: String, _scope: String) -> void: pass
func tick(_now: float) -> void: pass
func checkpoint() -> Dictionary: return {}
func restore(_raw: Dictionary) -> void: pass

static func ok(value: Variant = null, reason := "ok") -> Dictionary:
	return {"status":"ok","value":value,"reason":reason}

static func fail(reason: String) -> Dictionary:
	return {"status":"failed","reason":reason}

static func pending() -> Dictionary:
	return {"status":"pending"}
