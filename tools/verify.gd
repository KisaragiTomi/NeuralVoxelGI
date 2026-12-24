extends SceneTree
const G = preload("res://scripts/graph.gd")

func _initialize() -> void:
	var batch = ClassDB.instantiate("RDGBatch")
	if batch == null:
		quit(1)
		return
	var ok := run(batch)
	batch.release()
	quit(0 if ok else 1)

func run(batch) -> bool:
	var m := G.load_meta()
	var n := int(m.faces)
	var d := int(m.directions)
	var h := G.header(m)
	var kernels := {"Decode":h+G.src("faces.inc")+G.src("common.inc")+G.src("decode.inc")+G.src("direct.inc")+G.src("verify.comp"),
		"Diff":h+"#define TOTAL %d\n#define TRAIN %d\n"%[d,m.train]+G.src("errors.comp")}
	for key in kernels:
		var r: Dictionary = batch.compile_kernel(key,kernels[key])
		if r.has("error"):
			push_error(str(r))
			return false
	var buffers := [G.input("faces"),G.input("solid"),G.input("suns"),G.input("features"),
		G.input("weights"),G.input("direct_features"),G.input("direct_weights"),G.buf("Decoded",n*d*16),
		G.input("predictions"),G.input("reference"),G.input("direct_predictions"),G.input("direct_reference"),G.buf("Stats",n*16)]
	var expected := [n*32,int(m.size[0]*m.size[1]*m.size[2])*4,d*16,int(m.voxel_count)*32,1891*4,int(m.voxel_count)*32,2993*4,n*d*16,n*d*16,n*d*16,n*d*4,n*(d+432)*4,n*16]
	for i in range(buffers.size()):
		if buffers[i].bytes != expected[i]:
			push_error("Unexpected data size at %s, use -Bake -Train."%buffers[i].name)
			return false
	var passes := [G.dispatch("Decode",[0,1,2,3,4,5,6],[7],n,d),G.dispatch("Diff",[7,8,9,10,11],[12],n,1)]
	var result: Dictionary = batch.execute(buffers,passes,PackedInt32Array([12]))
	if result.has("error"):
		push_error(str(result))
		return false
	var vals: PackedFloat32Array = result.data[0].to_float32_array()
	var worst := 0.0
	var mse := 0.0
	var sun_diff := 0.0
	var sun_sq := 0.0
	for i in range(n):
		worst = maxf(worst,vals[4*i])
		mse += vals[4*i+1]
		sun_diff = maxf(sun_diff,vals[4*i+2])
		sun_sq += vals[4*i+3]
	var count := float(n*(d-int(m.train))*3)
	var rmse := sqrt(mse/count)
	var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(G.PATH+"stats.json"))
	var direct: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(G.PATH+"direct_stats.json"))
	var sun_rmse:=sqrt(sun_sq*3./count)
	var ok: bool = sun_diff<0.0001 and absf(sun_rmse-direct.held_out.rmse)<0.00001 and sun_rmse<direct.cosine_only.rmse and worst < 0.0001 and absf(rmse-stats.held_out.rmse)<0.00001 and rmse < stats.mean_baseline.rmse
	var report := {"ok":ok, "max_pytorch_delta":worst,"max_sun_delta":sun_diff, "sun_rmse":sun_rmse,"rmse":rmse,"passes":result.passes,
		"wall_ms_with_upload_sync_readback":result.wall_ms_with_upload_sync_readback}
	var f := FileAccess.open(G.PATH+"validation.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(report,"  "))
	print("RDG VALIDATION ",report)
	return ok
