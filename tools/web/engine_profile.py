# The trimmed web engine (tools/build-engine.sh): Godot 4.6.3's web_nothreads release template
# with only what the game uses. 2D through the Compatibility renderer, GDScript, WebSocket
# (online play), WebRTC (direct links between two browsers), RegEx, the fallback text server (the
# HD scoreboard and names), HTTPRequest and the core audio streams, and 3D meshes for the HD skaters. No physics, navigation, XR, GUI beyond the basic controls,
# compressed-texture codecs or audio/video decoders.
optimize = "speed_trace"   # -O2
lto = "full"
production = "yes"
deprecated = "no"
disable_3d = "no"   # the HD skaters are a 3D model (view/hd/live.gd)
disable_advanced_gui = "yes"
disable_physics_2d = "yes"
disable_physics_3d = "yes"
disable_navigation_2d = "yes"
disable_navigation_3d = "yes"
disable_xr = "yes"
minizip = "no"
brotli = "yes"   # the default font, which the HD graphics write with, is WOFF2
modules_enabled_by_default = "no"
module_gdscript_enabled = "yes"
module_regex_enabled = "yes"
module_webp_enabled = "yes"   # the pictures of the HD graphics
module_websocket_enabled = "yes"
module_webrtc_enabled = "yes"
module_text_server_fb_enabled = "yes"
module_freetype_enabled = "yes"
module_mbedtls_enabled = "yes"
