// Texture order is the one opaque instance group of the original CAD export.
// Only linked showreel performances bind and enable it; all other paths are identical.
uniform bool linked_fx_light_on = false;
uniform sampler2D linked_fx_receivers : filter_nearest, repeat_disable;
uniform vec4 linked_fx_gain;
uniform vec3 linked_fx_light_a;
uniform vec3 linked_fx_light_b;
uniform vec3 linked_fx_light_c;

vec3 ink_linked_fx_light(vec3 base, int instance_id) {
	if (!linked_fx_light_on) return base;
	vec4 w = texelFetch(linked_fx_receivers, ivec2(instance_id % 512, instance_id / 512), 0) * linked_fx_gain;
	vec3 cast = w.r * linked_fx_light_a + w.g * linked_fx_light_b + w.b * linked_fx_light_c;
	vec3 charred = base * vec3(0.39, 0.35, 0.37);
	vec3 albedo = mix(base, charred, clamp(w.a, 0.0, 0.86));
	return clamp(albedo + (1.0 - albedo * 0.30) * cast, vec3(0.0), vec3(1.0));
}
