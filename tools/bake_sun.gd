extends SceneTree
const G=preload("res://scripts/graph.gd")
func _initialize() -> void:
	var batch=ClassDB.instantiate("RDGBatch")
	if batch==null:
		quit(1)
		return
	var ok:=run(batch)
	batch.release()
	quit(0 if ok else 1)

func run(batch) -> bool:
	var m:=G.load_meta()
	var n:=int(m.faces)
	var suns:=G.read_file("suns").to_float32_array()
	# The first 72 entries preserve the full train/test index contract of the diffuse model.
	# All supplemental azimuths are offset from BOTH sets.
	for j in range(9):
		var e:=deg_to_rad(18.+7.*j)
		for k in range(48):
			var az:=deg_to_rad(3.75+7.5*k)
			suns.append_array(PackedFloat32Array([sin(az)*cos(e),sin(e),cos(az)*cos(e),0.]))
	var count:=suns.size()/4
	var stream:=FileAccess.open(G.PATH+"direct_suns.bin",FileAccess.WRITE)
	stream.store_buffer(suns.to_byte_array())
	stream.close()
	var shader:=G.header(m)+G.src("faces.inc")+G.src("common.inc")+G.src("sun_targets.comp")
	var compiled:Dictionary=batch.compile_kernel("DirectTargets",shader)
	if compiled.has("error"):
		push_error(str(compiled))
		return false
	var inputs:=[G.input("faces"),G.input("solid"),G.input("direct_suns"),G.buf("Irradiance",count*n*4)]
	var result:Dictionary=batch.execute(inputs,[G.dispatch("DirectTargets",[0,1,2],[3],n,count)],PackedInt32Array([3]))
	if result.has("error"):
		push_error(str(result))
		return false
	stream=FileAccess.open(G.PATH+"direct_reference.bin",FileAccess.WRITE)
	stream.store_buffer(result.data[0])
	stream.close()
	result.erase("data")
	print("DIRECT ",count," x ",n," ",result)
	return true
