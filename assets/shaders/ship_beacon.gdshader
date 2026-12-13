shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
// Distant glow that keeps a far ship visible: a camera-facing quad that never gets smaller than `px` of the screen.
uniform float size = 10.0;
uniform float px = 0.006;
uniform vec4 col : source_color = vec4(1.0);
varying vec2 uv;

void vertex() {
	float d = length((MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	float s = max(size, d * px);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX *= s;
	uv = UV * 2.0 - 1.0;
}

void fragment() {
	float a = clamp(1.0 - length(uv), 0.0, 1.0);
	ALBEDO = col.rgb * (0.4 + a);
	ALPHA = a * a;
}
