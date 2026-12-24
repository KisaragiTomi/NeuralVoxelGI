extends Node
const R=preload("res://scripts/blast_renderer.gd")
const DURATION:=15.
const ROOT:="res://docs/blast/"
var renderer:=R.new()
var screen:=Texture2DRD.new()
var view:=TextureRect.new()
var ui:=preload("res://scripts/blast_ui.gd").new()
var test:=preload("res://scripts/blast_test.gd").new()
var args:=OS.get_cmdline_user_args()
var offline:bool="--blast-test" in args or "--blast-movie" in args or "--blast-check" in args or "--blast-pulses" in args
var started:=false
var clock:=0.
var azimuth:=0.
var elevation:=0.
var zoom:=1.
var gain:=1.
var quality:=1
var playing:=true
var timer:=0.
var gpu_ms:=-1.
var speed:=1.
var drag:=false
var scrub:=false
var step_override:=0
var reduced:=false
var vdb_mode:=false
var steps:=R.QUALITY
const LABELS:=["快速","均衡","精细"]
const MARKS:=[.0,.85,1.9,4.3,7.8,11.7]
const STAGES:=["静场","起爆","火球上升","云冠翻卷","烟柱成形","余烬"]

func _ready() -> void:
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var display:=ShaderMaterial.new()
	display.shader=Shader.new()
	display.shader.code="shader_type canvas_item; render_mode unshaded,blend_disabled;void fragment(){COLOR=vec4(texture(TEXTURE,UV).rgb,1.);}"
	view.material=display
	ui.app=self
	add_child(ui)
	if offline: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.call_on_render_thread(renderer.setup.bind(offline and not vdb_mode,finish))

func finish(textures:Dictionary) -> void:
	if textures.is_empty():
		get_tree().quit(1)
		return
	screen.texture_rd_rid=textures[0]
	view.texture=screen
	started=true
	if offline:
		ui.visible=false
		test.run(self)

func params(i:int) -> PackedByteArray:
	var t:=maxf(0.,clock-.85)
	var travel:=1.-exp(-t*.16)
	var yaw:=azimuth+.052*sin(t*.185)
	var distance:=(12.85+6.35*travel)*zoom
	var target:=Vector3(.11*travel,1.79+2.08*travel,0.)
	var eye:=Vector3(sin(yaw)*distance,1.42+1.12*travel+elevation,cos(yaw)*distance)
	var look:=(target-eye).normalized()
	var right:=look.cross(Vector3.UP).normalized()
	var up:=right.cross(look)
	return PackedFloat32Array([eye.x,eye.y,eye.z,clock,right.x,right.y,right.z,step_override if step_override>0 else steps[i],
		up.x,up.y,up.z,tan(deg_to_rad(15.5)),look.x,look.y,look.z,gain]).to_byte_array()

func submit(i:int,tag:String) -> void:
	RenderingServer.call_on_render_thread(renderer.render.bind(i,params(i),tag))

func _process(delta:float) -> void:
	if offline or not started: return
	if playing:
		clock=minf(DURATION,clock+speed*minf(delta,.07))
		if clock>=DURATION: playing=false
	submit(quality,"live")
	timer+=delta
	if timer>.5:
		RenderingServer.call_on_render_thread(renderer.collect.bind(show_time,true))
		timer=0.
	ui.queue_redraw()

func show_time(stats:Dictionary) -> void:
	var samples:Array=[]
	for row in stats.get("live",[]): samples.append(row[0])
	if samples.is_empty(): return
	samples.sort()
	gpu_ms=samples[samples.size()/2]

func phase() -> String:
	for i in range(MARKS.size()-1,-1,-1):
		if clock>=MARKS[i]: return STAGES[i]
	return STAGES[0]

func action(id:String) -> void:
	match id:
		"play":
			if clock>=DURATION: clock=0.
			playing=not playing
		"rewind":
			clock=0.
			playing=true
		"slow": speed=1. if speed<1. else .25
		"dim":
			reduced=not reduced
			gain=.13 if reduced else 1.
		"reset":
			zoom=1.
			azimuth=0.
			elevation=0.
		"hide": ui.visible=not ui.visible
		"back","next":
			playing=false
			clock=clampf(clock+(-1. if id=="back" else 1.)/30.,0.,DURATION)
		"1","2","3":
			quality=int(id)-1
			gpu_ms=-1.
		"peak":
			clock=8.55
			playing=false
	ui.queue_redraw()

func _input(e:InputEvent) -> void:
	if offline or not started: return
	if e is InputEventKey and e.pressed:
		var keys:={KEY_SPACE:"play",KEY_R:"rewind",KEY_S:"slow",KEY_L:"dim",KEY_H:"hide",
			KEY_1:"1",KEY_2:"2",KEY_3:"3",KEY_LEFT:"back",KEY_RIGHT:"next",KEY_V:"reset",KEY_G:"peak"}
		if keys.has(e.keycode) and (not e.echo or e.keycode in [KEY_LEFT,KEY_RIGHT]): action(keys[e.keycode])
	if e is InputEventMouseButton:
		if e.button_index==MOUSE_BUTTON_LEFT:
			drag=false
			scrub=false
			if e.pressed:
				var control:String=ui.hit(e.position) if ui.visible else ""
				if control=="timeline":
					scrub=true
					playing=false
					clock=ui.seek(e.position.x)
				elif not control.is_empty(): action(control)
				else: drag=true
		if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom=clampf(zoom*(.92 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.087),.59,1.45)
	if e is InputEventMouseMotion:
		ui.hover(e.position)
		if scrub: clock=ui.seek(e.position.x)
		elif drag and e.button_mask&MOUSE_BUTTON_MASK_LEFT:
			azimuth-=e.relative.x*.004
			elevation=clampf(elevation+e.relative.y*.015,-1.,6.)

func _exit_tree() -> void:
	screen.texture_rd_rid=RID()
	RenderingServer.call_on_render_thread(renderer.release)
