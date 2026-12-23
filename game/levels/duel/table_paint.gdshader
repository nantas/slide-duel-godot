shader_type spatial;
#include "res://systems/presentation/duel_light.gdshaderinc"

uniform vec3 panel_size;
uniform bool slope;
uniform bool highlight;
uniform vec3 tint : source_color;
uniform float bevel;

varying vec3 point;
varying vec3 face;

void vertex() {
	face = NORMAL;
	if (bevel > 0.0) {
		// 每轴五个顶点。中间三点铺平面，外圈沿圆角法线展开。
		vec3 grid = VERTEX * 4.0 / panel_size;
		vec3 core = clamp(grid, vec3(-1.0), vec3(1.0));
		face = normalize(grid - core);
		VERTEX = core * (panel_size * 0.5 - bevel) + face * bevel;
	}
	point = VERTEX;
}

vec3 molded_plastic() {
	vec3 normal = normalize(face);
	float light = dot(normal, normalize(vec3(-0.42, 0.80, 0.42)));
	// 上倒角反射一圈柔光，平直立面从暖暗过渡到亮色。
	float shine = smoothstep(0.86, 0.99, dot(vec2(length(normal.xz), normal.y), vec2(0.60, 0.80)));
	float height = point.y / panel_size.y + 0.5;
	vec3 shade = mix(vec3(0.68, 0.47, 0.58), vec3(1.0), smoothstep(0.0, 1.0, height));
	vec3 plastic = tint * shade * (0.86 + 0.18 * light);
	return mix(plastic, vec3(1.0, 1.0, 0.95), shine * (0.26 + 0.12 * light));
}

float ink(float d) {
	float aa = max(fwidth(d) * 0.55, 0.0001);
	return 1.0 - smoothstep(-aa, aa, d);
}

vec3 play_surface() {
	vec2 uv = point.xz / panel_size.xz;
	vec2 edge = panel_size.xz * 0.5 - abs(point.xz);
	float start = panel_size.z * 0.5 + (slope ? -point.z : point.z);
	float rim = smoothstep(0.0, 0.08, min(edge.x, edge.y));
	float pool = max(0.0, 1.0 - dot(uv, uv) * 2.0);
	vec3 paint = vec3(0.205, 0.32, 0.56) + vec3(0.070, 0.097, 0.115) * pool;
	if (slope) {
		paint = mix(vec3(0.085, 0.185, 0.405), vec3(0.155, 0.345, 0.655), uv.y + 0.5);
		paint += vec3(0.025, 0.048, 0.085) * pool;
		if (highlight) {
			paint += vec3(0.005, 0.165, 0.15);
		}
		float rail = max(abs(edge.x - 0.060) - 0.006, abs(uv.y) - 0.42);
		paint = mix(paint, vec3(0.39, 0.82, 1.0), ink(rail) * 0.58);
	}
	if (studio_light) {
		float glow = max(0.0, 1.0 - dot(uv + vec2(0.14, -0.04), uv + vec2(0.14, -0.04)) * 2.4);
		paint += vec3(0.11, 0.18, 0.185) * glow + vec3(0.015, 0.04, 0.055);
	}
	paint *= 0.72 + 0.28 * rim;
	// 白线的两端嵌入黄色短标，线心对准两块面板的公共边。
	float line = max(start - 0.016, 0.028 - edge.x);
	float tip = max(abs(edge.x - 0.065) - 0.037, start - 0.026);
	paint = mix(paint, vec3(0.96, 0.99, 1.0), ink(line));
	return mix(paint, vec3(1.0, 0.81, 0.16), ink(tip));
}

void fragment() {
	if (bevel > 0.0) {
		ALBEDO = molded_plastic();
	} else {
		ALBEDO = face.y > 0.0 ? play_surface() : vec3(0.10, 0.19, 0.41);
	}
	apply_paint(ALBEDO, EMISSION);
}
