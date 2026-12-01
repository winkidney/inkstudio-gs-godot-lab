uniform sampler2D source_scene : hint_screen_texture, filter_nearest;
uniform sampler2D solid_depth : hint_depth_texture, filter_nearest;
uniform sampler2D columns : filter_nearest, repeat_disable;
uniform sampler2D reflect0 : filter_nearest, repeat_disable;
uniform sampler2D reflect1 : filter_nearest, repeat_disable;
uniform sampler2D reflect2 : filter_nearest, repeat_disable;
uniform int body_base;
uniform int style_base;
uniform int reflection_base;
uniform int body_count;
uniform vec3 water_background;
uniform float scene_clock;
#ifdef INK_MOONRISE_WATER
uniform float moonrise_moon_fresnel = 0.92;
uniform float moonrise_lamp_fresnel = 0.88;
uniform vec4 moonrise_optical_regions[3];
#include "res://moon/hall_water.gdshaderinc"
#endif

void vertex() { POSITION = vec4(VERTEX.xy, 1.0, 1.0); }

vec4 item(int index) {
	int width = textureSize(columns, 0).x;
	return texelFetch(columns, ivec2(index % width, index / width), 0);
}

bool slab(inout vec2 interval, float origin, float ray, float lo, float hi) {
	if (abs(ray) < 1e-9) return origin >= lo && origin <= hi;
	vec2 edges = (vec2(lo, hi) - origin) / ray;
	interval = vec2(max(interval.x, min(edges.x, edges.y)), min(interval.y, max(edges.x, edges.y)));
	return interval.y > interval.x;
}

vec3 capture_tap(int slot, vec2 uv) {
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) return water_background;
	// The reflected transform has a negative determinant. The mirror camera
	// negates its X basis to keep face winding, so undo that sign in the capture.
	uv.x = 1.0 - uv.x;
	vec4 c = slot == 0 ? texture(reflect0, uv) : slot == 1 ? texture(reflect1, uv) : texture(reflect2, uv);
	return c.rgb + (1.0 - c.a) * water_background;
}

#ifdef INK_MOONRISE_WATER
bool moonrise_light_near(vec2 p, vec2 pad) {
	for (int i = 0; i < 3; i++) {
		vec4 bounds = moonrise_optical_regions[i];
		if (all(greaterThanEqual(p, bounds.xy - pad)) && all(lessThanEqual(p, bounds.zw + pad)))
			return true;
	}
	return false;
}

vec4 moonrise_tap(vec2 uv, float base) {
	// Private tags written only by the real, depth-tested moon and lamp meshes
	// in the existing C01 reflection capture. Decode the surviving texel before
	// filtering so an occluding rail or a covered water cell cannot gain light.
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0))))
		return vec4(water_background * base, base);
	uv.x = 1.0 - uv.x;
	vec4 c = texture(reflect0, uv);
	float transfer = base;
	if (c.a > 0.5 && c.g < 0.035 && c.r > 0.54) {
		if (c.b > 0.54) {
			c.g = min(1.0, 0.965 * c.r + 0.022);
			transfer = max(base, moonrise_moon_fresnel);
		} else if (c.b < 0.035) {
			c.gb = c.r * vec2(0.75, 0.40);
			transfer = max(base, moonrise_lamp_fresnel);
		}
	}
	return vec4((c.rgb + (1.0 - c.a) * water_background) * transfer, transfer);
}

#endif

