extends RefCounted
const G=preload("res://scripts/graph.gd")
const Model=preload("res://scripts/transfer_model.gd")
signal captured(data:PackedByteArray)

func run(app) -> void:
	var output:=FileAccess.open("res://logs/transfer_rays.bin",FileAccess.WRITE)
	for shape in range(3):
		app.clouds.set_shape(shape)
		for pose in [[.46,.53,61],[1.44,1.14,70],[-1.1,.16,63]]:
			app.yaw=pose[0]
			app.pitch=pose[1]
			app.reframe()
			app.switch_light(pose[2])
			for k in [4,8]:
				app.clouds.set_shared(k)
				for j in range(5): await RenderingServer.frame_post_draw
				var tex:RID=app.clouds.volumes[shape].get_rid()
				var v:Vector3=app.clouds.mat.get_shader_parameter("to_camera")
				RenderingServer.call_on_render_thread(probe.bind(app.clouds.cache,k,tex,v,app.light_dir()))
				var data:PackedByteArray=await captured
				if data.size()!=256*192*64:
					app.get_tree().quit(1)
					return
				output.store_buffer(data)
		print("Checked both GPU decoders on shape ",shape)
	output.close()
	app.get_tree().quit(0)

func probe(cache,k:int,density:RID,v:Vector3,l:Vector3) -> void:
	var rd:RenderingDevice=cache.rd
	var m:=Model.new()
	if not m.load_data(k):
		captured.emit.call_deferred(PackedByteArray())
		return
	var src:=RDShaderSource.new()
	src.source_compute=G.src("transfer_probe.comp")+m.sampler_code()+m.decoder()+m.composite().replace("decode_ray","mix_ray")+"""
void main(){
	uvec2 pixel=gl_GlobalInvocationID.xy;
	uint index=4u*(pixel.x+256u*pixel.y);
	vec2 mid=(vec2(pixel)+.5)/vec2(256.,192.);
	vec2 slope=to_camera.xz/to_camera.y*vec2(24./144.,24./108.);
	rays[index]=trace_ray(mid,slope,128);
	rays[index+1u]=trace_ray(mid,slope,24);
	rays[index+2u]=decode_ray(to_camera,sun_dir,%s);
	rays[index+3u]=mix_ray(to_camera,sun_dir,%s);
}
"""%[m.sample_args(),m.sample_args()]
	var spv:=rd.shader_compile_spirv_from_source(src)
	if not spv.compile_error_compute.is_empty():
		push_error(spv.compile_error_compute)
		captured.emit.call_deferred(PackedByteArray())
		return
	var shader:=rd.shader_create_from_spirv(spv)
	var pipeline:=rd.compute_pipeline_create(shader)
	var net:=rd.storage_buffer_create(m.weights.size(),m.weights)
	var buffer:=rd.storage_buffer_create(256*192*64)
	var uniforms:Array[RDUniform]=[]
	for rid in [RenderingServer.texture_get_rd_texture(density),cache.images[k],net,buffer]:
		var u:=RDUniform.new()
		u.binding=uniforms.size()
		u.uniform_type=RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		if u.binding<2:
			u.uniform_type=RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			u.add_id(cache.linear)
		u.add_id(rid)
		uniforms.append(u)
	var bindings:=rd.uniform_set_create(uniforms,shader,0)
	var cl:=rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl,pipeline)
	rd.compute_list_bind_uniform_set(cl,bindings,0)
	rd.compute_list_set_push_constant(cl,PackedFloat32Array([v.x,v.y,v.z,0.,l.x,l.y,l.z,0.]).to_byte_array(),32)
	rd.compute_list_dispatch(cl,32,24,1)
	rd.compute_list_end()
	var data:=rd.buffer_get_data(buffer)
	for rid in [bindings,pipeline,shader,net,buffer]: rd.free_rid(rid)
	captured.emit.call_deferred(data)
