layout(std430,set=0,binding=1) readonly buffer Occupancy { uint solid[]; };
layout(std430,set=0,binding=2) readonly buffer Sun { vec4 sun[]; };
// Exit the emitting face, then traverse the grid with a 3D DDA.
int trace_grid(vec3 origin, vec3 dir){
    ivec3 p=ivec3(floor(origin)), s=ivec3(sign(dir));
    vec3 inv=1.0/max(abs(dir),vec3(1e-8));
    vec3 t=(mix(fract(origin),1.-fract(origin),greaterThan(dir,vec3(0))))*inv;
    int side=0;
    for(int i=0;i<GRID.x+GRID.y+GRID.z;++i){
        if(any(lessThan(p,ivec3(0)))||any(greaterThanEqual(p,GRID))) return -1;
        int index=p.x+GRID.x*(p.y+GRID.y*p.z);
        if(solid[index]!=0u) return index*6+side;
        int a=t.x<t.y ? (t.x<t.z ? 0:2) : (t.y<t.z ? 1:2);
        p[a]+=s[a]; t[a]+=inv[a]; side=2*a+(s[a]>0 ? 1:0);
    }
    return -1;
}
vec3 origin_for(Face f){return f.cell.xyz+.5+.501*normals[int(f.color.w)];}
mat3 frame(vec3 n){
    vec3 u=normalize(cross(n,abs(n.y)>.95 ? vec3(1,0,0):vec3(0,1,0)));
    return mat3(u,cross(n,u),n);
}
vec3 direct_light(Face f,vec3 L){
    vec3 n=normals[int(f.color.w)];
    if(dot(n,L)<-.10) return vec3(0);
    mat3 basis=frame(L);
    float energy=0.;
    for(int i=0;i<SOFT;i++){
        float a=2.39996323*float(i);
        vec2 disk=vec2(cos(a),sin(a))*sqrt((float(i)+.5)/float(SOFT));
        vec3 d=normalize(basis*vec3(.095*disk,1));
        float cosine=dot(n,d);
        if(cosine>0. && trace_grid(origin_for(f),d)==-1) energy+=cosine;
    }
    return vec3(1.70,1.41,1.04)*energy/float(SOFT);
}
