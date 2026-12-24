// Directional transmission. This head is independent of scene occupancy.
layout(set=0,binding=5,std430) readonly buffer ShadowCodes { uint z_sun[]; };
layout(set=0,binding=6,std430) readonly buffer ShadowWeights { float sw[]; };
float decode_direct(Face f, vec3 l) {
    vec3 n=normals[int(f.color.w)];
    float d=dot(n,l);
    float c=clamp(.5*(d+sqrt(d*d+.0016))-.001,0.,1.);
    if(c<=0.) return 0.;
    float x[28], a[48], b[32];
    for(int i=0;i<8;i++){
        vec2 v=unpackHalf2x16(z_sun[8*int(f.cell.w)+i]);
        x[i*2]=v.x; x[i*2+1]=v.y;
    }
    vec3 t=3.14159265*l;
    for(int i=0;i<3;i++){
        x[16+i]=n[i]; x[19+i]=l[i]; x[22+i]=sin(t[i]); x[25+i]=cos(t[i]);
    }
    for(int i=0;i<48;i++){
        int off=i*29;
        float h=sw[off+28];
        for(int k=0;k<28;k++) h+=sw[off+k]*x[k];
        a[i]=max(0.,h);
    }
    for(int i=0;i<32;i++){
        int off=1392+i*49;
        float h=sw[off+48];
        for(int k=0;k<48;k++) h+=sw[off+k]*a[k];
        b[i]=max(0.,h);
    }
    float y=sw[2992];
    for(int i=0;i<32;i++) y+=sw[2960+i]*b[i];
    return c/(1.+exp(-y));
}
