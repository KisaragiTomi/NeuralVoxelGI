extends "res://scripts/blast_app.gd"
const Stream=preload("res://scripts/vdb_stream.gd")
var stream:=Stream.new()
var waiting:=false
var stalls:=0
var previews:=0
var live_trial:=false
var start_time:=0

func _ready() -> void:
	vdb_mode=true
	offline="--vdb-test" in args or "--vdb-movie" in args or "--vdb-check" in args
	steps=[208,320,448]
	quality=2
	live_trial="--vdb-live-test" in args
	if live_trial:
		clock=4.25
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	renderer=preload("res://scripts/vdb_renderer.gd").new()
	test=preload("res://scripts/vdb_test.gd").new()
	if not offline: stream.start()
	super._ready()

func source_frame() -> float:
	return clampf((clock-.85)/(DURATION-.85),0.,1.)*(Stream.FRAMES-1)

func source_base() -> int:
	return floori(source_frame())

func _process(delta:float) -> void:
	if live_trial and started and start_time==0: start_time=Time.get_ticks_usec()
	super._process(0. if waiting else delta)
	if live_trial and started and clock>=8.25 and not waiting:
		var duration:=(Time.get_ticks_usec()-start_time)/1.e6
		print("Live stream ",previews," submitted, ",stalls," waiting, ",duration," s")
		var file:=FileAccess.open("res://docs/vdb/live.json",FileAccess.WRITE)
		file.store_string(JSON.stringify({"seconds":duration,"animation_seconds":clock-4.25,
			"submitted":previews,"waiting":stalls,"quality":quality}))
		get_tree().quit()

func params(i:int) -> PackedByteArray:
	var f:=source_frame()
	var motion:=1.-exp(-f*.015)
	var yaw:=azimuth+.08*sin(f*.009)
	var rising:=smoothstep(82.,157.,f)
	var distance:=(12.4+7.2*motion+.94*rising)*zoom
	var target:=Vector3(0.,1.53+2.56*motion+.47*rising,0.)
	var eye:=Vector3(sin(yaw)*distance,1.35+1.07*motion+elevation,cos(yaw)*distance)
	var look:=(target-eye).normalized()
	var right:=look.cross(Vector3.UP).normalized()
	var up:=right.cross(look)
	var first:=mini(floori(f),Stream.FRAMES-2)
	var blend:=f-first
	if first%2==1: blend=1.-blend
	return PackedFloat32Array([eye.x,eye.y,eye.z,clock,right.x,right.y,right.z,step_override if step_override>0 else steps[i],
		up.x,up.y,up.z,tan(deg_to_rad(15.5)),look.x,look.y,look.z,gain,blend,f,0.,0.]).to_byte_array()

func submit(i:int,tag:String) -> void:
	var k:=mini(source_base(),Stream.FRAMES-2)
	var pair:=stream.pair(k,offline)
	waiting=pair.is_empty()
	if waiting:
		if not stream.error.is_empty():
			push_error(stream.error)
			get_tree().quit(1)
		stalls+=1
		return
	previews+=1
	RenderingServer.call_on_render_thread(renderer.draw_pair.bind(i,params(i),tag,k,pair[0],pair[1]))

func action(id:String) -> void:
	super.action(id)
	if id=="peak": clock=5.7

func _exit_tree() -> void:
	stream.stop()
	super._exit_tree()
