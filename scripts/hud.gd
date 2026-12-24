extends Control
const TEXT := Color("ebf2f3")
const MUTED := Color("91a9b7")
const TEAL := Color("72e2c1")
const GOLD := Color("ffc777")
const LINE := Color("294151")
const PANEL := Color("11222f")
var font := SystemFont.new()
var bold := SystemFont.new()
var mono := SystemFont.new()
var app
var hits: Dictionary = {}
var hover := ""
var tip := -1

func _ready() -> void:
	font.font_names=PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"])
	bold.font_names=font.font_names
	bold.font_weight=700
	mono.font_names=PackedStringArray(["Consolas","Menlo","DejaVu Sans Mono"])
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter=Control.MOUSE_FILTER_IGNORE

func box(r: Rect2,c: Color,radius:=9,edge:=Color.TRANSPARENT) -> void:
	var b := StyleBoxFlat.new()
	b.bg_color=c
	b.set_corner_radius_all(radius)
	if edge.a>0:
		b.set_border_width_all(1)
		b.border_color=edge
	draw_style_box(b,r)

func label(x:float,y:float,s:String,size_px:=17,c:=TEXT,type:=0) -> void:
	var f: Font=font if type==0 else (bold if type==1 else mono)
	draw_string(f,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px,c)

func button(x:float,y:float,w:float,h:float,id:String,s:String,active:=false,sz:=16) -> void:
	var r:=Rect2(x,y,w,h)
	hits[id]=r
	box(r,TEAL if active else (Color("294453") if hover==id else Color("1d3342")),7)
	var width:=font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x
	label(x+(w-width)/2.,y+h/2.+sz*.36,s,sz,Color("0b2828") if active else TEXT)

func update_hover(p:Vector2) -> void:
	var target := ""
	for key in hits:
		if hits[key].has_point(p):
			target=key
	var idx := -1
	if Rect2(1166,446,288,106).has_point(p):
		idx=clampi(int((p.x-1166)/18),0,15)
	if hover!=target or tip!=idx:
		hover=target
		tip=idx
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hover!="" else Input.CURSOR_ARROW)
		queue_redraw()

