extends RefCounted
const ROOT:="res://docs/transfer/"
const BASE:=["off","march24","tap4","tap8","mix4","mix8"]
const SHAPES:=["original","bands","ring"]
var app
var vp:Viewport
var report:Dictionary={}
var raw:Dictionary={}
signal gathered(timings:Dictionary)

func run(root) -> void:
	app=root
	vp=app.get_viewport()
	app.hud.visible=false
	app.mat.set_shader_parameter("selected",-1)
	app.set_clouds(2)
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(),true)
	for label in ["tap8","tap4","mix8","mix4","fine","march24"]:
		select(label)
		for j in range(16): await RenderingServer.frame_post_draw
	if app.clouds.shared.size()!=4:
		push_error("Transfer setup failed")
		app.get_tree().quit(1)
		return
	# Compare the first frame after a direction change with a settled frame.
	setup("wide")
	select("tap4")
	for j in range(10): await RenderingServer.frame_post_draw
	app.yaw+=.36
	app.reframe()
	app.switch_light(67)
	await RenderingServer.frame_post_draw
	var first:=vp.get_texture().get_image().get_data()
	for j in range(5): await RenderingServer.frame_post_draw
	report["cache_fresh"]=first==vp.get_texture().get_image().get_data()
	print("First frame after rotation matches settled frame: ",report.cache_fresh)
	for size in [Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160)]:
		DisplayServer.window_set_size(size)
		for j in range(10): await RenderingServer.frame_post_draw
		if vp.get_texture().get_image().get_size()!=size:
			push_error("Incorrect viewport size")
			app.get_tree().quit(1)
			return
		for shape in range(3):
			if shape!=0 and size.y==2160: continue
			app.clouds.set_shape(shape)
			var options:=BASE.duplicate()
			if shape==0: options.append("fine")
			for view in ["wide","close","low","top","side"]:
				if shape!=0 and view=="side": continue
				if size.y!=1080 and view not in ["wide","close"]: continue
				setup(view)
				var name:String=SHAPES[shape]+"_"+view
				if size.y==1080:
					for label in options+["ref128"]:
						select(label)
						await save(name+"_"+label)
				if (shape==0 and view in ["wide","close"]) or (shape!=0 and view=="close" and size.y==1440):
					await profile(str(size.y)+"_"+name,options,false)
					if size.y==1440: await profile("rotate_"+name,options,true)
	for i in range(10):
		RenderingServer.call_on_render_thread(app.clouds.cache.poll)
		await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(app.clouds.cache.collect.bind(gathered.emit))
	var costs:Dictionary=await gathered
	for label in costs:
		report["rebuild_"+label]=summarize(costs[label])
		raw["rebuild_"+label]=costs[label]
		print("Rebuild ",label," ",report["rebuild_"+label])
	report["device"]=RenderingServer.get_video_adapter_name()
	report["info"]="GPU ms. Vulkan 2x MSAA. rotate = matched yaw motion at 1440p. rebuild = separate compute timestamps, outside the viewport."
	var out:=FileAccess.open(ROOT+"performance.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(report,"  "))
	out.close()
	out=FileAccess.open("res://docs/transfer/frames.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(raw))
	out.close()
	DisplayServer.window_set_size(Vector2i(1500,900))
	app.hud.visible=true
	app.clouds.set_shape(0)
	setup("wide")
	select("tap8")
	await save("preview")
	app.handle("shared_compare")
	if app.clouds.taps!=0 or app.clouds.level!=2: push_error("M toggle failed")
	app.handle("shared_compare")
	if app.clouds.taps!=8: push_error("M restore failed")
	app.handle("shape")
	app.handle("shared")
	app.handle("focus")
	if not app.detail or app.clouds.taps!=4 or app.clouds.shape!=1: push_error("U/J/G toggle failed")
	await save("detail")
	app.handle("analytic")
	if not app.clouds.analytic or app.clouds.taps!=4: push_error("K toggle failed")
	app.handle("compare")
	if app.clouds.network!=2 or app.clouds.shape!=0: push_error("B reset failed")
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
	if label=="fine":
		app.clouds.set_network(2)
	else:
		app.clouds.set_shared(4 if label in ["tap4","mix4"] else (8 if label in ["tap8","mix8"] else 0),label.begins_with("mix"))
	if label=="ref128": app.clouds.mat.set_shader_parameter("steps",128)

func save(label:String) -> void:
	for i in range(7): await RenderingServer.frame_post_draw
	if vp.get_texture().get_image().save_png(ROOT+label+".png")!=OK: push_error("Cannot save "+label)

func summarize(values:Array) -> Dictionary:
	var a:=values.duplicate()
	a.sort()
	var n:=a.size()
	if n<60: push_error("Too few GPU samples")
	return {"samples":n,"p10":a[int(n*.1)],"p90":a[int(n*.9)-1],"median":(a[(n-1)/2]+a[n/2])*.5}

func profile(tag:String,options:Array,moving:bool) -> void:
	var samples:Dictionary={}
	for label in options: samples[label]=[]
	var initial:float=app.yaw
	for run_id in range(4):
		for j in range(options.size()):
			var key:String=options[(j+run_id)%options.size()]
			select(key)
			for i in range(32):
				if moving:
					if i<4: RenderingServer.call_on_render_thread(app.clouds.cache.poll)
					app.clouds.cache_tag=tag+"_"+key if i>=12 else ""
					app.yaw=initial+.014*(i-19.5)
					app.reframe()
				await RenderingServer.frame_post_draw
				if i<12: continue
				var t:=RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
				if is_finite(t) and t>0.: samples[key].append(t)
			app.clouds.cache_tag=""
			if moving: RenderingServer.call_on_render_thread(app.clouds.cache.poll)
	app.yaw=initial
	app.reframe()
	var summary:Dictionary={}
	for key in options: summary[key]=summarize(samples[key])
	print(tag," ",summary)
	report[tag]=summary
	raw[tag]=samples
