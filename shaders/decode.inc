layout(set=0,binding=3,std430) readonly buffer Codes { uint code[]; };
layout(set=0,binding=4,std430) readonly buffer Weights { float w[]; };
vec3 decode(Face f,vec3 light){
    float x[22], a[32], b[32];
    int row=int(f.cell.w)*8;
    for(int k=0;k<8;++k){
        vec2 z=unpackHalf2x16(code[row+k]);
        x[2*k]=z.x; x[2*k+1]=z.y;
    }
    vec3 n=normals[int(f.color.w)];
    for(int k=0;k<3;++k){ x[16+k]=n[k]; x[19+k]=light[k]; }
    for(int i=0;i<32;++i){
        int base=i*23;
        float t=w[base+22];
        for(int k=0;k<22;++k) t+=w[base+k]*x[k];
        a[i]=max(0.,t);
    }
    for(int i=0;i<32;++i){
        int base=736+i*33;
        float t=w[base+32];
        for(int k=0;k<32;++k) t+=w[base+k]*a[k];
        b[i]=max(0.,t);
    }
    vec3 rgb;
    for(int c=0;c<3;++c){
        int base=1792+c*33;
        float t=w[base+32];
        for(int k=0;k<32;++k) t+=w[base+k]*b[k];
        rgb[c]=max(0.,t);
    }
    return rgb;
}
