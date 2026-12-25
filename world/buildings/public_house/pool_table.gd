extends "res://world/buildings/public_house/table_station.gd"
## The pool table: sixteen balls that roll (pool_rules.gd) and one cue. Taking the cue from the rail
## starts a game, putting it back or walking away ends it. On a desktop he looks where the ball
## should go, holds the button to draw the cue back and lets go to strike. In a headset the cue is
## in his hand and strikes when its tip meets the ball, wherever and however fast that is.
##
## He plays alone for now. A mare on the floor holds a cue in her mouth at .74 m and the rail is
## above that, so she needs something to stand on before she can have a turn of her own.
const RULES := preload("res://world/buildings/public_house/pool_rules.gd")
## The cue from its tip to where the back hand holds it.
const GRIP := 1.13
const LENGTH := 1.438
const DRAW := 1.5
const PULL := .24
const TAP := .12
const SPEED := Vector2(.6,6.2)
## The butt is held above the rail.
const TILT := .11
const ARM := 2.1
const FORGOTTEN := 8.

var game := {}
## The hand that has the cue ("desktop", "left", "right") or "".
var hand := ""
## The hand that is moving the cue ball, or "".
var placing := ""
var drawing := -1.
var _rack: Array = []
var _balls: Array[MeshInstance3D] = []
var _cue: MeshInstance3D
var _rest := Transform3D.IDENTITY
var _tip := Vector3.INF
var _follow := 0.
var _line := Transform3D.IDENTITY
var _away := 0.
var _pull := 0.


func configure(data: Dictionary, props: Dictionary) -> void:
	position = _point(data.pos)
	for row: Array in data.rack: _rack.append(Vector2(row[0]-position.x,row[2]-position.z))
	for n in 16: _balls.append(_piece(props["Ball%d"%n],"Ball%d"%n))
	_cue = _piece(props.Cue,"Cue")
	_rest = Transform3D(Basis(Vector3.UP,deg_to_rad(float(data.cue.angle))),_point(data.cue.pos)-position)
	_cue.transform = _rest
	_show_balls(RULES.racked(_rack))


