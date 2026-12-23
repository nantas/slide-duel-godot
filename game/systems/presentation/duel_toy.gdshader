shader_type spatial;
#include "res://systems/presentation/duel_light.gdshaderinc"

uniform vec4 tint : source_color;
uniform sampler2D palette : source_color, filter_linear, repeat_disable;
uniform vec3 strip;
uniform float roundness;
uniform float gloss;
uniform float shine;
uniform bool striped;
uniform bool rim_mark;
uniform sampler2D pattern : source_color, filter_linear, repeat_enable, hint_default_white;
uniform float pattern_scale = 0.0;

varying vec3 local_point;
varying vec3 radial;
varying vec3 local_normal;

void vertex() {
	local_point = VERTEX;
	local_normal = NORMAL;
	radial = MODEL_NORMAL_MATRIX * VERTEX;
	// 色带随物品旋转，室内光照保持世界方向。每个部件用自己的高度范围。
	UV = vec2(strip.x, (strip.y - VERTEX.y) * strip.z);
}

// 偏心宽带交代滚动。绕带轴自转时看带上的橙点，远处淡出小标记。
vec3 rubber_pattern(vec3 base) {
	vec3 point = normalize(local_point);
	float seam = dot(point, normalize(vec3(0.36, 0.91, -0.20)));
	float blur = max(0.012, fwidth(seam) * 0.55);
	float band = 1.0 - smoothstep(0.145 - blur, 0.145 + blur, abs(seam - 0.105));
	float mark = distance(point, normalize(vec3(-0.16, 0.40, 0.90)));
	float feather = max(0.012, fwidth(mark) * 0.55);
	float dot_mask = 1.0 - smoothstep(0.087 - feather, 0.087 + feather, mark);
	band *= 1.0 - dot_mask * (1.0 - smoothstep(0.025, 0.060, feather));
	return mix(base, vec3(1.0, 0.935, 0.736), band);
}

void fragment() {
	vec3 base = strip.x > 0.0 ? texture(palette, UV).rgb : tint.rgb;
	if (striped) {
		base = rubber_pattern(base);
	}
	if (rim_mark) {
		// 吸盘肩上的短印随木柄轴旋转。色块不改变接触面。
		vec3 q = (local_point - vec3(0.0, -0.159, 0.080)) / vec3(0.016, 0.021, 0.017);
		float distance_to_mark = length(q);
		float aa = max(0.03, fwidth(distance_to_mark) * 0.5);
		float mark = 1.0 - smoothstep(0.95 - aa, 0.95 + aa, distance_to_mark);
		float outside = step(0.0, dot(local_normal.xz, local_point.xz));
		base = mix(base, vec3(1.0, 0.83, 0.42), mark * outside);
	}
	if (pattern_scale > 0.0) {
		// 纹理随物品转动，缩到选物尺寸时淡出过密的细节。
		vec3 point = local_point * pattern_scale;
		vec3 weights = abs(local_normal);
		vec2 uv = weights.x > weights.z ? point.zy : point.xy;
		if (weights.y > max(weights.x, weights.z)) { uv = point.xz; }
		float detail = 1.0 - smoothstep(0.04, 0.16, length(fwidth(point)));
		vec3 texel = texture(pattern, uv).rgb;
		if (strip.x > 0.0) {
			// 色带决定明暗和色相，纹理只补充孔洞、木纹和绒面的局部变化。
			float relief = dot(texel - tint.rgb, vec3(0.30, 0.59, 0.11));
			base *= 1.0 + clamp(1.25 * relief, -0.65, 0.18) * detail;
		} else {
			base = mix(vec3(0.42, 0.49, 0.60), texel, 0.78 * detail);
		}
	}
	vec3 normal = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	// 主体朝外的面混入径向法线，保留剪影和接缝内壁。
	vec3 curved = radial / max(length(radial), 0.00001);
	float weight = roundness * smoothstep(0.15, 0.7, dot(curved, normal));
	normal = normalize(mix(normal, curved, weight));
	vec3 view = mat3(INV_VIEW_MATRIX) * VIEW;
	vec3 key = normalize(studio_light ? vec3(-0.54, 1.0, 0.31) : vec3(-0.56, 0.84, 0.32));
	float light = smoothstep(-0.56, 0.94, dot(normal, key));
	vec3 fill = vec3(0.58, 0.54, 0.69) + vec3(0.065, 0.08, 0.095) * normal.y;
	vec3 paint = base * mix(fill, vec3(1.09, 1.045, 1.01), light);
	// 暗部留冷色补光，黑鳍与深蓝背景分离。
	float edge = pow(1.0 - clamp(dot(normal, view), 0.0, 1.0), 3.0);
	float highlight = pow(max(dot(normal, normalize(key + view)), 0.0), shine);
	ALBEDO = paint + vec3(0.025, 0.029, 0.055) * (1.0 - light)
		+ vec3(0.64, 0.80, 1.0) * edge * (0.078 + 0.15 * max(normal.y, 0.0))
		+ vec3(1.0, 0.91, 0.81) * highlight * gloss;
	if (studio_light) {
		float bounce = max(-normal.y, 0.0);
		float softbox = pow(max(dot(normal, normalize(key + view)), 0.0), 9.0);
		vec3 sky = vec3(0.69, 0.72, 0.88) + 0.055 * normal.y;
		vec3 lit = base * mix(sky, vec3(1.17, 1.085, 0.99), light);
		lit += vec3(0.02, 0.075, 0.14) * bounce;
		lit += vec3(0.52, 0.82, 1.0) * edge * (0.13 + 0.22 * max(normal.y, 0.0));
		lit += vec3(1.0, 0.94, 0.81) * (gloss * highlight + softbox * 0.078);
		ALBEDO = lit;
	}
	apply_paint(ALBEDO, EMISSION);
}
