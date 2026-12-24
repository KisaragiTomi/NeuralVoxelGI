extends Node3D
const G = preload("res://scripts/graph.gd")
const Geo = preload("res://scripts/geometry.gd")
const Live = preload("res://scripts/live.gd")
const Hud = preload("res://scripts/hud.gd")
var start_mode := ""
var meta := G.load_meta()
var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(G.PATH+"stats.json"))
var live := Live.new()
var atlas := Texture2DRD.new()
var oracle: ImageTexture
var sun_oracle:ImageTexture
var direct_features:=G.read_file("direct_features")
var sun_stats:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(G.PATH+"direct_stats.json"))
var lights:=G.read_file("suns").to_float32_array()
var clouds:=preload("res://scripts/clouds.gd").new()
var reflections:=true
var show_sun:=true
var exact:=false
var manual_direction:=Vector3.ZERO
var wide:=false
var gpu_ms:=-1.
var gpu_samples:Array[float]=[]
var gpu_timer:=0.
var detail:=false
var pool:=false
var meter:=preload("res://scripts/bench.gd").new()
var ray_test:bool="--ray-bench" in OS.get_cmdline_user_args()
var probe_test:bool="--transfer-probe" in OS.get_cmdline_user_args()
var probe_meter:=preload("res://scripts/transfer_probe.gd").new()
var transfer_test:bool="--transfer-bench" in OS.get_cmdline_user_args()
var transfer_meter:=preload("res://scripts/transfer_bench.gd").new()
var bench:bool=probe_test or transfer_test or ray_test or "--bench" in OS.get_cmdline_user_args()
var ray_meter:=preload("res://scripts/ray_bench.gd").new()
var mat := ShaderMaterial.new()
var camera := Camera3D.new()
var model := MeshInstance3D.new()
var hud := Hud.new()
var features := G.read_file("features")
var cells := {}
var light := int(meta.train)+1
var mode := 0
var indirect := false
var cycling := false
var timer := 0.
var selected := 0
var values := []
var cell := Vector3i(45,18,40)
var yaw := .46
var pitch := .53
var zoom := 109.
var manual := false
var user_angles := [0.,0.]
var sun_drag := false
var dragging := false
var down := Vector2.ZERO
var running := false
var loaded_ref := -1
signal atlas_checked(worst: float)
var capture: bool = "--capture" in OS.get_cmdline_user_args()

func _ready() -> void:
	if RenderingServer.get_rendering_device()==null:
		push_error("Use Godot with Forward+ and Vulkan.")
		get_tree().quit(1)
		return
	if capture:
		DisplayServer.window_set_size(Vector2i(1500,900))
	Engine.max_fps=0 if bench else 60
	if bench: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var f:=G.read_file("faces").to_float32_array()
	if f.size()!=int(meta.faces)*8 or features.size()!=int(meta.voxel_count)*32 or G.read_file("weights").size()!=1891*4 or direct_features.size()!=features.size() or G.read_file("direct_weights").size()!=2993*4:
		push_error("Incomplete model data. Rebuild with -Bake -Train.")
		get_tree().quit(1)
		return
	for i in range(0,f.size(),8):
		cells[Vector3i(f[i],f[i+1],f[i+2])]=int(f[i+3])
	model.mesh=Geo.build(f)
	mat.shader=preload("res://scripts/surface.gdshader")
	select_cell(cell)
	preload("res://scripts/reflection.gd").bind_scene(mat,f,meta)
	model.material_override=mat
	model.visible=false
	add_child(model)
	add_child(camera)
	add_child(clouds)
	clouds.init()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.current=true
	reframe()
	var overlay:=CanvasLayer.new()
	add_child(overlay)
	hud.app=self
	overlay.add_child(hud)
	var blank:=Image.create_empty(1,1,false,Image.FORMAT_RGBAF)
	oracle=ImageTexture.create_from_image(blank)
	mat.set_shader_parameter("oracle",oracle)
	sun_oracle=ImageTexture.create_from_image(Image.create_empty(1,1,false,Image.FORMAT_RF))
	mat.set_shader_parameter("sun_oracle",sun_oracle)
	refresh()
	RenderingServer.call_on_render_thread(live.init.bind(meta,finish,light))

