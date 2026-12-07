shader_type spatial;
render_mode blend_mix, cull_disabled;
uniform vec4 shallow_color : source_color = vec4(0.28,0.48,0.45,1.0);
uniform vec4 deep_color : source_color = vec4(0.07,0.25,0.30,1.0);
uniform float wave_height : hint_range(0.0,0.1) = 0.025;
uniform vec3 plane_origin=vec3(0,0,20);
uniform vec3 plane_normal=vec3(0,1,-0.06);
varying vec3 world_pos;
void vertex(){
 vec3 p=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 VERTEX.y+=wave_height*(sin(p.x*1.5+TIME*1.1)+cos(p.z*1.8+TIME*0.9));
 world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}
void fragment(){
 float ground=plane_origin.y-(plane_normal.x*(world_pos.x-plane_origin.x)+plane_normal.z*(world_pos.z-plane_origin.z))/max(plane_normal.y,0.15);
 float depth=max(0.0,world_pos.y-ground);
 float foam=(1.0-smoothstep(0.01,0.18,depth))*smoothstep(-0.5,0.6,sin(world_pos.x*5.0+world_pos.z*3.0-TIME*2.0));
 float dx=wave_height*1.5*cos(world_pos.x*1.5+TIME*1.1);
 float dz=-wave_height*1.8*sin(world_pos.z*1.8+TIME*0.9);
 NORMAL=normalize((VIEW_MATRIX*vec4(normalize(vec3(-dx,1.0,-dz)),0.0)).xyz);
 ALBEDO=mix(mix(shallow_color.rgb,deep_color.rgb,smoothstep(0.0,2.0,depth)),vec3(0.79,0.85,0.77),foam*0.55);
 ROUGHNESS=0.19+foam*0.3;
 SPECULAR=0.65;
 METALLIC=0.0;
 ALPHA=mix(0.35,0.88,smoothstep(0.0,1.3,depth));
}
