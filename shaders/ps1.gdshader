// PS1-style surface: vertex snapping to the low-res pixel grid, affine (non-perspective)
// texture warping, nearest sampling, per-vertex lighting, baked AO from vertex colour.
shader_type spatial;
render_mode vertex_lighting, cull_back, diffuse_lambert, specular_disabled;

global uniform vec2 ps1_res;
global uniform float ps1_jitter;
global uniform float ps1_affine;

// Nearest texels up close, nearest mip levels in the distance: keeps the crunchy PS1 look
// without far floors and walls crawling into moire.
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float ao_strength = 1.0;
uniform float ao_gamma = 0.55;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float tex_emission = 0.0;
uniform float glow_pulse = 0.0;
uniform float affine_amount = 1.0;
uniform float snap_amount = 1.0;
uniform bool alpha_cut = false;
uniform vec2 uv_offset = vec2(0.0);
// Tappable objects glint / flash through this (0..1).
uniform float highlight = 0.0;

varying vec3 v_affine;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	float s = snap_amount * ps1_jitter;
	if (s > 0.001 && clip.w > 0.0) {
		vec2 grid = ps1_res * 0.5 / s;
		vec2 ndc = clip.xy / clip.w;
		ndc = round(ndc * grid) / grid;
		clip.xy = ndc * clip.w;
	}
	POSITION = clip;
	v_affine = vec3((UV + uv_offset) * clip.w, clip.w);
}

void fragment() {
	vec2 uv_persp = UV + uv_offset;
	vec2 uv_aff = v_affine.xy / v_affine.z;
	vec2 uv = mix(uv_persp, uv_aff, clamp(affine_amount * ps1_affine, 0.0, 1.0));
	vec4 tex = texture(albedo_tex, uv);
	if (alpha_cut && tex.a < 0.5) {
		discard;
	}
	float ao = mix(1.0, pow(clamp(COLOR.r, 0.0, 1.0), ao_gamma), ao_strength);
	ALBEDO = tex.rgb * tint.rgb * ao;
	EMISSION = (emission_color * emission_energy + tex.rgb * tex_emission) * (1.0 + glow_pulse) * ao;
	EMISSION += (tex.rgb * 0.9 + vec3(0.3, 0.2, 0.08)) * highlight;
}
