extends "res://scripts/volume_device.gd"
const Model=preload("res://scripts/transfer_model.gd")
const MODES:=["off","march24","net4","net8","mix4","mix8","low48","ref128","stable","oracle"]
const LAYERS:=[0,0,4,8,4,8,1,0,1,0]
const RES:=[Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160),Vector2i(960,540)]
const FAR_GRID:=Vector2i(640,540)
const GRID:=Vector2i(640,360)
var slabs:Dictionary={}
var nets:Dictionary={}
var field:RID
var weather:RID
var linear:RID
var tile:RID
var repeat3:RID
var prev_density:=PackedByteArray()
var prev_atlas:=PackedByteArray()
var prev_k:=-1
var key_index:=-9999
var key_water:=-1.
var key_row:=0
var was_streaming:=false


func compile(id:String,body:String) -> void:
	var group:="#define ROW_GROUP\n" if id=="stable_slabs" else ""
	compile_source(id,"#version 450\n"+group+G.src("sky_common.inc")+body)

# Stable subpixel positions allow the eight planes to capture different parts
# of a feature. Sampling in the final pass inverts each plane's displacement.
func header(k:int) -> String:
	var s:="#define LAYERS %d\n"%k
	if k==0: return s
	var offsets:Array[String]=[]
	for i in range(k):
		var x:=float(i+.5)/k-.5
		var y:=float((i*3)%k+.5)/k-.5
		offsets.append("vec2(%.7f,%.7f)"%[x,y])
	return s+"const vec2 offsets[LAYERS]=vec2[]("+",".join(offsets)+");\n"

func build_draw(index:int) -> void:
	var k:int=LAYERS[index]
	var code:=header(k)
	var expr:=""
	if index in [1,7,9]:
		code+=G.src("sky_volume.inc")
		expr="value=integrate(ray,768.,.0001);" if index==9 else "value=march(ray,%d);"%[24 if index==1 else 128]
	elif index==6 or index==8:
		if index==8: code+="#define FILTER_SKY\n"
		expr="value=fetch_layer(uv,0);"
	elif k>1:
		var model:=Model.new()
		if not model.load_data(k):
			push_error("Missing shared weights")
			failed=true
			return
		if index in [2,3]:
			nets[k]=own(rd.storage_buffer_create(model.weights.size(),model.weights))
			code+="layout(set=0,binding=3,std430) readonly buffer Net {vec4 coeff[];};\n"+model.decoder()
		else:
			code+=model.composite()
		var args:Array[String]=[]
		for i in range(k): args.append("fetch_layer(uv,%d)"%i)
		expr="value=decode_ray(-ray,sun,"+",".join(args)+");"
	compile(MODES[index],code+G.src("sky_draw.comp").replace("RAY_EXPRESSION",expr))

