shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform sampler2D neural : filter_nearest, repeat_disable;
uniform sampler2D oracle : filter_nearest, repeat_disable;
uniform sampler2D sun_oracle : filter_nearest, repeat_disable;
uniform sampler2D voxel_map : filter_nearest, repeat_disable;
uniform sampler2D material_map : filter_nearest, repeat_disable;
uniform ivec3 dims;
uniform vec3 to_camera;
uniform vec3 to_sun;
uniform int mode = 0;
uniform int selected = -1;
uniform bool indirect = false;
uniform bool reflections = true;
uniform float exposure = 1.1;
varying flat float face_id;
varying flat float voxel_id;
varying vec3 point;
varying flat vec3 axis;
const vec3 SUN=vec3(1.70,1.41,1.04);
void vertex(){
	face_id=UV.x;
	voxel_id=UV.y;
	point=VERTEX;
	axis=round(NORMAL);
}
vec4 light_at(ivec2 p){
	if(mode==1) return vec4(texelFetch(oracle,p,0).xyz,texelFetch(sun_oracle,p,0).r);
	return texelFetch(neural,p,0);
}
vec3 pool_ray(vec3 origin,vec3 ray){
	ivec3 v=ivec3(floor(origin)),sgn=ivec3(sign(ray));
	vec3 dt=1.0/max(vec3(.000001),abs(ray));
	vec3 t=mix(fract(origin),1.-fract(origin),greaterThan(ray,vec3(0.)))*dt;
	int side=3;
	for(int step=0;step<214;step++){
		if(any(lessThan(v,ivec3(0)))||any(greaterThanEqual(v,dims))) break;
		int word=int(texelFetch(voxel_map,ivec2(v.x,v.z*dims.y+v.y),0).r);
		if(word!=0 && (word & (1<<side))!=0) {
			int mask=word & ((1<<side)-1);
			int id=word>>6;
			for(int k=0;k<5;k++) id+=(mask>>k)&1;
			ivec2 p=ivec2(id%256,id/256);
			vec4 hit=light_at(p);
			return texelFetch(material_map,p,0).rgb*(hit.rgb+SUN*hit.a);
		}
		int a=t.x<t.y ? (t.x<t.z ? 0:2) : (t.y<t.z ? 1:2);
		v[a]+=sgn[a];
		t[a]+=dt[a];
		side=a*2+(sgn[a]>0 ? 1:0);
	}
	return mix(vec3(.66,.86,1.02),vec3(.15,.38,.71),clamp(ray.y,0.,1.));
}
vec3 reflect_light(vec3 base,vec3 n,vec3 view,float energy){
	bool pool=n.y>.99 && abs(point.y-8.)<.01 && point.x>=30. && point.x<60. && point.z>=31. && point.z<51.;
	vec3 norm=n;
	if(pool){
		vec2 p=point.xz;
		vec2 tilt=vec2(sin(p.x*2.4+p.y*.56)+.65*cos(p.y*3.7),cos(p.y*1.8+p.x*.8)+.5*sin(p.x*4.4))*.013;
		norm=normalize(vec3(tilt.x,1.,tilt.y));
	}
	vec3 r=reflect(-view,norm);
	float fresnel=pow(1.-clamp(dot(norm,view),0.,1.),5.);
	float facing=clamp(energy/max(.055,dot(n,to_sun)),0.,1.);
	float shine=pow(max(0.,dot(r,to_sun)),pool ? 230.:32.)*facing;
	if(pool){
		vec3 reflected=pool_ray(point+vec3(0,.002,0),r);
		base=mix(base*.63,reflected,.32+.58*fresnel);
	}
	return base+SUN*(pool ? 3.1:.065)*shine;
}
void fragment(){
	int id=int(face_id+.5);
	ivec2 p=ivec2(id%256,id/256);
	vec4 baked=light_at(p);
	vec3 direct=indirect ? vec3(0.) : SUN*baked.w;
	vec3 gi=mode==3 ? vec3(0.):baked.rgb;
	vec3 c=COLOR.rgb*(direct+gi);
	if(reflections && !indirect && mode<=1) c=reflect_light(c,axis,to_camera,baked.w);
	c*=exposure;
	c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
	if(mode==2){
		float e=abs(baked.w-texelFetch(sun_oracle,p,0).r)/.16;
		if(indirect) e=dot(abs(gi-texelFetch(oracle,p,0).rgb),vec3(1./3.))/.055;
		vec3 cold=mix(vec3(.004,.012,.034),vec3(.018,.32,.48),smoothstep(0.,.35,e));
		vec3 hot=mix(vec3(.98,.64,.11),vec3(1.,.04,.012),smoothstep(.72,1.,e));
		c=mix(cold,hot,smoothstep(.34,.72,e));
	}
	if(int(voxel_id+.5)==selected && mode!=2) c=mix(c,vec3(.06,1.,.75),.84);
	ALBEDO=clamp(c,vec3(0.),vec3(1.));
}
