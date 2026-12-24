extends RefCounted
const R=preload("res://scripts/sky_renderer.gd")
const DIR:="res://docs/sky/"
const NAMES:=["dawn","drift","above","sunset","blue"]
var app
signal data(bytes:PackedByteArray)
signal gathered(samples:Dictionary)

func read(res:int) -> PackedByteArray:
	RenderingServer.call_on_render_thread(app.renderer.read.bind(res,data.emit))
	var raw:PackedByteArray=await data
	assert(raw.size()==R.RES[res].x*R.RES[res].y*8)
	return raw

func render(i:int,res:int) -> void:
	app.submit(i,res,"")
	await RenderingServer.frame_post_draw

func save(label:String,raw:PackedByteArray,res:int,still:bool) -> void:
	var file:=FileAccess.open("res://logs/sky_rays/"+label+".bin",FileAccess.WRITE)
	file.store_buffer(raw)
	file.close()
	if still:
		var img:=Image.create_from_data(R.RES[res].x,R.RES[res].y,false,Image.FORMAT_RGBAH,raw)
		img.convert(Image.FORMAT_RGB8)
		if img.save_png(DIR+label+".png")!=OK: push_error("Error saving "+label)

func capture() -> void:
	app.streaming=false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://logs/sky_rays"))
	for pose in range(NAMES.size()):
		app.set_pose(pose)
		for i in range(8):
			await render(i,0)
			var raw:=await read(0)
			save(NAMES[pose]+"_"+R.MODES[i],raw,0,true)
		print("Captured ",NAMES[pose])
	app.set_pose(0)
	for n in range(16):
		app.clock=4.+n/30.
		app.fly(app.clock)
		app.streaming=false
		for i in range(8):
			await render(i,3)
			var raw:=await read(3)
			save("motion%02d_"%n+R.MODES[i],raw,3,false)
		app.streaming=true
		for i in [5,6,7]:
			await render(i,3)
			var raw:=await read(3)
			save("stream%02d_"%n+R.MODES[i],raw,3,false)
	print("Captured temporal sequence")

func timing(res:int,kind:String) -> void:
	app.streaming=kind=="stream"
	var tag:=kind+"_"+str(R.RES[res].y)
	# Identical motion and weather in each mode, three separated track segments.
	for run in range(3):
		for j in range(8):
			var index:=(j+run*3)%8
			app.set_pose(0)
			for frame in range(30):
				var t:=float([0.,4.,13.][run])+frame/60.
				if kind in ["fly","camera","stream"]: app.fly(t)
				if kind=="camera":
					app.water=.52
					app.sun_y=.167
					app.sun_angle=.345
				if kind in ["fly","wind","stream"]: app.clock=t
				app.submit(index,res,tag+"/"+R.MODES[index] if frame>=6 else "")
				await RenderingServer.frame_post_draw
	print("Timed ",tag)

func verify() -> bool:
	app.set_pose(0)
	for i in range(app.TITLES.size()):
		await render(i,3)
		var first:=await read(3)
		await render(i,3)
		if first!=await read(3):
			push_error("Unstable fixed view "+R.MODES[i])
			return false
		app.clock+=1.5
		await render(i,3)
		var moved:=await read(3)
		if i>0 and moved==first:
			push_error("Density did not advance")
			return false
		app.clock-=1.5
		await render(i,3)
		if first!=await read(3):
			push_error("Failed to replay "+R.MODES[i])
			return false
	# A sequential render must match jumping directly to the same instant.
	for i in range(20):
		app.clock=12.+i/60.
		await render(5,3)
	var forward:=await read(3)
	app.clock=1.
	await render(5,3)
	app.clock=12.+19./60.
	await render(5,3)
	if forward!=await read(3):
		push_error("Keyframe ring mismatch")
		return false
	print("All 9 paths reproduce a frozen frame after rewinding time")
	return true

