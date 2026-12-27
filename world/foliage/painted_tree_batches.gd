extends Node3D
## Detailed trees use 32 m batches; the last (far) level uses 512 m far tiles, and past
## tree_impostors.gd's hand-over (500 m) a baked two-triangle impostor where one exists.
## Each near batch and its far span share one range center, with no size multiplier.
const SPAN := 32.0
const CPU_PROFILE := preload("res://world/performance/cpu_profile.gd")
const FAR_SPAN := 512.0
const FAR_REBUILD_MS := 2000
const IMPOSTORS := preload("res://world/foliage/impostors/tree_impostors.gd")
## painted_lod meta of impostor instances (0-2 are the mesh levels).
const IMPOSTOR_LOD := 3
var asset_parts: Callable
var asset_lods: Callable
var batches: Dictionary = {}
var dirty: Dictionary = {}
## far cell -> {"node", "species": [{"spans": [{start, count, centre, threshold, state, reach}],
## "meshes": [[MultiMeshInstance3D, span buffer slices]], "impostor": [] or [MultiMeshInstance3D, slices]}]}
var far: Dictionary = {}
var far_dirty: Dictionary = {}
## far key -> {batch key: true}, in batch creation order, so _flush_far skips the other tiles.
var far_index: Dictionary = {}
## Returns true while the owner is still building cells; far tiles then rebuild at most every FAR_REBUILD_MS.
var streaming: Callable
var _far_flushed_at: Dictionary = {}
var _flushes := 0
var _far_budget_deferred := false
var _impostor_from := IMPOSTORS.from
var _far_selection_dirty := true
var _far_eye := Vector3.INF
var _far_margin_squared := 0.0
# A full scan also remembers which tiles and spans could change anywhere
# within this distance of its camera. Each tile has its own scan origin.
const SELECTION_RADIUS := 16.0
const ROUNDING_ALLOWANCE := 0.01
var _scan_eye := Vector3.INF
var _near_boundaries: Dictionary = {}
## dev 2026-10-20 multithreading: PonyFoliageFill (set by biome_foliage.gd while its native fill is on)
## packs the MultiMesh buffers and merges the bounds in C++, the same floats as the GDScript loops
## below; null keeps those loops.
var native: Object = null

## Impostor hand-over distance from the quality tier (impostor_from: 500 m, Medium 300, Low 180,
## Very Low 110); _process re-syncs every far tile when IMPOSTORS.from moves.
func _ready() -> void:
	var quality := get_node_or_null("/root/Quality")
	if quality == null: return
	quality.preset_changed.connect(_apply_quality)
	_use_regions = native!=null \
		and native.has_method("pack_region_cards") and RenderingServer.get_current_rendering_method()=="forward_plus" \
		and DisplayServer.get_name()!="headless" and not get_viewport().use_xr \
		and IMPOSTORS.SHADER.code.contains("region_card_range")
	if _use_regions: quality.preset_changed.connect(_card_quality)
	_apply_quality(0)

func _apply_quality(_preset: int) -> void:
	var quality := get_node_or_null("/root/Quality")
	if quality == null: return
	var wanted := float(quality.get_value("impostor_from", IMPOSTORS.FROM))
	if not is_equal_approx(wanted, IMPOSTORS.from): IMPOSTORS.set_from(wanted)
## Off: far tiles never switch to impostors (overhead captures, where view-facing quads collapse).
var impostors := true
# Distant cells need their far tile, not thousands of invisible detailed instances.
# Keep the exact same meshes/ranges, creating them before the camera reaches them.
const DETAIL_MARGIN := 64.0
var _detail_cells := {}
var _detail_eye := Vector3.INF
var _detail_reach := 160.0

## Lane memory 2026-11-21: a batch holding one cell shares that cell's transform array with its
## near and far groups instead of a merged copy (High kept every tree of the 12 km reach twice).
## false = the old copy.
const SHARE_SINGLE_CELL := true
## Test hook (tools/profile/test_tree_share.gd compares both paths); play uses the constant.
static var share_single_cell := SHARE_SINGLE_CELL
func _key(cell: Vector2i) -> Vector2i:return cell
func _far_key(key: Vector2i) -> Vector2i:return Vector2i(floori(key.x/16.0),floori(key.y/16.0))

func put(cell: Vector2i, groups: Dictionary) -> void:
	if groups.is_empty():erase(cell);return
	var key:=_key(cell)
	if not batches.has(key):
		batches[key]={"cells":{},"node":null,"far_groups":{}}
		var fkey:=_far_key(key)
		if not far_index.has(fkey):far_index[fkey]={}
		far_index[fkey][key]=true
	batches[key].cells[cell]=groups;dirty[key]=true

func erase(cell: Vector2i) -> void:
	var key:=_key(cell)
	if batches.has(key):batches[key].cells.erase(cell);dirty[key]=true

