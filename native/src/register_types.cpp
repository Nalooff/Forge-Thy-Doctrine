#include "register_types.h"
#include "forge_native.h"
#include <godot_cpp/core/class_db.hpp>
using namespace godot;
void initialize_forge_native_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
	GDREGISTER_CLASS(ForgeMapGen);
	GDREGISTER_CLASS(ForgeGrid);
	GDREGISTER_CLASS(ForgeUtil);
}
void uninitialize_forge_native_module(ModuleInitializationLevel p_level) {}
extern "C" {
GDExtensionBool GDE_EXPORT forge_native_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address, const GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
	init_obj.register_initializer(initialize_forge_native_module);
	init_obj.register_terminator(uninitialize_forge_native_module);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
}
