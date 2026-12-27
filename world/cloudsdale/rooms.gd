extends Node3D
## What stands in a home of Cloudsdale and what its walls are papered with. The art built four houses
## and put the same furniture into each of them. Here that furniture is folded away, whoever lives in
## the house has her own paper, floor and curtains, and her own things stand where rooms.json lists them
## (every layout was tried against walls, windows, the door, the bed and the ways between them before).
## The pieces are the painted kit of the town (world/interiors/horseville): the same cupboards that open,
## the same seats, lamps, stoves and books. The solids are there for everypony, always. The pictures of a
## home are drawn only while somebody could look into it: homes.gd says near(), and away from it this
## costs a frame nothing.
const FITTINGS:=preload("res://world/interiors/horseville/fittings.gd")
const KIT:=preload("res://world/interiors/horseville/room_layout.gd")
const SINGLES:=preload("res://world/interiors/horseville/singles.res")
const PAINT:=preload("res://world/interiors/horseville/palette.gd")
const ASSETS:=preload("res://world/interiors/furniture_assets.gd")
const COOKING:=preload("res://world/cooking/cooking_fit.gd")
const CLOTH:=preload("res://world/interiors/furniture.gdshader")
const EXIT:=preload("res://world/life/couch/exit_space.gd")
const EDGES:=preload("res://world/cloudsdale/edges.gd")
const GLOW:=preload("res://world/cloudsdale/glow.gd")
const BODIES:=preload("res://world/household/surfaces.gd")
const BOOK:="res://world/cloudsdale/rooms.json"
const CURTAINS:="curtains"
## Models of the flying ponies' own things, as they stand in the Cloudominium.
const MODELS:={
	"poster":"res://world/buildings/cloudominium/models/room_pack/wonderbolts_poster.scn",
	"flag":"res://world/buildings/cloudominium/models/room_pack/rainbow_flag.scn",
	"photo":"res://world/buildings/cloudominium/models/room_pack/rd_picture.scn",
	"trophy":"res://world/buildings/cloudominium/models/trophy.scn",
	"guitar":"res://world/buildings/cloudominium/models/guitar.scn",
	"amp":"res://world/buildings/cloudominium/models/amp.scn",
	"helmet":"res://world/buildings/cloudominium/models/helmet_bust.scn",
}
## Middle and size of the block a hoof meets.
const BLOCKS:={"guitar":[Vector3(0,.6,0),Vector3(.62,1.2,.13)],"amp":[Vector3(0,.21,0),Vector3(.5,.42,.26)],
	"helmet":[Vector3(0,.425,0),Vector3(.34,.85,.38)],"trophy":[Vector3(0,.15,0),Vector3(.2,.3,.14)]}
## Bed -> mattress width, bed width, length.
const BEDS:={true:Vector2(.924,.976),false:Vector2(1.94,2.05)}
## Prints for one metre of wall.
const PRINT:=.5
## The art paints a whole house with one material. These are its lines that a room changes.
const PIECES:=["void vertex(){"," weight=sel==0 ? 0. : clamp(UV2.y,0.,1.);",
	" vec3 base=COLOR.rgb*mix(vec3(.766),clamp(paper,vec3(.324),vec3(1.)),weight);"]