## Flushes at least `minimum` near batches. Negative budget keeps unbudgeted behavior.
## A ready far tile may defer once when the remaining budget is exhausted.
func flush_one(minimum := 1, budget_usec := -1) -> void:
	_flushes+=1
	var until:=Time.get_ticks_usec()+maxi(0,budget_usec)
	if not dirty.is_empty():
		var done:=0
		while not dirty.is_empty() and (done<minimum or Time.get_ticks_usec()<until):
			var key: Vector2i=_first(dirty);dirty.erase(key)
			_flush_near(key);far_dirty[_far_key(key)]=true;done+=1
	# Far tiles wait for their batches to settle, so streaming does not rebuild it repeatedly.
	if far_dirty.is_empty():
		_far_budget_deferred=false
		return
	var fkey: Vector2i=_first(far_dirty)
	if streaming.is_valid() and streaming.call():
		# One near flush per frame empties `dirty` during the fill, so the %4 rule never held a tile back.
		var now:=Time.get_ticks_msec();var ready:=false
		for candidate: Vector2i in far_dirty:
			if now-int(_far_flushed_at.get(candidate,-FAR_REBUILD_MS))>=FAR_REBUILD_MS:fkey=candidate;ready=true;break
		if not ready:return
	elif not dirty.is_empty() and _flushes%4!=0:return
	# Do not stack far work on an exhausted fill frame, but guarantee progress
	# on the next eligible call even when streaming continually uses the budget.
	if budget_usec>=0 and Time.get_ticks_usec()>=until and not _far_budget_deferred:
		_far_budget_deferred=true
		return
	_far_budget_deferred=false
	far_dirty.erase(fkey);_far_flushed_at[fkey]=Time.get_ticks_msec()
	_flush_far(fkey)

## First key in insertion order, without copying keys() of a large dictionary.
static func _first(keys: Dictionary) -> Vector2i:
	for key: Vector2i in keys:return key
	return Vector2i.ZERO

func _flush_near(key: Vector2i) -> void:
	var record: Dictionary=batches[key]
	# New cells reach this point in far_index insertion order. Any edit or
	# removal invalidates the entire tile prefix, including equal-sized
	# replacements whose transforms or species may have changed.
	var tile: Dictionary = far.get(_far_key(key), {})
	if tile.has("merged"):
		if record.has("near_groups") or record.cells.is_empty():
			tile.erase("merged")
		else:
			tile.incoming[key] = true
	var merged:={}
	if share_single_cell and record.cells.size()==1 and record.cells.has(key):
		# The batch is its own cell (_key is the identity): the merge would copy every transform
		# with a zero shift. Share the cell's array instead; only -0.0 origin components become
		# +0.0, as the old copy made them.
		for id: String in record.cells[key]:
			var group: Dictionary=record.cells[key][id]
			var transforms: Array=group.transforms
			for i in transforms.size():
				var o: Vector3=(transforms[i] as Transform3D).origin
				if o.x==0.0 or o.y==0.0 or o.z==0.0:
					var shifted: Transform3D=transforms[i];shifted.origin+=Vector3.ZERO;transforms[i]=shifted
			merged[id]={"entry":group.entry,"transforms":transforms}
	else:
		for cell: Vector2i in record.cells:
			for id: String in record.cells[cell]:
				var group: Dictionary=record.cells[cell][id]
				if not merged.has(id):merged[id]={"entry":group.entry,"transforms":[]}
				for source: Transform3D in group.transforms:
					var transform:=source;transform.origin+=Vector3(cell.x*32-key.x*SPAN,0,cell.y*32-key.y*SPAN)
					merged[id].transforms.append(transform)
	var offset := Vector3(key.x*SPAN,0,key.y*SPAN)
	if is_instance_valid(record.node): record.node.queue_free()
	record.node = null; _detail_cells.erase(key)
	record.far_groups={}; record["near_groups"] = []
	for group: Dictionary in merged.values():
		var levels:Array=asset_lods.call(group.entry) if asset_lods.is_valid() else []
		if levels.is_empty():levels=[{"parts":asset_parts.call(group.entry),"begin":0.0,"end":0.0}]
		var shared_bounds:=AABB()
		var first:=true
		var scale:=1.0
		for source:Transform3D in group.transforms:
			scale=maxf(scale,maxf(source.basis.x.length(),maxf(source.basis.y.length(),source.basis.z.length())))
		for level:Dictionary in levels:
			for part:Array in level.parts:
				var local:AABB=part[0].get_aabb();var placement:Transform3D=part[1]
				if native!=null:
					var native_bounds:Array=native.merge_bounds(shared_bounds,first,group.transforms,placement,local,true)
					shared_bounds=native_bounds[0];first=native_bounds[1];continue
				for source:Transform3D in group.transforms:
					var box:AABB=(source*placement)*local
					shared_bounds=box if first else shared_bounds.merge(box);first=false
		shared_bounds=shared_bounds.grow(1)
		for level:Dictionary in levels:
			if float(level.end)!=0.0:
				record.near_groups.append({"group":group,"level":level,"bounds":shared_bounds,"scale":scale,
					"centre":offset+shared_bounds.get_center()})
				# The lookup is a square in XZ. A tree's altitude can be hundreds
				# of metres above its cell origin but never expands that square.
				var centre := shared_bounds.get_center()
				_detail_reach = maxf(_detail_reach, float(level.end) + maxf(absf(centre.x), absf(centre.z)))
			else:record.far_groups[group.entry.id]={"entry":group.entry,"level":level,"transforms":group.transforms,
				"offset":offset,"centre":offset+shared_bounds.get_center(),"threshold":float(level.begin),"scale":scale}
	var camera := preload("res://world/player_view.gd").camera(self)
	if camera == null or _want_detail(record,camera.global_position): _make_detail(key,record)
	if record.cells.is_empty():
		if is_instance_valid(record.node): record.node.queue_free()
		_detail_cells.erase(key); batches.erase(key)
		var fkey:=_far_key(key);far_index[fkey].erase(key)
		if far_index[fkey].is_empty():far_index.erase(fkey)

