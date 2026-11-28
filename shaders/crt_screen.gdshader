// Diegetic CRT screen on a cabinet: shows a SubViewport texture, unshaded and glowing,
// with texel-row scanlines, an edge falloff and a power level (0 = dead dark glass).
shader_type spatial;
render_mode unshaded, cull_back;

global uniform vec2 ps1_res;
global uniform float ps1_jitter;

uniform sampler2D screen_tex : source_color, filter_nearest;
uniform vec2 tex_size = vec2(192.0, 128.0);
uniform float brightness = 1.1;
uniform float power = 1.0;
uniform float flicker = 0.0;
uniform vec3 glass_color : source_color = vec3(0.02, 0.035, 0.03);
uniform vec3 tint : source_color = vec3(1.0);

void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	if (ps1_jitter > 0.001 && clip.w > 0.0) {
		vec2 grid = ps1_res * 0.5 / ps1_jitter;
		clip.xy = round(clip.xy / clip.w * grid) / grid * clip.w;
	}
	POSITION = clip;
}

vec3 sample_screen(vec2 uv) {
	// When a texel covers less than a screen pixel (far away / steep angle), average a
	// few taps so text and reels don't sparkle.
	vec2 fp = fwidth(uv) * tex_size;
	float k = max(fp.x, fp.y);
	if (k <= 1.1) {
		return texture(screen_tex, uv).rgb;
	}
	vec2 o = 0.35 * fwidth(uv);
	return (texture(screen_tex, uv + vec2(-o.x, -o.y)).rgb + texture(screen_tex, uv + vec2(o.x, -o.y)).rgb
		+ texture(screen_tex, uv + vec2(-o.x, o.y)).rgb + texture(screen_tex, uv + vec2(o.x, o.y)).rgb) * 0.25;
}

void fragment() {
	vec3 c = sample_screen(UV) * tint;
	float row = fract(UV.y * tex_size.y);
	c *= 0.8 + 0.2 * step(0.5, row);
	vec2 d = UV - 0.5;
	c *= clamp(1.0 - dot(d, d) * 1.4, 0.0, 1.0);
	float f = 1.0 - flicker * (0.5 + 0.5 * sin(TIME * 90.0));
	ALBEDO = mix(glass_color, c * brightness * f + glass_color, power);
}