func run(root) -> void:
	app=root
	if not await verify():
		app.get_tree().quit(1)
		return
	var smoke:bool="--sky-smoke" in OS.get_cmdline_user_args()
	if not smoke:
		await capture()
		for res in [0,1,2]:
			await timing(res,"fly")
			await timing(res,"stream")
		for kind in ["still","camera","wind"]: await timing(1,kind)
	else:
		for i in range(24):
			app.clock=i/30.
			app.submit(5,0,"smoke")
			await RenderingServer.frame_post_draw
	for j in range(10):
		RenderingServer.call_on_render_thread(app.renderer.poll)
		await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(app.renderer.collect.bind(gathered.emit,false))
	var samples:Dictionary=await gathered
	if smoke:
		print("Samples ",samples.smoke.slice(1,5))
		print("Timestamp samples ",samples.get("smoke",[]).size()," example ",samples.get("smoke",[null])[0])
		if samples.get("smoke",[]).size()<16: push_error("Missing timestamps")
	else:
		var file:=FileAccess.open(DIR+"frames.json",FileAccess.WRITE)
		file.store_string(JSON.stringify({"gpu":RenderingServer.get_video_adapter_name(),"timings":samples}))
		file.close()
		if samples.size()!=72: push_error("Missing timing groups")
		for key in samples:
			if samples[key].size()<60: push_error("Incomplete GPU timings "+key)
	app.set_pose(0)
	app.mode=8
	app.streaming=true
	app.action("compare")
	if app.mode!=1: push_error("Comparison toggle failed")
	app.action("compare")
	if app.mode!=8: push_error("Comparison restore failed")
	app.action("t")
	app.action("pose")
	if not app.inspect_t or not app.stopped or app.pose!=1: push_error("Inspection controls failed")
	app.action("t")
	app.action("reset")
	DisplayServer.window_set_size(Vector2i(1600,900))
	app.ui.visible=true
	for j in range(16):
		app.clock+=1./60.
		app.fly(app.clock)
		app.submit(8,0,"live8")
		await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(app.renderer.collect.bind(app.show_ms,true))
	for j in range(5): await RenderingServer.frame_post_draw
	app.get_viewport().get_texture().get_image().save_png(DIR+"preview.png")
	app.get_tree().quit()

# Fixed timestep capture of actual GPU frames. Feed RGB directly to the encoder.
func movie(root) -> void:
	app=root
	var out:=ProjectSettings.globalize_path(DIR+"flight.mp4")
	var args:=PackedStringArray(["-hide_banner","-loglevel","error","-y","-f","rawvideo","-pix_fmt","rgb24",
		"-s","1920x1080","-framerate","30","-i","pipe:0","-frames:v","300","-an","-c:v","libx264",
		"-threads","5","-preset","veryfast","-crf","16","-pix_fmt","yuv420p","-movflags","+faststart",out])
	var pipes:=OS.execute_with_pipe("ffmpeg",args,true)
	if pipes.is_empty():
		push_error("FFmpeg is required to export a video")
		app.get_tree().quit(1)
		return
	app.set_pose(0)
	for j in range(300):
		if not OS.is_process_running(pipes.pid):
			push_error("FFmpeg stopped before the last frame")
			app.get_tree().quit(1)
			return
		app.clock=j/30.
		app.fly(app.clock)
		await render(8,0)
		var raw:=await read(0)
		var img:=Image.create_from_data(1920,1080,false,Image.FORMAT_RGBAH,raw)
		img.convert(Image.FORMAT_RGB8)
		pipes.stdio.store_buffer(img.get_data())
		if j%60==59: print("Flight frames ",j+1)
	pipes.stdio.close()
	while OS.is_process_running(pipes.pid): await app.get_tree().create_timer(.05).timeout
	var status:=OS.get_process_exit_code(pipes.pid)
	if not FileAccess.file_exists(out) or status>0: push_error("FFmpeg export failed")
	print("Flight video complete, encoder exit ",status)
	app.get_tree().quit()

func test_horizon(root) -> void:
	app=root
	app.streaming=true
	var path:="res://logs/sky_test/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))
	for kind in ["turn","wind","flight","flight4","flight9"]:
		app.set_pose(0)
		for step in range(36):
			var t:=step/60.
			if kind=="turn": app.pitch=.163+t*.048
			if kind=="wind": app.clock=t
			if kind.begins_with("flight"):
				t+=float(kind.trim_prefix("flight").to_int())
				app.clock=t
				app.fly(t)
			for i in [6,8,9]:
				await render(i,0)
				var raw:=await read(0)
				# 1920 x 1080. Keep just the 400 rows crossing the horizon and cloud bank.
				var row:=0 if kind=="flight9" else (160 if kind=="flight4" else 350)
				var f:=FileAccess.open(path+kind+"_"+str(i)+"_%02d.bin"%step,FileAccess.WRITE)
				f.store_buffer(raw.slice(row*1920*8,(row+400)*1920*8))
				f.close()
		print("Captured ",kind)
	for res in [0,1,2]:
		for trial in range(4):
			for index in ([6,8] if trial%2==0 else [8,6]):
				app.set_pose(0)
				for j in range(36):
					var t:=float([0.,4.,10.,15.][trial])+j/60.
					app.fly(t)
					app.clock=t
					app.submit(index,res,str(R.RES[res].y)+"/"+R.MODES[index] if j>=6 else "")
					await RenderingServer.frame_post_draw
	for j in range(9):
		RenderingServer.call_on_render_thread(app.renderer.poll)
		await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(app.renderer.collect.bind(gathered.emit,false))
	var samples:Dictionary=await gathered
	var file:=FileAccess.open("res://docs/stability/frames.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(samples))
	file.close()
	print("Horizon timings ",samples.keys())
	app.get_tree().quit()
