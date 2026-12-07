shader_type spatial;
uniform vec4 dry_color : source_color = vec4(0.34,0.29,0.23,1.0);
uniform vec4 wet_color : source_color = vec4(0.17,0.20,0.18,1.0);
uniform float water_height = -1.2;
uniform float grain_strength : hint_range(0.0,0.3) = 0.07;
varying vec3 world_pos;
float hash(vec3 p){return fract(sin(dot(p,vec3(127.1,311.7,74.7)))*43758.5453);}
float noise3(vec3 p){
 vec3 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);
 return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);
}
void vertex(){world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;}
void fragment(){
 float broad=noise3(world_pos*0.55);
 float medium=noise3(world_pos*5.0);
 float fine=noise3(world_pos*65.0);
 float wet=1.0-smoothstep(water_height-0.05,water_height+0.8,world_pos.y);
 wet=max(wet,smoothstep(0.55,0.78,broad)*0.6);
 ALBEDO=mix(dry_color.rgb,wet_color.rgb,wet)*(0.84+medium*0.25+fine*0.12);
 ROUGHNESS=mix(0.88,0.23,wet);
 SPECULAR=0.45;
 float gx=noise3((world_pos+vec3(0.008,0,0))*30.0)-noise3((world_pos-vec3(0.008,0,0))*30.0);
 float gz=noise3((world_pos+vec3(0,0,0.008))*30.0)-noise3((world_pos-vec3(0,0,0.008))*30.0);
 NORMAL=normalize(NORMAL+(VIEW_MATRIX*vec4(gx,0.0,gz,0.0)).xyz*grain_strength);
}
