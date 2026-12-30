#include "sw_clip.h"
#include "sw_ground.h"
#include "sw_movie.h"
#include "sw_pose.h"
#include "sw_shade.h"
#include "sw_storage.h"
#include "sw_ui.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static void initialize_swnative(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
	GDREGISTER_CLASS(SwStorage);
	GDREGISTER_CLASS(SwUi);
	GDREGISTER_CLASS(SwMovie);
	GDREGISTER_CLASS(SwPose);
	GDREGISTER_CLASS(SwShade);
	GDREGISTER_CLASS(SwGround);
	GDREGISTER_CLASS(SwClip);
}

static void uninitialize_swnative(ModuleInitializationLevel level) { (void)level; }

extern "C" {
GDExtensionBool GDE_EXPORT swnative_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		const GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
	init.register_initializer(initialize_swnative);
	init.register_terminator(uninitialize_swnative);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
}
