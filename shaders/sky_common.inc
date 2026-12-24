#ifdef ROW_GROUP
// Adjacent rays at similar elevations have similar loop lengths.
layout(local_size_x=32,local_size_y=2) in;
#else
layout(local_size_x=8,local_size_y=8) in;
#endif
layout(push_constant,std430) uniform Parameters {
    vec4 eye_time;
    vec4 right_extent;
    vec4 up_extent;
    vec4 forward_coverage;
    vec4 sun_haze;
} pc;
#define eye pc.eye_time.xyz
#define seconds pc.eye_time.w
#define sun pc.sun_haze.xyz
#define coverage pc.forward_coverage.w
const float depth_km=1.2;
const float tile_km=18.432;
vec3 ray_at(vec2 uv){
    vec2 p=2.*uv-1.;
    return normalize(pc.forward_coverage.xyz + pc.right_extent.xyz*pc.right_extent.w*p.x
                     - pc.up_extent.xyz*pc.up_extent.w*p.y);
}