func finish(rid:RID) -> void:
	if not rid.is_valid():
		get_tree().quit(1)
		return
	atlas.texture_rd_rid=rid
	mat.set_shader_parameter("neural",atlas)
	model.visible=true
	running=true
	if start_mode == "--clouds" or "--clouds" in OS.get_cmdline_user_args(): set_clouds(2)
	if start_mode == "--transfer" or "--transfer" in OS.get_cmdline_user_args():
		set_clouds(2)
		clouds.set_shared(8)
	if not bench and not capture:
		get_window().files_dropped.connect(import_cloud)
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--cloud-file="):
				import_cloud(PackedStringArray([arg.trim_prefix("--cloud-file=")]))
	if "--transfer-smoke" in OS.get_cmdline_user_args(): check_import()
	if start_mode == "--raynet" or "--raynet" in OS.get_cmdline_user_args():
		set_clouds(2)
		clouds.set_network(2)
		print("Neural cloud enabled, variant ",clouds.network)
		if "--ray-preview" in OS.get_cmdline_user_args(): preview_cloud()
	if not bench and not capture: RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),true)
	print("NEURAL GI ready. ",meta.voxel_count," codes, ",meta.faces," faces, angle ",light)
	if capture: capture_test()
	if probe_test:
		set_clouds(2)
		probe_meter.run(self)
	elif transfer_test: transfer_meter.run(self)
	elif ray_test: ray_meter.run(self)
	elif bench: meter.run(self)

func import_cloud(paths:PackedStringArray) -> void:
	if paths.size()!=1 or not clouds.load_external(paths[0]):
		var notice:=AcceptDialog.new()
		notice.title="无法读取云形"
		notice.dialog_text="请提供单个 256 × 48 × 192 的 R8 密度文件，共 2,359,296 字节。"
		add_child(notice)
		notice.visibility_changed.connect(func():
			if not notice.visible: notice.queue_free())
		notice.popup_centered()
		return
	set_clouds(2)
	if clouds.taps==0: clouds.set_shared(clouds.last_taps)
	hud.queue_redraw()

func check_import() -> void:
	hud.visible=false
	for j in range(20): await RenderingServer.frame_post_draw
	if clouds.shape!=3 or clouds.taps!=8:
		push_error("External input not loaded")
		get_tree().quit(1)
		return
	for i in [1,2]:
		if i==2: import_cloud(PackedStringArray(["res://data/clouds_ring.bin"]))
		for j in range(5): await RenderingServer.frame_post_draw
		var actual:=get_viewport().get_texture().get_image().get_data()
		clouds.set_shape(i)
		for j in range(5): await RenderingServer.frame_post_draw
		if actual!=get_viewport().get_texture().get_image().get_data():
			push_error("External input differs from built-in cloud")
			get_tree().quit(1)
			return
	handle("shape")
	if clouds.shape!=3: push_error("Custom cloud missing from J cycle")
	print("External density load and replacement match built-in renders")
	get_tree().quit()

func preview_cloud() -> void:
	for j in range(14): await RenderingServer.frame_post_draw
	await snap("raynet/preview")
	handle("compare")
	if clouds.network!=0 or clouds.level!=2: push_error("B toggle failed")
	handle("network")
	handle("focus")
	await snap("raynet/compact_preview")
	if clouds.network!=1 or not detail: push_error("N or G toggle failed")
	handle("network")
	handle("clouds")
	if clouds.network!=0 or clouds.level!=2: push_error("C toggle failed")
	get_tree().quit()

func format_count(n:int) -> String:
	return "%d,%03d"%[n/1000,n%1000]

