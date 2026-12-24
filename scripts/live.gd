extends RefCounted
# RDGBatch owns a separate device. The live atlas must belong to the renderer's RD.
const G = preload("res://scripts/graph.gd")
const WIDTH := 256
var rd: RenderingDevice
var texture: RID
var shader: RID
var pipeline: RID
var bindings: RID
var buffers: Array[RID] = []
var num_faces: int
var on_ready: Callable

func init(m: Dictionary, callback: Callable, light: int) -> void:
	rd = RenderingServer.get_rendering_device()
	num_faces = int(m.faces)
	on_ready = callback
	var src := RDShaderSource.new()
	src.source_compute = G.header(m)+G.src("faces.inc")+G.src("common.inc")+G.src("decode.inc")+G.src("direct.inc")+G.src("live.comp")
	var spv := rd.shader_compile_spirv_from_source(src)
	if not spv.compile_error_compute.is_empty():
		push_error(spv.compile_error_compute)
		callback.call_deferred(RID())
		return
	shader = rd.shader_create_from_spirv(spv)
	pipeline = rd.compute_pipeline_create(shader)
	var fmt := RDTextureFormat.new()
	fmt.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	fmt.width = WIDTH
	fmt.height = ceili(float(num_faces)/WIDTH)
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	texture = rd.texture_create(fmt,RDTextureView.new())
	var uniforms: Array[RDUniform] = []
	for key in ["faces","solid","suns","features","weights","direct_features","direct_weights"]:
		var data := G.read_file(key)
		var rid := rd.storage_buffer_create(data.size(),data)
		buffers.append(rid)
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.binding = uniforms.size()
		u.add_id(rid)
		uniforms.append(u)
	var dest := RDUniform.new()
	dest.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	dest.binding = 7
	dest.add_id(texture)
	uniforms.append(dest)
	bindings = rd.uniform_set_create(uniforms,shader,0)
	update(light)
	callback.call_deferred(texture)

func update(light: int, sun := Vector3.ZERO, path := 0) -> void:
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl,pipeline)
	rd.compute_list_bind_uniform_set(cl,bindings,0)
	var pc:=PackedInt32Array([light,WIDTH,path,0]).to_byte_array()
	pc.append_array(PackedFloat32Array([sun.x,sun.y,sun.z,0.]).to_byte_array())
	rd.compute_list_set_push_constant(cl,pc,32)
	rd.compute_list_dispatch(cl,ceili(num_faces/64.0),1,1)
	rd.compute_list_end()

# Test-only readback of the actual render texture, never run in interactive mode.
func check_atlas(index: int, callback: Callable) -> void:
	var gold:=FileAccess.open(G.PATH+"predictions.bin",FileAccess.READ)
	if not gold:
		callback.call_deferred(INF)
		return
	gold.seek(index*num_faces*16)
	var expected:=gold.get_buffer(num_faces*16).to_float32_array()
	var sun_file:=FileAccess.open(G.PATH+"direct_predictions.bin",FileAccess.READ)
	sun_file.seek(index*num_faces*4)
	var direct:=sun_file.get_buffer(num_faces*4).to_float32_array()
	var actual:=rd.texture_get_data(texture,0).to_float32_array()
	var worst:=0.0
	if expected.size()!=num_faces*4 or actual.size()<expected.size():
		callback.call_deferred(INF)
		return
	for i in range(num_faces):
		worst=maxf(worst,absf(actual[i*4+3]-direct[i]))
		for c in range(3):
			var k:=4*i+c
			worst=maxf(worst,absf(actual[k]-expected[k]))
	callback.call_deferred(worst)

# GPU timestamps are returned several frames later. Each pair brackets repeated
# writes to the same atlas, including the device's compute barriers.
var samples:Dictionary={"0":[],"1":[],"2":[]}
var last_frame:=-1

func measure(i:int,repeat_count:int) -> void:
	var frame_id:=rd.get_captured_timestamps_frame()
	if last_frame!=frame_id:
		last_frame=frame_id
		var label:=""
		var t0:=0
		for k in range(rd.get_captured_timestamps_count()):
			var marker:=rd.get_captured_timestamp_name(k)
			if marker.begins_with("GI_start"):
				label=marker.right(1)
				t0=rd.get_captured_timestamp_gpu_time(k)
			elif marker=="GI_end" and t0>0 and label!="":
				var ns:=rd.get_captured_timestamp_gpu_time(k)-t0
				if ns>0: samples[label].append(float(ns)/(1.e6*repeat_count))
				label=""
	if i<0: return
	var path:=i%3
	rd.capture_timestamp("GI_start"+str(path))
	for j in range(repeat_count):
		update((i/3+j)%72,Vector3.ZERO,path)
	rd.capture_timestamp("GI_end")

func flush_samples(callback:Callable) -> void:
	callback.call_deferred(samples.duplicate(true))

func release() -> void:
	if rd == null:
		return
	for rid in [bindings,pipeline,shader,texture]+buffers:
		if rid.is_valid():
			rd.free_rid(rid)
	buffers.clear()
	on_ready = Callable()
