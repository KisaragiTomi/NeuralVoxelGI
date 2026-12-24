extends SceneTree
const G = preload("res://scripts/graph.gd")

func _initialize() -> void:
	if not ClassDB.class_exists("RDGBatch"):
		push_error("RDGBatch unavailable. Use the custom Godot RDG engine.")
		quit(1)
		return
	var batch = ClassDB.instantiate("RDGBatch")
	var ok := run(batch)
	batch.release()
	quit(0 if ok else 1)

func run(batch) -> bool:
	var m := G.load_meta()
	var n := int(m.faces)
	var d := int(m.directions)
	var size := n*d*16
	var common := G.header(m)+G.src("faces.inc")+G.src("common.inc")
	var face_decl := G.header(m)+G.src("faces.inc")
	var gather := G.src("bounce.comp")
	var kernels := {"Trace":common+G.src("links.comp"),"Sun":common+G.src("source.comp"),
		"First":face_decl+gather,"Second":face_decl+"#define FINAL 1\n"+gather}
	var device := ""
	for key in kernels:
		var r: Dictionary = batch.compile_kernel(key,kernels[key])
		if r.has("error"):
			push_error(str(r))
			return false
		device = str(r.get("device","Vulkan"))
	var buffers := [G.input("faces"),G.input("solid"),G.input("suns"),G.input("face_index"),
		G.buf("Links",n*int(m.rays)*4),G.buf("Sky",n*16),G.buf("Source",size),
		G.buf("Bounce1",size),G.buf("GI",size)]
	var passes := [G.dispatch("Trace",[0,1,2,3],[4,5],n,1),
		G.dispatch("Sun",[0,1,2,5],[6],n,d),G.dispatch("First",[0,4,6],[7],n,d),
		G.dispatch("Second",[0,4,7,5],[8],n,d)]
	var r: Dictionary = batch.execute(buffers,passes,PackedInt32Array([8]))
	if r.has("error"):
		push_error(str(r))
		return false
	var out := FileAccess.open(G.PATH+"reference.bin",FileAccess.WRITE)
	out.store_buffer(r.data[0])
	out.close()
	r.erase("data")
	r["device"]=device
	print("RDG BAKE ",r)
	var stats := FileAccess.open(G.PATH+"bake.json",FileAccess.WRITE)
	stats.store_string(JSON.stringify(r,"  "))
	return true