const HEAD:="""uniform vec3 gone_low[24];
uniform vec4 gone_high[24]; // w: everything in the box goes, else only what is not plaster
uniform int gone_count=0;
uniform vec4 edge[48]; // inner faces of the walls, from xy to zw, the room on the left
uniform vec3 edge_run[48]; // where its paper begins, how much paper a metre takes, how high the room is
uniform int edge_count=0;
uniform vec4 bounds; // the rooms on the ground, least and most
uniform vec4 level; // floor, skirting, cornice, ceiling
uniform vec2 plaster; // how much colour still is a wall, west of here also the white ones
uniform vec3 wall_ink;
uniform vec3 trim_ink;
uniform vec3 floor_dark;
uniform vec3 floor_light;
uniform vec3 ceiling_ink;
uniform vec3 wood_ink;
uniform vec3 cloth_ink;
uniform vec3 wall_roll; // print, repeats, strength
varying flat int side; // the edge whose wall this is
varying flat int face; // 0 as the art painted it, 1 wall, 2 floor, 3 ceiling, 4 other plaster of the room, 5 wood, 6 cloth
varying vec3 spot;
void vertex(){"""
const FOLD:=""" weight=sel==0 ? 0. : clamp(UV2.y,0.,1.);
 for(int i=0;i<gone_count;i++){
  if((sel!=6 || gone_high[i].w>.5) && all(greaterThanEqual(VERTEX,gone_low[i])) && all(lessThanEqual(VERTEX,gone_high[i].xyz))){VERTEX.y=level.x-.04;break;}
  // Feet stand on the floor itself, under the box. Whatever else ends there may go down as well: nobody sees below the floor.
  if(gone_low[i].y<level.x+.02 && NORMAL.y<.7 && abs(VERTEX.y-level.x)<.0045 && all(greaterThanEqual(VERTEX.xz,gone_low[i].xz)) && all(lessThanEqual(VERTEX.xz,gone_high[i].xz))){VERTEX.y=level.x-.04;break;}
 }
 spot=VERTEX;
 face=0;
 side=0;
 vec2 p=VERTEX.xz;
 float high=VERTEX.y-level.x;
 if(all(greaterThan(p,bounds.xy-.6)) && all(lessThan(p,bounds.zw+.6)) && high>-.6 && VERTEX.y<level.w+.6){
  if(sel==2)face=5;
  else if(sel==14)face=6;
  else if(sel==6){
   float near=9.;
   float best=9.;
   bool within=false;
   // The walls lean outwards, and they go on below the floor and over the ceiling.
   float reach=high<.02 ? .3 : .22+.1*max(0.,high-1.8);
   for(int i=0;i<edge_count;i++){
    vec2 a=edge[i].xy;
    vec2 b=edge[i].zw;
    if((a.y>p.y)!=(b.y>p.y) && p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x)within=!within;
    if(high>edge_run[i].z+.6)continue;
    vec2 way=b-a;
    float d=distance(p,a+way*clamp(dot(p-a,way)/max(dot(way,way),1e-6),0.,1.));
    float facing=dot(NORMAL.xz,normalize(vec2(-way.y,way.x)));
    if(facing>.5 && d<reach && d+.3*(1.-facing)<best){best=d+.3*(1.-facing);side=i;}
    near=min(near,d);
   }
   if(NORMAL.y>.7 && high<.025)face=2;
   else if(NORMAL.y<-.7 && high>2.4)face=3;
   else if(best<9.)face=1;
   else if(within || (near<.12 && abs(NORMAL.y)>.5))face=4;
  }
 }"""
const COAT:=""" vec3 base=COLOR.rgb*mix(vec3(.766),clamp(paper,vec3(.324),vec3(1.)),weight);
 if(face>0){
  vec3 c=COLOR.rgb;
  float light=dot(c,vec3(.2126,.7152,.0722));
  float most=max(c.r,max(c.g,c.b));
  float colour=1.-min(c.r,min(c.g,c.b))/max(most,1e-4);
  bool cool=c.b>min(c.r,c.g)*1.004 && c.b>c.r*.9;
  if(face==1){
   bool pale_wall=cool && colour<plaster.x || spot.x<plaster.y && !cool;
   if(pale_wall && spot.y>level.x+level.y && spot.y<level.x+level.z){
    // One roll of paper around the room, whatever the wall is made of.
    vec2 along=normalize(edge[side].zw-edge[side].xy);
    vec2 roll=vec2(edge_run[side].x+dot(spot.xz-edge[side].xy,along)*edge_run[side].y,(level.x-spot.y)*wall_roll.y);
    vec3 sheet=texture(prints,vec3(roll,wall_roll.x)).rgb;
    base=wall_ink*mix(vec3(.766),clamp(sheet,vec3(.12),vec3(1.)),wall_roll.z)*clamp(light/.76,.62,1.08);
   }
   else if(cool)base=trim_ink*.766*clamp(light/(colour<plaster.x ? .7 : .3),.72,1.22);
  }
  else if(face==2)base=mix(floor_dark,floor_light,smoothstep(.27,.74,light))*mix(vec3(.766),paper,weight);
  else if(face==3)base=ceiling_ink*.766*clamp(light/.6,.7,1.1);
  else if(face==4){if(cool)base=trim_ink*.766*clamp(light/.3,.72,1.22);}
  else if(face==5)base=wood_ink*mix(vec3(.766),paper,weight)*clamp(light/.24,.42,1.35);
  else if(face==6)base=cloth_ink*mix(vec3(.766),paper,weight)*clamp(light/.3,.45,1.7);
 }"""
