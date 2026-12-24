// Stylized VFX in scene units. Every field is a function of the timeline
// so frame stepping, replay and orbiting a frozen plume are deterministic.
layout(local_size_x=8,local_size_y=8) in;
layout(push_constant,std430) uniform Params {
    vec4 position_time;
    vec4 right_steps;
    vec4 up_extent;
    vec4 forward_gain;
#ifdef VDB_SEQUENCE
    vec4 sequence;
#endif
} pc;
#define eye pc.position_time.xyz
#define time (pc.position_time.w)
#define age max(0.,time-.85)
#define total_steps int(pc.right_steps.w)
#ifdef VDB_SEQUENCE
const vec3 corner=vec3(-4.4,-.2,-4.4);
const vec3 extent=vec3(8.8);
const vec3 bounds=corner+extent;
#else
const vec3 bounds=vec3(5.4,8.4,5.4);
const vec3 corner=vec3(-5.4,0.,-5.4);
const vec3 extent=vec3(10.8,8.4,10.8);
#endif
const vec3 sun_dir=vec3(-.71,.61,-.35);
const float PI=3.14159265;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float pulse(){return smoothstep(.85,.98,time)*exp(-2.8*max(0.,time-.98));}
float active_light(){return smoothstep(.85,1.,time)*exp(-.19*age);}
float head_y(){return .085+1.35*(1.-exp(-1.75*age))+4.67*(1.-exp(-.137*age));}
float plume(){return 1.-exp(-.26*max(0.,age-1.1));}
float bulb(){return .035+1.36*(1.-exp(-2.8*age))+.27*(1.-exp(-.31*age));}
float spread(){return bulb()+1.94*plume();}
vec3 center(){return vec3(.26*plume(),head_y(),-.12*plume());}
vec3 ray_at(vec2 uv){
    vec2 p=(2.*uv-1.)*vec2(1.77777778,-1.)*pc.up_extent.w;
    return normalize(pc.forward_gain.xyz+pc.right_steps.xyz*p.x+pc.up_extent.xyz*p.y);
}
vec2 project(vec3 p){
    vec3 d=p-eye;
    vec2 q=vec2(dot(d,pc.right_steps.xyz)/1.77777778,-dot(d,pc.up_extent.xyz));
    return .5+.5*q/(pc.up_extent.w*max(1.,dot(d,pc.forward_gain.xyz)));
}
vec3 map_point(vec3 p){return (p-corner)/extent;}
float hash(float h){return fract(sin(h*123.47+52.8)*4156.51);}
