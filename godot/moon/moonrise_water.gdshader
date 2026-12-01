shader_type spatial;
// Static water columns plus live captures of three horizontal reflection planes.
// The column ray and optical transfer follow pinned Ink Studio (MIT).
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled;

#define INK_MOONRISE_WATER
#include "res://ink_garden_water.gdshaderinc"
