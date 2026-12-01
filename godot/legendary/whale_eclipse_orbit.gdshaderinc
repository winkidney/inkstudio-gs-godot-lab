uniform vec3 whale_basis_x = vec3(1.0, 0.0, 0.0);
uniform vec3 whale_basis_y = vec3(0.0, 1.0, 0.0);
uniform vec3 whale_basis_z = vec3(0.0, 0.0, 1.0);
uniform vec3 whale_shift = vec3(0.0);
const vec3 WHALE_PIVOT = vec3(0.0, 5.0, 0.0);

mat3 whale_basis() {
	return mat3(whale_basis_x, whale_basis_y, whale_basis_z);
}

vec3 whale_orbit(vec3 position) {
	return whale_basis() * (position - WHALE_PIVOT) + WHALE_PIVOT + whale_shift;
}
