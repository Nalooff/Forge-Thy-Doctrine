shader_type spatial;
render_mode unshaded, cull_disabled;
// Ship Forge guide lines (hull rings, module boxes, links, rulers) drawn with the vertex colours.
// The hull is now an opaque solid, and the ring lines lie exactly on its skin: they are pulled a hair toward the
// camera so they stay visible on the surface instead of z-fighting with it (and still hide behind the far side).
uniform float bias = 0.002;

void vertex() {
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		v.z += bias * abs(v.z) + 0.02;   // orthographic: move along the view axis only
	} else {
		v.xyz *= 1.0 - bias;             // perspective: slide along the line of sight, the screen position does not change
	}
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
