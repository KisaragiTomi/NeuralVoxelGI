extends SceneTree
const G=preload("res://scripts/graph.gd")
const Model=preload("res://scripts/ray_model.gd")
func _initialize() -> void:
	var batch=ClassDB.instantiate("RDGBatch")
	if batch==null:
		quit(1)
		return
	var out:Dictionary={}
	for key in ["compact","fine"]:
		var model:=Model.new()
		if not model.load_data(key): break
		var kernel:Dictionary=batch.compile_kernel(key,model.validation_kernel())
		if kernel.has("error"):
			push_error(str(kernel))
			break
		var buffers:=[G.input(model.name+"_atlas"),G.input(model.name+"_net"),G.input(model.name+"_probe"),G.buf("Delta",8192*16)]
		var r:Dictionary=batch.execute(buffers,[G.dispatch(key,[0,1,2],[3],8192,1)],PackedInt32Array([3]))
		if r.has("error"):
			push_error(str(r))
			break
		var values:PackedFloat32Array=r.data[0].to_float32_array()
		var worst:=0.
		for v in values:
			if not is_finite(v): worst=INF
			worst=maxf(v,worst)
		print("Cloud RDG: ",key," max delta ",worst)
		if worst>.0001: break
		out[key]=worst
	batch.release()
	var file:=FileAccess.open("res://docs/raynet/validation.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(out,"  "))
	quit(0 if out.size()==2 else 2)
