extends RefCounted
## The city has a through hall with its own departures panel. In the
## valley the cabinet can be reached directly from the village road.
const BOARD := preload("res://world/express/departures.gd")
const STOP := preload("res://world/express/concourse.gd")
const ALIGN := preload("res://world/express/easement.gd")
var panels: Array[BOARD] = []
var low: Node3D
var high: Node3D

func attach(service: Node, town: Node, district: Node3D) -> void:
	if town: low=town.get_node_or_null(STOP.STOP+"/Platform")
	if district: high=district.places.structures.station.node
	if low:
		var ground:float = -.274 if ALIGN.valley()=="mill" else -.122
		_add(service,false,BOARD.RACK,Vector3(-12.682,ground,1.676),.34)
		_add(service,false,BOARD.CABINET,Vector3(-4.586,1.12,-1.555),PI)
	if high:
		_add(service,true,BOARD.RACK,Vector3(4.641,.69,5.019),-.153)
		var plate:Dictionary=district.places.structures.station.info.extras.board
		_add(service,true,BOARD.ALCOVE,Vector3(plate.at[0],plate.at[2],-plate.at[1]),plate.turn)

func _add(host:Node,upper:bool,kind:int,at:Vector3,yaw:float) -> void:
	var board:=BOARD.new()
	board.install(host,high if upper else low,upper,kind,Transform3D(Basis(Vector3.UP,yaw),at))
	panels.append(board)

func focus(where:Vector3, hours:float, seconds:float) -> void:
	for board:BOARD in panels:
		board.focus(where)
		if board.global_position.distance_squared_to(where)<80.*80.:
			board.update(hours,seconds)

func detach() -> void:
	for b:BOARD in panels:
		if is_instance_valid(b): b.queue_free()
	panels.clear()
