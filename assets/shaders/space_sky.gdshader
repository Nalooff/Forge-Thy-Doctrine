shader_type sky;
// Black space with a sparse hash-based star field. `tint` is the map's background colour.
uniform vec3 tint = vec3(0.004, 0.005, 0.011);

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = tint;
	vec3 g = floor(d * 520.0);
	float h = hash(g);
	col += vec3(step(0.9988, h) * (0.4 + 0.6 * hash(g + 7.1)));
	COLOR = col;
}