func _want_detail(record: Dictionary, eye: Vector3) -> bool:
	for group: Dictionary in record.get("near_groups",[]):
		if eye.distance_to(group.centre) < float(group.level.end)+DETAIL_MARGIN: return true
	return false

func _make_detail(key: Vector2i, record: Dictionary) -> void:
	if is_instance_valid(record.node) or record.get("near_groups",[]).is_empty(): return
	var holder := Node3D.new(); holder.position = Vector3(key.x*SPAN,0,key.y*SPAN)
	for group: Dictionary in record.near_groups:
		_add_level(holder,group.group,group.level,group.bounds,group.scale)
	add_child(holder); record.node = holder; _detail_cells[key] = true

func _refresh_details(eye: Vector3) -> void:
	if _detail_eye.is_finite() and eye.distance_squared_to(_detail_eye)<64.0: return
	_detail_eye = eye
	var wanted := {}
	var centre := Vector2i(floori(eye.x/SPAN),floori(eye.z/SPAN))
	var radius := ceili((_detail_reach+DETAIL_MARGIN)/SPAN)+1
	for z in range(centre.y-radius,centre.y+radius+1):
		for x in range(centre.x-radius,centre.x+radius+1):
			var key := Vector2i(x,z)
			if batches.has(key) and _want_detail(batches[key],eye):
				wanted[key] = true; _make_detail(key,batches[key])
	for key: Vector2i in _detail_cells.keys():
		if wanted.has(key): continue
		if batches.has(key) and is_instance_valid(batches[key].node):
			batches[key].node.queue_free(); batches[key].node = null
		_detail_cells.erase(key)

func _add_level(holder:Node3D,group:Dictionary,level:Dictionary,shared_bounds:AABB,scale:float)->void:
		for part: Array in level.parts:
			var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.mesh=part[0];mm.instance_count=group.transforms.size()
			var placement: PackedFloat32Array = native.pack_transforms(group.transforms,part[1],true) if native!=null else _pack_placed(group.transforms,part[1])
			mm.buffer = placement
			# Every representation uses the same center for range selection; source
			# leaf/trunk bounds differ and would otherwise open holes at the boundary.
			mm.custom_aabb=shared_bounds
			var instance:=MultiMeshInstance3D.new();instance.multimesh=mm;instance.lod_bias=scale
			# Each detail mesh is stationary. Its transform buffer is uploaded
			# once before this holder enters the tree. Reading it back for
			# physics interpolation forces a GPU wait at every cell crossing.
			if not preload("res://world/perf/try_switch.gd").off("still_trees"):
				instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			# Zero means no range cutoff. Camera/frustum clipping still applies.
			instance.visibility_range_begin=float(level.begin)
			instance.visibility_range_end=float(level.end)
			instance.visibility_range_begin_margin=0
			instance.visibility_range_end_margin=0
			instance.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			var options: Dictionary = part[2] if part.size() > 2 else {}
			if options.get("shadow_only",false):
				instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				instance.set_meta("everfree_shadow_proxy",true)
			elif options.get("shadow_off",false):
				instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if options.get("everfree_leaf",false): instance.set_meta("everfree_leaf",true)
			instance.set_meta("painted_tree_id",group.entry.id)
			instance.set_meta("painted_lod",level.get("lod",0))
			preload("res://world/foliage/boughs/seasonal_wood.gd").watch(instance, str(group.entry.id), false, placement)
			holder.add_child(instance)

