extends RefCounted
const N := [Vector3.RIGHT,Vector3.LEFT,Vector3.UP,Vector3.DOWN,Vector3.BACK,Vector3.FORWARD]

static func build(faces: PackedFloat32Array) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var size := faces.size()/8
	vertices.resize(size*4)
	uv.resize(size*4)
	colors.resize(size*4)
	normals.resize(size*4)
	indices.resize(size*6)
	for i in range(size):
		var p := i*8
		var n: Vector3 = N[int(faces[p+7])]
		var center := Vector3(faces[p],faces[p+1],faces[p+2])+Vector3.ONE*.5+n*.5
		var a := (Vector3.UP if n.y == 0 else Vector3.BACK)*.5
		var b := a.cross(n)
		var v := i*4
		vertices[v]=center-a-b
		vertices[v+1]=center+a-b
		vertices[v+2]=center+a+b
		vertices[v+3]=center-a+b
		var c := Color(faces[p+4],faces[p+5],faces[p+6])
		for j in range(4):
			uv[v+j] = Vector2(i,faces[p+3])
			colors[v+j] = c
			normals[v+j] = n
		var f := i*6
		indices[f]=v
		indices[f+1]=v+1
		indices[f+2]=v+2
		indices[f+3]=v
		indices[f+4]=v+2
		indices[f+5]=v+3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_TEX_UV]=uv
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh
