extends "res://scripts/blast_renderer.gd"
const SIZE:=352
const CAPACITY:=20*1024*1024
var frames:Array[RID]=[]
var staging:Array[RID]=[]
var resident:=[-1,-1]

func shader_defines() -> String:
	return "#define VDB_SEQUENCE\n"

func setup_volume(header:String,_linear:RID,wrap:RID,_noise:RID) -> RID:
	compile_source("unpack",G.src("vdb_unpack.comp"))
	compile_source("vdb_light",header+G.src("vdb_light.comp"))
	for j in range(2):
		var vol:=texture(SIZE,SIZE,SIZE,RenderingDevice.DATA_FORMAT_R8G8_UNORM,PackedByteArray(),false,1,true)
		var buf:=own(rd.storage_buffer_create(CAPACITY))
		frames.append(vol)
		staging.append(buf)
		bind_set("unpack"+str(j),"unpack",[buf,vol],0)
	var n:=SIZE/2
	var light:=texture(n,n,n,RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM)
	# Clamp the volume at its edges so light cannot wrap around to the underside.
	bind_set("vdb_light","vdb_light",[[_linear,frames[0]],[_linear,frames[1]],light])
	return light

func trace_inputs(linear:RID,lit:RID,_wrap:RID,_noise:RID,hdr:RID,sky:RID) -> Array:
	return [[linear,lit],[linear,frames[0]],hdr,[_wrap,sky],[linear,frames[1]]]

func upload(index:int,src:PackedByteArray) -> void:
	var slot:=index%2
	if resident[slot]==index: return
	var blocks:=src.decode_u32(0)
	rd.texture_clear(frames[slot],Color(0,0,0,0),0,1,0,1)
	if blocks>0:
		rd.buffer_update(staging[slot],0,src.size(),src)
		var cl:=rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(cl,pipelines.unpack)
		rd.compute_list_bind_uniform_set(cl,sets["unpack"+str(slot)],0)
		rd.compute_list_dispatch(cl,256,(blocks+255)/256,1)
		rd.compute_list_end()
	resident[slot]=index

func draw_pair(i:int,pc:PackedByteArray,tag:String,index:int,a:PackedByteArray,b:PackedByteArray) -> void:
	poll()
	var t:=pc.decode_float(12)
	if tag!="": rd.capture_timestamp("pyro/"+tag)
	if t!=last_time:
		upload(index,a)
		upload(index+1,b)
		dispatch("vdb_light","vdb_light",pc,Vector2i(SIZE/2,SIZE/2),SIZE/2)
		last_time=t
	draw_volume(i,pc,tag)