void surface_bounce(vec3 p, vec3 ray, vec4 column, vec4 coat, vec4 capture, vec2 uv,
		mat3 view_axes, vec2 pixel, inout vec3 incoming, inout vec3 available) {
	int slot = int(capture.x) - 1;
	vec2 flowing = p.xz - column.zw * scene_clock * 0.25;
	vec2 wave = sin(vec2(dot(flowing, vec2(3.1, 1.9)) + scene_clock * 2.0,
		dot(flowing, vec2(-1.7, 4.4)) - scene_clock * 1.6));
	vec3 shift = view_axes * vec3(wave.x, 0.0, wave.y);
	vec2 src = uv + vec2(shift.x, -shift.y) * capture.y * pixel;
	#ifdef INK_MOONRISE_WATER
	if (slot == 0) {
		src += hall_ripple_texels(p, view_axes) * pixel;
		incoming += available * hall_water_spill(p);
	}
	// Projected emitter bounds include their maximum source billboard radius.
	// Pad for the cross filter. Outside them even edge taps use standard water.
	if (slot == 0 && moonrise_light_near(src, pixel * (capture.z + 1.0))) {
		float f0 = -1.0 - coat.w;
		float base = f0 + (1.0 - f0) * pow(1.0 - abs(ray.y), 5.0);
		vec4 flux = moonrise_tap(src, base);
		if (capture.z > 0.0) {
			vec2 blur = pixel * capture.z;
			flux = 0.4 * flux + 0.15 * (
				moonrise_tap(src + vec2(blur.x, 0.0), base) + moonrise_tap(src - vec2(blur.x, 0.0), base)
				+ moonrise_tap(src + vec2(0.0, blur.y), base) + moonrise_tap(src - vec2(0.0, blur.y), base));
		}
		incoming += available * flux.rgb * coat.rgb;
		available *= 1.0 - flux.a;
		return;
	}
#endif
	vec3 reflected = vec3(1.0);
	if (slot >= 0 && slot < 3) {
		vec2 blur = pixel * capture.z;
		reflected = capture_tap(slot, src);
		if (capture.z > 0.0) {
			reflected = 0.4 * reflected + 0.15 * (capture_tap(slot, src + vec2(blur.x, 0.0)) + capture_tap(slot, src - vec2(blur.x, 0.0))
				+ capture_tap(slot, src + vec2(0.0, blur.y)) + capture_tap(slot, src - vec2(0.0, blur.y)));
		}
	}
	float f0 = -1.0 - coat.w;
	float amount = f0 + (1.0 - f0) * pow(1.0 - abs(ray.y), 5.0);
	incoming += available * reflected * coat.rgb * amount;
	available *= 1.0 - amount;
}

