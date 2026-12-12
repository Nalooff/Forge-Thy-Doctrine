class_name Accel
extends RefCounted
## Native helpers (GDExtension "forge_native", see native/README.md) with a GDScript fallback everywhere:
## the game runs without the library, only slower. Set `enabled = false` to force the GDScript paths (tests).

static var enabled := true
static var _util: Object = null


static func has_native() -> bool:
	return ClassDB.class_exists("ForgeMapGen") and ClassDB.class_exists("ForgeGrid") and ClassDB.class_exists("ForgeUtil")


static func active() -> bool:
	return enabled and has_native()


## A fresh native map generator, or null.
static func map_gen() -> Object:
	return ClassDB.instantiate("ForgeMapGen") if active() else null


## A fresh native module grid, or null.
static func grid() -> Object:
	return ClassDB.instantiate("ForgeGrid") if active() else null


## The shared native utility object (nearest distances), or null.
static func util() -> Object:
	if not active():
		return null
	if _util == null:
		_util = ClassDB.instantiate("ForgeUtil")
	return _util


static func status() -> String:
	if not has_native():
		return "GDScript (native library not loaded)"
	return "native C++ (forge_native)" if enabled else "GDScript (native disabled)"