func _flush_far(fkey: Vector2i) -> void:
	_far_selection_dirty = true
	var origin:=Vector3(fkey.x*FAR_SPAN,0,fkey.y*FAR_SPAN)
	# During a fill, a tile is usually an append to the same immutable
	# cells. Keep their spans, packed chunks and bounds in insertion order.
	# A cell edit or a change of representation rebuilds from far_index.
	var previous: Dictionary = far.get(fkey, {})
	if _use_regions and previous.has("card_sets"): _remove_cards(previous)
	var append_only := previous.has("merged") and bool(previous.use_impostors) == impostors
	var merged: Dictionary = previous.merged if append_only else {}
	var keys: Dictionary = previous.incoming if append_only else far_index.get(fkey, {})
	for key: Vector2i in keys:
		for id: String in batches[key].far_groups:
			var source: Dictionary = batches[key].far_groups[id]
			if not merged.has(id):
				merged[id] = {"entry":source.entry, "level":source.level, "scale":1.0,
					"caches":[], "spans":[], "count":0, "parts":{},
					"card":IMPOSTORS.mesh(str(source.entry.id)) if impostors else null}
			var target: Dictionary = merged[id]
			var cache := _far_cache(source, origin, target.level.parts, target.card)
			target.spans.append({"start":target.count, "count":source.transforms.size(),
				"centre":source.centre, "threshold":source.threshold, "state":-1, "reach":cache.reach})
			target.caches.append(cache)
			target.count += source.transforms.size()
			target.scale = maxf(target.scale, source.scale)
	if is_instance_valid(previous.get("node")): previous.node.queue_free()
	if merged.is_empty(): far.erase(fkey); return
	var holder := Node3D.new(); holder.position = origin
	var record := {"node":holder, "species":[], "merged":merged, "incoming":{}, "use_impostors":impostors}
	var camera := preload("res://world/player_view.gd").camera(self)
	for group: Dictionary in merged.values():
		var impostor: Mesh = group.card
		var parts: Array = group.level.parts
		var caches: Array = group.caches
		var entry:={"spans":group.spans,"meshes":[],"impostor":[],"id":str(group.entry.id)}
		for p in parts.size():
			var mesh: Mesh=parts[p][0] if impostor==null else IMPOSTORS.fading(parts[p][0],str(group.entry.id))
			var built:=_far_instance(mesh,caches,p,group,group.scale,1.0,camera==null)
			built[0].set_meta("painted_lod",group.level.get("lod",0))
			# A far tile is one 512 m object: casting, it drew every tree in it into each shadow
			# cascade, though the sun's shadows end at 200 m (the Everfree opening, dev 2026-10-01).
			built[0].cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(built[0]);entry.meshes.append(built)
		if impostor!=null:
			# Two triangles per tree past the hand-over; nothing that far casts into the shadow maps.
			var built:=_far_instance(impostor,caches,-1,group,group.scale,group.scale*float(impostor.get_aabb().size.x),camera==null)
			var instance: MultiMeshInstance3D=built[0]
			instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			instance.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
			instance.set_meta("painted_lod",IMPOSTOR_LOD)
			holder.add_child(instance);entry.impostor=built
		record.species.append(entry)
	# With a camera, _sync_far writes the compacted buffer before the
	# holder enters the scene. Avoid uploading all trees only to overwrite
	# them immediately. Headless builders keep the original full buffer.
	if camera!=null:_sync_far(record,camera.global_position,true)
	add_child(holder);far[fkey]=record
	if _use_regions: _track_cards(fkey,record)

## One batch's far group placed in its far tile: per part the instance buffer and the merged
## bounds of that part's mesh, the impostor's likewise, and the span's reach. Kept on the group,
## so a tile rebuild repacks only batches that changed (_flush_near replaces far_groups).
func _far_cache(group: Dictionary,origin: Vector3,parts: Array,impostor: Mesh)->Dictionary:
	var cache: Dictionary=group.get("far_cache",{})
	if not cache.is_empty() and is_same(cache.parts,parts) and cache.impostor==impostor and cache.origin==origin:return cache
	var shift: Vector3=group.offset-origin
	var placed:=[];var reach:=0.0
	for source: Transform3D in group.transforms:
		var transform:=source;transform.origin+=shift;placed.append(transform)
		reach=maxf(reach,(origin+transform.origin).distance_to(group.centre))
	cache={"parts":parts,"impostor":impostor,"origin":origin,"reach":reach,"chunks":[],"boxes":[]}
	for part: Array in parts:
		var mesh: Mesh=part[0] if impostor==null else IMPOSTORS.fading(part[0],str(group.entry.id))
		if native!=null:
			# placed[i]*part[1] packed and bounded in C++: the floats the loop below builds and packs.
			cache.chunks.append(native.pack_transforms(placed,part[1],true))
			cache.boxes.append(native.merge_bounds(AABB(),true,placed,part[1],mesh.get_aabb(),true)[0]);continue
		var transforms:=[]
		for transform: Transform3D in placed:transforms.append(transform*part[1])
		cache.chunks.append(_pack_placed(transforms,Transform3D.IDENTITY,false));cache.boxes.append(_bounds(transforms,mesh))
	if impostor!=null:
		if native!=null:
			cache.impostor_chunk=native.pack_transforms(placed,Transform3D.IDENTITY,false)
			cache.impostor_box=native.merge_bounds(AABB(),true,placed,Transform3D.IDENTITY,impostor.get_aabb(),false)[0]
		else:cache.impostor_chunk=_pack_placed(placed,Transform3D.IDENTITY,false);cache.impostor_box=_bounds(placed,impostor)
	group.far_cache=cache
	return cache

