#pragma once
// Native helpers for Forge Thy Doctrine (GDExtension). Same design rules as the Colossus core:
// data in / data out as packed arrays, no Dictionaries across the boundary in hot paths, every query is
// read-only on immutable data (so GDScript may call them from WorkerThreadPool tasks), deterministic maths.
//
//  ForgeMapGen  - map chunks: the whole of MapStreamer.chunk_objects in C++, output = ready MultiMesh buffers.
//  ForgeGrid    - uniform hash grid over a ship's module boxes: segment / near queries with HP kept natively.
//  ForgeUtil    - nearest-source distances (generator priority) for km-long ships.
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <cstdint>
#include <unordered_map>
#include <vector>

struct ForgeMapData;

class ForgeMapGen : public godot::RefCounted {
	GDCLASS(ForgeMapGen, godot::RefCounted)
public:
	ForgeMapGen();
	~ForgeMapGen();
	// fields: Array of the MapDefs field dictionaries. keep_out: [[x, y, z, r], ...]
	void set_map(int64_t seed, const godot::Array &fields, const godot::Array &keep_out);
	// Returns [rock, ice, shard, monolith, wreck, lattice, colliders]: six PackedFloat32Array of 16 floats per
	// instance (a MultiMesh buffer: 3 rows of 4 = basis * scale | position, then RGBA) and, for level 0 only,
	// the colliders (16 floats each: kind, pos(3), scale(3), basis rows(9)). Safe to call from worker threads.
	godot::Array gen_chunk(int level, int64_t x, int64_t y, int64_t z) const;
	// Chunks of `level` the camera sees: flat [x, y, z, distance / ring radius, ...].
	godot::PackedFloat64Array wanted_level(int level, double cx, double cy, double cz, double slack) const;
protected:
	static void _bind_methods();
private:
	ForgeMapData *d = nullptr;
};

class ForgeGrid : public godot::RefCounted {
	GDCLASS(ForgeGrid, godot::RefCounted)
public:
	// boxes: 6 floats per module (min xyz, max xyz) in ship space. Returns the module count.
	int build(const godot::PackedFloat32Array &boxes, double cell);
	void set_alive(int i, bool on);
	void set_all_alive(bool on);
	int count() const { return n; }
	// candidate module indices whose cells the segment / the sphere touches (alive or not)
	godot::PackedInt32Array along(const godot::Vector3 &a, const godot::Vector3 &b);
	godot::PackedInt32Array near_point(const godot::Vector3 &p, double r);
	// alive modules the segment really crosses: [PackedInt32Array indices, PackedFloat32Array distances from a], nearest first
	godot::Array segment_hits(const godot::Vector3 &a, const godot::Vector3 &b);
protected:
	static void _bind_methods();
private:
	int n = 0;
	float cell = 8.0f;
	std::vector<float> box;
	std::vector<uint8_t> alive;
	std::unordered_map<uint64_t, std::pair<int, int>> cells;
	std::vector<int> items;
	std::vector<uint32_t> stamp;
	uint32_t tick = 0;
	void collect(int64_t x, int64_t y, int64_t z, std::vector<int> &out);
	void gather_along(const godot::Vector3 &a, const godot::Vector3 &b, std::vector<int> &out);
};

class ForgeUtil : public godot::RefCounted {
	GDCLASS(ForgeUtil, godot::RefCounted)
public:
	// distance from every point to the nearest source (exact)
	godot::PackedFloat32Array nearest_dist(const godot::PackedVector3Array &points, const godot::PackedVector3Array &sources) const;
	int version() const { return 1; }
protected:
	static void _bind_methods();
};
