extends Control
const INK:=Color("101e30ef")
const WHITE:=Color("f6f7fc")
const SOFT:=Color("b5cadb")
const GOLD:=Color("ffcf93")
const BLUE:=Color("93e7de")
var app
var font:=SystemFont.new()
var bold:=SystemFont.new()
var mono:=SystemFont.new()
var hits:Dictionary={}
var hot:=""

func _ready() -> void:
	font.font_names=PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"])
	bold.font_names=font.font_names
	bold.font_weight=700
	mono.font_names=PackedStringArray(["Consolas","DejaVu Sans Mono"])
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter=Control.MOUSE_FILTER_IGNORE

func hit(pos:Vector2) -> String:
	for id in hits:
		if hits[id].has_point(pos): return id
	return ""

func hover(pos:Vector2) -> void:
	var id:=hit(pos)
	if id!=hot:
		hot=id
		queue_redraw()

func box(rect:Rect2,c:Color,r:=10) -> void:
	var style:=StyleBoxFlat.new()
	style.set_corner_radius_all(r)
	style.bg_color=c
	draw_style_box(style,rect)

func label(x:float,y:float,s:String,sz:int,c:Color,f:Font) -> void:
	draw_string(f,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,-1.,sz,c)

func button(x:float,y:float,w:float,id:String,s:String,active:=false) -> void:
	var rect:=Rect2(x,y,w,36)
	hits[id]=rect
	box(rect,BLUE if active else (Color("3b576d") if hot==id else Color("24374a")),7)
	var width:=font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1.,16).x
	label(x+(w-width)*.5,y+24.,s,16,INK if active else WHITE,font)

func _draw() -> void:
	hits.clear()
	box(Rect2(30,26,355,72),INK,16)
	var origin:=Vector2(71,66)
	draw_circle(origin-Vector2(0,9),10,GOLD)
	for i in range(3):
		var p:=origin+Vector2(0,i*6)
		draw_line(p+Vector2(-23+i*4,0),p+Vector2(23-i*4,0),BLUE,2.,true)
	label(112,58,"云海飞行",23,WHITE,bold)
	label(112,82,"CLOUD  /  RDG",13,SOFT,mono)
	draw_line(Vector2(254,42),Vector2(254,82),Color("405267"),1.)
	label(276,56,"距云顶",14,SOFT,font)
	label(276,82,"%.0f m"%((app.eye.y-1.2)*1000.),19,GOLD,mono)
	var right:=size.x-334.
	box(Rect2(right,26,304,72),INK,16)
	label(right+20,55,"GPU   1080p",15,SOFT,mono)
	label(right+20,81,"%.3f ms"%app.gpu_ms if app.gpu_ms>0. else "—",20,BLUE,mono)
	label(right+166,55,"透射率 T" if app.inspect_t else app.TITLES[app.mode],16,WHITE,bold)
	label(right+166,81,"已暂停" if app.stopped else ("自动巡航" if app.flying else "手动视角"),15,GOLD,font)
	var x:=(size.x-1184.)*.5
	var y:=size.y-149.
	box(Rect2(x-16,y-14,1216,143),INK,18)
	var names:=["0   晴空","1   24 步","2   网络 4","3   网络 8","4   分层 4","5   分层 8","6   原版 48 步","7   128 步","8   远景稳定"]
	for i in range(names.size()): button(x+i*132.5,y,124.5,str(i),names[i],i==app.mode)
	var options:=[
		["pause","空格  继续" if app.stopped else "空格  暂停",app.stopped],
		["flight","F   巡航",app.flying],["wind","C   风场",app.wind],
		["interpolate","I   插值" if app.streaming else "I   全量",app.streaming],
		["pose","V   换机位",false],["compare","M   对照 24 步",false],
		["t","T   透射率",app.inspect_t],["hud","H   隐藏",false]]
	for i in range(options.size()):
		var o:Array=options[i]
		button(x+i*149.,y+44.,141.,o[0],o[1],o[2])
	label(x+5,y+107,"拖动转向     滚轮变焦     WASD 移动     Q / E 升降     Shift 加速     方向键调整太阳     R 复位",15,SOFT,font)
	label(x+962,y+107,"512 × 512 × 48   /   R8",15,BLUE,mono)