## One MultiMeshInstance3D for a far tile species (a part index, or -1 for its impostor) from the
## batches' cached buffers, plus those buffers as the per-span chunks _pack uses; `grow` pads
## bounds (impostors turn about Y).
func _far_instance(mesh: Mesh,caches: Array,part: int,group: Dictionary,scale: float,grow: float,upload_full := true)->Array:
	# A replacement gets a fresh group. Appended spans can extend the
	# previous bounds in the exact same order as a complete rebuild.
	var parts: Dictionary = group.get("parts", {})
	var previous: Dictionary = parts.get(part, {})
	var chunks: Array = previous.get("chunks", [])
	var bounds: AABB = previous.get("bounds", AABB())
	var first: bool = previous.get("first", true)
	for i in range(chunks.size(), caches.size()):
		var cache: Dictionary = caches[i]
		var chunk: PackedFloat32Array=cache.chunks[part] if part>=0 else cache.impostor_chunk
		chunks.append(chunk)
		if chunk.is_empty():continue
		var box: AABB=cache.boxes[part] if part>=0 else cache.impostor_box
		bounds=box if first else bounds.merge(box);first=false
	parts[part] = {"chunks":chunks, "bounds":bounds, "first":first}
	var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.mesh=mesh;mm.instance_count=int(group.count)
	if upload_full:
		var data := PackedFloat32Array()
		for chunk: PackedFloat32Array in chunks: data.append_array(chunk)
		mm.buffer = data
	mm.custom_aabb=bounds.grow(maxf(1.0,grow))
	var instance:=MultiMeshInstance3D.new();instance.multimesh=mm;instance.lod_bias=scale
	# Compaction reuses indices for unrelated stationary trees; interpolating their
	# transforms invents moving/scaled canopy geometry between physics ticks.
	instance.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	instance.set_meta("painted_tree_id",group.entry.id)
	# Retain references to existing per-span AABBs for partial selections.
	# The foliage atlas turns toward the eye on both axes. The half diagonal
	# covers every quad corner even when the camera looks straight down.
	var pad := maxf(1.0, grow)
	if mesh is QuadMesh:
		pad = maxf(pad, (mesh as QuadMesh).size.length() * 0.5 * scale)
	return [instance, chunks, caches, part, pad, mm.custom_aabb]

## MultiMesh.buffer layout, the 3x4 matrix row by row (the floats set_instance_transform writes),
## for each transform times `part`; `multiply` off packs them as given (bit-identical, signed zeros too).
static func _pack_placed(transforms: Array,part: Transform3D,multiply:=true)->PackedFloat32Array:
	var data:=PackedFloat32Array();data.resize(transforms.size()*12)
	for i in transforms.size():
		var t: Transform3D=transforms[i]*part if multiply else transforms[i];var b:=t.basis;var o:=t.origin;var k:=i*12
		data[k]=b.x.x;data[k+1]=b.y.x;data[k+2]=b.z.x;data[k+3]=o.x
		data[k+4]=b.x.y;data[k+5]=b.y.y;data[k+6]=b.z.y;data[k+7]=o.y
		data[k+8]=b.x.z;data[k+9]=b.y.z;data[k+10]=b.z.z;data[k+11]=o.z
	return data

## Merged bounds of `mesh` placed by each transform, in order.
static func _bounds(transforms: Array,mesh: Mesh)->AABB:
	var local:=mesh.get_aabb();var bounds:=AABB()
	for i in transforms.size():
		var box: AABB=transforms[i]*local;bounds=box if i==0 else bounds.merge(box)
	return bounds

func _process(_delta: float) -> void:
	if not CPU_PROFILE.enabled:
		_profiled_process(_delta)
		return
	var started := Time.get_ticks_usec()
	_profiled_process(_delta)
	CPU_PROFILE.record("painted_tree_batches", started)

func _profiled_process(_delta: float) -> void:
	var camera:=preload("res://world/player_view.gd").camera(self)
	if camera==null:return
	var eye:=camera.global_position
	if _use_regions:
		if eye.is_finite() and eye.distance_squared_to(_card_eye)>=CARD_STEP*CARD_STEP:
			_card_eye=eye
			for tile: Vector2i in far: _update_card_range(tile,far[tile])
		if not _card_queue.is_empty(): _build_cards()
	_refresh_details(eye)
	var force := IMPOSTORS.from != _impostor_from
	if not force and not _far_selection_dirty and (eye == _far_eye or eye.distance_squared_to(_far_eye) < _far_margin_squared):
		return
	_impostor_from = IMPOSTORS.from
	var remaining := SELECTION_RADIUS - eye.distance_to(_scan_eye) - ROUNDING_ALLOWANCE
	var scan_all := force or _far_selection_dirty or remaining <= 0.0
	var margin := INF if scan_all else remaining
	if scan_all:
		_scan_eye = eye
		_near_boundaries.clear()
	for fkey: Vector2i in (far if scan_all else _near_boundaries):
		var record: Dictionary = far[fkey]
		_sync_far(record, eye, force)
		# Each tile can retain a different cached eye. Subtract that displacement
		# to get a conservative radius around this eye; keep a rounding allowance.
		var safe := maxf(0.0, float(record.margin) - eye.distance_to(record.eye) - ROUNDING_ALLOWANCE)
		if scan_all and safe <= SELECTION_RADIUS: _near_boundaries[fkey] = true
		margin = minf(margin, safe)
	_far_eye = eye
	_far_margin_squared = margin * margin
	_far_selection_dirty = false

