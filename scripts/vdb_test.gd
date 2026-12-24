extends "res://scripts/blast_test.gd"
const DIR:="res://docs/vdb/"
func save(file:String,img:Image) -> void:
	if img.save_png(DIR+file+".png")!=OK: push_error("Failed to save "+file)

func check_frames() -> bool:
	var reference:=await capture(5.7,2)
	var first:=await capture(.3,1)
	var last:=await capture(15.,1)
	if first.get_data()==last.get_data(): return false
	var repeat:=await capture(5.7,2)
	if reference.get_data()!=repeat.get_data(): return false
	app.azimuth=1.
	app.elevation=1.9
	var side:=await capture(5.7,2)
	if side.get_data()==reference.get_data(): return false
	save("side",side)
	app.action("reset")
	app.action("peak")
	if app.playing or app.clock!=5.7: return false
	for t in [1.65,3.2,5.7,8.55,12.5,15.0]:
		var img:=await capture(t,2)
		save("time%03d"%roundi(t*10),img)
	print("VDB first, last, seek, orbit and peak OK")
	return true

func time_stream() -> void:
	app.stream.io_usec.clear()
	for run in range(2):
		for p in range(3):
			var q:=(p+run)%3
			for j in range(40):
				app.clock=5.7+(j-24)/60.
				var k:int=app.source_base()
				var changes:bool=k!=floori((app.clock-.85-1./60.)*299./14.15)
				var tag:String=NAMES[q]+("/upload" if changes else "/reuse")
				app.submit(q,tag if j>=8 else "")
				await RenderingServer.frame_post_draw
	for j in range(10):
		RenderingServer.call_on_render_thread(app.renderer.poll)
		await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(app.renderer.collect.bind(result.emit,true))
	var samples:Dictionary=await result
	var count:=0
	for key in samples:
		count+=samples[key].size()
	if count!=192: push_error("Expected 192 GPU frames, got "+str(count))
	var file:=FileAccess.open(DIR+"frames.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"device":RenderingServer.get_video_adapter_name(),
		"gpu_ms":samples,"read_decode_us":app.stream.io_usec}))
	print("VDB GPU samples ",count)

func run(root) -> void:
	app=root
	if "--vdb-movie" in app.args:
		await movie(root)
		return
	if not await check_frames():
		push_error("VDB frame check failed")
		app.get_tree().quit(1)
		return
	if "--vdb-test" in app.args: await time_stream()
	DisplayServer.window_set_size(Vector2i(1600,900))
	app.ui.visible=true
	app.action("peak")
	app.quality=2
	for n in range(8):
		app.submit(2,"")
		app.ui.queue_redraw()
		await RenderingServer.frame_post_draw
	save("preview",app.get_viewport().get_texture().get_image())
	app.get_tree().quit()
