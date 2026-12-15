extends Node3D
## One shared sparkle layer per pointing hand. Only the original visual moves.
## Collision, the issued item's grip and its slot on the table never move.
const STYLE := preload("res://world/ui/menu_style.gd")
const CURRENCY := preload("res://world/ui/currency.gd")
const SHIMMER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
uniform float amount=0.0;
uniform bool still=false;
float twinkle(vec2 p,float r) {
	vec2 q=sqrt(abs(p)*vec2(1.25,1.0)/r);
	return 1.0-smoothstep(.84,1.10,q.x+q.y);
}
void fragment() {
	vec2 p=UV-.5;
	float t=still ? .45 : TIME*3.7;
	float glow=0.17*(1.-smoothstep(.04,.48,length(p)));
	float a=twinkle(p-vec2(-.28,-.14),.095+.021*sin(t));
	a+=twinkle(p-vec2(.215,-.255),.093-.025*cos(t));
	a+=twinkle(p-vec2(.307,.131),.068+.018*sin(t+1.));
	a+=twinkle(p-vec2(-.133,.237),.049-.012*cos(t));
	float halo=1.-smoothstep(.001,.019,abs(length(vec2(p.x,p.y*4.1-.83))-.29));
	ALBEDO=mix(vec3(.96,.35,.60),vec3(1.,.85,.35),min(1.,a+halo));
	EMISSION=vec3(.95,.58,.16)*a;
	ALPHA=amount*min(1.,glow+halo*.72+a);
}
"""
static var _shader: Shader
static var _white: GradientTexture2D
var _stars: Sprite3D
var _label: Label3D
var _ink: ShaderMaterial
var _part: Node3D
var _home:=Vector3.ZERO
var _span:=.08
var _centre:=Vector3.ZERO
var _still:=false
var _height:=0.
var _age:=0.
var _amount:=0.
var target: RigidBody3D

func setup(with_text: bool) -> void:
	top_level=true
	hide()
	if _shader==null:
		_shader=Shader.new()
		_shader.code=SHIMMER
		_white=GradientTexture2D.new()
		_white.gradient=Gradient.new()
		_white.width=8
		_white.height=8
	_ink=ShaderMaterial.new()
	_ink.shader=_shader
	_stars=Sprite3D.new()
	_stars.texture=_white
	_stars.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stars.material_override=_ink
	add_child(_stars)
	if not with_text:return
	_label=Label3D.new()
	_label.font=CURRENCY.font(STYLE.BOLD)
	_label.font_size=44
	_label.outline_size=12
	_label.outline_modulate=STYLE.INK
	_label.modulate=STYLE.CREAM
	_label.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_label)

static func bounds(item: Node3D) -> AABB:
	if item.has_meta("food_bounds"):return item.get_meta("food_bounds")
	for child in item.get_children():
		if child is CollisionShape3D and child.shape is BoxShape3D:
			var extent:Vector3=child.shape.size
			return child.transform*AABB(-extent*.5,extent)
	return AABB(-Vector3.ONE*.04,Vector3.ONE*.08)

func clear() -> void:
	if is_instance_valid(_part):_part.position=_home
	_part=null
	target=null
	_age=0.
	_amount=0.
	hide()

func offer(item: RigidBody3D, text: String="") -> void:
	if not is_instance_valid(item):
		clear()
		return
	if _label!=null:_label.text=text
	if target==item:return
	clear()
	target=item
	var box:=bounds(item)
	_centre=item.to_global(box.get_center())
	_span=clampf(box.size.length()*.67,.082,.61)
	_height=clampf(.025+_span*.125,.037,.078)
	# The scarves and socks fit closely under the next rail in the boutique.
	if item.has_meta("shop_display"):
		var rack:Node=item.get_meta("shop_display")
		if is_instance_valid(rack) and rack.display_id.begins_with("horseville:boutique:") and box.size.y>.32:
			_height=.015
	_still=STYLE.still()
	_part=item.get_meta("food_visual") if item.has_meta("food_visual") else item.get_child(0)
	_home=_part.position
	_ink.set_shader_parameter("still",_still)
	show()

func tick(eye: Camera3D, dt: float) -> void:
	if not visible:return
	if not is_instance_valid(target) or not is_instance_valid(_part) or not is_instance_valid(eye) or not target.is_visible_in_tree() or not (target.is_in_group("shop_items") or target.is_in_group("world_food")):
		clear()
		return
	_age+=dt
	_amount=1. if _still else 1.-pow(maxf(0.,1.-_age*6.),3.)
	var lift:=0. if _still else _height*_amount*(1.+.089*sin(_age*4.4))
	_part.position=_home+target.global_basis.inverse()*Vector3.UP*lift
	var facing:=eye.global_basis.orthonormalized()
	var d:=eye.global_position.distance_to(_centre)
	var front:=minf(.065*_span,d*.05)
	global_transform=Transform3D(facing,_centre+Vector3.UP*lift+facing.z*front)
	_stars.pixel_size=maxf(.27,_span*2.53)/8.
	_ink.set_shader_parameter("amount",_amount)
	if _label!=null:
		_label.position=Vector3(0,maxf(.14,_span*.92)+d*.043,.034)
		_label.pixel_size=clampf(d*.00047,.00039,.0014)