func reframe() -> void:
	camera.size=zoom
	var dir:=Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))
	mat.set_shader_parameter("to_camera",dir)
	clouds.set_direction("to_camera",dir)
	var target:=Vector3(44,28 if wide else 17,35)+Vector3(cos(yaw),0,-sin(yaw))*zoom*.194
	if detail: target=Vector3(7,56,57)
	if pool: target=Vector3(45,9,40)+Vector3(cos(yaw),0,-sin(yaw))*zoom*.194
	camera.look_at_from_position(target+dir*190.,target,Vector3.UP)

func select_cell(p:Vector3i) -> void:
	if not cells.has(p): return
	cell=p
	selected=cells[p]
	values.clear()
	for k in range(16):
		values.append((direct_features if show_sun else features).decode_half(selected*32+k*2))
	mat.set_shader_parameter("selected",selected)
	hud.queue_redraw()

func pick(pos:Vector2) -> void:
	var ray:=camera.project_ray_normal(pos)
	var start:=camera.project_ray_origin(pos)
	var bounds:=AABB(Vector3.ZERO,Vector3(meta.size[0],meta.size[1],meta.size[2]))
	var intersection=bounds.intersects_ray(start,ray)
	if intersection==null: return
	var origin: Vector3=intersection+ray*.0001
	var p:=Vector3i(origin.floor())
	var step:=Vector3i(ray.sign())
	var dt:=Vector3.ONE/ray.abs().max(Vector3.ONE*1e-8)
	var t:Vector3=(Vector3(p)+Vector3(step.max(Vector3i.ZERO))-origin).abs()*dt
	for i in range(256):
		if cells.has(p):
			select_cell(p)
			return
		var axis:=t.min_axis_index()
		p[axis]+=step[axis]
		t[axis]+=dt[axis]

func set_clouds(level:int, adjust:=true) -> void:
	if adjust and level==0: detail=false
	if adjust and level>0: pool=false
	if level==0 and (clouds.network!=0 or clouds.taps!=0): clouds.set_network(0)
	clouds.set_level(level)
	if adjust and wide!=(level>0):
		wide=level>0
		zoom=156. if wide else 109.
		reframe()
	hud.queue_redraw()

func light_dir() -> Vector3:
	if manual: return manual_direction
	return Vector3(lights[light*4],lights[light*4+1],lights[light*4+2])

func dispatch_light() -> void:
	RenderingServer.call_on_render_thread(live.update.bind(-1 if manual else light,light_dir(),1 if exact else 0))

func refresh() -> void:
	mat.set_shader_parameter("to_sun",light_dir())
	mat.set_shader_parameter("reflections",reflections)
	clouds.set_direction("sun_dir",light_dir())
	mat.set_shader_parameter("mode",mode)
	mat.set_shader_parameter("indirect",indirect)
	if mode in [1,2] and loaded_ref!=light:
		var file:=FileAccess.open(G.PATH+"reference.bin",FileAccess.READ)
		var length:=int(meta.faces)*16
		file.seek(light*length)
		var bytes:=file.get_buffer(length)
		var rows:=ceili(float(meta.faces)/Live.WIDTH)
		bytes.resize(rows*Live.WIDTH*16)
		oracle.set_image(Image.create_from_data(Live.WIDTH,rows,false,Image.FORMAT_RGBAF,bytes))
		var direct_file:=FileAccess.open(G.PATH+"direct_reference.bin",FileAccess.READ)
		direct_file.seek(light*int(meta.faces)*4)
		var illum:=direct_file.get_buffer(int(meta.faces)*4)
		illum.resize(rows*Live.WIDTH*4)
		sun_oracle.set_image(Image.create_from_data(Live.WIDTH,rows,false,Image.FORMAT_RF,illum))
		loaded_ref=light
	hud.queue_redraw()