## Per span of trees (one 32 m batch): 0 hidden (its detailed batch is drawn), 1 far mesh,
## 2 both (inside the crossfade band, the shaders dither per tree), 3 impostor only.
## Drawn spans are packed at the front of each MultiMesh and the rest cut by visible_instance_count,
## so hidden trees cost nothing on the GPU.
func _sync_far(record: Dictionary,eye: Vector3,force: bool)->void:
	# margin = smallest |distance - boundary| at the last pass: a smaller eye move cannot change a state.
	# A tile assembled between cameras has full buffers. Even if old span
	# states happen to agree, repack it on the first camera selection.
	var first_selection := force or not record.has("eye")
	if not first_selection and eye.distance_to(record.eye) + ROUNDING_ALLOWANCE < float(record.margin):return
	# A camera cut can outrun every local margin. Outside the box of
	# all transitions this tile is already in its final distance state
	# (impostor, or the far mesh if there is none). Keep its exact span
	# order and buffers. A quality change or a new tile always repacks.
	if not first_selection and record.has("transition_bounds"):
		var box:AABB=record.transition_bounds
		var before:Vector3=record.eye
		var clear:=eye.distance_to(eye.clamp(box.position,box.end))
		if clear>SELECTION_RADIUS+ROUNDING_ALLOWANCE and before.distance_to(before.clamp(box.position,box.end))>ROUNDING_ALLOWANCE:
			record.eye=eye
			record.margin=clear
			record.scan_eye=eye
			record.near_boundaries.clear()
			return
	record.eye=eye
	# Only a full selection may move scan_eye. On a partial pass the omitted
	# spans remain safe inside the original sphere, even on a curved path.
	var remaining := 0.0 if first_selection else SELECTION_RADIUS - eye.distance_to(record.scan_eye) - ROUNDING_ALLOWANCE
	var scan_all := remaining <= 0.0
	var margin := INF if scan_all else remaining
	if scan_all:
		record.scan_eye = eye
		record.near_boundaries = []
	var lo:=Vector3.INF
	var hi:=-Vector3.INF
	for species: Dictionary in (record.species if scan_all else record.near_boundaries):
		if scan_all: species.candidates = []
		var band:=IMPOSTORS.band_for(str(species.get("id","")))
		var has_impostor: bool=not species.impostor.is_empty()
		var mesh_changed := first_selection
		var card_changed := first_selection
		for span: Dictionary in (species.spans if scan_all else species.candidates):
			var d := eye.distance_to(span.centre)
			var state := 1
			var threshold: float = span.threshold
			if first_selection:
				# Include the entire crossfade, even for tall, wide or
				# off-centre groups that reach past their grid square.
				var radius:=maxf(threshold,band.y+float(span.reach)) if has_impostor else maxf(threshold,0.)
				var pad:=Vector3.ONE*(radius+ROUNDING_ALLOWANCE)
				var centre:Vector3=span.centre
				lo=lo.min(centre-pad)
				hi=hi.max(centre+pad)
			var safe := absf(d - threshold) if threshold > 0.0 else INF
			if threshold > 0.0 and d < threshold: state = 0
			elif has_impostor:
				var reach: float = span.reach
				safe = minf(safe, minf(absf(d + reach - band.x), absf(d - reach - band.y)))
				state = 1 if d + reach < band.x else (3 if d - reach > band.y else 2)
			margin = minf(margin, safe)
			if scan_all and safe <= SELECTION_RADIUS: species.candidates.append(span)
			var old: int = span.state
			if state == old: continue
			span.state = state
			# Crossing only one edge of a fade changes one buffer. The
			# other still has the same spans, transforms and bounds.
			if (state == 1 or state == 2) != (old == 1 or old == 2): mesh_changed = true
			if (state >= 2) != (old >= 2): card_changed = true
		if scan_all and not species.candidates.is_empty(): record.near_boundaries.append(species)
		if mesh_changed:
			for pair: Array in species.meshes: _pack(pair, species.spans, [1, 2])
		if has_impostor and card_changed: _pack(species.impostor, species.spans, [2, 3])
	record.margin=margin
	if first_selection and lo.is_finite() and hi.is_finite():
		record.transition_bounds=AABB(lo,hi-lo)