static var _book:Dictionary={}

## The resident and the design this is, "" for a home nobody has.
var key:=""
## fittings.gd and cooking_fit.gd ask these of a house.
var floor_y:=0.
var home:Node3D
var row:Dictionary={}
var refused:PackedStringArray=[]
var _paper:ShaderMaterial
var _fitter:FITTINGS
var _next:=0
var _since:=-1
var _near:=false
var _ink:ShaderMaterial
## The art's own paint, for as long as nobody is near.
var _was:Material
var _theme:Dictionary={}
## [path, placement, ready resource if the room left the tree between request and placement]
var _coming:Array[Array]=[]
var _asked:=false

# ---- the book ----

static func book()->Dictionary:
	if _book.is_empty() and FileAccess.file_exists(BOOK):
		var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(BOOK))
		if raw is Dictionary:_book=raw
	return _book

## What the art stood into a house of this design: solids, the boxes to fold away, its table lamp.
static func design(kind:String)->Dictionary:
	return book().get("kinds",{}).get(kind,{})

## The layout for whoever lives there. A home that nopony has waits for a guest in colours of its own.
static func choice(id:String,kind:String,who:Array)->Dictionary:
	if design(kind).is_empty():return {}
	for pony:Variant in who:
		var hers:Dictionary=_book.who.get(str(pony),{})
		if hers.has(kind):return {"key":"%s:%s"%[pony,kind],"plan":hers[kind],"theme":_book.theme[str(pony)]}
	var free:Dictionary=_book.home.get(id,{})
	return {} if free.is_empty() else {"key":id,"plan":free,"theme":_book.theme[id]}

static func body_of(site:Node3D)->MeshInstance3D:
	return site.get_node_or_null("Body") as MeshInstance3D

## The code of the art's paint with a room in it. "" for a paint this was not written for: then the
## art's own furniture stays.
static func code_of(site:Node3D)->String:
	var body:=body_of(site)
	if body==null or body.mesh==null or body.mesh.get_surface_count()!=1:return ""
	var source:=body.get_active_material(0) as ShaderMaterial
	if source==null or source.shader==null:return ""
	var code:=source.shader.code
	for line:String in PIECES:
		if code.count(line)!=1:return ""
	return code.replace(PIECES[0],HEAD).replace(PIECES[1],FOLD).replace(PIECES[2],COAT)

# ---- her things ----

func assign(house:Node3D,choice_:Dictionary,paint:Shader)->void:
	name="Rooms"
	home=house
	key=choice_.key
	row=choice_.plan
	_theme=choice_.theme
	_was=body_of(house.site).material_override
	floor_y=house.floor_y
	visible=false
	_ink=PAINT._paint(choice_.theme.ink)
	set_meta("cottage_paint",_ink)
	_paper=_wallpaper(choice_.theme.room,paint)

func place_id()->String:
	return home.address

func _ready()->void:
	var plan:=KIT.new()
	plan.key=home.address
	plan.level=[0.]
	plan.interest=str(row.get("keen",""))
	_fitter=FITTINGS.new(self,plan,ASSETS._add_seating,COOKING.attach)
	_bed()

func _bed()->void:
	var id:String=row.bed[3]
	var view:=MeshInstance3D.new()
	view.name="BedPaint"
	view.mesh=SINGLES.get_meta("models")[id].body if id.begins_with("single") else KIT.models[id].body
	view.material_override=_ink
	view.transform=home.bed.transform
	FITTINGS._range(view,true)
	add_child(view)
	home.bed.add_child(GLOW.twin(view.mesh))

## Everything stands. The colliders answer after the next step of the physics.
func built()->bool:
	return _since>=0

