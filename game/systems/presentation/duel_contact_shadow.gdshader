shader_type spatial;
render_mode unshaded, depth_draw_never;

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	ALBEDO = vec3(0.018, 0.036, 0.113);
	ALPHA = 0.54 * (1.0 - smoothstep(0.16, 1.0, radius));
}