bool march_body(int body, vec2 limits, vec3 eye, vec3 ray, float stop, vec2 uv, mat3 view_axes,
		vec2 pixel, inout vec3 incoming, inout vec3 available) {
	int addr = body_base + body * 4;
	vec4 lo = item(addr), hi = item(addr + 1), grid = item(addr + 2);
	ivec2 count = ivec2(grid.zw);
	vec2 origin = (eye.xz - lo.xz) / grid.xy;
	vec2 speed = ray.xz / grid.xy;
	ivec2 step_cell = ivec2(sign(speed));
	vec2 entry = origin + speed * limits.x;
	ivec2 cell = ivec2(floor(entry - vec2(speed.x < 0.0 ? .000001 : 0.0, speed.y < 0.0 ? .000001 : 0.0)));
	cell = clamp(cell, ivec2(0), count - 1);
	vec2 face = vec2(cell) + max(vec2(step_cell), 0.0);
	vec2 next = vec2(abs(speed.x) < 1e-8 ? 1e20 : (face.x - origin.x) / speed.x,
		abs(speed.y) < 1e-8 ? 1e20 : (face.y - origin.y) / speed.y);
	vec2 delta = vec2(abs(speed.x) < 1e-8 ? 0.0 : abs(1.0 / speed.x),
		abs(speed.y) < 1e-8 ? 0.0 : abs(1.0 / speed.y));
	int surface_id = int(hi.w);
	vec3 tint = item(style_base + surface_id * 6).rgb;
	vec3 loss = item(style_base + surface_id * 6 + 1).rgb;
	vec4 coat = item(style_base + surface_id * 6 + 2);
	vec3 deep_tint = item(style_base + surface_id * 6 + 3).rgb;
	vec2 depth_range = item(style_base + surface_id * 6 + 5).xy;
	vec4 capture = item(reflection_base + surface_id);
	float at = limits.x;
	bool wet = false;
	for (int step_index = 0; step_index < 128; step_index++) {
		float end = max(at, min(limits.y, min(next.x, next.y)));
		vec2 volume = vec2(at, end);
		vec4 column = item(int(lo.w) + cell.y * count.x + cell.x);
		if (end > at && column.y > column.x && slab(volume, eye.y, ray.y, column.x, column.y)) {
			float hit_top = (column.y - eye.y) / (abs(ray.y) < 1e-8 ? 1e-8 : ray.y);
			bool at_surface = abs(ray.y) >= 1e-8 && hit_top >= at - 1e-6 && hit_top < end && hit_top < stop;
			if (at_surface && ray.y < 0.0) surface_bounce(eye + ray * hit_top, ray, column, coat, capture, uv, view_axes, pixel, incoming, available);
			vec3 remaining = exp(-loss * (volume.y - volume.x));
			float h = column.y - (eye.y + (volume.x + volume.y) * 0.5 * ray.y);
			incoming += available * (1.0 - remaining) * mix(tint, deep_tint, smoothstep(depth_range.x, depth_range.y, h));
			available *= remaining;
			if (at_surface && ray.y > 0.0) surface_bounce(eye + ray * hit_top, ray, column, coat, capture, uv, view_axes, pixel, incoming, available);
			wet = true;
		}
		if (end >= limits.y) break;
		bool cross_x = next.x <= next.y;
		bool cross_z = next.y <= next.x;
		if (cross_x) { cell.x += step_cell.x; next.x += delta.x; }
		if (cross_z) { cell.y += step_cell.y; next.y += delta.y; }
		if (any(lessThan(cell, ivec2(0))) || any(greaterThanEqual(cell, count))) break;
		at = end;
	}
	return wet;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 ndc = uv * 2.0 - 1.0;
	vec4 near = INV_PROJECTION_MATRIX * vec4(ndc, 1.0, 1.0);
	bool ortho = PROJECTION_MATRIX[3][3] > 0.5;
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 ray = -INV_VIEW_MATRIX[2].xyz;
	if (ortho) eye += (INV_VIEW_MATRIX * vec4(near.xy / near.w, 0.0, 0.0)).xyz;
	else ray = normalize((INV_VIEW_MATRIX * vec4(near.xyz / near.w, 0.0)).xyz);
	float depth = texture(solid_depth, uv).r;
	vec4 hit = INV_PROJECTION_MATRIX * vec4(ndc, depth, 1.0);
	float stop = depth > 0.0 ? (-hit.z / hit.w) / max(1e-6, dot(ray, -INV_VIEW_MATRIX[2].xyz)) : 400.0;
	vec2 intervals[3];
	for (int body = 0; body < 3; body++) {
		intervals[body] = vec2(1e20, 0.0);
		if (body >= body_count) break;
		vec3 lo = item(body_base + body * 4).xyz, hi = item(body_base + body * 4 + 1).xyz;
		vec2 range = vec2(0.0, stop);
		// Restrict the DDA to the bounded water columns, not a rectangular overlay.
		if (slab(range, eye.x, ray.x, lo.x, hi.x) && slab(range, eye.y, ray.y, lo.y, hi.y) && slab(range, eye.z, ray.z, lo.z, hi.z)) intervals[body] = range;
	}
	vec3 incoming = vec3(0.0), available = vec3(1.0);
	bool touched = false;
	for (int i = 0; i < 3; i++) {
		int body = 0;
		if (intervals[1].x < intervals[body].x) body = 1;
		if (intervals[2].x < intervals[body].x) body = 2;
		if (intervals[body].x > stop) break;
		if (march_body(body, intervals[body], eye, ray, stop, uv, mat3(VIEW_MATRIX), 1.0 / VIEWPORT_SIZE, incoming, available)) touched = true;
		intervals[body] = vec2(1e20, 0.0);
	}
	if (!touched) discard;
	ALBEDO = incoming + available * texture(source_scene, uv).rgb;
	ALPHA = 1.0;
}
