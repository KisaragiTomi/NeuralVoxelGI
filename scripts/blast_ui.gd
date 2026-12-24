extends Control
const INK:=Color("10171ff0")
const WHITE:=Color("f6f7fc")
const SOFT:=Color("b3bfcb")
const GOLD:=Color("ffcf93")
const BLUE:=Color("ffb467")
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
	box(rect,BLUE if active else (Color("3b576d") if hot==id else Color("27313c")),7)
	var width:=font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1.,16).x
	label(x+(w-width)*.5,y+24.,s,16,INK if active else WHITE,font)

func seek(x:float) -> float:
	var r:Rect2=hits.timeline
	return app.DURATION*clampf((x-r.position.x)/r.size.x,0.,1.)

func _draw() -> void:
	hits.clear()
	box(Rect2(30,26,313,70),INK,13)
	var c:=Vector2(66,61)
	for i in range(12):
		var v:=Vector2.from_angle(i*TAU/12.)
		draw_line(c+v*10.,c+v*(22 if i%3==0 else 16),BLUE,2.,true)
	draw_circle(c,6.,GOLD)
	label(107,57,"核爆云",23,WHITE,bold)
	label(108,79,"VDB  /  300 F" if app.vdb_mode else "VOLUME   /   01",14,SOFT,mono)
	draw_line(Vector2(232,40),Vector2(232,82),Color("434853"),1.)
	label(251,66,app.phase(),17,GOLD,bold)
	var right:=size.x-291.
	box(Rect2(right,26,261,70),INK,13)
	label(right+18,53,"GPU   /   1080p",15,SOFT,mono)
	label(right+18,78,"%.3f ms"%app.gpu_ms if app.gpu_ms>0. else "…",20,BLUE,mono)
	label(right+164,54,app.LABELS[app.quality],17,WHITE,bold)
	label(right+164,78,"%d 步/宽"%app.steps[app.quality],15,SOFT,font)
	var x:=(size.x-1248.)*.5
	var y:=size.y-128.
	box(Rect2(x-16,y-13,1280,122),INK,16)
	button(x,y,134,"play","空格  "+("重播" if app.clock>=app.DURATION else ("暂停" if app.playing else "播放")),true)
	button(x+143,y,94,"rewind","R   重播")
	button(x+246,y,114,"slow","S   0.25×",app.speed<1.)
	button(x+369,y,112,"peak","G   云冠")
	button(x+490,y,116,"dim","L   减光",app.reduced)
	for i in range(3): button(x+627+124*i,y,115,str(i+1),"%d   "%(i+1)+app.LABELS[i],app.quality==i)
	button(x+1002,y,130,"reset","V   镜头复位")
	button(x+1141,y,107,"hide","H   隐藏")
	var start:=x+9.
	var end:=x+1075.
	var p:=lerpf(start,end,app.clock/app.DURATION)
	var yy:=y+59.
	hits.timeline=Rect2(start,yy-14,end-start,28)
	draw_line(Vector2(start,yy),Vector2(end,yy),Color("485564"),4.)
	draw_line(Vector2(start,yy),Vector2(p,yy),GOLD,4.)
	for t in app.MARKS:
		var mark:=lerpf(start,end,t/app.DURATION)
		draw_circle(Vector2(mark,yy),3.5,WHITE)
	draw_circle(Vector2(p,yy),7.,BLUE)
	label(x+1099,y+65,"%05.2f / 15.00 s"%app.clock,17,WHITE,mono)
	label(x+7,y+91,"拖动旋转　 /　 滚轮缩放　 /　 ← → 逐帧　 /　 点击或拖动时间轴",15,SOFT,font)
	label(x+1000,y+91,("352³   VDB    %03d / 300"%(app.source_base()+1)) if app.vdb_mode else "224 × 192 × 224    RGBA",15,SOFT,mono)
