// Snow on the dead TV: per-texel noise that changes every frame, with rolling bars.
shader_type spatial;
render_mode unshaded, cull_back;

global uniform vec2 ps1_res;
global uniform float ps1_jitter;

uniform float intensity = 0.55;
uniform vec2 grain = vec2(48.0, 36.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	if (ps1_jitter > 0.001 && clip.w > 0.0) {
		vec2 g = ps1_res * 0.5 / ps1_jitter;
		clip.xy = round(clip.xy / clip.w * g) / g * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	vec2 cell = floor(UV * grain);
	float t = floor(TIME * 24.0);
	float n = hash(cell + vec2(t * 1.7, t * 3.1));
	float bar = 0.75 + 0.25 * sin((UV.y + TIME * 0.35) * 18.0);
	vec2 d = UV - 0.5;
	float vig = clamp(1.0 - dot(d, d) * 2.2, 0.0, 1.0);
	ALBEDO = vec3(n * bar * intensity * vig) * vec3(0.85, 0.95, 1.0);
}
