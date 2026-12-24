extends RefCounted
# Resources are created and destroyed on the renderer's RD thread.
const G=preload("res://scripts/graph.gd")
var rd:RenderingDevice
var owned:Array[RID]=[]
var sets:Dictionary={}
var shaders:Dictionary={}
var pipelines:Dictionary={}
var outputs:Dictionary={}
var failed:=false
var frame:=-1
var timings:Dictionary={}

func own(id:RID) -> RID:
	if not id.is_valid():
		failed=true
		push_error("Sky resource creation failed")
	else: owned.append(id)
	return id

func sampler(xy:bool,z:bool) -> RID:
	var s:=RDSamplerState.new()
	s.min_filter=RenderingDevice.SAMPLER_FILTER_LINEAR
	s.mag_filter=s.min_filter
	s.mip_filter=RenderingDevice.SAMPLER_FILTER_LINEAR
	s.max_lod=9.
	s.repeat_u=RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT if xy else RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	s.repeat_v=s.repeat_u
	s.repeat_w=RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT if z else RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	return own(rd.sampler_create(s))

func texture(w:int,h:int,d:int,format_id:int,source:PackedByteArray=PackedByteArray(),readback:=false,levels:=1,clearable:=false) -> RID:
	var fmt:=RDTextureFormat.new()
	fmt.format=format_id
	fmt.width=w
	fmt.height=h
	fmt.depth=d
	fmt.mipmaps=levels
	if d>1: fmt.texture_type=RenderingDevice.TEXTURE_TYPE_3D
	fmt.usage_bits=RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	if source.is_empty(): fmt.usage_bits|=RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	if readback: fmt.usage_bits|=RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	if clearable: fmt.usage_bits|=RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var data:Array[PackedByteArray]=[]
	if not source.is_empty(): data.append(source)
	return own(rd.texture_create(fmt,RDTextureView.new(),data))


func compile_source(id:String,glsl:String) -> void:
	var src:=RDShaderSource.new()
	src.source_compute=glsl
	var spv:=rd.shader_compile_spirv_from_source(src)
	if not spv.compile_error_compute.is_empty():
		push_error(id+" "+spv.compile_error_compute)
		failed=true
		return
	shaders[id]=own(rd.shader_create_from_spirv(spv))
	pipelines[id]=own(rd.compute_pipeline_create(shaders[id]))


func bind_set(key:String,program:String,args:Array,buffer_binding:=3) -> void:
	if failed: return
	var all:Array[RDUniform]=[]
	for i in range(args.size()):
		if args[i]==null: continue
		var u:=RDUniform.new()
		u.binding=i
		if args[i] is Array:
			u.uniform_type=RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			u.add_id(args[i][0])
			u.add_id(args[i][1])
		else:
			u.uniform_type=RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER if i==buffer_binding else RenderingDevice.UNIFORM_TYPE_IMAGE
			u.add_id(args[i])
		all.append(u)
	sets[key]=own(rd.uniform_set_create(all,shaders[program],0))


func collect(cb:Callable,clear:bool) -> void:
	cb.call_deferred(timings.duplicate(true))
	if clear: timings.clear()

func read(res:int,done:Callable) -> void:
	done.call_deferred(rd.texture_get_data(outputs[res],0))

func release() -> void:
	owned.reverse()
	for rid in owned: rd.free_rid(rid)
	owned.clear()
