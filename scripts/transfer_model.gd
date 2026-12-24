extends RefCounted
const G=preload("res://scripts/graph.gd")
const Code=preload("res://scripts/ray_model.gd")
var name:String
var taps:int
var weights:PackedByteArray
var metadata:Dictionary

static func layer_size(k:int) -> Vector2i:
	# The orthographic camera has pitch >= .08 radians. Include the ray
	# footprint even if the center of the slab falls outside the volume.
	var pad:=70 if k==4 else 36
	return Vector2i(256+2*pad,192+2*pad)

func load_data(k:int) -> bool:
	taps=k
	name="transfer"+str(k)
	metadata=JSON.parse_string(FileAccess.get_file_as_string(G.PATH+name+".json"))
	weights=G.read_file(name+"_net")
	return metadata.config[0]==k and weights.size()==int(metadata.weight_bytes)

func decoder() -> String:
	var args:Array[String]=[]
	var inputs:Array[String]=[]
	var accum:=""
	for i in range(taps):
		args.append("vec4 z%d"%i)
		for ch in ["x","y","z","w"]: inputs.append("z%d."%i+ch)
		accum+="sums+=z%d.xy+z%d.zw; moment+=dot(z%d.xz,vec2(%.9f,%.9f));\n"%[i,i,i,(i+.25)/taps,(i+.75)/taps]
	var s:="vec4 decode_ray(vec3 v, vec3 l, "+",".join(args)+"){\nvec2 sums=vec2(0.); float moment=0.;\n"+accum
	s+="""
	float inv=1./max(sums.x,1.e-5);
	float direct=sums.y*inv;
	float height=moment*inv;
	vec2 avg=sums/%d.;
	float mu=dot(v,l);
"""%(2*taps)
	inputs.append_array(["v.y","sqrt(v.y)","mu","l.y","avg.x","avg.y","direct","height"])
	s+=Code.emit_network(inputs,[int(metadata.config[1]),int(metadata.config[2]),4],weights.size())
	return s+"""
	float tau=max(0.,(3.6+.35*block2_0.w)*avg.x);
	float transmission=exp(-tau/v.y);
	vec3 prior=vec3(.17,.25,.38)+vec3(.34,.39,.46)*height+vec3(.68,.57,.41)*direct+.22*pow(max(-mu,0.),3.);
	return vec4(clamp(prior+block2_0.rgb,vec3(0.),vec3(1.5))*(1.-transmission),transmission);
}
"""

# Control experiment. Same descriptors, exact front-to-back composition
# of homogeneous sublayers, no learned weights.
func composite() -> String:
	var args:Array[String]=[]
	for i in range(taps): args.append("vec4 z%d"%i)
	var code:="vec4 decode_ray(vec3 v,vec3 l,"+",".join(args)+"){\n"
	code+="""
	float trans=1.;
	float height=0.;
	float light=0.;
	float ds=3.6/(%d.*v.y);
"""%(taps*2)
	for i in range(taps*2-1,-1,-1):
		code+="""
	{
		vec2 pair=z%d.%s;
		float step_t=exp(-pair.x*ds);
		float weight=trans*(1.-step_t);
		height+=weight*%.9f;
		light+=weight*pair.y/max(pair.x,.00001);
		trans*=step_t;
	}
"""%[i/2,("zw" if i%2==1 else "xy"),(i+.5)/(2*taps)]
	return code+"""
	vec3 ambient=vec3(.17,.25,.38)+.22*pow(max(-dot(v,l),0.),3.);
	return vec4(ambient*(1.-trans)+vec3(.34,.39,.46)*height+vec3(.68,.57,.41)*light,trans);
}
"""

func sampler_code() -> String:
	var size:=layer_size(taps)
	return """
vec4 feature_at(vec2 p,float row){
	vec2 tc=clamp(p*vec2(256.,192.)+%d.,vec2(.5),vec2(%d.,%d.)-.5);
	return textureLod(planes,(tc+vec2(0.,row))/vec2(%d.,%d.),0.);
}
"""%[(size.x-256)/2,size.x,size.y,size.x,taps*size.y]

func sample_args() -> String:
	var size:=layer_size(taps)
	var args:Array[String]=[]
	for i in range(taps):
		args.append("feature_at(mid+slope*(%.9f),%d.)"%[(i+.5)/taps-.5,i*size.y])
	return ",".join(args)

func material(tex:Texture2DRD,analytic:=false) -> ShaderMaterial:
	var code:="""shader_type spatial;
render_mode unshaded,cull_back,depth_draw_never,blend_mix,fog_disabled;
uniform sampler2D planes : filter_linear, repeat_disable;
uniform vec4 coeff[%d];
uniform vec3 sun_dir;
uniform vec3 to_camera;
varying vec3 entry;
void vertex(){entry=VERTEX/vec3(144.,24.,108.)+.5;}
"""%(weights.size()/16)+sampler_code()+(composite() if analytic else decoder())+"""
void fragment(){
	vec2 slope=to_camera.xz/to_camera.y*vec2(24./144.,24./108.);
	vec2 mid=entry.xz+(.5-entry.y)*slope;
"""
	code+="vec4 result=decode_ray(to_camera,sun_dir,"+sample_args()+");\n"
	code+="""
	float opacity=1.-result.w;
	ALBEDO=result.rgb/max(.0001,opacity);
	ALPHA=opacity;
}
"""
	var program:=Shader.new()
	program.code=code
	var m:=ShaderMaterial.new()
	m.shader=program
	var coeff:=PackedVector4Array()
	var vals:=weights.to_float32_array()
	for i in range(0,vals.size(),4): coeff.append(Vector4(vals[i],vals[i+1],vals[i+2],vals[i+3]))
	if not analytic: m.set_shader_parameter("coeff",coeff)
	m.set_shader_parameter("planes",tex)
	return m

func validation_kernel() -> String:
	var args:Array[String]=[]
	for i in range(taps): args.append("rows[base+%d]"%i)
	return """#version 450
layout(local_size_x=64) in;
layout(set=0,binding=0,std430) readonly buffer Net { vec4 coeff[]; };
layout(set=0,binding=1,std430) readonly buffer Probe { vec4 rows[]; };
layout(set=0,binding=2,std430) writeonly buffer Diff { vec4 errors[]; };
"""+decoder()+"""
void main(){
	int i=int(gl_GlobalInvocationID.x);
	int base=i*%d;
	int j=base+%d;
	vec4 r=decode_ray(rows[j].xyz,vec3(rows[j].w,rows[j+1].xy),%s);
	errors[i]=abs(vec4(r.xyz,1.-r.w)-rows[j+2]);
}
"""%[taps+3,taps,",".join(args)]
