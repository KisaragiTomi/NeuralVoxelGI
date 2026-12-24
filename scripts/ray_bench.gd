extends RefCounted
const ROOT:="res://docs/raynet/"
const OPTIONS:=["off","march24","compact","fine"]
var app
var vp:Viewport
var report:Dictionary={}
var raw:Dictionary={}
var quick:=false
func run(root) -> void:
	app=root
	vp=app.get_viewport()
	quick="--quick" in OS.get_cmdline_user_args()
	app.hud.visible=false
	app.mat.set_shader_parameter("selected",-1)
	app.set_clouds(2)
	app.clouds.set_network(1)
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(),true)
	for v in [1,2,0]:
		app.clouds.set_network(v)
		for j in range(8): await RenderingServer.frame_post_draw
	var sizes:=[Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160)]
	if quick: sizes=[Vector2i(1920,1080)]
	for size in sizes:
		DisplayServer.window_set_size(size)
		for j in range(10): await RenderingServer.frame_post_draw
		if vp.get_texture().get_image().get_size()!=size:
			push_error("Incorrect viewport size")
			app.get_tree().quit(1)
			return
		for view in ["wide","close","side","top","low"]:
			if size.x!=1920 and view not in ["wide","close"]: continue
			setup(view)
			if size.x==1920: await capture(view)
			if view in ["wide","close"]: await profile(str(size.y)+"_"+view)
	report["device"]=RenderingServer.get_video_adapter_name()
	report["info"]="Viewport GPU milliseconds. Uncapped Vulkan, 2x MSAA, no HUD, no changing camera or sun within a pose."
	var out:=FileAccess.open(ROOT+"performance.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(report,"  "))
	out.close()
	out=FileAccess.open("res://docs/raynet/frames.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(raw))
	out.close()
	if not quick:
		DisplayServer.window_set_size(Vector2i(1500,900))
		app.hud.visible=true
		setup("wide")
		app.clouds.set_network(2)
		await save("preview")
		app.handle("compare")
		if app.clouds.network!=0 or app.clouds.level!=2: push_error("Compare toggle failed")
		app.handle("network")
		if app.clouds.network!=1: push_error("Compact toggle failed")
	app.get_tree().quit(0)

func setup(view:String) -> void:
	var params:Array={
		"wide":[.46,.53,61,156.],"close":[.46,.53,61,27.],
		"side":[-1.46,.61,65,39.],"top":[1.44,1.14,70,46.],
		"low":[-1.1,.16,63,38.]}[view]
	app.detail=view!="wide"
	app.wide=true
	app.yaw=params[0]
	app.pitch=params[1]
	app.zoom=params[3]
	app.reframe()
	app.switch_light(params[2])

func select(label:String) -> void:
	app.set_clouds(0 if label=="off" else 2,false)
	app.clouds.set_network(1 if label=="compact" else (2 if label=="fine" else 0))
	if label=="ref128": app.clouds.mat.set_shader_parameter("steps",128)

func save(label:String) -> void:
	for i in range(7): await RenderingServer.frame_post_draw
	var image:=vp.get_texture().get_image()
	if image.save_png(ROOT+label+".png")!=OK: push_error("Cannot save "+label)

func capture(view:String) -> void:
	for label in OPTIONS+["ref128"]:
		select(label)
		await save(view+"_"+label)

func profile(tag:String) -> void:
	var samples:Dictionary={}
	for label in OPTIONS: samples[label]=[]
	for run_id in range(4):
		for j in range(4):
			var key:String=OPTIONS[(j+run_id)%4]
			select(key)
			for i in range(12): await RenderingServer.frame_post_draw
			for i in range(20):
				await RenderingServer.frame_post_draw
				var t:=RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
				if is_finite(t) and t>0.: samples[key].append(t)
	var summary:Dictionary={}
	for key in OPTIONS:
		var a:Array=samples[key].duplicate()
		a.sort()
		if a.size()!=80:
			push_error("Missing viewport timestamps")
			continue
		summary[key]={"samples":a.size(),"p10":a[8],"p90":a[71],"median":(a[39]+a[40])*.5}
	print(tag," ",summary)
	report[tag]=summary
	raw[tag]=samples
