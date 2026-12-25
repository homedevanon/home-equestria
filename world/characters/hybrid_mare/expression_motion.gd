extends RefCounted
## The inside end of the lash line can turn up or extend toward the nose.
## First vector = rise L/R, straight extension L/R. The stroke and the lid
## share an attachment vertex in Blender and travel as one piece.
## Second vector = vertical accent, seconds to settle, roll, attack time.
# Preserve the timing, head turn and lid contours. The strongest vertical
# accent is 1.56%, including a fresh reaction during an earlier one.
const HEIGHT_AMOUNT := .24
const HEIGHT_LIMIT := .0156
const REST := [Vector4.ZERO, Vector4(0,.5,0,.22)]
const ACTING := {
	"neutral": REST,
	"happy":         [Vector4.ZERO, Vector4(-.017,.51, .7,.16)],
	"delighted":     [Vector4.ZERO, Vector4(-.058,.59,-1.2,.112)],
	"silly":         [Vector4.ZERO, Vector4(-.049,.64,3.7,.102)],
	"amused":        [Vector4.ZERO, Vector4(-.023,.51,-1.9,.145)],
	"crookedsmile":  [Vector4(0,.42,0,0), Vector4(.018,.59,2.4,.177)],
	"relaxed":       [Vector4.ZERO, Vector4(-.011,.88,-.95,.218)],
	"shy":           [Vector4(.42,.5,.1,0), Vector4(-.022,.78,1.8,.213)],
	"sad":           [Vector4(1,.92,0,.05), Vector4(-.034,.91,-1.6,.211)],
	"annoyed":       [Vector4(.73,.68,0,0), Vector4(-.024,.48,.34,.146)],
	"angersmug":     [Vector4(0,0,.54,.78), Vector4(-.028,.51,-2.7,.14)],
	"suspicious":    [Vector4(0,.55,0,.13), Vector4(-.017,.67,2.1,.184)],
	"angry":         [Vector4(0,0,.8,.83), Vector4(-.044,.47,.59,.131)],
	"ponyrage":      [Vector4(.11,.11,.88,.88), Vector4(-.062,.43,0,.094)],
	"fearful":       [Vector4(.44,.44,.1,.1), Vector4(.055,.66,1.4,.1)],
	"disgusted":     [Vector4(0,.31,0,.66), Vector4(-.038,.55,-3.4,.142)],
	"gasp":          [Vector4.ZERO, Vector4(.065,.62,-.61,.085)],
	"surprised":     [Vector4.ZERO, Vector4(.059,.51,1.15,.078)],
	"confused":      [Vector4(.74,0,.15,0), Vector4(.029,.74,4.4,.159)],
	"ooo":           [Vector4.ZERO, Vector4(.04,.61,-1.9,.128)],
	"anticipation":  [Vector4.ZERO, Vector4(.033,.63,.8,.13)],
	"affectionate":  [Vector4.ZERO, Vector4(-.015,.78,-1.6,.211)],
	"pain":          [Vector4(.58,.72,.13,0), Vector4(-.054,.52,3,.099)],
}
var corner := Vector4.ZERO
var detached := 0.0
var attack := .22
var pose := Vector2.ZERO
var locked := false
var _from := Vector2.ZERO
var _age := 1.0
var _beat: Vector4 = REST[1]
var _target: Array = REST
var _last := ""


func begin(face: String) -> void:
	if face == _last: return
	_last = face
	_age = 0.0
	_from = pose
	_target = ACTING.get(face, REST)
	_beat = _target[1]
	attack = _beat.w


func advance(delta: float, physical: float) -> void:
	_age = minf(_age + maxf(0.0, delta), _beat.y)
	var t := _age / _beat.y
	var reach := 1.0 - exp(-delta / (attack if _last != "" else .22))
	corner = corner.lerp(_target[0],reach)
	if corner.distance_squared_to(_target[0]) < .00000001: corner = _target[0]
	# One skeptical aside carries a short separate brow, after the lid
	# has lowered. It is gone by the time the eye opens again.
	var extra := .54 * smoothstep(.36,.68,t) if _last == "suspicious" else 0.0
	detached = lerpf(detached,extra,1.0-exp(-delta/.08))
	if absf(detached-extra)<.0001: detached=extra
	# Ease out of the previous pose. Lead the eyes with a short reverse
	# movement, hit the main accent once, then let the weight settle.
	var draw := smoothstep(0.0, .145, t)
	var hit := smoothstep(.145, .41, t)
	var bounce := smoothstep(.41, .735, t)
	var settle := smoothstep(.735, 1.0, t)
	var stretch := -.29*draw + 1.29*hit - 1.14*bounce + .14*settle
	var turn := 1.12*smoothstep(.085, .6, t) - .72*smoothstep(.6, 1., t)
	pose = _from * (1.0 - smoothstep(0.0, .35, t))
	pose += Vector2(_beat.x * stretch * HEIGHT_AMOUNT, deg_to_rad(_beat.z) * turn)
	pose.x = clampf(pose.x, -HEIGHT_LIMIT, HEIGHT_LIMIT)
	pose *= 1.0 - clampf(physical,0.,1.)
	if pose.length_squared() < 1.0e-12: pose = Vector2.ZERO
