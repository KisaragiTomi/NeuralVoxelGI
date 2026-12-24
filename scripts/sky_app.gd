extends Node
const Renderer=preload("res://scripts/sky_renderer.gd")
const TITLES:=["晴空","24 步体积云","共享网络 · 4 次","共享网络 · 8 次","分层合成 · 4 次","分层合成 · 8 次","低分辨率 · 48 步","128 步参考","远景稳定"]
const ARGS:="--sky-bench"
var movie:="--sky-movie" in OS.get_cmdline_user_args()
var stability:="--sky-stability" in OS.get_cmdline_user_args()
var bench:=stability or movie or ARGS in OS.get_cmdline_user_args() or "--sky-smoke" in OS.get_cmdline_user_args()
var renderer:=Renderer.new()
var camera:=Camera3D.new()
var canvas:=TextureRect.new()
var screen:=Texture2DRD.new()
var ui:=preload("res://scripts/sky_ui.gd").new()
var tester:=preload("res://scripts/sky_bench.gd").new()
var ready_to_draw:=false
var mode:=8
var last_mode:=8
var pose:=0
var stopped:=false
var inspect_t:=false
var eye:=Vector3.ZERO
var yaw:=0.
var pitch:=0.
var sun_angle:=0.
var sun_y:=0.
var water:=.5
var clock:=0.
var wind:=true
var streaming:=true
var flying:=true
var route:=0.
var dragging:=false
var timer:=0.
var gpu_ms:=-1.

func _ready() -> void:
	add_child(camera)
	camera.fov=56.
	camera.current=true
	camera.far=120.
	add_child(canvas)
	canvas.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	canvas.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var display:=ShaderMaterial.new()
	display.shader=Shader.new()
	display.shader.code="""shader_type canvas_item;
render_mode unshaded,blend_disabled;
uniform bool inspect_t=false;
void fragment(){
	vec4 px=texture(TEXTURE,UV);
	COLOR=vec4(inspect_t ? vec3(px.a) : px.rgb,1.);
}"""
	canvas.material=display
	ui.app=self
	add_child(ui)
	set_pose(0)
	if bench: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.call_on_render_thread(renderer.init.bind(bench,started))

func started(textures:Dictionary) -> void:
	if textures.is_empty():
		get_tree().quit(1)
		return
	screen.texture_rd_rid=textures[0]
	canvas.texture=screen
	ready_to_draw=true
	if bench:
		ui.visible=false
		if stability: tester.test_horizon(self)
		elif movie: tester.movie(self)
		else: tester.run(self)

func set_pose(i:int) -> void:
	pose=i
	camera.fov=56.
	var p:Array=[
		[0.,3.12,0.,0.,.163,.345,.167,.52,0.],
		[2.3,2.03,-3.,-.53,.24,-.84,.45,.516,16.],
		[-3.1,3.5,2.2,.61,1.18,.9,.95,.58,30.],
		[4.,2.5,-1.,-.1,.056,-.38,.16,.56,42.],
		[1.,2.24,-2.,-.65,.41,.2,.69,.46,61.]][i]
	eye=Vector3(p[0],p[1],p[2])
	yaw=p[3]
	pitch=p[4]
	sun_angle=p[5]
	sun_y=p[6]
	water=p[7]
	clock=p[8]
	route=0.

func fly(t:float) -> void:
	eye=Vector3(2.*sin(t*.072),3.12+.89*sin(t*.103),-t*.22)
	pitch=.163+.145*sin(t*.18)+.28*(1.-cos(t*.107))
	yaw=.33*sin(t*.14)
	sun_angle=.345+.15*sin(t*.081)
	sun_y=.167+.19*(1.-cos(t*.059))


func params() -> PackedByteArray:
	camera.position=eye
	camera.rotation=Vector3(-pitch,yaw,0.)
	var basis:=camera.global_basis
	var s:=Vector3(sin(sun_angle)*cos(sun_y),sin(sun_y),-cos(sun_angle)*cos(sun_y))
	var half_height:=tan(deg_to_rad(camera.fov)*.5)
	var a:=basis.x
	var b:=basis.y
	var c:=-basis.z
	return PackedFloat32Array([eye.x,eye.y,eye.z,clock,a.x,a.y,a.z,half_height*16./9.,
		b.x,b.y,b.z,half_height,c.x,c.y,c.z,water,s.x,s.y,s.z,.042]).to_byte_array()

