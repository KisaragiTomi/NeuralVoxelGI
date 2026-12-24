layout(set=0,binding=0) uniform sampler3D field;
const vec3 meters_to_uv=vec3(1./tile_km,1./tile_km,1./depth_km);
vec3 column_start(vec3 ray){
    vec2 bottom=eye.xz+ray.xz*(eye.y/-ray.y);
    return vec3(bottom/tile_km,0.);
}
vec3 column_delta(vec3 ray){
    return vec3(ray.xz*(depth_km/(tile_km*ray.y)),1.);
}
vec2 local_features(vec3 p){
    float d=textureLod(field,p,0.).r;
    if(d<.002)return vec2(0.);
    vec3 dl=sun.xzy*meters_to_uv*(depth_km/24.);
    float od=3.*textureLod(field,p+dl*1.8,0.).r+4.*textureLod(field,p+dl*5.2,0.).r
             +7.*textureLod(field,p+dl*11.,0.).r;
    return vec2(d,d*exp(-.18*od));
}
// Same radiance and optical thickness as the shared decoder's teacher.
// A fractional interval count keeps the sample lattice continuous as
// elevation changes. Both exterior faces have zero density.
vec4 integrate(vec3 ray,float count,float limit){
    vec3 delta=column_delta(ray);
    vec3 origin=column_start(ray);
    float step_y=1./count;
    float ds=3.6*step_y/-ray.y;
    float T=1., moment=0., light=0.;
    int steps=int(ceil(count));
    for(int i=0;i<steps;++i){
        float y=1.-(float(i)+.5)*step_y;
        vec2 z=local_features(origin+delta*y);
        if(z.x>0.){
            float tr=exp(-z.x*ds);
            float w=T*(1.-tr);
            moment+=y*w;
            light+=z.y/z.x*w;
            T*=tr;
            if(T<limit) break;
        }
    }
    float phase=.22*pow(max(dot(ray,sun),0.),3.);
    return vec4((vec3(.17,.25,.38)+phase)*(1.-T)+vec3(.34,.39,.46)*moment+vec3(.68,.57,.41)*light,T);
}
vec4 march(vec3 ray,int count){
    return integrate(ray,float(count),.012);
}
#ifdef STABLE
vec4 stable_march(vec3 ray){
    // Target 33 m horizontal spacing vs. a 36 m density texel.
    float rate=depth_km*length(ray.xz)/(-ray.y*.033);
    return integrate(ray,clamp(rate,48.,384.),.002);
}
#endif