func move_sun(pos:Vector2) -> void:
	var vec:=pos-Vector2(1212,161)
	var az:=fposmod(atan2(vec.x,vec.y),TAU)
	var el:=deg_to_rad(lerpf(74.,18.,clampf(vec.length()/43.,0.,1.)))
	user_angles=[rad_to_deg(az),rad_to_deg(el)]
	var dir:=Vector3(sin(az)*cos(el),sin(el),cos(az)*cos(el))
	manual=true
	cycling=false
	if mode in [1,2]: mode=0
	manual_direction=dir
	dispatch_light()
	refresh()

func switch_light(id:int) -> void:
	manual=false
	light=id
	dispatch_light()
	refresh()

func handle(action:String) -> void:
	var test:=light>=int(meta.train)
	var first:=int(meta.train) if test else 0
	var last:=int(meta.directions) if test else int(meta.train)
	match action:
		"prev","next": switch_light(wrapi(light+(1 if action=="next" else -1),first,last))
		"set": switch_light(0 if test else int(meta.train))
		"clouds":
			if clouds.network!=0 or clouds.taps!=0:
				clouds.set_network(0)
				set_clouds(2)
			else: set_clouds((clouds.level+1)%4)
		"shared":
			set_clouds(2)
			clouds.set_shared(4 if clouds.taps==8 else 8,clouds.analytic)
		"analytic":
			set_clouds(2)
			clouds.set_shared(clouds.last_taps,not clouds.analytic)
		"shared_compare":
			set_clouds(2)
			clouds.set_shared(0 if clouds.taps>0 else clouds.last_taps,clouds.last_analytic)
		"shape":
			set_clouds(2)
			if clouds.network!=0: clouds.set_shared(clouds.last_taps)
			clouds.set_shape((clouds.shape+1)%(4 if clouds.volumes.has(3) else 3))
		"network":
			set_clouds(2)
			clouds.set_network((clouds.network+1)%3)
		"compare":
			set_clouds(2)
			clouds.set_network(0 if clouds.network>0 else 2)
		"pool":
			if clouds.level!=0: set_clouds(0)
			pool=not pool
			zoom=25. if pool else 109.
			pitch=.64 if pool else .53
			yaw=.27 if pool else .46
			reframe()
		"focus":
			if clouds.level==0: set_clouds(2)
			detail=not detail
			zoom=27. if detail else 156.
			reframe()
		"hud": hud.visible=not hud.visible
		"reflections": reflections=not reflections
		"features":
			show_sun=not show_sun
			select_cell(cell)
		"exact":
			exact=not exact
			mode=0
			indirect=false
			dispatch_light()
		"auto":
			cycling=not cycling
			timer=0.
		"indirect":
			if mode==3: mode=0
			indirect=not indirect
		"1","2","3","4":
			mode=int(action)-1
			if mode==2 and exact:
				exact=false
				dispatch_light()
			if manual and mode in [1,2]: switch_light(light)
			if mode==3: indirect=false
		"reset":
			detail=false
			pool=false
			yaw=.46
			pitch=.53
			zoom=156. if wide else 109.
			reframe()
	refresh()

func _input(e:InputEvent) -> void:
	if not running: return
	if e is InputEventKey and e.pressed and not e.echo:
		var actions:={KEY_1:"1",KEY_2:"2",KEY_3:"3",KEY_4:"4",KEY_SPACE:"auto",KEY_LEFT:"prev",KEY_RIGHT:"next",KEY_R:"reset",KEY_I:"indirect",KEY_T:"set",KEY_C:"clouds",KEY_F:"reflections",KEY_V:"features",KEY_D:"exact",KEY_P:"pool",KEY_N:"network",KEY_B:"compare",KEY_G:"focus",KEY_H:"hud",KEY_U:"shared",KEY_M:"shared_compare",KEY_J:"shape",KEY_K:"analytic"}
		if actions.has(e.keycode): handle(actions[e.keycode])
	if e is InputEventMouseMotion:
		hud.update_hover(e.position)
		if sun_drag: move_sun(e.position)
		if dragging:
			yaw-=e.relative.x*.006
			pitch=clampf(pitch+e.relative.y*.005,.08,1.50)
			reframe()
	if e is InputEventMouseButton:
		hud.update_hover(e.position)
		if e.button_index==MOUSE_BUTTON_LEFT:
			if e.pressed:
				if hud.visible and e.position.distance_to(Vector2(1212,161))<50.:
					sun_drag=true
					move_sun(e.position)
				elif hud.visible and hud.hover!="": handle(hud.hover)
				elif not hud.visible or e.position.x<1130:
					dragging=true
					down=e.position
			else:
				if dragging and e.position.distance_to(down)<4: pick(e.position)
				dragging=false
				sun_drag=false
		if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom=clampf(zoom*(.92 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.087),18.,200.)
			reframe()