func _piece(mesh: Mesh, key: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = key
	node.mesh = mesh
	node.visibility_range_end = 24.
	node.visibility_range_end_margin = 2.
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _ready() -> void:
	add_to_group("mechanics_station_nodes")
	_cue.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	set_physics_process(false)
	set_process(false)


static func over(at: Vector2) -> Vector3: return Vector3(at.x,RULES.R,at.y)
static func flat(at: Vector3) -> Vector2: return Vector2(at.x,at.z)
func cue_ball() -> Vector2: return game.balls[0].p


# --- Taking and leaving ---------------------------------------------------------------------------

func take(which: String) -> bool:
	if not hand.is_empty(): return false
	game = RULES.fresh(PLAYER,"",_rack)
	hand = which
	drawing = -1.
	placing = ""
	_tip = Vector3.INF
	_away = 0.
	_show_balls(game.balls)
	set_physics_process(true)
	set_process(true)
	_sound("prop_pickup",_rest.origin,.6)
	return true


## The cue goes back, the balls are racked, and the table is anypony's.
func leave() -> void:
	if hand.is_empty(): return
	hand = ""
	placing = ""
	drawing = -1.
	game = {}
	_cue.transform = _rest
	_show_balls(RULES.racked(_rack))
	_sound("prop_place",_rest.origin,.5)
	set_physics_process(false)
	set_process(false)


func _show_balls(balls: Array) -> void:
	for b: Dictionary in balls:
		var node := _balls[b.n]
		node.visible = not b.in
		node.transform = Transform3D(Basis.IDENTITY,over(b.p))
		node.reset_physics_interpolation()


# --- The roll -------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if game.is_empty(): return
	var viewer := _viewer()
	var gone: float = to_local(viewer.global_position).length() if viewer!=null else INF
	_away = _away+delta if gone>3.6 else 0.
	if gone>9. or _away>FORGOTTEN:
		leave()
		return
	if RULES.rolling(game):
		_roll(delta)
		_tip = Vector3.INF
	elif hand!="desktop": _track(delta)


func _roll(delta: float) -> void:
	var heard: Array = []
	var ended := RULES.advance(game,delta,heard)
	var loud := 0
	for event: Dictionary in heard:
		if loud>=3 or float(event.force)<.08: continue
		loud += 1
		_sound("prop_impact" if event.what=="kiss" else "prop_place",over(event.at),clampf(float(event.force)/3.,.12,1.))
	for b: Dictionary in game.balls:
		var node := _balls[b.n]
		if b.in:
			node.visible = false
			continue
		var turn: Vector3 = b.w
		var basis := node.basis
		if turn.length()>.01: basis = Basis(turn.normalized(),turn.length()*delta)*basis
		node.transform = Transform3D(basis.orthonormalized(),over(b.p))
	if ended: _ended()


func _ended() -> void:
	var cue: Dictionary = game.balls[0]
	if not _balls[0].visible and not cue.in:
		_balls[0].visible = true
		_balls[0].transform = Transform3D(Basis.IDENTITY,over(cue.p))
		_balls[0].reset_physics_interpolation()
	_balls[8].visible = not game.balls[8].in
	_balls[8].position = over(game.balls[8].p)
	if game.phase=="over":
		_tell("The eight is down and the table is yours." if game.winner==0 else "The eight went down too soon.")
		return
	var said := str(game.said)
	if game.in_hand: said += " Put the cue ball where you like."
	if not said.is_empty(): _tell(said)


## A headset: the tip strikes when it reaches the ball. Nothing else does.
func _track(delta: float) -> void:
	var now := _held_cue()
	if not now.origin.is_finite():
		_tip = Vector3.INF
		return
	_cue.transform = now
	var before := _tip
	_tip = now.origin
	if not placing.is_empty() or not before.is_finite() or game.balls[0].in: return
	var hit := contact(before,_tip,-now.basis.z,over(cue_ball()),delta)
	if hit.is_empty(): return
	if RULES.strike(game,flat(-now.basis.z),hit.speed,hit.touch).is_empty(): _struck(hit.speed)


## Where a tip that moved from `before` to `now` in `delta` seconds met the ball, or {}. `touch` is
## the place on the ball's face (right, up), one at the edge.
static func contact(before: Vector3, now: Vector3, along: Vector3, ball: Vector3, delta: float) -> Dictionary:
	along = along.normalized()
	var way := now-before
	var forward := way.dot(along)
	var speed := forward/maxf(.0001,delta)
	if speed<.12 or flat(along).length()<.5: return {}
	var rel := ball-before
	var depth := rel.dot(along)
	var off := along*depth-rel
	if off.length()>=RULES.R*.96: return {}
	var face := depth-sqrt(RULES.R*RULES.R-off.length_squared())
	if face<0. or face>forward: return {}
	var right := along.cross(Vector3.UP).normalized()
	return {"speed":speed,"touch":Vector2(off.dot(right),off.dot(right.cross(along)))/RULES.R}


## The cue as his hands have it: the back hand holds it, the other may lead the shaft.
func _held_cue() -> Transform3D:
	var none := Transform3D(Basis.IDENTITY,Vector3.INF)
	var ui := _ui()
	if ui==null: return none
	var sample: Dictionary = ui.hand_sample(hand)
	if not sample.get("active",false): return none
	var aim: Transform3D = sample.get("aim",sample.pose)
	var grip := to_local(sample.get("grip_position",sample.pose.origin))
	var way := (global_basis.inverse()*(-aim.basis.z)).normalized()
	var lead: Dictionary = ui.hand_sample("left" if hand=="right" else "right")
	if lead.get("active",false) and placing.is_empty():
		var bridge := to_local(lead.get("grip_position",lead.pose.origin))-grip
		if bridge.length()>.25 and bridge.length()<GRIP and bridge.normalized().dot(way)>.8: way = bridge.normalized()
	return Transform3D(Basis.looking_at(way,Vector3.UP if absf(way.y)<.95 else Vector3.RIGHT),grip+way*GRIP)


func _struck(speed: float) -> void:
	_sound("prop_impact",over(cue_ball()),clampf(speed/4.,.2,1.))
	if game.shot.get("miscue",false): _tell("The cue slipped.")
	var ui := _ui()
	if hand!="desktop" and ui!=null and ui.has_method("_haptic"): ui.call("_haptic",hand)


# --- A desktop ------------------------------------------------------------------------------------

## Where the middle of the view meets the cloth, or INF.
func _view_spot(ui: Node) -> Vector2:
	if not is_instance_valid(ui.get("camera")): return Vector2.INF
	var eye := to_local(ui.camera.global_position)
	var ahead: Vector3 = global_basis.inverse()*(-ui.camera.global_basis.z)
	if ahead.y>-.03: return Vector2.INF
	return flat(eye+ahead*((RULES.R-eye.y)/ahead.y))


## The line he would play from where he stands: {} when he cannot, with a reason when he is close.
func _shot(ui: Node) -> Dictionary:
	if game.is_empty() or game.phase not in ["break","aim"] or not placing.is_empty(): return {}
	var spot := _view_spot(ui)
	if not spot.is_finite() or absf(spot.x)>1.6 or absf(spot.y)>1.: return {}
	var ball := cue_ball()
	var eye := flat(to_local(ui.camera.global_position))
	var way := spot-ball
	if way.length()<.06: way = ball-eye
	if way.length()<.001: return {}
	way = way.normalized()
	if (ball-eye).dot(way)<.12: return {"why":"Walk round behind the cue ball"}
	if eye.distance_to(ball)>ARM: return {"why":"The cue ball is out of reach from here"}
	return {"way":way}


func _drunk() -> float:
	var needs: Node = get_tree().get_first_node_in_group("player_needs")
	return clampf(float(needs.get("drunk")),0.,4.) if is_instance_valid(needs) else 0.


func _process(delta: float) -> void:
	if hand!="desktop": return
	var ui := _ui()
	if ui==null or not is_instance_valid(ui.get("camera")): return
	_follow = maxf(0.,_follow-delta)
	if _follow>0.:
		_cue.transform = _cue.transform.interpolate_with(_line.translated_local(Vector3(0.,0.,-.09)),1.-exp(-delta*30.))
		return
	if placing=="desktop":
		var spot := _view_spot(ui)
		if spot.is_finite():
			spot = spot.clamp(-RULES.HALF+Vector2.ONE*RULES.R,RULES.HALF-Vector2.ONE*RULES.R)
			_balls[0].position = over(spot)+Vector3.UP*(.0 if RULES.fits(game,spot) else .05)
	var shot := _shot(ui)
	if shot.has("way") and not RULES.rolling(game):
		if drawing>=0.: drawing += delta
		_pull = clampf(drawing/DRAW,0.,1.)
		var way: Vector2 = shot.way
		# The longer he waits and the more he has had, the less the tip stays where he wants it.
		var shake := (.0016+.0045*_drunk())*(1.+maxf(0.,drawing-2.5))
		way = way.rotated(sin(Time.get_ticks_msec()*.0031)*shake)
		_line = _laid(cue_ball(),way,.012+_pull*PULL)
		_cue.transform = _cue.transform.interpolate_with(_line,1.-exp(-delta*18.))
	else:
		drawing = -1.
		var eye: Transform3D = global_transform.affine_inverse()*ui.camera.global_transform.orthonormalized()
		_cue.transform = _cue.transform.interpolate_with(eye*Transform3D(Basis(Vector3.RIGHT,1.25),Vector3(.3,.35,-.62)),1.-exp(-delta*10.))


## The cue behind the ball on this line, its butt lifted over the rail.
static func _laid(ball: Vector2, way: Vector2, gap: float) -> Transform3D:
	var ahead := Vector3(way.x,0.,way.y)*cos(TILT)+Vector3.DOWN*sin(TILT)
	return Transform3D(Basis.looking_at(ahead,Vector3.UP),over(ball)-ahead*(RULES.R+gap))


func _release_desktop() -> void:
	var time := drawing
	drawing = -1.
	if time<TAP or game.is_empty() or RULES.rolling(game): return
	var ui := _ui()
	var shot := _shot(ui) if ui!=null else {}
	if not shot.has("way"): return
	var ahead := flat(-_line.basis.z)
	var speed := lerpf(SPEED.x,SPEED.y,pow(clampf(time/DRAW,0.,1.),1.6))
	if RULES.strike(game,ahead,speed).is_empty():
		_line = _laid(cue_ball(),ahead.normalized(),0.)
		_follow = .3
		_struck(speed)


# --- His hands ------------------------------------------------------------------------------------

func _offer(ui: Node, which: String) -> Dictionary:
	var press := "Click" if which=="desktop" else "Grip"
	var rail := to_global(_rest*Vector3(0.,0.,LENGTH*.5))
	if hand.is_empty():
		return {"do":"take","text":press+" · Take the cue","point":rail} if _reached(ui,which,rail,.34,2.4) else {}
	if RULES.rolling(game): return {}
	if not placing.is_empty():
		if placing!=which: return {}
		return {"do":"put","text":("Click" if which=="desktop" else "Let go")+" · Put the ball down","point":to_global(_balls[0].position)}
	if game.phase=="over":
		var middle := to_global(Vector3(0.,RULES.R,0.))
		if _reached(ui,which,middle,.6,2.4) and (which=="desktop" or which!=hand): return {"do":"rack","text":press+" · Rack the balls","point":middle}
	elif game.in_hand and (which=="desktop" or which!=hand) and _reached(ui,which,to_global(over(cue_ball())),.05,2.6):
		return {"do":"lift","text":press+" · Move the cue ball","point":to_global(over(cue_ball()))}
	if which!="desktop": return {}
	var shot := _shot(ui)
	if shot.has("way"): return {"do":"draw","text":"Hold to draw back, release to strike","point":to_global(over(cue_ball()))}
	if _reached(ui,which,rail,.34,2.4): return {"do":"return","text":"Click · Put the cue back","point":rail}
	if shot.has("why"): return {"do":"","text":shot.why,"point":to_global(over(cue_ball()))}
	return {}


func station_hint(ui: Node, which: String) -> Dictionary:
	if drawing>=0.: return {}
	var offer := _offer(ui,which)
	return {} if offer.is_empty() else {"target":self,"point":offer.point,"text":offer.text}


func station_use(ui: Node, which: String, down: bool) -> bool:
	if not down:
		if which==hand and which=="desktop": _release_desktop()
		elif which==hand: leave()
		elif which==placing: _put(ui,which)
		return true
	var offer := _offer(ui,which)
	match str(offer.get("do","")):
		"take": return take(which)
		"return": leave()
		"rack":
			game = RULES.fresh(PLAYER,"",_rack)
			_show_balls(game.balls)
		"lift": placing = which
		"put": _put(ui,which)
		"draw": drawing = 0.
		_: return false
	return true


## The ball stays where it was when the new place will not do.
func _put(ui: Node, which: String) -> void:
	var spot := _view_spot(ui) if which=="desktop" else Vector2.INF
	if which!="desktop":
		var sample: Dictionary = ui.hand_sample(which)
		if sample.get("active",false): spot = flat(to_local(sample.get("grip_position",sample.pose.origin)))
	if spot.is_finite(): spot = spot.clamp(-RULES.HALF+Vector2.ONE*RULES.R,RULES.HALF-Vector2.ONE*RULES.R)
	placing = ""
	if not spot.is_finite() or not RULES.place(game,spot): _tell("Behind the line for the break." if game.phase=="break" else "It does not fit there.")
	_balls[0].transform = Transform3D(Basis.IDENTITY,over(cue_ball()))
	_balls[0].reset_physics_interpolation()
	_sound("prop_place",over(cue_ball()),.4)


func _sound(event: String, point: Vector3, force: float) -> void:
	if is_inside_tree(): SOUND.play_event(self,event,{"intensity":force},to_global(point))
