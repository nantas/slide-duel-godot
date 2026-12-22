shader_type spatial;
render_mode unshaded, cull_front;

uniform bool showcase;
varying vec3 point;

void vertex() {
	point = showcase ? VERTEX : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 arena_color(vec3 ray) {
	// 棚顶、远墙和地坪共用一个内壳。远景随视线变色，脚下的光区固定在赛道两端。
	float horizon = 1.0 - smoothstep(0.02, 0.90, abs(ray.y));
	vec3 room = mix(vec3(0.065, 0.10, 0.24), vec3(0.22, 0.34, 0.56), horizon);
	float warm = smoothstep(-0.8, 0.9, ray.x + ray.z * 0.42);
	room += mix(vec3(0.01, 0.09, 0.12), vec3(0.15, 0.04, 0.06), warm) * horizon;
	float glow = length(vec2(ray.x, ray.y + 0.13));
	room += vec3(0.10, 0.12, 0.14) * (1.0 - smoothstep(0.04, 0.88, glow));

	vec2 p = point.xz;
	float radius = length(vec2(p.x, p.y - clamp(p.y, -1.8, 7.9)));
	float end = 1.0 - smoothstep(0.8, 6.5, length(p - vec2(0.0, 8.8)));
	vec3 floor_color = mix(vec3(0.17, 0.30, 0.49), vec3(0.38, 0.31, 0.50), end);
	floor_color *= 0.74 + 0.26 * smoothstep(1.3, 2.7, radius);
	floor_color *= 1.0 - 0.24 * smoothstep(3.5, 3.55, radius);
	return mix(floor_color, room, smoothstep(4.0, 15.0, radius));
}

void fragment() {
	if (showcase) {
		// 从热身台面连续过渡到远处的柔光背景，不在玩具背后留下地平线。
		float distance_to_cast = length(point.xz * vec2(0.75, 1.0));
		vec3 pool = mix(vec3(0.35, 0.49, 0.69), vec3(0.45, 0.60, 0.76), smoothstep(0.1, 1.1, distance_to_cast));
		ALBEDO = mix(pool, vec3(0.51, 0.66, 0.81), smoothstep(1.1, 4.5, distance_to_cast));
	} else {
		ALBEDO = arena_color(normalize(point - CAMERA_POSITION_WORLD));
	}
}
