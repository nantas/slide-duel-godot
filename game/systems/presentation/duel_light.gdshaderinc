// 玩具和承托面自带明暗。只取单盏方向光的遮挡，避免重复照亮色带和刻度。
render_mode ambient_light_disabled, specular_disabled;

uniform bool studio_light = false;
uniform bool native_light = false;
uniform float shadow_strength = 1.0;

void light() {
	vec3 shadow = vec3(0.46, 0.52, 0.67);
	DIFFUSE_LIGHT += mix(vec3(1.0), shadow, (1.0 - ATTENUATION) * shadow_strength);
}

// 转台和无灯对照直接输出画色，避免受场景中的其他灯光影响。
void apply_paint(inout vec3 paint_color, out vec3 emission_color) {
	emission_color = native_light ? vec3(0.0) : paint_color;
	if (!native_light) {
		paint_color = vec3(0.0);
	}
}
