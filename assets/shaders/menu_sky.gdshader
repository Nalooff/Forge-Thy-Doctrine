shader_type sky;
// Main menu backdrop: near-black space with a faint ember glow on one side and sparse stars.

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = vec3(0.012, 0.006, 0.006) + vec3(0.05, 0.012, 0.006) * pow(max(0.0, d.x * 0.6 + d.y * 0.3), 3.0);
	vec3 g = floor(d * 520.0);
	col += vec3(step(0.9988, hash(g)) * (0.4 + 0.6 * hash(g + 7.1)));
	COLOR = col;
}
