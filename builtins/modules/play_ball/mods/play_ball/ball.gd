extends RigidBody3D
## The play ball (play_ball): Rainbow Dash's pink star ball (the game's own, furniture_music.gd
## star_ball, 0.16 m radius), a real bouncing body. Held (by Anon or a pony): frozen, touching
## nothing. Thrown: it simulates, bounces and rolls. Once it lies still it freezes again ("resting")
## until someone picks it up. Every contact while flying is reported to the main script (`touched`),
## which decides whether it was a catch or the end of a rally.

signal touched(ball: Node, body: Node)

const MUSIC := preload("res://world/buildings/cloudominium/furniture_music.gd")
const RADIUS := 0.16
const LAYER_FLYING := 8
const MASK_FLYING := 1 | 2
const FLIGHT_SECONDS := 25.0

var state := "resting"          # held | flying | resting
var thrower: Node               # the player body or a pony actor; null for a drop
var holder: Node                # who holds it (player body or pony actor)
var _epoch := 0
var _still := 0.0


func _init() -> void:
	name = "PlayBall"
	mass = 0.2
	continuous_cd = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	collision_layer = 0
	collision_mask = 0
	contact_monitor = true
	max_contacts_reported = 4
	can_sleep = true
	linear_damp = 0.1
	angular_damp = 1.2
	var material := PhysicsMaterial.new()
	material.bounce = 0.55
	material.friction = 0.7
	physics_material_override = material
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = RADIUS
	shape.shape = sphere
	add_child(shape)
	body_shape_entered.connect(_on_body_shape_entered)


func _ready() -> void:
	MUSIC.star_ball(self, Vector3.ZERO)


func hold(by: Node) -> void:
	_epoch += 1
	state = "held"
	holder = by
	freeze = true
	collision_layer = 0
	collision_mask = 0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


## Let go with this velocity; `by` never collides with its own throw.
func throw(velocity: Vector3, by: Node) -> void:
	if not velocity.is_finite(): velocity = Vector3.ZERO
	_epoch += 1
	if is_instance_valid(thrower) and thrower is PhysicsBody3D and thrower != by: remove_collision_exception_with(thrower)
	state = "flying"
	thrower = by
	holder = null
	_still = 0.0
	if by is PhysicsBody3D and is_instance_valid(by): add_collision_exception_with(by)
	collision_layer = LAYER_FLYING
	collision_mask = MASK_FLYING
	freeze = false
	sleeping = false
	linear_velocity = velocity
	angular_velocity = Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4)) if velocity.length() > 1.0 else Vector3.ZERO
	var epoch := _epoch
	if is_inside_tree(): get_tree().create_timer(FLIGHT_SECONDS, false).timeout.connect(func() -> void: if epoch == _epoch and state == "flying": rest())


## Lying still where it is.
func rest() -> void:
	_epoch += 1
	state = "resting"
	holder = null
	freeze = true
	collision_layer = 0
	collision_mask = 0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	if is_instance_valid(thrower) and thrower is PhysicsBody3D: remove_collision_exception_with(thrower)


func _physics_process(delta: float) -> void:
	if state != "flying": return
	# Rolling to a stop: still enough for a moment, it rests (sleep alone can take long on a slope).
	if linear_velocity.length() < 0.15: _still += delta
	else: _still = 0.0
	if sleeping or _still > 0.6: rest()


func _on_body_shape_entered(_rid: RID, body: Node, _shape: int, _local: int) -> void:
	if state != "flying": return
	touched.emit(self, body)