## One more piece of the list goes into the room. True when all of it stands and every seat has a place
## to get up to.
func build(city:Node3D)->bool:
	var list:Array=row.things
	if _next<list.size():
		_put(_next,list[_next])
		_next+=1
		return false
	if _since<0:
		_join()
		_since=Engine.get_physics_frames()
		return false
	if Engine.get_physics_frames()<_since+2:return false
	for seat:Node in find_children("Seat*","Node3D",true,false):
		if not seat.is_in_group("player_seats"):continue
		# A cushion on the floor is as high as the step down from it.
		if seat.position.y<.21:seat.position.y=.212
		var reason:String=city.fit(seat)
		if reason=="" and not _way_out(seat):reason="no way out of it"
		if reason!="":
			refused.append("%s %s"%[seat.get_parent().get_parent().name,reason])
			seat.queue_free()
	return true

## city.gd finds a spot beside a seat where somebody fits. The way there has to be free as well, or whoever sat
## down never gets up again (a sofa behind its table, next to a wall). The player's own rule decides that.
func _way_out(seat:Node3D)->bool:
	var body:CharacterBody3D=EDGES.mover(get_tree().current_scene)
	if body==null or _leaves(body,seat) or _aside(body,seat):return true
	# Her own low table stands close in front of the sofa. He steps over the things of this one home, never through
	# a wall, and only on to a spot that is free (exit_space.gd).
	seat.set_meta(&"step_over",self)
	return _leaves(body,seat) or _aside(body,seat)

func _aside(body:CharacterBody3D,seat:Node3D)->bool:
	var marker:Marker3D=seat.get_meta(&"aisle") if seat.has_meta(&"aisle") else null
	if marker==null:
		marker=Marker3D.new()
		marker.name="Aisle"
		seat.add_child(marker)
		seat.set_meta(&"aisle",marker)
	var at:=seat.global_transform.orthonormalized()
	var ground:=home.to_global(Vector3(0.,floor_y,0.)).y
	for far:float in [.7,.85,1.,1.2,1.4]:
		for i:int in 16:
			# Straight ahead first, then further and further to the sides.
			var turn:=float((i+1)/2)*(1. if i%2==1 else -1.)*TAU/16.
			marker.global_position=at*(Vector3(sin(turn),0.,-cos(turn))*far)
			marker.global_position.y=ground
			if _leaves(body,seat):return true
	seat.remove_meta(&"aisle")
	marker.queue_free()
	return false

func _leaves(body:CharacterBody3D,seat:Node3D)->bool:
	return EXIT.find_exit(body,seat,seat.global_position,1.7,.28).is_finite()

func _put(index:int,at:Array)->void:
	var id:String=at[0]
	var bounds:AABB=KIT.models[id].bounds
	var piece:={"id":id,"pos":Vector2(at[1],at[2]),"yaw":float(at[3]),"lift":float(at[4]),"index":index,"room":0,"scale":1.,"size":bounds.size}
	if int(at[5])>=0:piece["support"]=int(at[5])
	if _carries(index):piece["decoration"]=true
	if id in KIT.STOVES:_fitter.plan.counter_key=id
	var before:=get_child_count()
	_fitter.place(piece)
	if get_child_count()==before:return
	var model:=get_child(before) as Node3D
	# The walls lean a little. What hangs on them leans with them.
	if float(at[6])!=0.:model.rotate_object_local(Vector3.RIGHT,float(at[6]))
	var lamp:=model.get_node_or_null("Lamp")
	# It belongs to the household (world/life/house_lamps.gd), not to the lamps of the street.
	if lamp!=null and lamp.has_method("set_household"):lamp.set_household(false)

func _carries(index:int)->bool:
	for other:Array in row.things:
		if int(other[5])==index:return true
	return false

## What never moves is drawn at once, as in the houses of the town (fittings.gd merge()).
func _join()->void:
	for casts:bool in _fitter.static_parts:
		var parts:Array=_fitter.static_parts[casts]
		if parts.size()<2:continue
		var tool_:=SurfaceTool.new()
		tool_.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool_.set_material(_ink)
		for part:MeshInstance3D in parts:
			preload("res://world/performance/draw_source.gd").append(tool_,part.mesh,(part.get_parent() as Node3D).transform)
			part.hide()
			# The outline shows the one piece again while he looks at it (world/ui/interact_outline.gd).
			part.set_meta(&"batched_hidden",true)
		var all:=MeshInstance3D.new()
		all.name="Cabinetry" if casts else "Furnishings"
		all.mesh=tool_.commit()
		all.add_to_group("house_furniture")
		FITTINGS._range(all,casts)
		add_child(all)
	_fitter=null

