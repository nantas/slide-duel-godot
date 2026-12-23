shader_type spatial;
render_mode unshaded, depth_draw_never;

uniform int part_count = 0;
uniform vec2 plane_size = vec2(1.0, 1.0);
uniform float curvature = 0.0;
uniform float max_z_curve = 10.0;
uniform vec4 part_bounds[12];
uniform vec4 part_axes[12];
uniform float part_alpha[12];

varying vec2 local_xz;

void vertex() {
	local_xz = VERTEX.xz * plane_size;
	if (curvature > 0.0) {
		float z_curve = min(local_xz.y, max_z_curve);
		VERTEX.y += 0.5 * curvature * z_curve * z_curve;
	}
}

void fragment() {
	ALBEDO = vec3(0.018, 0.036, 0.113);
	if (part_count <= 0) {
		float radius = length(UV * 2.0 - 1.0);
		ALPHA = 0.54 * (1.0 - smoothstep(0.16, 1.0, radius));
	} else {
		float alpha = 0.0;
		int count = min(part_count, 12);
		for (int i = 0; i < 12; i++) {
			if (i >= count) {
				break;
			}
			float strength = part_alpha[i];
			if (strength <= 0.001) {
				continue;
			}
			vec4 bounds = part_bounds[i];
			vec4 axes = part_axes[i];
			vec2 rel = local_xz - bounds.xy;
			vec2 q = vec2(rel.x * axes.x + rel.y * axes.y, -rel.x * axes.y + rel.y * axes.x);
			float corner = min(axes.z, min(bounds.z, bounds.w));
			vec2 inner = max(bounds.zw - vec2(corner), vec2(0.0));
			vec2 d = abs(q) - inner;
			float sdf = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - corner;
			float soft = max(axes.w, 0.004);
			float mask = 1.0 - smoothstep(-soft, soft, sdf);
			float shade = strength * mask;
			// 相邻部件的半影在接缝处柔和过渡。
			float blend = max(0.0, 0.18 - abs(alpha - shade)) / 0.18;
			alpha = max(alpha, shade) + 0.16 * min(alpha, shade) * blend * blend;
		}
		ALPHA = alpha;
	}
}