func _process(delta:float) -> void:
	if running and not bench and not capture:
		gpu_timer+=delta
		var ms:=RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
		if ms>0.: gpu_samples.append(ms)
		if gpu_timer>.55 and not gpu_samples.is_empty():
			gpu_samples.sort()
			gpu_ms=gpu_samples[gpu_samples.size()/2]
			gpu_samples.clear()
			gpu_timer=0.
			hud.queue_redraw()
	if cycling and running:
		timer+=delta
		if timer>.95:
			timer=0.
			handle("next")

func capture_test() -> void:
	for key in ["1","2","3","4","indirect","next"]:
		handle(key)
		for i in range(5): await RenderingServer.frame_post_draw
		if key=="1" or key=="next":
			RenderingServer.call_on_render_thread(live.check_atlas.bind(light,atlas_checked.emit))
			var delta_max:float=await atlas_checked
			print("LIVE ATLAS light=",light," max neural RGB delta=",delta_max)
			if not is_finite(delta_max) or delta_max>0.0001:
				get_tree().quit(6)
				return
		var im:=get_viewport().get_texture().get_image()
		if im.save_png("res://docs/"+key+".png")!=OK:
			get_tree().quit(1)
			return
		print("CAPTURE ",key," ",im.get_size())
	move_sun(Vector2(1185,155))
	for i in range(4): await RenderingServer.frame_post_draw
	if not manual or mode!=0:
		get_tree().quit(4)
		return
	get_viewport().get_texture().get_image().save_png("res://docs/manual.png")
	handle("2")
	if manual:
		get_tree().quit(5)
		return
	handle("1")
	indirect=false
	switch_light(int(meta.train)+1)
	handle("features")
	if show_sun or values[0]!=features.decode_half(selected*32):
		get_tree().quit(7)
		return
	handle("features")
	await snap("neural")
	handle("exact")
	await snap("traced")
	handle("exact")
	set_clouds(2)
	await snap("clouds")
	set_clouds(0)
	hud.visible=false
	mat.set_shader_parameter("selected",-1)
	zoom=46.
	pitch=.43
	yaw=.27
	reframe()
	await snap("reflection")
	handle("reflections")
	await snap("matte")
	handle("reflections")
	yaw=-.57
	reframe()
	await snap("other_view")
	handle("pool")
	await snap("pool_close")
	handle("reflections")
	await snap("pool_flat")
	handle("reflections")
	handle("reset")
	hud.visible=true
	mat.set_shader_parameter("selected",selected)
	var prev:=selected
	pick(camera.unproject_position(Vector3(34.5,8.1,42.5)))
	print("PICK ",cell," id=",selected)
	if selected==prev or values.size()!=16:
		get_tree().quit(2)
		return
	handle("set")
	handle("prev")
	if light!=int(meta.train)-1:
		get_tree().quit(3)
		return
	for i in range(3): await RenderingServer.frame_post_draw
	get_tree().quit(0)

func snap(tag:String) -> void:
	for j in range(6): await RenderingServer.frame_post_draw
	var im:=get_viewport().get_texture().get_image()
	if im.save_png("res://docs/"+tag+".png")!=OK: push_error("Failed screenshot "+tag)
	print("CAPTURE ",tag)

func _exit_tree() -> void:
	running=false
	atlas.texture_rd_rid=RID()
	RenderingServer.call_on_render_thread(live.release)
