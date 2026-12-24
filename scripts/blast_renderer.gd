extends "res://scripts/volume_device.gd"
const OUTPUT:=[Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160)]
const TRACE:=[Vector2i(960,540),Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1706,960),Vector2i(2560,1440)]
const QUALITY:=[128,208,288,208,208]
const DISPLAY:=[0,0,0,1,2]
const VOLUME:=Vector3i(224,192,224)
var last_time:=-100.
var bloom_sizes:Dictionary={}

func setup_volume(header:String,linear:RID,wrap:RID,noise:RID) -> RID:
	for id in ["field","light"]:
		compile_source(id,header+G.src("blast_"+id+".comp"))
	var field:=texture(VOLUME.x,VOLUME.y,VOLUME.z,RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM)
	var lit:=texture(VOLUME.x,VOLUME.y,VOLUME.z,RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	bind_set("field","field",[[wrap,noise],field])
	bind_set("light","light",[[linear,field],lit])
	return lit

func shader_defines() -> String:
	return ""

func trace_inputs(linear:RID,lit:RID,wrap:RID,noise:RID,hdr:RID,sky:RID) -> Array:
	return [[linear,lit],[wrap,noise],hdr,[wrap,sky]]

func setup(bench:bool,callback:Callable) -> void:
	rd=RenderingServer.get_rendering_device()
	var linear:=sampler(false,false)
	var wrap:=sampler(true,true)
	var levels:=G.read_file("sky_noise")
	var mips:=G.read_file("blast_mips")
	if levels.size()!=128*128*128*4 or mips.size()!=1198372:
		push_error("Blast noise levels missing. Regenerate with tools/sky_noise.py and tools/blast_noise.py.")
		callback.call_deferred({})
		return
	levels.append_array(mips)
	var noise:=texture(128,128,128,RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM,levels,false,8)
	var map:=Image.create_from_data(512,512,false,Image.FORMAT_RGBA8,G.read_file("sky_weather"))
	map.generate_mipmaps()
	var sky:=texture(512,512,1,RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM,map.get_data(),false,1+map.get_mipmap_count())
	var header:="#version 450\n"+shader_defines()+G.src("blast_common.inc")
	for id in ["trace","blur","finish"]:
		compile_source(id,header+G.src("blast_"+id+".comp"))
	compile_source("bright",header+"#define HIGHLIGHTS\n"+G.src("blast_blur.comp"))
	var f16:=RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	var lit:=setup_volume(header,linear,wrap,noise)
	for i in range(3 if bench else 1):
		outputs[i]=texture(OUTPUT[i].x,OUTPUT[i].y,1,f16,PackedByteArray(),true)
	for i in range(TRACE.size() if bench else 3):
		var size:Vector2i=TRACE[i]
		var hdr:=texture(size.x,size.y,1,f16)
		bind_set("trace"+str(i),"trace",trace_inputs(linear,lit,wrap,noise,hdr,sky))
		var args:=[[linear,hdr],[wrap,sky],outputs[DISPLAY[i]]]
		var source:=hdr
		bloom_sizes[i]=[]
		for level in range(5):
			size=(size+Vector2i.ONE)/2
			bloom_sizes[i].append(size)
			var target:=texture(size.x,size.y,1,f16)
			bind_set("blur%d_%d"%[i,level],"bright" if level==0 else "blur",[[linear,source],target])
			args.append([linear,target])
			source=target
		bind_set("finish"+str(i),"finish",args)
	callback.call_deferred({} if failed else outputs.duplicate())

func dispatch(program:String,bindings:String,pc:PackedByteArray,size:Vector2i,depth:=1) -> void:
	var cl:=rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl,pipelines[program])
	rd.compute_list_bind_uniform_set(cl,sets[bindings],0)
	rd.compute_list_set_push_constant(cl,pc,pc.size())
	rd.compute_list_dispatch(cl,(size.x+7)/8,(size.y+7)/8,depth)
	rd.compute_list_end()

func render(i:int,pc:PackedByteArray,tag:String) -> void:
	poll()
	var t:=pc.decode_float(12)
	if tag!="": rd.capture_timestamp("pyro/"+tag)
	if t!=last_time:
		dispatch("field","field",pc,Vector2i(VOLUME.x,VOLUME.y),VOLUME.z)
		dispatch("light","light",pc,Vector2i(VOLUME.x,VOLUME.y),VOLUME.z)
		last_time=t
	draw_volume(i,pc,tag)

func draw_volume(i:int,pc:PackedByteArray,tag:String) -> void:
	if tag!="": rd.capture_timestamp("pyro_field")
	dispatch("trace","trace"+str(i),pc,TRACE[i])
	if tag!="": rd.capture_timestamp("pyro_integral")
	for level in range(5):
		dispatch("bright" if level==0 else "blur","blur%d_%d"%[i,level],pc,bloom_sizes[i][level])
	dispatch("finish","finish"+str(i),pc,OUTPUT[DISPLAY[i]])
	if tag!="": rd.capture_timestamp("pyro_end")

func poll() -> void:
	var f:=rd.get_captured_timestamps_frame()
	if f==frame: return
	frame=f
	var tag:=""
	var stamps:Array[int]=[]
	for j in range(rd.get_captured_timestamps_count()):
		var marker:=rd.get_captured_timestamp_name(j)
		if marker.begins_with("pyro/"):
			tag=marker.substr(5)
			stamps=[rd.get_captured_timestamp_gpu_time(j)]
		elif tag!="" and marker in ["pyro_field","pyro_integral","pyro_end"]:
			stamps.append(rd.get_captured_timestamp_gpu_time(j))
			if marker=="pyro_end" and stamps.size()==4 and stamps[3]>stamps[0]:
				if not timings.has(tag): timings[tag]=[]
				timings[tag].append([(stamps[3]-stamps[0])*1.e-6,(stamps[1]-stamps[0])*1.e-6,
					(stamps[2]-stamps[1])*1.e-6,(stamps[3]-stamps[2])*1.e-6])
				tag=""
