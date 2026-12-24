extends RefCounted
signal read_times(values:Dictionary)
var app
var raw:Dictionary={}
var report:Dictionary={}

func stats(a:Array) -> Dictionary:
	a=a.duplicate()
	a.sort()
	var n:=a.size()
	if n==0:
		push_error("No valid GPU timestamps")
		return {"count":0,"median":-1.}
	return {"count":n,"median":a[n/2],"p10":a[int(n*.10)],"p90":a[int(n*.90)]}

func run(root) -> void:
	app=root
	app.hud.visible=false
	app.mat.set_shader_parameter("selected",-1)
	app.wide=true
	app.zoom=156.
	app.reframe()
	var vp:Viewport=app.get_viewport()
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(),true)
	for j in range(16): await RenderingServer.frame_post_draw
	# GPU timestamps for a batch of updates. No CPU upload or atlas readback is included.
	for i in range(132):
		RenderingServer.call_on_render_thread(app.live.measure.bind(i if i<120 else -1,10))
		await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(app.live.flush_samples.bind(read_times.emit))
	var captured:Dictionary=await read_times
	var updates:Dictionary={}
	for key in ["0","1","2"]:
		updates[key]=stats(captured[key].slice(4))
	print("UPDATE ms ",updates)
	report["compute_ms"]=updates
	raw["compute_ms"]=captured
	app.switch_light(int(app.meta.train)+1)
	for size in [Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160)]:
		DisplayServer.window_set_size(size)
		for j in range(12): await RenderingServer.frame_post_draw
		var actual:=vp.get_texture().get_image().get_size()
		if actual!=size:
			push_error("Wrong benchmark target "+str(actual)+" vs "+str(size))
			break
		var tag:="%dx%d"%[size.x,size.y]
		app.wide=true
		for close in [false,true]:
			app.detail=close
			app.zoom=27. if close else 156.
			app.reframe()
			await test_scene(vp,tag+("_near" if close else ""),size.x==1920)
		# Center the water and repeat reflection on/off with a larger pool footprint.
		app.set_clouds(0,false)
		app.detail=false
		app.wide=false
		app.handle("pool")
		var pool_points:Dictionary={"matte":[],"reflections":[]}
		for pass_id in range(6):
			app.reflections=pass_id%2==1
			app.refresh()
			for i in range(12): await RenderingServer.frame_post_draw
			for i in range(18):
				await RenderingServer.frame_post_draw
				var elapsed:=RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
				if elapsed>0.: pool_points["reflections" if app.reflections else "matte"].append(elapsed)
		raw[tag+"_pool"]=pool_points
		report[tag+"_pool"]={"matte":stats(pool_points.matte),"reflections":stats(pool_points.reflections)}
		print(tag," POOL ",report[tag+"_pool"])
		app.handle("pool")
	report["gpu"]=RenderingServer.get_video_adapter_name()
	report["light"]=app.light
	report["repeat_dispatches"]=10
	var out:=FileAccess.open("res://docs/performance.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(report,"  "))
	out.close()
	out=FileAccess.open("res://docs/benchmark_samples.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(raw))
	out.close()
	app.get_tree().quit(0 if report.has("3840x2160_near") else 8)

func test_scene(vp:Viewport,tag:String,compare:bool) -> void:
	var points:Dictionary={"matte":[],"reflections":[],"cloud12":[],"cloud24":[],"cloud48":[]}
	var keys:=points.keys()
	if compare:
		for steps in [0,12,24,48,128]:
			app.reflections=true
			app.set_clouds(2 if steps else 0,false)
			app.clouds.mat.set_shader_parameter("steps",steps)
			app.refresh()
			for j in range(6): await RenderingServer.frame_post_draw
			var image:=vp.get_texture().get_image()
			var name:="res://docs/"+tag+"_"+str(steps)+".png"
			if image.save_png(name)!=OK: push_error("Screenshot save failed")
	for r in range(3):
		for j in range(5):
			var id:=(j*2+r*3)%5
			var key:String=keys[id]
			app.reflections=id>0
			app.set_clouds(maxi(id-1,0),false)
			app.refresh()
			# Keep the HUD and camera identical, and discard buffered timestamps.
			for i in range(12): await RenderingServer.frame_post_draw
			for i in range(18):
				await RenderingServer.frame_post_draw
				var elapsed:=RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
				if is_finite(elapsed) and elapsed>0.: points[key].append(elapsed)
	var summary:Dictionary={}
	for key in keys: summary[key]=stats(points[key])
	print(tag," VIEWPORT GPU ms ",summary)
	raw[tag]=points
	report[tag]=summary
