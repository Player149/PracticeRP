shader_type spatial;
render_mode cull_disabled, shadows_disabled;

uniform sampler2D flood_levels : filter_nearest, repeat_disable;
uniform bool mask_ready = false;
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 coordinate = (world_position.xz + vec2(24.0)) / vec2(48.0, 52.8);
	bool inside = all(greaterThanEqual(coordinate, vec2(0.0))) && all(lessThan(coordinate, vec2(1.0)));
	if (inside && (!mask_ready || texture(flood_levels, coordinate).r > world_position.y)) {
		discard;
	}
	ALBEDO = vec3(0.25, 0.53, 0.66);
	ROUGHNESS = 0.68;
	ALPHA = 0.46;
}
