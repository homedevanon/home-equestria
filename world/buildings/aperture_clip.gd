extends RefCounted
## Clip convex geometry, retaining the source normals and UVs.
static func divide(poly: Array, normal: Vector3, distance: float) -> Array:
	var inside: Array=[];var outside: Array=[]
	for i in poly.size():
		var a: Dictionary=poly[i];var b: Dictionary=poly[(i+1)%poly.size()]
		var da:float=normal.dot(a.p)-distance;var db:float=normal.dot(b.p)-distance
		(inside if da>=0 else outside).append(a)
		if (da>=0)!=(db>=0):
			var t:=da/(da-db)
			var v:={"p":a.p.lerp(b.p,t),"n":a.n.lerp(b.n,t).normalized(),"uv":a.uv.lerp(b.uv,t)}
			inside.append(v);outside.append(v)
	return [inside,outside]

static func outside_volume(poly:Array,planes:Array) -> bool:
	for plane:Array in planes:
		var outside:=true
		for vertex:Dictionary in poly:
			if Vector3(plane[0]).dot(vertex.p)>=float(plane[1]):outside=false;break
		if outside:return true
	return false

static func emit(st: SurfaceTool, poly: Array, offset: Vector3=Vector3.ZERO) -> int:
	for i in range(1,poly.size()-1):
		for v: Dictionary in [poly[0],poly[i],poly[i+1]]:
			st.set_normal(v.n);st.set_uv(v.uv);st.add_vertex(v.p-offset)
	return maxi(0,poly.size()-2)