# ---- paper, floor and curtains ----

static func _colour(hex:String,strength:=1.3)->Vector3:
	var ink:=Color.from_string(hex,Color.WHITE).srgb_to_linear()
	return Vector3(ink.r,ink.g,ink.b)*strength

func _wallpaper(theme:Dictionary,paint:Shader)->ShaderMaterial:
	var art:=body_of(home.site).get_active_material(0) as ShaderMaterial
	var own:Dictionary=design(home.kind)
	var out:=art.duplicate() as ShaderMaterial
	out.shader=paint
	# The whole sheet of prints, wallpapers included.
	out.set_shader_parameter("prints",PAINT.BASE.get_shader_parameter("prints"))
	var low:=PackedVector3Array()
	var high:=PackedVector4Array()
	for box:Array in own.gone:
		low.append(Vector3(box[0][0],box[0][1],box[0][2]))
		high.append(Vector4(box[1][0],box[1][1],box[1][2],box[2]))
	out.set_shader_parameter("gone_low",low)
	out.set_shader_parameter("gone_high",high)
	out.set_shader_parameter("gone_count",low.size())
	var edges:=PackedVector4Array()
	var runs:=PackedVector3Array()
	var least:=Vector2.INF
	var most:=-Vector2.INF
	var ceiling:=0.
	for room:Array in home.plan.rooms:
		var line:=PackedVector2Array(room[0])
		# Outlines run either way round. The shader wants the room on the left.
		var area:=0.
		for i:int in line.size():area+=line[i].cross(line[(i+1)%line.size()])
		if area<0.:line.reverse()
		# The paper meets itself behind the last corner, so it goes round a whole number of times.
		var round_:=0.
		for i:int in line.size():round_+=line[i].distance_to(line[(i+1)%line.size()])
		var turns:=maxf(1.,roundf(round_*float(theme.paper[1])*PRINT))
		var run:=0.
		for i:int in line.size():
			var a:=line[i]
			var b:=line[(i+1)%line.size()]
			edges.append(Vector4(a.x,a.y,b.x,b.y))
			runs.append(Vector3(run*turns/round_,turns/round_,float(room[1])))
			run+=a.distance_to(b)
			least=least.min(a)
			most=most.max(a)
		ceiling=maxf(ceiling,float(room[1]))
	out.set_shader_parameter("edge",edges)
	out.set_shader_parameter("edge_run",runs)
	out.set_shader_parameter("edge_count",edges.size())
	out.set_shader_parameter("bounds",Vector4(least.x,least.y,most.x,most.y))
	out.set_shader_parameter("level",Vector4(home.floor_y,own.skirting,own.cornice,home.floor_y+ceiling))
	out.set_shader_parameter("plaster",Vector2(own.plaster[0],own.plaster[1]))
	out.set_shader_parameter("wall_ink",_colour(theme.wall))
	out.set_shader_parameter("trim_ink",_colour(theme.trim))
	out.set_shader_parameter("floor_dark",_colour(theme.floor[0]))
	out.set_shader_parameter("floor_light",_colour(theme.floor[1]))
	out.set_shader_parameter("ceiling_ink",_colour(theme.ceiling))
	out.set_shader_parameter("wood_ink",_colour(theme.wood))
	out.set_shader_parameter("cloth_ink",_colour(theme.cloth))
	out.set_shader_parameter("wall_roll",Vector3(theme.paper[0],float(theme.paper[1])*PRINT,theme.paper[2]))
	return out

## Somebody could look in, or nobody can.
func near(yes:bool)->void:
	if yes and not _asked:_ask()
	if not _coming.is_empty() and yes:_receive()
	if yes==_near:return
	_near=yes
	visible=yes
	var body := body_of(home.site)
	body.material_override = _paper if yes else _was
	# The baked sun shadow can arrive before or after the first room.
	# Only change the blocks containing the original built-in furniture.
	body.set_meta(&"uses_room_furniture", yes)
	if body.has_meta(&"room_shadow"):
		var update: Callable = body.get_meta(&"room_shadow")
		if update.is_valid(): update.call(yes)

