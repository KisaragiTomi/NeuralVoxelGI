extends RefCounted
const R=preload("res://scripts/blast_renderer.gd")
var app
signal data(raw:PackedByteArray)
signal result(timings:Dictionary)
func capture(t:float,q:int) -> Image:
	app.clock=t
	app.submit(q,"")
	await RenderingServer.frame_post_draw
	var res:int=R.DISPLAY[q]
	RenderingServer.call_on_render_thread(app.renderer.read.bind(res,data.emit))
	var pixels:PackedByteArray=await data
	var im:=Image.create_from_data(R.OUTPUT[res].x,R.OUTPUT[res].y,false,Image.FORMAT_RGBAH,pixels)
	im.convert(Image.FORMAT_RGB8)
	return im
const POSES:={"quiet":.35,"flash":1.18,"fire":2.7,"roll":5.8,"crown":8.55,"ash":14.55}
const NAMES:=["fast","balanced","fine","qhd","uhd"]

func save(file:String,img:Image) -> void:
	if img.save_png(app.ROOT+file+".png")!=OK: push_error("Failed to save "+file)

func verify() -> bool:
	var first:=await capture(7.85,1)
	var next:=await capture(8.95,1)
	if next.get_data()==first.get_data(): return false
	app.azimuth=1.65
	var side:=await capture(7.85,1)
	if side.get_data()==first.get_data(): return false
	app.action("reset")
	var repeat:=await capture(7.85,1)
	if first.get_data()!=repeat.get_data(): return false
	app.action("peak")
	app.action("slow")
	app.action("3")
	app.action("dim")
	if app.playing or app.clock!=8.55 or app.speed!=.25 or app.quality!=2 or not app.reduced: return false
	var dim:=await capture(1.11,0)
	app.action("dim")
	var bright:=await capture(1.11,0)
	if dim.get_data()==bright.get_data(): return false
	app.action("slow")
	app.action("2")
	app.action("rewind")
	if not app.playing or app.clock!=0.: return false
	print("Replay, time, orbit, gain and controls OK")
	return true

func pictures() -> void:
	for name in POSES:
		for q in range(3):
			var im:=await capture(POSES[name],q)
			save(name+"_"+NAMES[q],im)
		app.step_override=576
		var reference:=await capture(POSES[name],2)
		save(name+"_ref",reference)
		app.step_override=0
		print("Saved ",name)
	app.azimuth=1.15
	app.elevation=2.5
	save("orbit",await capture(8.55,2))
	app.action("reset")

func motion() -> void:
	var file:=FileAccess.open("res://logs/blast_motion.bin",FileAccess.WRITE)
	for start in [2.16,7.60,13.]:
		for n in range(12):
			for i in range(4):
				app.step_override=576 if i==3 else 0
				var frame:=await capture(start+n/30.,mini(i,2))
				file.store_buffer(frame.get_region(Rect2i(480,54,960,864)).get_data())
	file.close()
	app.step_override=0
	print("Captured 3 motion sequences")

func profile() -> void:
	for name in POSES:
		for run in range(3):
			for k in range(NAMES.size()):
				var index:=(k+run*2)%NAMES.size()
				for j in range(28):
					app.clock=float(POSES[name])+float(j-17)/60.
					app.submit(index,name+"/"+NAMES[index] if j>=8 else "")
					await RenderingServer.frame_post_draw
		print("Timed ",name)
	for j in range(9):
		RenderingServer.call_on_render_thread(app.renderer.poll)
		await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(app.renderer.collect.bind(result.emit,false))
	var samples:Dictionary=await result
	if samples.size()!=POSES.size()*NAMES.size(): push_error("Incomplete stage measurements")
	for tag in samples:
		if samples[tag].size()<56: push_error("Insufficient timing samples "+tag)
	var file:=FileAccess.open(app.ROOT+"frames.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"device":RenderingServer.get_video_adapter_name(),"timings":samples}))
	file.close()

# Consistent frame triplets for a short pulse test independent of video encoding.
func flicker() -> bool:
	var file:=FileAccess.open("res://logs/blast_pulses.bin",FileAccess.WRITE)
	if file==null:
		push_error("Could not open blast pulse recording")
		return false
	const STARTS:={"wave":2.38,"roll":5.1,"crown":8.0,"ash":12.4,"orbit":8.55}
	for sequence in STARTS:
		for j in range(36):
			var t:float=STARTS[sequence]+j/30.
			if sequence=="orbit":
				app.azimuth=-.82+.0085*j
				app.elevation=1.4+.017*j
				app.zoom=1.02
				t=8.55
			var img:=await capture(t,1)
			file.store_buffer(img.get_region(Rect2i(0,0,1920,768)).get_data())
		print("Captured ",sequence)
	var ok:=file.get_error()==OK
	file.close()
	app.action("reset")
	return ok

func run(root) -> void:
	app=root
	if "--blast-pulses" in app.args:
		var ok:=await flicker()
		app.get_tree().quit(0 if ok else 1)
		return
	if "--blast-movie" in app.args:
		await movie(app)
		return
	if not await verify():
		push_error("Blast verification failed")
		app.get_tree().quit(1)
		return
	if "--blast-test" in app.args:
		await pictures()
		await motion()
		await profile()
	DisplayServer.window_set_size(Vector2i(1600,900))
	app.ui.visible=true
	for i in range(22):
		app.clock=7.95+i/60.
		app.submit(1,"live")
		await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(app.renderer.collect.bind(app.show_time,true))
	for j in range(6):
		app.ui.queue_redraw()
		await RenderingServer.frame_post_draw
	save("preview",app.get_viewport().get_texture().get_image())
	app.get_tree().quit()

func movie(root) -> void:
	app=root
	var orbit:bool="--orbit" in app.args
	var frames:=240 if orbit else 450
	var out:=ProjectSettings.globalize_path(("res://docs/vdb/" if app.vdb_mode else app.ROOT)+("orbit.mp4" if orbit else "blast.mp4"))
	var args:=PackedStringArray(["-hide_banner","-loglevel","error","-y","-f","rawvideo","-pix_fmt","rgb24",
		"-s","1920x1080","-framerate","30","-i","pipe:0","-frames:v",str(frames),"-an","-c:v","libx264",
		"-threads","5","-preset","veryfast","-crf","16","-pix_fmt","yuv420p","-movflags","+faststart",out])
	var pipes:=OS.execute_with_pipe("ffmpeg",args,true)
	if pipes.is_empty():
		push_error("FFmpeg is required to export a video")
		app.get_tree().quit(1)
		return
	app.quality=2
	for j in range(frames):
		if not OS.is_process_running(pipes.pid):
			push_error("FFmpeg stopped before the last frame")
			app.get_tree().quit(1)
			return
		var t:=j/30.
		if orbit:
			var phase:=float(j)/(frames-1)
			app.azimuth=lerpf(-.88,1.16,phase)
			app.elevation=1.1+1.35*sin(phase*PI)
			app.zoom=1.02
			t=6.37+t*.42
			if app.vdb_mode:
				t=4.25+phase*3.2
				app.zoom=.98+.07*phase
		var img:=await capture(t,2)
		pipes.stdio.store_buffer(img.get_data())
		if j%60==59: print("Blast frames ",j+1)
	pipes.stdio.close()
	while OS.is_process_running(pipes.pid): await app.get_tree().create_timer(.05).timeout
	var status:=OS.get_process_exit_code(pipes.pid)
	if not FileAccess.file_exists(out) or status>0: push_error("FFmpeg export failed")
	print("Blast video complete, encoder exit ",status)
	app.get_tree().quit()