func _pack(pair: Array,spans: Array,states: Array)->void:
	var instance: MultiMeshInstance3D=pair[0];var chunks: Array=pair[1];var mm:=instance.multimesh
	if _use_regions and _card_keys.has(instance): _release_cards(_card_keys[instance])
	var data:=PackedFloat32Array();var used:=0
	for i in spans.size():
		if spans[i].state in states:data.append_array(chunks[i]);used+=int(spans[i].count)
	# A mixed tile can have its entire mesh population behind the viewer
	# while the impostors in front keep the original 512 m box on screen.
	# Tighten only during a repack. Keep the full box for an all-visible
	# batch, and leave the 32 m near/far selection centres untouched.
	var full: AABB = pair[5]
	var bounds := full
	if used > 0 and used < mm.instance_count:
		var caches: Array = pair[2]
		var part: int = pair[3]
		var first := true
		for i in spans.size():
			if spans[i].state not in states: continue
			var cache: Dictionary = caches[i]
			var box: AABB = cache.boxes[part] if part >= 0 else cache.impostor_box
			bounds = box if first else bounds.merge(box)
			first = false
		bounds = bounds.grow(pair[4]).intersection(full)
	if mm.custom_aabb != bounds: mm.custom_aabb = bounds
	data.resize(mm.instance_count*12)
	mm.buffer=data;mm.visible_instance_count=used
	instance.visible=used>0

## The original species draws own every LOD, placement and selection. A
## combined draw replaces only their visible cards. Nearby and dense sets
## stay in their 512 m tile. Only sparse, distant horizon cards can span
## tiles, up to the original 4 x 4 footprint.
const CARD_SPECIES := preload("res://world/foliage/impostors/card_species.gd")
const CARD_WIDTH := 4
const MAX_SOURCE := 512
const MAX_CARDS := 8192 # pack_region_cards limit, including across species
const CARD_BUILD_US := 180
const CARD_STEP := 96.0
const CARD_NEAR := 1000.0
var _card_eye := Vector3.INF
var _use_regions := false
var _card_groups := {} # [regional, tile or region, texture set] -> draws
var _card_keys := {} # original instance -> group key
var _card_queue := {} # changed groups, in insertion order

func _card_quality(_preset: int) -> void:
	# Restore original draws while FarLandscape sets their new range.
	for key: Array in _card_groups: _release_cards(key)

func _track_cards(fkey: Vector2i, record: Dictionary) -> void:
	var first := true
	var area := AABB()
	var xf: Transform3D = record.node.global_transform
	var sets := {}
	for s: Dictionary in record.species:
		if s.impostor.is_empty(): continue
		var full: AABB = s.impostor[5]
		area = xf * full if first else area.merge(xf * full)
		first = false
		_track_species(sets, s, s.impostor, false)
		if s.meshes.size() == 1: _track_species(sets, s, s.meshes[0], true)
	if first or sets.is_empty() or not area.is_finite(): return
	record.card_area = area
	record.card_sets = sets
	if _card_eye.is_finite(): _update_card_range(fkey, record)

func _track_species(sets: Dictionary, s: Dictionary, pair: Array, copse: bool) -> void:
	var node: MultiMeshInstance3D = pair[0]
	var mm := node.multimesh
	if mm == null or mm.instance_count <= 0 or mm.instance_count > MAX_CARDS: return
	var bank := CARD_SPECIES.bank(s.id, mm.mesh, copse)
	if bank == null: return
	if not sets.has(bank): sets[bank] = {"regional":not copse, "sources":{}}
	var batch: Dictionary = sets[bank]
	if mm.instance_count > MAX_SOURCE: batch.regional = false
	batch.sources[node] = [pair[1], s.spans]

# A full tile bound remains valid through partial selections. The entire
# near/far decision uses that box, including the 96 m travel allowance.
func _update_card_range(fkey: Vector2i, record: Dictionary) -> void:
	if not record.has("card_area"): return
	var area: AABB = record.card_area
	var x := _card_eye.x - clampf(_card_eye.x,area.position.x,area.end.x)
	var z := _card_eye.z - clampf(_card_eye.z,area.position.z,area.end.z)
	var limit := CARD_NEAR + CARD_STEP * (1.0 if record.get("card_far", false) else 1.5)
	var distant := x*x + z*z > limit*limit
	if record.has("card_far"):
		if distant == bool(record.card_far): return
		_remove_cards(record)
	record.card_far = distant
	for bank: CARD_SPECIES.Bank in record.card_sets:
		var batch: Dictionary = record.card_sets[bank]
		var regional: bool = distant and batch.regional
		var tile := fkey
		if regional: tile = Vector2i(floori(float(fkey.x)/CARD_WIDTH),floori(float(fkey.y)/CARD_WIDTH))
		var key := [regional, tile, bank]
		if not _card_groups.has(key):
			_card_groups[key] = {"sources":{}, "draws":[], "hidden":[]}
		var group: Dictionary = _card_groups[key]
		for node: MultiMeshInstance3D in batch.sources:
			group.sources[node] = batch.sources[node]
			_card_keys[node] = key
		_release_cards(key)

func _remove_cards(record: Dictionary) -> void:
	for batch: Dictionary in record.card_sets.values():
		var key: Array = []
		for node: MultiMeshInstance3D in batch.sources:
			if not _card_keys.has(node): continue
			if key.is_empty():
				key = _card_keys[node]
				_release_cards(key)
			_card_keys.erase(node)
			_card_groups[key].sources.erase(node)
		if not key.is_empty() and _card_groups[key].sources.is_empty():
			_card_groups.erase(key)
			_card_queue.erase(key)

