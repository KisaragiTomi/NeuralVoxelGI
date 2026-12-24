extends RefCounted

# Faces are sorted by Z, Y, X, normal ID. Store a base face and the six-bit
# exposed side mask in one exact R32F integer. The reflected ray can recover
# the side's atlas offset using the number of lower-index sides present.
static func bind_scene(mat:ShaderMaterial,faces:PackedFloat32Array,m:Dictionary) -> void:
	var dims:=Vector3i(m.size[0],m.size[1],m.size[2])
	var cell:=PackedFloat32Array()
	cell.resize(dims.x*dims.y*dims.z)
	var rows:=ceili(m.faces/256.)
	var color:=Image.create_empty(256,rows,false,Image.FORMAT_RGBA8)
	assert(int(m.faces)<262144)
	for j in range(int(m.faces)):
		var i:=j*8
		var p:=int(faces[i])+dims.x*(int(faces[i+1])+dims.y*int(faces[i+2]))
		if cell[p]==0: cell[p]=j*64
		cell[p]+=1<<int(faces[i+7])
		color.set_pixel(j%256,j/256,Color(faces[i+4],faces[i+5],faces[i+6]))
	var vox:=Image.create_from_data(dims.x,dims.y*dims.z,false,Image.FORMAT_RF,cell.to_byte_array())
	mat.set_shader_parameter("voxel_map",ImageTexture.create_from_image(vox))
	mat.set_shader_parameter("material_map",ImageTexture.create_from_image(color))
	mat.set_shader_parameter("dims",dims)
