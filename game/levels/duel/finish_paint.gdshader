shader_type spatial;
render_mode unshaded;

uniform vec3 yellow : source_color;
varying vec2 point;

void vertex() {
	point = VERTEX.xy;
}

// 黄板中心的奖杯和两侧向内的箭头都压在原板面，近处看不到浮起的贴片。
float stamp(vec2 p) {
	p.x = abs(p.x);
	float bowl = max(p.x - (0.135 + 0.45 * p.y), abs(p.y - 0.070) - 0.13);
	float handle = abs(length(p - vec2(0.17, 0.085)) - 0.074) - 0.022;
	float stem = max(p.x - 0.033, abs(p.y + 0.10) - 0.075);
	float foot = max(p.x - 0.115, abs(p.y + 0.19) - 0.027);
	float arrow = max(abs(p.x - 0.87 - 0.76 * abs(p.y)) - 0.066, abs(p.y) - 0.19);
	return min(arrow, min(min(bowl, handle), min(stem, foot)));
}

void fragment() {
	float d = stamp(point);
	float aa = max(fwidth(d) * 0.5, 0.0001);
	float inset = 1.0 - smoothstep(-aa, aa, d);
	float rim = 1.0 - smoothstep(-aa, aa, stamp(point + vec2(0.0, 0.022)));
	vec3 enamel = mix(yellow, vec3(1.0, 0.91, 0.50), rim);
	ALBEDO = mix(enamel, vec3(0.89, 0.59, 0.04), inset);
}
