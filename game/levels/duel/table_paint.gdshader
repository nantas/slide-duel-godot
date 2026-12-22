shader_type spatial;
render_mode unshaded;

uniform vec2 panel_size;
uniform bool slope;

varying vec2 point;
varying float up;

void vertex() {
	point = VERTEX.xz / panel_size;
	up = NORMAL.y;
}

void fragment() {
	// 桌沿压暗，陈列区留出亮面，让深色物品与接触影分开。
	vec2 edge = (0.5 - abs(point)) * panel_size;
	float rim = smoothstep(0.0, 0.075, min(edge.x, edge.y));
	float pool = max(0.0, 1.0 - dot(point, point) * 2.4);
	vec3 base = slope ? vec3(0.105, 0.20, 0.405) : vec3(0.19, 0.28, 0.49);
	vec3 paint = base * (0.76 + 0.24 * rim) + vec3(0.075, 0.105, 0.14) * pool;
	if (slope) {
		// 三个朝向坡底的箭头印在同一表面，尖端没有透明片重叠。
		float x = abs(point.x) * panel_size.x;
		float z = point.y * panel_size.y - 0.48 * x + 0.055;
		float spacing = panel_size.y * 0.25;
		float band = abs(z - clamp(round(z / spacing), -1.0, 1.0) * spacing);
		float d = max(band - 0.017, x - 0.225);
		float aa = max(fwidth(d) * 0.6, 0.0001);
		paint = mix(paint, vec3(0.25, 0.70, 0.96), (1.0 - smoothstep(-aa, aa, d)) * (0.68 - point.y * 0.6));
	}
	ALBEDO = up > 0.0 ? paint : vec3(0.10, 0.19, 0.41);
}
