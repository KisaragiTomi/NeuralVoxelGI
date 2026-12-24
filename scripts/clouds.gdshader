shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, blend_mix, fog_disabled;
uniform sampler3D density_tex : filter_linear, repeat_disable;
uniform vec3 sun_dir;
uniform vec3 to_camera;
uniform int steps=24;
uniform float extinction=.15;
varying vec3 entry;
const vec3 SIZE=vec3(144.,24.,108.);
void vertex(){
	entry=VERTEX/SIZE+.5;
}
void fragment(){
	vec3 d=-to_camera/SIZE;
	vec3 t=(step(vec3(0.),d)-entry)/(d+vec3(1.e-9));
	float length_world=max(0.,min(t.x,min(t.y,t.z)));
	float ds=length_world/float(steps);
	vec3 dl=sun_dir/SIZE;
	vec3 p=entry+d*(.5*ds);
	vec3 color=vec3(0.);
	float transmittance=1.;
	float phase=.22*pow(max(dot(sun_dir,-to_camera),0.),3.);
	for(int i=0;i<steps;++i){
		float density=textureLod(density_tex,p,0.).r;
		if(density>.002){
			float optical=textureLod(density_tex,p+dl*1.8,0.).r*3.;
			optical+=textureLod(density_tex,p+dl*5.2,0.).r*4.;
			optical+=textureLod(density_tex,p+dl*11.,0.).r*7.;
			float sunlight=exp(-optical*extinction*1.2);
			vec3 ambient=mix(vec3(.17,.25,.38),vec3(.51,.64,.84),p.y);
			vec3 radiance=ambient+vec3(.68,.57,.41)*sunlight+phase;
			float a=1.-exp(-extinction*ds*density);
			color+=radiance*a*transmittance;
			transmittance*=1.-a;
			if(transmittance<.012) break;
		}
		p+=d*ds;
	}
	ALBEDO=color/max(.0001,1.-transmittance);
	ALPHA=1.-transmittance;
}
