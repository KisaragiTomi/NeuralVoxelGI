extends RefCounted
# Renderer-owned device and a pair of shared RGBA8 atlases, one per preset.
const G=preload("res://scripts/graph.gd")
const Model=preload("res://scripts/transfer_model.gd")
var rd:RenderingDevice
var shader:RID
var pipeline:RID
var linear:RID
var images:Dictionary={}
var sets:Dictionary={}
var timings:Dictionary={}
var last_frame:=-1

func init(ready:Callable) -> void:
	rd=RenderingServer.get_rendering_device()
	var source:=RDShaderSource.new()
	source.source_compute=G.src("transfer.comp")
	var spv:=rd.shader_compile_spirv_from_source(source)
	if not spv.compile_error_compute.is_empty():
		push_error(spv.compile_error_compute)
		return
	shader=rd.shader_create_from_spirv(spv)
	pipeline=rd.compute_pipeline_create(shader)
	var state:=RDSamplerState.new()
	state.min_filter=RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter=RenderingDevice.SAMPLER_FILTER_LINEAR
	state.repeat_u=RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	state.repeat_v=state.repeat_u
	state.repeat_w=state.repeat_u
	linear=rd.sampler_create(state)
	for k in [4,8]:
		var size:=Model.layer_size(k)
		var fmt:=RDTextureFormat.new()
		fmt.format=RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
		fmt.width=size.x
		fmt.height=size.y*k
		fmt.usage_bits=RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		images[k]=rd.texture_create(fmt,RDTextureView.new())
	ready.call_deferred(images.duplicate())

func uniforms(k:int,texture:RID) -> RID:
	var key:=[k,texture]
	if not sets.has(key):
		var src:=RDUniform.new()
		src.uniform_type=RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		src.binding=0
		src.add_id(linear)
		src.add_id(RenderingServer.texture_get_rd_texture(texture))
		var dest:=RDUniform.new()
		dest.uniform_type=RenderingDevice.UNIFORM_TYPE_IMAGE
		dest.binding=1
		dest.add_id(images[k])
		sets[key]=rd.uniform_set_create([src,dest],shader,0)
	return sets[key]

func update(k:int,texture:RID,v:Vector3,l:Vector3,tag:String) -> void:
	var bindings:=uniforms(k,texture)
	var size:=Model.layer_size(k)
	var pc:=PackedFloat32Array([v.x,v.y,v.z,k,l.x,l.y,l.z,0.]).to_byte_array()
	if not tag.is_empty():
		poll()
		rd.capture_timestamp("slabs/"+tag)
	var cl:=rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl,pipeline)
	rd.compute_list_bind_uniform_set(cl,bindings,0)
	rd.compute_list_set_push_constant(cl,pc,32)
	rd.compute_list_dispatch(cl,ceili(size.x/8.),ceili(size.y/8.),k)
	rd.compute_list_end()
	if not tag.is_empty(): rd.capture_timestamp("slabs_end")

func poll() -> void:
	var frame:=rd.get_captured_timestamps_frame()
	if frame==last_frame: return
	last_frame=frame
	var label:=""
	var t:=0
	for i in range(rd.get_captured_timestamps_count()):
		var marker:=rd.get_captured_timestamp_name(i)
		if marker.begins_with("slabs/"):
			label=marker.trim_prefix("slabs/")
			t=rd.get_captured_timestamp_gpu_time(i)
		elif marker=="slabs_end" and t>0 and label!="":
			var dt:=rd.get_captured_timestamp_gpu_time(i)-t
			if not timings.has(label): timings[label]=[]
			if dt>0: timings[label].append(float(dt)*1.e-6)
			label=""

func collect(done:Callable) -> void:
	done.call_deferred(timings.duplicate(true))

func release() -> void:
	if rd==null: return
	for u in sets.values():
		if rd.uniform_set_is_valid(u): rd.free_rid(u)
	for rid in [pipeline,shader,linear]+images.values():
		if rid.is_valid(): rd.free_rid(rid)
