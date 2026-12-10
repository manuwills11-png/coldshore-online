shader_type spatial;
// Grey North-Atlantic sea: two scrolling noise normal layers, fresnel against the sky, soft depth fade on the shore.
render_mode cull_disabled, depth_draw_always;
uniform vec3 deep : source_color = vec3(0.035, 0.07, 0.085);
uniform vec3 shallow : source_color = vec3(0.12, 0.2, 0.2);
uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, filter_linear_mipmap;
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p){ vec2 i = floor(p), f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1,0)), u.x), mix(hash(i + vec2(0,1)), hash(i + vec2(1,1)), u.x), u.y); }
float waves(vec2 p, float t){ return vnoise(p * 0.08 + t * vec2(0.05, 0.02)) * 0.6 + vnoise(p * 0.21 - t * vec2(0.03, 0.06)) * 0.3 + vnoise(p * 0.7 + t * 0.1) * 0.1; }
void vertex(){
	vec2 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	VERTEX.y += (waves(wp, TIME) - 0.5) * 0.7;
}
void fragment(){
	vec2 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	float e = 0.25; float h0 = waves(wp, TIME);
	vec3 n = normalize(vec3(h0 - waves(wp + vec2(e, 0), TIME), e * 0.6, h0 - waves(wp + vec2(0, e), TIME)));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float depth = texture(DEPTH_TEXTURE, SCREEN_UV).r;
	vec4 world = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0); world.xyz /= world.w;
	float thick = clamp((VERTEX.z - world.z) * 0.25, 0.0, 1.0);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mix(shallow, deep, thick);
	ROUGHNESS = 0.06; METALLIC = 0.0; SPECULAR = 0.6;
	float foam = smoothstep(0.92, 1.0, 1.0 - thick) * (0.6 + 0.4 * vnoise(wp * 1.3 + TIME));
	ALBEDO = mix(ALBEDO, vec3(0.75, 0.78, 0.76), foam * 0.7);
	ALPHA = clamp(0.55 + thick * 0.45 + fres * 0.3, 0.0, 1.0);
}
