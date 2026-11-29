shader_type spatial;
render_mode cull_back;

// lit_vc.gdshader for shop awnings (ShopDressing): stripes painted the marker colour
// take each instance's own colour from INSTANCE_CUSTOM.rgb (sRGB).
#define AWNING
#include "res://shaders/lit_vc.gdshaderinc"