## The pictures of a few pieces are files of their own. They are read beside the game.
func _ask()->void:
	_asked=true
	for at:Array in row.models:_want(MODELS[at[0]],_stand.bind(at))
	if row.curtains.is_empty():return
	_want(ASSETS.PROP_DIR+CURTAINS+"_mask.png",Callable())
	_want(ASSETS._scene_path(CURTAINS),_hang)

func _want(path:String,then:Callable)->void:
	if not ResourceLoader.exists(path):return
	# A cache hit after request() still owns one get(), even when a
	# neighbouring house or the furniture kit is reading the same file.
	if ResourceLoader.load_threaded_request(path)==OK:
		_coming.append([path,then,null])

func _exit_tree()->void:
	# Don't build furniture on departure. A room that re-enters can
	# resume placing these ready pieces at the usual one per visit.
	for i in range(_coming.size()-1,-1,-1):
		var item:Array=_coming[i]
		if item[2]!=null:continue
		item[2]=ResourceLoader.load_threaded_get(item[0])
		if item[2]==null:_coming.remove_at(i)

func _receive()->void:
	var next:Array=_coming[0]
	var path:String=next[0]
	var got:Resource=next[2]
	if got==null:
		if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:return
		got=ResourceLoader.load_threaded_get(path)
	_coming.pop_front()
	if got==null:return
	set_meta(path.get_file().validate_node_name(),got)
	if (next[1] as Callable).is_valid():next[1].call(got)

func _pose(at:Array,size:=1.)->Transform3D:
	return Transform3D(Basis(Vector3.UP,float(at[3])).scaled(Vector3.ONE*size),Vector3(at[1],floor_y+float(at[4]),at[2]))

func _stand(scene:PackedScene,at:Array)->void:
	var thing:=Node3D.new()
	thing.name="Furniture_%s"%at[0]
	thing.transform=_pose(at,float(at[5]))
	if float(at[6])!=0.:thing.rotate_object_local(Vector3.RIGHT,float(at[6]))
	thing.add_to_group("house_furniture")
	thing.set_meta("furniture",at[0])
	var view:=scene.instantiate()
	thing.add_child(view)
	for part:Node in thing.find_children("*","MeshInstance3D",true,false):FITTINGS._range(part,false)
	if BLOCKS.has(at[0]):
		var block:Array=BLOCKS[at[0]]
		BODIES.box(BODIES.body(thing,"Solid"),block[0],block[1])
	add_child(thing,true)

func _hang(scene:PackedScene)->void:
	var cloth:Dictionary=_theme.ink
	var dyed:={}
	for at:Array in row.curtains:
		var model:=scene.instantiate() as Node3D
		var box:=ASSETS._model_box(CURTAINS,model)
		var size:=Vector3(float(at[4])/box.size.x,float(at[5])/box.size.y,float(at[5])/box.size.y)
		var turn:=Basis(Vector3.UP,float(at[2]))*Basis.from_scale(size)
		model.transform=Transform3D(turn,Vector3(at[0],floor_y+float(at[3]),at[1])-turn*Vector3(box.get_center().x,box.end.y,box.position.z))
		model.name="Curtains"
		for part:MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			for i:int in part.mesh.get_surface_count():part.set_surface_override_material(i,dyed.get_or_add(i,_dye(part.mesh.surface_get_material(i),cloth)))
			FITTINGS._range(part,false)
		add_child(model,true)

func _dye(source:Material,cloth:Dictionary)->Material:
	var base:=source as StandardMaterial3D
	var mask:Variant=get_meta((CURTAINS+"_mask.png").validate_node_name(),null)
	if base==null or base.albedo_texture==null or mask==null:return source
	var out:=ShaderMaterial.new()
	out.shader=CLOTH
	out.set_shader_parameter("albedo_tex",base.albedo_texture)
	out.set_shader_parameter("mr_tex",base.roughness_texture if base.roughness_texture!=null else base.metallic_texture)
	out.set_shader_parameter("mask_tex",mask)
	out.set_shader_parameter("wood_color",Color.html(cloth.wood))
	out.set_shader_parameter("wood_mix",1.)
	for role:String in ["fabric","linen"]:
		out.set_shader_parameter(role+"_color",Color.html(cloth.curtain if role=="fabric" else cloth.pleat))
		out.set_shader_parameter(role+"_mix",1.)
	return out
