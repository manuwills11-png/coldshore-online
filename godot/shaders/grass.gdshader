shader_type spatial;
// Grass clumps: colour varies by world position, tips bend with gusting wind, lit from both sides.
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
uniform vec3 root_col : source_color = vec3(0.12, 0.14, 0.06);
uniform vec3 tip_a : source_color = vec3(0.42, 0.45, 0.2);
uniform vec3 tip_b : source_color = vec3(0.5, 0.42, 0.22);
varying float vh; varying vec3 wpos;
float hash(vec2 p){ return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453); }
float vnoise(vec2 p){ vec2 i = floor(p), f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1,0)), u.x), mix(hash(i + vec2(0,1)), hash(i + vec2(1,1)), u.x), u.y); }
void vertex(){
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vh = clamp(1.0 - UV.y, 0.0, 1.0);
	float gust = vnoise(wpos.xz * 0.05 + TIME * vec2(0.35, 0.2));
	float sway = sin(TIME * 2.3 + wpos.x * 0.6 + wpos.z * 0.4) * 0.5 + 0.5;
	vec2 bend = vec2(0.9, 0.4) * (gust * 0.35 + sway * 0.08) * vh * vh;
	VERTEX.xz += (inverse(mat3(MODEL_MATRIX)) * vec3(bend.x, 0.0, bend.y)).xz;
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment(){
	float pick = vnoise(wpos.xz * 0.04);
	vec3 tip = mix(tip_a, tip_b, smoothstep(0.35, 0.75, pick));
	ALBEDO = mix(root_col, tip, vh);
	ROUGHNESS = 0.9;
	AO = mix(0.4, 1.0, vh); AO_LIGHT_AFFECT = 0.6;
	BACKLIGHT = vec3(0.25, 0.3, 0.1) * vh;
}
