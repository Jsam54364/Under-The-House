// Upscales the low-res 3D render with nearest sampling and finishes the PS1 look:
// 15-bit colour (5 bits per channel) with 4x4 Bayer dithering, vignette, optional CRT
// scanlines, plus effect hooks driven by scripts (flash, fade, red tint, chroma split).
shader_type canvas_item;

uniform vec2 low_res = vec2(426.0, 240.0);
uniform float color_levels = 24.0;
uniform float dither = 1.0;
uniform float vignette = 0.9;
uniform float scanlines = 0.0;
uniform float flash = 0.0;
uniform vec3 flash_color : source_color = vec3(1.0, 0.85, 0.6);
uniform float fade = 0.0;
uniform float red_tint = 0.0;
uniform float chroma = 0.0;
uniform float gamma = 0.9;

const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec2 px = floor(UV * low_res);
	vec2 uv = (px + 0.5) / low_res;
	vec3 c;
	if (chroma > 0.0) {
		vec2 o = vec2(chroma / low_res.x, 0.0);
		c = vec3(texture(TEXTURE, uv + o).r, texture(TEXTURE, uv).g, texture(TEXTURE, uv - o).b);
	} else {
		c = texture(TEXTURE, uv).rgb;
	}
	c = pow(max(c, vec3(0.0)), vec3(gamma));
	c += flash_color * flash;
	float lum = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(c, vec3(lum * 1.6, lum * 0.15, lum * 0.1), red_tint);
	vec2 d = uv - 0.5;
	d.x *= low_res.x / low_res.y * 0.62;
	c *= clamp(1.0 - dot(d, d) * vignette, 0.0, 1.0);
	c *= 1.0 - fade;
	int bi = int(mod(px.y, 4.0)) * 4 + int(mod(px.x, 4.0));
	// Ordered dither mixed with static per-pixel noise: a film-grain speckle like CloverPit.
	float noise = fract(sin(dot(px, vec2(12.9898, 78.233))) * 43758.5453);
	float t = mix(BAYER[bi] / 16.0, noise, 0.45) - 0.5;
	c = floor(c * color_levels + 0.5 + t * dither) / color_levels;
	if (scanlines > 0.0) {
		float f = fract(UV.y * low_res.y);
		c *= 1.0 - scanlines * step(0.55, f) * 0.45;
	}
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