func _release_cards(key: Array) -> void:
	var group: Dictionary = _card_groups[key]
	_card_queue.erase(key)
	_card_queue[key] = Time.get_ticks_msec()
	for draw: MultiMeshInstance3D in group.draws:
		draw.hide()
		draw.queue_free()
	group.draws.clear()
	for node: MultiMeshInstance3D in group.hidden:
		node.visible = node.multimesh.visible_instance_count != 0
	group.hidden.clear()

func _build_cards() -> void:
	if _card_queue.is_empty(): return
	# Streaming can change a tile repeatedly. Keep original draws until
	# it settles and replace each group atomically on the main thread.
	var stable_before := Time.get_ticks_msec() - 300
	var limit := Time.get_ticks_usec()+CARD_BUILD_US
	while not _card_queue.is_empty():
		var key: Array
		for first: Array in _card_queue:
			key = first
			break
		if int(_card_queue[key]) > stable_before: break
		_card_queue.erase(key)
		_join_cards(_card_groups[key], key[2])
		if Time.get_ticks_usec() >= limit: break

func _join_cards(group: Dictionary, bank: CARD_SPECIES.Bank) -> void:
	var sources: Dictionary = group.sources
	if sources.size() < 2 or global_transform != Transform3D.IDENTITY: return
	var reach := 0.
	var count := 0
	var rows := []
	for node: MultiMeshInstance3D in sources:
		var mm := node.multimesh
		if mm.visible_instance_count == 0: continue
		if not node.is_visible_in_tree() or not bank.sources.has(mm.mesh): return
		if node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: return
		if node.global_basis != Basis.IDENTITY or node.layers != 1 or node.material_override or node.material_overlay: return
		if node.visibility_range_begin != 0. or node.visibility_range_end_margin != 0. or node.visibility_range_end <= 0.: return
		if node.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED: return
		if reach != 0. and reach != node.visibility_range_end: return
		reach = node.visibility_range_end
		if count + mm.visible_instance_count > MAX_CARDS:
			_upload_cards(group, bank, rows, count, reach)
			rows = []
			count = 0
		var chunks: Array = sources[node][0]
		if mm.visible_instance_count != mm.instance_count:
			# _pack already assigned these states. Use exactly its order and
			# selected spans, never a readback of the rendered MultiMesh.
			var spans: Array = sources[node][1]
			var selected := []
			for i in spans.size():
				var state: int = spans[i].state
				var visible_here := (state == 1 or state == 2) if bank.copse else (state >= 2)
				if visible_here: selected.append(chunks[i])
			chunks = selected
		count += mm.visible_instance_count
		rows.append([node, chunks, bank.sources[mm.mesh]])
	_upload_cards(group, bank, rows, count, reach)

func _upload_cards(group: Dictionary, bank: CARD_SPECIES.Bank, rows: Array, count: int, reach: float) -> void:
	if rows.size() < 2: return
	var first: MultiMeshInstance3D = rows[0][0]
	var slots := []
	for i in CARD_SPECIES.SLOT_COUNT: slots.append([])
	var bounds := AABB()
	var ends := PackedInt32Array()
	ends.resize(CARD_SPECIES.SLOT_COUNT)
	for row: Array in rows:
		var node: MultiMeshInstance3D = row[0]
		if node.gi_mode != first.gi_mode: return
		var mm := node.multimesh
		var box := node.global_transform * mm.custom_aabb
		bounds = box if node == first else bounds.merge(box)
		var slot: int = row[2]
		slots[slot].append([row[1], node.global_position, box.get_center()])
		ends[slot] += mm.visible_instance_count
	var input := []
	for i in slots.size():
		input.append_array(slots[i])
		if i > 0: ends[i] += ends[i-1]
	var data: PackedFloat32Array = native.pack_region_cards(input, count, reach)
	if data.size() != count * 16: return
	var packed := MultiMesh.new()
	packed.transform_format = MultiMesh.TRANSFORM_3D
	packed.use_custom_data = true
	packed.mesh = bank.mesh
	packed.instance_count = count
	packed.buffer = data
	packed.custom_aabb = bounds.grow(.02)
	var joined := MultiMeshInstance3D.new()
	joined.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	joined.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	joined.gi_mode = first.gi_mode
	joined.multimesh = packed
	joined.material_override = bank.material
	joined.set_instance_shader_parameter(&"forest_ends_a", Vector4(ends[0], ends[1], ends[2], ends[3]))
	joined.set_instance_shader_parameter(&"forest_ends_b", Vector2(ends[4], ends[5]))
	joined.add_to_group("landscape")
	joined.visibility_range_end = reach + bounds.size.length()*.5 + 1.
	group.draws.append(joined)
	add_child(joined)
	for row: Array in rows:
		var node: MultiMeshInstance3D = row[0]
		group.hidden.append(node)
		node.hide()