func init(bench:bool,done:Callable) -> void:
	rd=RenderingServer.get_rendering_device()
	linear=sampler(false,false)
	tile=sampler(true,false)
	repeat3=sampler(true,true)
	var n:=G.read_file("sky_noise")
	var w:=G.read_file("sky_weather")
	if n.size()!=128*128*128*4 or w.size()!=512*512*4:
		push_error("Missing sky noise tables")
		done.call_deferred({})
		return
	var noise:=texture(128,128,128,RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM,n)
	var map:=Image.create_from_data(512,512,false,Image.FORMAT_RGBA8,w)
	map.generate_mipmaps()
	weather=texture(512,512,1,RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM,map.get_data(),false,1+map.get_mipmap_count())
	field=texture(512,512,48,RenderingDevice.DATA_FORMAT_R8_UNORM)
	compile("density",G.src("sky_density.comp"))
	bind_set("density","density",[[tile,weather],[repeat3,noise],field])
	compile("blend",G.src("sky_blend.comp"))
	var volumes:Array[RID]=[]
	for i in range(3):
		volumes.append(texture(512,512,48,RenderingDevice.DATA_FORMAT_R8_UNORM))
		bind_set("volume"+str(i),"density",[[tile,weather],[repeat3,noise],volumes[i]])
	for i in range(3):
		bind_set("blend"+str(i),"blend",[volumes[i],volumes[(i+1)%3],field])
	for k in [1,4,8]:
		var id:="slabs"+str(k)
		slabs[k]=texture(GRID.x,GRID.y*k,1,RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
		compile(id,header(k)+G.src("sky_volume.inc")+G.src("sky_slabs.comp"))
		bind_set(id,id,[[tile,field],slabs[k]])
	slabs[-8]=texture(FAR_GRID.x,FAR_GRID.y,1,RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	compile("stable_slabs","#define STABLE\n"+header(1)+G.src("sky_volume.inc")+G.src("sky_slabs.comp"))
	bind_set("stable_slabs","stable_slabs",[[tile,field],slabs[-8]])
	var count:=MODES.size() if bench else MODES.size()-1
	for i in range(count): build_draw(i)
	for r in range(RES.size() if bench else 1):
		outputs[r]=texture(RES[r].x,RES[r].y,1,RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,PackedByteArray(),true)
		for i in range(count):
			var id:String=MODES[i]
			var k:int=LAYERS[i]
			bind_set(id+str(r),id,[[tile,field] if i in [1,7,9] else null,[tile,weather],
				[linear,slabs[-8 if i==8 else k]] if k>0 else null,nets[k] if i in [2,3] else null,outputs[r]])
	done.call_deferred({} if failed else outputs.duplicate())

func dispatch(id:String,bindings:String,pc:PackedByteArray,size:Vector2i,depth:=1) -> void:
	var cl:=rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl,pipelines[id])
	rd.compute_list_bind_uniform_set(cl,sets[bindings],0)
	rd.compute_list_set_push_constant(cl,pc,pc.size())
	if id=="stable_slabs": rd.compute_list_dispatch(cl,(size.x+31)/32,(size.y+1)/2,depth)
	else: rd.compute_list_dispatch(cl,(size.x+7)/8,(size.y+7)/8,depth)
	rd.compute_list_end()

func generate(pc:PackedByteArray,id:int,start:int,end:int) -> void:
	if end<=start: return
	var row:=pc.duplicate()
	row.encode_float(0,start)
	var bindings:="density"
	if id>=0:
		row.encode_float(12,id*.125)
		bindings="volume"+str(id%3)
	dispatch("density",bindings,row,Vector2i(512,512),end-start)

func stream(pc:PackedByteArray) -> void:
	var tick:=pc.decode_float(12)*8.
	var k:=floori(tick)
	var water:=pc.decode_float(60)
	if k!=key_index+1 and k!=key_index or key_water!=water:
		generate(pc,k,0,48)
		generate(pc,k+1,0,48)
		key_row=0
	elif k==key_index+1:
		# Complete the pending volume before promoting it to a read endpoint.
		generate(pc,k+1,key_row,48)
		key_row=0
	key_index=k
	key_water=water
	var target:=ceili((tick-k)*48.)
	generate(pc,k+2,key_row,target)
	key_row=maxi(key_row,target)
	dispatch("blend","blend"+str(k%3),pc,Vector2i(512,512),48)

func render(index:int,res:int,pc:PackedByteArray,tag:String,streaming:bool) -> void:
	poll()
	var k:int=LAYERS[index]
	var id:String=MODES[index]
	# Density depends on time and weather, the projected atlas on the full view.
	var key:=pc.slice(12,16)
	key.append_array(pc.slice(60,64))
	var density_dirty:=index!=0 and (key!=prev_density or streaming!=was_streaming)
	var atlas_key:=-8 if index==8 else k
	var atlas_dirty:=k>0 and (atlas_key!=prev_k or pc!=prev_atlas or density_dirty)
	if tag!="": rd.capture_timestamp("sea/"+tag)
	if density_dirty:
		if streaming: stream(pc)
		else: generate(pc,-1,0,48)
		was_streaming=streaming
		prev_density=key
		prev_k=-1
	if tag!="": rd.capture_timestamp("sea_density")
	if atlas_dirty:
		var pass_id:="stable_slabs" if index==8 else "slabs"+str(k)
		dispatch(pass_id,pass_id,pc,FAR_GRID if index==8 else GRID,k)
		prev_atlas=pc
		prev_k=atlas_key
	if tag!="": rd.capture_timestamp("sea_atlas")
	dispatch(id,id+str(res),pc,RES[res])
	if tag!="": rd.capture_timestamp("sea_end")

func poll() -> void:
	var f:=rd.get_captured_timestamps_frame()
	if f==frame: return
	frame=f
	var tag:=""
	var t:Array[int]=[]
	for j in range(rd.get_captured_timestamps_count()):
		var label:=rd.get_captured_timestamp_name(j)
		if label.begins_with("sea/"):
			tag=label.substr(4)
			t=[rd.get_captured_timestamp_gpu_time(j)]
		elif tag!="" and label in ["sea_density","sea_atlas","sea_end"]:
			t.append(rd.get_captured_timestamp_gpu_time(j))
			if label=="sea_end" and t.size()==4 and t[3]>t[0]:
				if not timings.has(tag): timings[tag]=[]
				timings[tag].append([(t[3]-t[0])*1.e-6,(t[1]-t[0])*1.e-6,(t[2]-t[1])*1.e-6,(t[3]-t[2])*1.e-6])
				tag=""