func _draw() -> void:
	hits.clear()
	if app==null: return
	var a=app
	if a.zoom<100.:
		box(Rect2(25,23,557,53),Color("11222fea"),10)
		box(Rect2(25,832,1070,44),Color("11222fea"),10)
	# Luminous cube mark.
	var center:=Vector2(51,50)
	var dx:=Vector2(19,10)
	var dz:=Vector2(-19,10)
	for i in range(3):
		var p:=center-Vector2(0,16-i*7)
		draw_colored_polygon(PackedVector2Array([p,p+dx,p+dx+dz,p+dz]),[Color("278d87"),Color("47bda9"),TEAL][2-i])
	label(86,57,"神经体素光照",26,TEXT,1)
	draw_line(Vector2(264,37),Vector2(264,62),LINE,1)
	label(286,56,"日光庭院",19,MUTED)
	if a.gpu_ms>0.: label(391,56,"视口 GPU %.3f ms"%a.gpu_ms,16,TEAL)
	var modes:=["神经重建","参考光照","误差热图","仅直射"]
	for i in range(4):
		button(607+i*125,31,117,40,str(i+1),str(i+1)+"   "+modes[i],a.mode==i)
	if a.mode==2:
		box(Rect2(33,96,290,64),PANEL,10,LINE)
		label(48,120,"间接光平均绝对误差" if a.indirect else "直射系数绝对误差",15)
		for i in range(160):
			var t:=i/159.
			var low:=Color(.004,.012,.034).lerp(Color(.018,.32,.48),smoothstep(0.,.35,t))
			var high:=Color(.98,.64,.11).lerp(Color(1.,.04,.012),smoothstep(.72,1.,t))
			draw_rect(Rect2(72+i,132,1,9),low.lerp(high,smoothstep(.34,.72,t)).linear_to_srgb())
		label(49,143,"0",14,MUTED,2)
		label(243,143,"0.055+" if a.indirect else "0.16+",14,MUTED,2)
	elif a.indirect:
		box(Rect2(33,96,195,39),PANEL)
		label(48,122,"仅显示天空光与反弹光",15,TEAL)
	button(33,793,150,34,"exact","D  逐光线对照" if a.exact else "D  神经遮挡",a.exact,15)
	button(192,793,156,34,"reflections","F  水面反射",a.reflections,15)
	var cloud_text:String="关闭" if a.clouds.level==0 else "%d 步"%a.clouds.STEPS[a.clouds.level]
	if a.clouds.network!=0 or a.clouds.taps!=0: cloud_text="回到 24 步"
	button(357,793,180,34,"clouds","C  云 · "+cloud_text,a.clouds.level>0 and a.clouds.network==0 and a.clouds.taps==0,15)
	button(690,793,193,34,"network","N  神经云 · "+("关闭" if a.clouds.network==0 or not a.clouds.visible else a.clouds.NAMES[a.clouds.network]),a.clouds.network!=0,15)
	button(892,793,196,34,"compare","B  精细 / 24 步",false,15)
	if a.clouds.level!=0:
		var taps:int=a.clouds.taps
		button(357,750,180,34,"analytic","K  分层 / 网络",a.clouds.analytic,15)
		button(546,750,135,34,"shape","J  云形 · "+a.clouds.TITLES[a.clouds.shape],false,15)
		button(690,750,193,34,"shared","U  纹理读取 · "+("%d 次"%taps if taps else "关闭"),taps>0,15)
		button(892,750,196,34,"shared_compare","M  对照 24 步",false,15)
		button(546,793,135,34,"focus","G  云层特写",a.detail,15)
	else:
		button(546,793,135,34,"pool","P  水池特写",a.pool,15)
	# Sun and validation controls.
	box(Rect2(1140,30,337,840),PANEL,18,LINE)
	label(1165,73,"太阳方向",20,TEXT,1)
	var test: bool=a.light>=int(a.meta.train)
	box(Rect2(1356,48,97,33),Color("203f3b") if test else Color("394036"),7)
	label(1370,70,"自由方向" if a.manual else ("留出测试" if test else "训练样本"),16,TEAL if test else GOLD)
	var angles: Array=a.user_angles if a.manual else a.meta.angles[a.light]
	var center2:=Vector2(1212,161)
	draw_arc(center2,43,0,TAU,80,LINE,2,true)
	draw_line(center2-Vector2(44,0),center2+Vector2(44,0),LINE)
	draw_line(center2-Vector2(0,44),center2+Vector2(0,44),LINE)
	var dir:=Vector2(sin(deg_to_rad(angles[0])),cos(deg_to_rad(angles[0])))
	var radius:=43.*clampf((74.-float(angles[1]))/56.,0.,1.)
	draw_line(center2,center2+dir*42,GOLD,1,true)
	draw_circle(center2+dir*radius,7,GOLD,true,-1,true)
	draw_circle(center2,3,Color("d6b480"))
	label(1285,139,"方位角",16,MUTED)
	label(1362,139,"%3d°"%angles[0],24,GOLD,2)
	label(1285,187,"仰   角",16,MUTED)
	label(1362,187,"%3d°"%angles[1],24,TEXT,2)
	button(1165,226,40,37,"prev","‹",false,24)
	button(1212,226,91,37,"set","测试集" if test else "训练集")
	button(1310,226,94,37,"auto","暂停" if a.cycling else "自动切换",a.cycling)
	button(1411,226,40,37,"next","›",false,24)
	label(1165,292,"拖动圆盘调整光照" if a.manual else "方向  %02d / %02d"%[a.light-int(a.meta.train)+1 if test else a.light+1,int(a.meta.directions-a.meta.train) if test else int(a.meta.train)],15,MUTED)
	button(1340,272,111,33,"indirect","仅间接光",a.indirect,15)
	draw_line(Vector2(1164,324),Vector2(1451,324),LINE)
	button(1165,338,155,38,"features","V  直射特征" if a.show_sun else "V  间接光特征",true,16)
	label(1348,364,"16 × FP16",17,TEAL,2)
	label(1165,399,"#%05d"%a.selected,18,TEXT,2)
	label(1255,399,"[ %d, %d, %d ]"%[a.cell.x,a.cell.y,a.cell.z],17,MUTED,2)
	label(1165,434,"点击模型选取体素，悬停查看数值",15,MUTED)
	var vals: Array=a.values
	var maxmag:=.01
	for val in vals: maxmag=maxf(maxmag,absf(val))
	draw_line(Vector2(1165,499),Vector2(1452,499),Color("537080"),1)
	for i in range(vals.size()):
		var h:float=vals[i]/maxmag*47
		var col:=TEAL if h>0 else GOLD
		if i==tip: col=Color.WHITE
		box(Rect2(1169+i*18,499-maxf(h,0),11,maxf(1.,absf(h))),col,2)
	if tip<0:
		label(1166,577,"01",15,MUTED,2)
		label(1249,577,"正值",14,TEAL)
		label(1327,577,"负值",14,GOLD)
		label(1432,577,"16",15,MUTED,2)
	else:
		label(1165,577,"z[%02d]  =  %+.6f"%[tip,vals[tip]],18,TEXT,2)
	draw_line(Vector2(1164,607),Vector2(1451,607),LINE)
	if (a.clouds.network>0 or a.clouds.taps>0) and a.clouds.visible:
		label(1165,651,("分层合成" if a.clouds.analytic else "共享网络") if a.clouds.taps else "神经云 · "+a.clouds.NAMES[a.clouds.network],20,TEXT,1)
		label(1366,650,"无网络" if a.clouds.analytic else "1 次推理",17,TEAL)
	else:
		label(1165,651,"地表训练",20,TEXT,1)
		label(1360,650,"%.2f s"%(a.sun_stats.seconds+a.stats.train_seconds),18,TEAL,2)
	var total_bytes:float=a.stats.feature_bytes+a.stats.decoder_bytes+a.sun_stats.feature_bytes+a.sun_stats.decoder_bytes
	var items:Array=[["两组特征与权重","%.2f MiB"%(total_bytes/1048576.)],["测试集直射 RMSE","%.5f"%a.sun_stats.held_out.rmse],["测试集间接光 RMSE","%.5f"%a.stats.held_out.rmse],["模型直射 RMSE","--" if a.manual else "%.5f"%a.sun_stats.per_angle[a.light].rmse]]
	if (a.clouds.network>0 or a.clouds.taps>0) and a.clouds.visible: items=a.clouds.cloud_stats()
	for i in range(items.size()):
		label(1165,698+i*43,items[i][0],16,MUTED)
		label(1450-mono.get_string_size(items[i][1],HORIZONTAL_ALIGNMENT_LEFT,-1,19).x,698+i*43,items[i][1],19,TEXT,2)
	label(33,859,"拖动旋转   /   滚轮缩放   /   R 复位   /   拖动太阳圆盘   /   ← → 换光   /   空格自动切换",16,MUTED)
	label(849,859,"H  隐藏面板  /  RDG",16,TEAL,2)
