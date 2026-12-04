// Keep the painted backdrop and every part of its solar effect on one ray.
uniform vec2 wallpaper_sky_ndc_shift = vec2(0.0);
uniform vec2 wallpaper_sky_scale = vec2(1.0);

vec3 ink_wonder_sky_ray(vec2 ndc, vec3 right, vec3 up, vec3 back, float tangent) {
	vec2 q = (ndc + wallpaper_sky_ndc_shift) * vec2(900.0/620.0, -1.0) * tangent * wallpaper_sky_scale;
	return normalize(right*q.x + up*q.y - back);
}
