// Asphalt (road_asphalt, road_runoff) on the phone tiers: the same layered
// road (road_body.gdshaderinc) without normal maps, second samples or the
// sealant meanders, at 1024 px textures.
shader_type spatial;
render_mode cull_back;
#define ROAD_LOW
#include "res://games/unleashed/tracks/saltline/shaders/road_body.gdshaderinc"
