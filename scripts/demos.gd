extends Control

const SCENES := ["main", "main", "main", "main", "sky", "blast", "vdb"]
const MODES := ["", "--clouds", "--raynet", "--transfer"]
const NAMES := ["日光庭院", "云层预览", "神经云对照", "跨云形对照", "云海飞行", "核爆云渲染", "核爆 VDB"]
const NOTES := [
	"体素光照、遮挡与水面反射", "24 步半透明体积云", "整段射线一次推理  ·  B 对照",
	"共享网络与分层合成  ·  J 换云形", "透视巡航  ·  6 / 8 对照远景稳定性", "程序化烟火  ·  开场有亮闪，L 减光"
]
const COVERS := ["1", "1920x1080_24", "raynet/close_fine", "transfer/ring_wide_tap8", "sky/dawn_ref128", "blast/crown_fine"]
const SOURCE := "https://www.youtube.com/watch?v=1DaaI_QmgjY"
const ACCENT := Color("78e2c8")
const MUTED := Color("adc2d2")
var font := SystemFont.new()
var images: Array[ImageTexture] = []
var active
var hover := -1
var local_vdb := false
var checking := false
var previous_fps := 0

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	checking = "--demo-check" in args
	if not args.is_empty() and not checking:
		# Preserve the original courtyard automation and benchmark command line.
		get_tree().change_scene_to_file.call_deferred("res://main.tscn")
		return
	previous_fps = Engine.max_fps
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
	local_vdb = has_cache()
	for path in COVERS:
		var img := Image.load_from_file("res://docs/" + path + ".png")
		if img == null:
			images.append(null)
			continue
		img.resize(920, roundi(920.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_LANCZOS)
		images.append(ImageTexture.create_from_image(img))
	if checking: check_demos.call_deferred()

func has_cache() -> bool:
	if not FileAccess.file_exists("res://vdb.tscn"): return false
	for i in range(300):
		if not FileAccess.file_exists("res://data/raffo/%04d.zst" % i): return false
	return true

func card(i: int) -> Rect2:
	if i == 6: return Rect2(60, 766, 1380, 78)
	return Rect2(60 + (i % 3) * 466, 132 + floori(i / 3.0) * 317, 448, 298)

func origin() -> Vector2:
	return (size - Vector2(1500, 900)) * 0.5

func label(at: Vector2, value: String, px: int, color := Color.WHITE) -> void:
	draw_string(font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)

func _draw() -> void:
	if active != null or images.is_empty(): return
	draw_rect(Rect2(Vector2.ZERO, size), Color("0c1219"))
	draw_set_transform(origin())
	label(Vector2(60, 70), "Neural Voxel GI", 40)
	label(Vector2(62, 104), "GODOT  RDG     /     实时渲染实验", 17, ACCENT)
	label(Vector2(1070, 82), "数字键 1–7 或点击进入     ·     Esc 返回", 20, MUTED)
	for i in range(7):
		var r := card(i)
		var p := r.position
		draw_rect(r, Color("1f3540") if i == hover else Color("14212c"))
		draw_rect(r, ACCENT if i == hover else Color("2a3c4b"), false, 2)
		if i == 6:
			label(p + Vector2(20, 49), "07", 22, ACCENT)
			label(p + Vector2(76, 49), NAMES[i], 24)
			label(p + Vector2(280, 49), "Raffo VFX    /    本地缓存可用，开场有亮闪" if local_vdb else "Raffo VFX    /    仅提供原作者来源", 19, MUTED)
			label(p + Vector2(1190, 48), "播放本地序列" if local_vdb else "查看来源  ↗", 20, ACCENT)
			continue
		var tex := images[i]
		if tex:
			var frame := Rect2(p + Vector2(1, 1), Vector2(446, 200))
			var crop := Vector2(tex.get_width(), tex.get_width() * frame.size.y / frame.size.x)
			draw_texture_rect_region(tex, frame, Rect2((tex.get_size() - crop) * 0.5, crop))
		label(p + Vector2(20, 239), "%02d" % (i + 1), 21, ACCENT)
		label(p + Vector2(72, 239), NAMES[i], 24)
		label(p + Vector2(20, 274), NOTES[i], 18, MUTED if i < 5 else Color("ffd192"))

func _input(event: InputEvent) -> void:
	if checking or images.is_empty(): return
	if active != null:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			back.call_deferred()
		return
	var index := -1
	if event is InputEventMouse:
		for i in range(7):
			if card(i).has_point(event.position - origin()): index = i
		if hover != index:
			hover = index
			queue_redraw()
		if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed): return
	elif event is InputEventKey and event.pressed and not event.echo:
		index = event.keycode - KEY_1
	if index >= 0 and index < 7:
		get_viewport().set_input_as_handled()
		launch.call_deferred(index)

func launch(i: int) -> void:
	if active != null: return
	if i == 6 and not local_vdb:
		OS.shell_open(SOURCE)
		return
	active = load("res://%s.tscn" % SCENES[i]).instantiate()
	if i < MODES.size(): active.start_mode = MODES[i]
	add_child(active)
	queue_redraw()

func back() -> void:
	if active == null: return
	active.queue_free()
	active = null
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), false)
	Engine.max_fps = previous_fps
	hover = -1
	queue_redraw()

func is_running(i: int) -> bool:
	match i:
		0: return active.running
		1: return active.running and active.clouds.level == 2 and active.clouds.network == 0
		2: return active.running and active.clouds.network == 2
		3: return active.running and active.clouds.taps == 8 and active.clouds.shared.has(8)
		4: return active.ready_to_draw
		_: return active.started

func check_demos() -> void:
	await RenderingServer.frame_post_draw
	if DirAccess.dir_exists_absolute("res://logs"):
		get_viewport().get_texture().get_image().save_png("res://logs/menu.png")
	if images.has(null):
		get_tree().quit(1)
		return
	for i in range(7 if local_vdb else 6):
		launch(i)
		var deadline := Time.get_ticks_msec() + 12000
		while not is_running(i):
			if Time.get_ticks_msec() > deadline:
				push_error("Demo startup timeout: " + NAMES[i])
				get_tree().quit(1)
				return
			await get_tree().process_frame
		if i == 0:
			active.handle("2")
			await RenderingServer.frame_post_draw
			active.handle("3")
		for frame in range(10): await RenderingServer.frame_post_draw
		print("Demo ready: ", NAMES[i])
		back()
		for frame in range(3): await RenderingServer.frame_post_draw
	print("Demo menu OK. Local VDB: ", local_vdb)
	get_tree().quit()