func submit(index:int,res:int,tag:String) -> void:
	RenderingServer.call_on_render_thread(renderer.render.bind(index,res,params(),tag,streaming))

func _process(dt:float) -> void:
	if not ready_to_draw or bench: return
	dt=minf(dt,.08)
	if wind and not stopped: clock+=dt
	if flying and not stopped:
		route+=dt
		fly(route)
	manual_control(dt)
	submit(mode,0,"live"+str(mode))
	timer+=dt
	if timer>.48:
		timer=0.
		RenderingServer.call_on_render_thread(renderer.collect.bind(show_ms,true))

func manual_control(dt:float) -> void:
	var axial:=float(Input.is_key_pressed(KEY_W))-float(Input.is_key_pressed(KEY_S))
	var strafe:=float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A))
	var altitude:=float(Input.is_key_pressed(KEY_E))-float(Input.is_key_pressed(KEY_Q))
	var az:=float(Input.is_key_pressed(KEY_RIGHT))-float(Input.is_key_pressed(KEY_LEFT))
	var el:=float(Input.is_key_pressed(KEY_UP))-float(Input.is_key_pressed(KEY_DOWN))
	if Vector3(axial,strafe,altitude)==Vector3.ZERO and az==0. and el==0.: return
	flying=false
	var speed:=1.9 if Input.is_key_pressed(KEY_SHIFT) else .62
	eye+=Vector3(strafe,altitude,-axial).rotated(Vector3.UP,yaw)*dt*speed
	eye.y=clampf(eye.y,1.28,6.8)
	sun_angle+=az*dt*.6
	sun_y=clampf(sun_y+el*dt*.4,.025,1.46)

func action(id:String) -> void:
	if id.is_valid_int() and int(id) in range(TITLES.size()):
		mode=int(id)
		if mode>1: last_mode=mode
	else:
		match id:
			"compare": mode=last_mode if mode==1 else 1
			"pause": stopped=not stopped
			"interpolate": streaming=not streaming
			"wind": wind=not wind
			"flight":
				flying=not flying
				stopped=false
			"pose":
				set_pose((pose+1)%5)
				flying=false
				stopped=true
			"reset":
				set_pose(0)
				flying=true
				stopped=false
				wind=true
			"t":
				inspect_t=not inspect_t
				canvas.material.set_shader_parameter("inspect_t",inspect_t)
			"hud": ui.visible=not ui.visible
	gpu_ms=-1.
	ui.queue_redraw()

func _input(e:InputEvent) -> void:
	if bench or not ready_to_draw: return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode>=KEY_0 and e.keycode<=KEY_8: action(str(e.keycode-KEY_0))
		var actions:={KEY_M:"compare",KEY_I:"interpolate",KEY_F:"flight",KEY_C:"wind",
			KEY_R:"reset",KEY_SPACE:"pause",KEY_H:"hud",KEY_V:"pose",KEY_T:"t"}
		if actions.has(e.keycode): action(actions[e.keycode])
	if e is InputEventMouseButton:
		if e.button_index==MOUSE_BUTTON_LEFT:
			dragging=false
			if e.pressed:
				var id:String=ui.hit(e.position) if ui.visible else ""
				if id!="": action(id)
				else: dragging=true
		if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			camera.fov=clampf(camera.fov+(-3. if e.button_index==MOUSE_BUTTON_WHEEL_UP else 3.),24.,86.)
	if e is InputEventMouseMotion:
		ui.hover(e.position)
		if dragging and e.button_mask&MOUSE_BUTTON_MASK_LEFT:
			flying=false
			yaw-=e.relative.x*.0035
			pitch=clampf(pitch+e.relative.y*.0035,-.86,1.55)

func show_ms(stats:Dictionary) -> void:
	var values:Array=[]
	for sample in stats.get("live"+str(mode),[]): values.append(sample[0])
	if not values.is_empty():
		values.sort()
		gpu_ms=values[values.size()/2]
	ui.queue_redraw()

func _exit_tree() -> void:
	screen.texture_rd_rid=RID()
	RenderingServer.call_on_render_thread(renderer.release)
