shader_type spatial;
render_mode blend_mix, cull_disabled;
void vertex() {
 VERTEX.y += sin(VERTEX.x * 0.7 + TIME) * 0.04 + cos(VERTEX.z * 0.9 + TIME * 0.8) * 0.035;
}
void fragment() {
 float wave = sin(UV.x * 160.0 + TIME) * cos(UV.y * 160.0 - TIME * 0.6);
 ALBEDO = mix(vec3(0.08,0.38,0.43), vec3(0.32,0.63,0.62), wave * 0.5 + 0.5);
 ROUGHNESS = 0.24;
 METALLIC = 0.25;
 ALPHA = 0.72;
}
