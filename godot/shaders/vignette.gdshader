shader_type canvas_item;
// Screen edges: a constant soft vignette, a red pulse as health drops, and a flash when you take a hit.
uniform float hurt = 0.0;
uniform float flash = 0.0;
void fragment(){
	vec2 uv = SCREEN_UV - 0.5;
	float r = length(uv * vec2(1.25, 1.0));
	float base = smoothstep(0.45, 0.85, r) * 0.45;
	float pulse = 0.65 + 0.35 * sin(TIME * (3.0 + hurt * 5.0));
	float red = smoothstep(0.2, 0.75, r) * (hurt * 0.75 * pulse + flash * 0.6);
	COLOR = vec4(mix(vec3(0.0), vec3(0.45, 0.0, 0.0), clamp(red / max(base + red, 0.001), 0.0, 1.0)), clamp(base + red, 0.0, 0.9));
}
