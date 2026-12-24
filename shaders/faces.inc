struct Face { vec4 cell; vec4 color; };
const vec3 normals[6]=vec3[6](vec3(1,0,0),vec3(-1,0,0),vec3(0,1,0),vec3(0,-1,0),vec3(0,0,1),vec3(0,0,-1));
layout(std430,set=0,binding=0) readonly buffer Faces { Face face[]; };
