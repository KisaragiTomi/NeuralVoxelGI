extends RefCounted
# Specialize the two fixed layer widths at load time. The generated fragment
# shader has one texture lookup per feature plane and one unrolled forward pass.
const G=preload("res://scripts/graph.gd")
var cfg:Array
var name:String
var weights:PackedByteArray
var atlas:PackedByteArray

func load_data(key:String) -> bool:
	name="ray_"+key
	var metadata:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(G.PATH+name+".json"))
	cfg=metadata.config.map(func(v): return int(v))
	weights=G.read_file(name+"_net")
	atlas=G.read_file(name+"_atlas")
	return weights.size()==int(metadata.weight_bytes) and atlas.size()==int(metadata.atlas_bytes)

func body() -> String:
	var layers:int=cfg[0]
	var width:int=cfg[1]
	var height:int=cfg[2]
	var s:="vec4 reconstruct(vec2 mid,vec3 viewdir,vec3 lightdir){\n"
	s+="vec2 slope=viewdir.xz/viewdir.y*vec2(24./144.,24./108.);\n"
	var inputs:Array[String]=[]
	var skips:Array[String]=[]
	for j in range(layers):
		var y:=(j+.5)/float(layers)-.5
		# One replicated border texel on each side, including between atlas rows.
		s+="vec2 z%d=feature_at(clamp(mid+slope*(%.9f),vec2(0.),vec2(1.))*vec2(%d.,%d.)+vec2(1.,%d.));\n"%[j,y,width,height,1+j*(height+2)]
		inputs.append("z%d.x"%j)
		inputs.append("z%d.y"%j)
		skips.append("z%d.x"%j)
	inputs.append_array(["viewdir.x","viewdir.y","viewdir.z","lightdir.x","lightdir.y","lightdir.z","dot(viewdir,lightdir)","sqrt(viewdir.y)"])
	s+=emit_network(inputs,[cfg[3],cfg[4],4],weights.size())
	s+="float tau=%.9f*(%s)+.35*block2_0.w;\n"%[3.6/layers,"+".join(skips)]
	s+="float transmission=exp(-max(tau,0.)/max(.04,viewdir.y));\n"
	s+="return vec4(clamp(block2_0.xyz,vec3(0.),vec3(1.5))*(1.-transmission),transmission);\n}\n"
	return s

func material() -> ShaderMaterial:
	var w:int=cfg[1]+2
	var h:int=(cfg[2]+2)*cfg[0]
	var program:=Shader.new()
	program.code="""shader_type spatial;
render_mode unshaded,cull_back,depth_draw_never,blend_mix,fog_disabled;
uniform sampler2D planes : filter_linear, repeat_disable;
uniform vec4 coeff[%d];
uniform vec3 sun_dir;
uniform vec3 to_camera;
varying vec3 entry;
vec2 feature_at(vec2 p){return textureLod(planes,p/vec2(%d.,%d.),0.).rg;}
void vertex(){entry=VERTEX/vec3(144.,24.,108.)+.5;}
"""%[weights.size()/16,w,h]+body()+"""
void fragment(){
	vec2 mid=entry.xz+(.5-entry.y)*to_camera.xz/to_camera.y*vec2(24./144.,24./108.);
	vec4 result=reconstruct(mid,to_camera,sun_dir);
	float opacity=1.-result.w;
	ALBEDO=result.rgb/max(.0001,opacity);
	ALPHA=opacity;
}
"""
	var m:=ShaderMaterial.new()
	m.shader=program
	var coeff:=PackedVector4Array()
	var vals:=weights.to_float32_array()
	for i in range(0,vals.size(),4): coeff.append(Vector4(vals[i],vals[i+1],vals[i+2],vals[i+3]))
	m.set_shader_parameter("coeff",coeff)
	var image:=Image.create_from_data(w,h,false,Image.FORMAT_RGH,atlas)
	m.set_shader_parameter("planes",ImageTexture.create_from_image(image))
	return m

func validation_kernel() -> String:
	var header:="""#version 450
layout(local_size_x=64) in;
layout(set=0,binding=0,std430) readonly buffer Atlas { uint texels[]; };
layout(set=0,binding=1,std430) readonly buffer Net { vec4 coeff[]; };
layout(set=0,binding=2,std430) readonly buffer Probe { float rows[]; };
layout(set=0,binding=3,std430) writeonly buffer Diff { vec4 errors[]; };
vec2 feature_at(vec2 p){
	vec2 a=fract(p-.5);
	ivec2 b=ivec2(floor(p-.5));
	int width=%d;
	int i=b.y*width+b.x;
	vec2 y0=mix(unpackHalf2x16(texels[i]),unpackHalf2x16(texels[i+1]),a.x);
	vec2 y1=mix(unpackHalf2x16(texels[i+width]),unpackHalf2x16(texels[i+width+1]),a.x);
	return mix(y0,y1,a.y);
}
"""%(cfg[1]+2)
	return header+body()+"""
void main(){
	int i=int(gl_GlobalInvocationID.x);
	if(i>=8192) return;
	int j=i*12;
	vec4 r=reconstruct(vec2(rows[j],rows[j+1]),vec3(rows[j+2],rows[j+3],rows[j+4]),vec3(rows[j+5],rows[j+6],rows[j+7]));
	errors[i]=abs(vec4(r.xyz,1.-r.w)-vec4(rows[j+8],rows[j+9],rows[j+10],rows[j+11]));
}
"""

static func emit_network(inputs:Array[String],widths:Array,byte_count:int) -> String:
	var s:=""
	var offset:=0
	var layer:=0
	for channels in widths:
		var outputs:Array[String]=[]
		for b in range(int(channels)/4):
			var symbol:="block%d_%d"%[layer,b]
			s+="vec4 %s=coeff[%d];\n"%[symbol,offset+inputs.size()]
			for x in inputs:
				s+="%s+=coeff[%d]*%s;\n"%[symbol,offset,x]
				offset+=1
			offset+=1
			if layer!=2: s+="%s=max(%s,vec4(0.));\n"%[symbol,symbol]
			for c in ["x","y","z","w"]: outputs.append(symbol+"."+c)
		inputs=outputs
		layer+=1
	assert(offset*16==byte_count)
	return s
