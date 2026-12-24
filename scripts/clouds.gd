extends MeshInstance3D
const G=preload("res://scripts/graph.gd")
const STEPS:=[0,12,24,48]
var mat:=ShaderMaterial.new()
var level:=0
var network:=0
var models:Array[ShaderMaterial]=[]
var reports:Array[Dictionary]=[]
const TransferModel=preload("res://scripts/transfer_model.gd")
const SHAPES:=["clouds","clouds_bands","clouds_ring"]
const TITLES:=["庭院","条带","云环","外部"]
var shape:=0
var taps:=0
var analytic:=false
var last_analytic:=false
var last_taps:=8
var volumes:Dictionary={}
var cache:=preload("res://scripts/transfer_cache.gd").new()
var requested:=false
var maps:Dictionary={}
var shared:Dictionary={}
var stats_by_taps:Dictionary={}
var cache_tag:=""
var cached:Array=[]

func cloud_stats() -> Array:
	if taps!=0 and stats_by_taps.has(taps):
		var dims:=TransferModel.layer_size(taps)
		if analytic:
			return [["分层纹理读取 / 像素","%d"%taps],
				["当前特征图","%.2f MiB"%(dims.x*dims.y*taps*4./1048576.)],
				["合成子层数","%d"%(taps*2)],["共享权重","0 KiB"]]
		var row:Dictionary=stats_by_taps[taps]
		var error:="未评估"
		if shape<3:
			var test:Dictionary=row.tests[["original","bands","ring"][shape]]
			error="%.5f"%test.net.rgb
		return [["分层纹理读取 / 像素","%d"%taps],
			["当前特征图","%.2f MiB"%(dims.x*dims.y*taps*4./1048576.)],
			["共享权重","%.2f KiB"%(row.weight_bytes/1024.)],
			["射线 RGB MAE",error]]
	if network==0: return []
	if reports.is_empty():
		for variant in ["compact","fine"]:
			var path:String=G.PATH+"ray_"+variant+".json"
			reports.append(JSON.parse_string(FileAccess.get_file_as_string(path)))
	var stats:=reports[network-1]
	return [["特征图读取 / 像素","%d"%stats.config[0]],
		["特征图与权重","%.2f MiB"%((stats.atlas_bytes+stats.weight_bytes)/1048576.)],
		["测试透射率 MAE","%.5f"%stats.random.transmittance.mae],
		["测试预乘 RGB MAE","%.5f"%stats.random.premul.mae]]

const NAMES:=["步进","轻量","精细"]
func set_direction(key:String,value:Vector3) -> void:
	mat.set_shader_parameter(key,value)
	for m in models: m.set_shader_parameter(key,value)
	for m in shared.values(): m.set_shader_parameter(key,value)

func set_network(id:int) -> void:
	taps=0
	analytic=false
	if id!=0: set_shape(0)
	if id!=0 and models.is_empty():
		for key in ["compact","fine"]:
			var model:=preload("res://scripts/ray_model.gd").new()
			if not model.load_data(key):
				models.clear()
				push_error("Run -TrainCloud to generate neural cloud data")
				return
			var m:=model.material()
			for param in ["to_camera","sun_dir"]: m.set_shader_parameter(param,mat.get_shader_parameter(param))
			models.append(m)
	network=id
	material_override=mat if id==0 else models[id-1]

func set_shape(index:int) -> void:
	if network!=0 and index!=0: set_network(0)
	shape=index
	if volumes.has(index):
		mat.set_shader_parameter("density_tex",volumes[index])
		return
	upload(index,G.read_file(SHAPES[index]))
	mat.set_shader_parameter("density_tex",volumes[index])

func load_external(path:String) -> bool:
	var file:=FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()!=256*48*192: return false
	var data:=file.get_buffer(256*48*192)
	if data.size()!=256*48*192: return false
	# Clamp-to-edge must sample empty space beyond the volume. Clear only
	# the in-memory copy of its outer shell, never write to the input file.
	for z in range(192):
		for y in range(48):
			var base:=(48*z+y)*256
			if z==0 or z==191 or y==0 or y==47:
				for x in range(256): data[base+x]=0
			else:
				data[base]=0
				data[base+255]=0
	upload(3,data)
	cached.clear()
	set_shape(3)
	return true

func upload(index:int,data:PackedByteArray) -> void:
	assert(data.size()==256*48*192)
	var layers:Array[Image]=[]
	for z in range(192):
		layers.append(Image.create_from_data(256,48,false,Image.FORMAT_R8,data.slice(12288*z,12288*(z+1))))
	if volumes.has(index):
		volumes[index].update(layers)
		return
	var tex:=ImageTexture3D.new()
	var result:=tex.create(Image.FORMAT_R8,256,48,192,false,layers)
	if result!=OK: push_error("Unable to create cloud texture")
	volumes[index]=tex

func init() -> void:
	set_shape(0)
	RenderingServer.frame_pre_draw.connect(refresh_cache)
	var box:=BoxMesh.new()
	box.size=Vector3(144,24,108)
	mesh=box
	position=Vector3(44,55,35)
	mat.shader=preload("res://scripts/clouds.gdshader")
	material_override=mat
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_level(0)

func set_level(index:int) -> void:
	level=index
	visible=index!=0
	if visible: mat.set_shader_parameter("steps",STEPS[index])

func set_shared(k:int,use_math:=false) -> void:
	assert(k in [0,4,8])
	network=0
	taps=k
	analytic=k!=0 and use_math
	if k!=0:
		last_taps=k
		last_analytic=analytic
		if not requested:
			requested=true
			RenderingServer.call_on_render_thread(cache.init.bind(cache_ready))
	material_override=shared.get(-k if analytic else k,mat)

func cache_ready(images:Dictionary) -> void:
	if not is_inside_tree(): return
	for k in [4,8]:
		var tex:=Texture2DRD.new()
		tex.texture_rd_rid=images[k]
		maps[k]=tex
		var model:=TransferModel.new()
		if not model.load_data(k):
			push_error("Missing transfer model. Run -TrainTransfer")
			return
		stats_by_taps[k]=model.metadata
		for mode in [false,true]:
			var m:=model.material(tex,mode)
			for key in ["to_camera","sun_dir"]: m.set_shader_parameter(key,mat.get_shader_parameter(key))
			shared[-k if mode else k]=m
	if taps>0: material_override=shared[-taps if analytic else taps]
	get_parent().hud.queue_redraw()

func refresh_cache() -> void:
	if taps==0 or not visible or not shared.has(taps): return
	var v:Vector3=mat.get_shader_parameter("to_camera")
	var l:Vector3=mat.get_shader_parameter("sun_dir")
	var key:=[shape,taps,v,l]
	if key==cached: return
	cached=key
	RenderingServer.call_on_render_thread(cache.update.bind(taps,volumes[shape].get_rid(),v,l,cache_tag))

func _exit_tree() -> void:
	RenderingServer.frame_pre_draw.disconnect(refresh_cache)
	for tex in maps.values(): tex.texture_rd_rid=RID()
	if requested: RenderingServer.call_on_render_thread(cache.release)
