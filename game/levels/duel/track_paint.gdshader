shader_type spatial;
#include "res://systems/presentation/duel_light.gdshaderinc"

// UV.x 为横向位置（两侧为 ±0.5），UV.y 为与计分一致的水平格数。
uniform vec3 accent : source_color;
uniform float finish;
uniform float interval;

varying float up;

void vertex() {
	up = NORMAL.y;
}

// 格线比像素窄时按覆盖率淡出，避免远端的刻度连成亮块。
float line_coverage(float distance_to_line, float half_width, float footprint) {
	float radius = 0.5 * footprint;
	float left = max(-half_width, distance_to_line - radius);
	float right = min(half_width, distance_to_line + radius);
	return max(0.0, right - left) / footprint;
}

void fragment() {
	float across = abs(UV.x);
	float cell = UV.y;
	float dx = max(fwidth(UV.x), 0.0001);
	float dy = max(fwidth(cell), 0.0001);
	vec3 blue = mix(vec3(0.21, 0.44, 0.92), vec3(0.10, 0.24, 0.64), smoothstep(0.1, 0.5, across));
	blue *= 0.84 + 0.16 * max(up, 0.0);
	if (studio_light) {
		float light_pool = smoothstep(0.0, 1.0, up) * (1.0 - across * across * 3.5);
		blue = mix(vec3(0.115, 0.265, 0.57), vec3(0.27, 0.62, 0.97), light_pool);
		blue += vec3(0.045, 0.058, 0.055) * (0.5 - UV.x);
	}
	float rail = line_coverage(abs(across - 0.467), 0.010, dx);
	vec3 paint = mix(blue, accent, rail);
	float minor = line_coverage(abs(cell - round(cell)), 0.022, dy);
	float major = line_coverage(abs(cell - round(cell / interval) * interval), 0.040, dy);
	float tick = smoothstep(0.33 - dx, 0.33 + dx, across);
	float ink = max(major, minor * mix(0.19, 0.76, tick));
	ink *= 1.0 - smoothstep(0.428 - dx, 0.428 + dx, across);
	paint = mix(paint, vec3(0.92, 0.97, 1.0), ink);

	// 终点前两排方格与黄板连成一体，末格数字仍从原位置读数。
	float remaining = finish - cell;
	float checkers = mod(floor((UV.x + 0.5) * 12.0) + floor(remaining * 2.4), 2.0);
	float contrast = 1.0 - smoothstep(0.2, 0.8, max(dx * 12.0, dy * 2.4));
	vec3 goal = mix(vec3(1.0, 0.81, 0.10), vec3(0.99, 0.95, 0.68), contrast * checkers);
	paint = mix(paint, goal, 1.0 - smoothstep(0.83 - dy * 0.5, 0.83 + dy * 0.5, remaining));
	ALBEDO = up > 0.0 ? paint : vec3(0.09, 0.18, 0.46);
	apply_paint(ALBEDO, EMISSION);
}
