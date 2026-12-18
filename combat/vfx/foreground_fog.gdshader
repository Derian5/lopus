shader_type canvas_item;
render_mode unshaded;

uniform vec4 fog_color : source_color = vec4(0.49, 0.48, 0.455, 1.0);
uniform float density : hint_range(0.0, 1.0) = 0.68;
// The reference line is halfway down the arena, not halfway down the window.
uniform float foreground_line : hint_range(0.0, 1.0) = 0.49;
uniform float fade_above : hint_range(0.01, 0.5) = 0.18;
uniform float aspect = 1.9;
uniform float weather_time = 0.0;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.57;
	for (int i = 0; i < 3; i++) {
		value += amplitude * noise(p);
		p = p * 2.07 + vec2(13.1, 7.4);
		amplitude *= 0.48;
	}
	return value;
}

void fragment() {
	vec2 p = UV * vec2(aspect * 3.0, 3.0);
	float t = weather_time;
	// Slow eddies bend two differently moving banks. Their features travel across
	// the arena and stretch/merge rather than merely fading in and out in place.
	vec2 eddies = vec2(
		noise(p * 0.7 + vec2(t * 0.037, -t * 0.021)),
		noise(p * 0.8 + vec2(9.3, t * 0.035))) - vec2(0.5);
	vec2 stream = p + eddies * 1.05;
	stream += vec2(sin(p.y * 1.4 + t * 0.19) * 0.22,
		cos(p.x * 0.8 - t * 0.17) * 0.13);
	float near_bank = fbm(stream - vec2(t * 0.14, t * 0.024));
	float far_bank = fbm(stream * vec2(1.37, 0.78)
		+ vec2(t * 0.09, -t * 0.045) + vec2(12.4, 3.8));
	float wisps = noise(p * vec2(1.5, 4.0) + eddies * 2.0
		- vec2(t * 0.23, t * 0.025));
	float bank = mix(near_bank, far_bank, 0.22);
	// Keep real openings between dense banks. A high constant floor or clamping
	// the noise sum to 1 would turn this back into a uniform grey overlay.
	float clouds = mix(0.10, 1.0, smoothstep(0.26, 0.71, bank));
	clouds *= mix(0.84, 1.0, smoothstep(0.25, 0.8, wisps));
	// A soft, slightly rolling upper edge, with no horizontal seam at the line.
	float edge = foreground_line + (near_bank - 0.5) * 0.055;
	float envelope = smoothstep(edge - fade_above, edge + 0.035, UV.y);
	// Thin the veil over the central melee, retaining the banks at the edges.
	float flank = smoothstep(0.18, 0.48, abs(UV.x - 0.5));
	float depth = mix(0.48 + flank * 0.34, 1.0, smoothstep(foreground_line, 1.0, UV.y));
	vec3 color = fog_color.rgb * mix(0.8, 1.14, wisps * 0.65 + bank * 0.35);
	COLOR = vec4(color, min(density * envelope * depth * clouds, 0.78) * fog_color.a);
}
