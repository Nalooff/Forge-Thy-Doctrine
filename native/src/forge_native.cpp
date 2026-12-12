#include "forge_native.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>

using namespace godot;

// ============================================================================ shared helpers
static const double TAU_D = 6.283185307179586;
static const double CELL0 = 5000.0;
static const double FACTOR = 3.0;
static const double LOAD_R = 3.0;
static const int SUB = 8;
static const int MAX_PER_CELL = 500;
enum Kind { K_ROCK = 0, K_ICE, K_SHARD, K_MONOLITH, K_WRECK, K_LATTICE, K_COUNT };

static int kind_of(const String &s) {
	if (s == "rock") return K_ROCK;
	if (s == "ice") return K_ICE;
	if (s == "shard") return K_SHARD;
	if (s == "monolith") return K_MONOLITH;
	if (s == "wreck") return K_WRECK;
	return K_LATTICE;
}

static double dget(const Dictionary &d, const char *k, double dflt) {
	String key(k);
	return d.has(key) ? (double)d[key] : dflt;
}
static void aget3(const Dictionary &d, const char *k, double *out, double a, double b, double c) {
	out[0] = a; out[1] = b; out[2] = c;
	String key(k);
	if (!d.has(key)) return;
	Array arr = d[key];
	if (arr.size() >= 3) { out[0] = (double)arr[0]; out[1] = (double)arr[1]; out[2] = (double)arr[2]; }
}

struct D3 { double x, y, z; };

struct Mask {
	enum T { UNIFORM, SLAB, SPHERE, SHELL, TORUS, RIBBON } type = UNIFORM;
	double y = 0, half = 0, r = 0, t = 1, R = 0, hemi = 0, amp = 0, wave = 1, width = 1;
	double c[3] = { 0, 0, 0 };
	double n[3] = { 0, 1, 0 };
};
struct Field {
	int kind = 0;
	double density = 0, rmin = 1, rmax = 1, spacing = 0;
	Color color;
	Mask mask;
};
struct ForgeMapData {
	int64_t seed = 0;
	std::vector<Field> fields;
	std::vector<std::array<double, 4>> keep;
};
struct Obj {
	int kind;
	Vector3 pos, scale;
	Basis basis;
	Color color;
};

static double cell_size(int level) { return CELL0 * std::pow(FACTOR, (double)level); }

// ---- deterministic RNG (identical to ChunkRng in map_streamer.gd): xorshift32 + integer hash on the output
struct Rng {
	uint32_t s;
	explicit Rng(int64_t seed) {
		uint32_t x = (uint32_t)((seed ^ 0x9E3779B9LL) & 0xFFFFFFFFLL);
		if (x == 0) x = 0x1234567u;
		s = x;
		for (int i = 0; i < 4; ++i) u32();
	}
	uint32_t u32() {
		uint32_t x = s;
		x ^= x << 13;
		x ^= x >> 17;
		x ^= x << 5;
		s = x;
		uint32_t h = x;
		h = ((h >> 16) ^ h) * 0x45d9f3bu;
		h = ((h >> 16) ^ h) * 0x45d9f3bu;
		return (h >> 16) ^ h;
	}
	double randf() { return (double)(u32() >> 8) / 16777216.0; }
	double range(double a, double b) { return a + (b - a) * randf(); }
};

static double lattice_hash(int64_t seed_v, int64_t i, int64_t j, int64_t k, int64_t axis) {
	int64_t h = (seed_v ^ (i * 374761393LL) ^ (j * 668265263LL) ^ (k * 2147483647LL) ^ (axis * 1274126177LL)) & 0x7fffffffLL;
	h = ((h ^ (h >> 13)) * 1274126177LL) & 0x7fffffffLL;
	return (double)(h % 10000) / 10000.0;
}

// ---- masks (ports of MapDefs.mask_overlaps / mask_value, same float32 steps as the GDScript Vector3 maths)
static bool mask_overlaps(const Mask &m, const D3 &o, double size) {
	double h = size * 0.5;
	double diag = size * 0.866;
	double cx = o.x + h, cy = o.y + h, cz = o.z + h;
	switch (m.type) {
		case Mask::SLAB:
			return std::fabs(cy - m.y) - h <= m.half;
		case Mask::SPHERE: {
			double len = (double)Vector3((real_t)(cx - m.c[0]), (real_t)(cy - m.c[1]), (real_t)(cz - m.c[2])).length();
			return len - diag <= m.r;
		}
		case Mask::SHELL: {
			Vector3 d((real_t)(cx - m.c[0]), (real_t)(cy - m.c[1]), (real_t)(cz - m.c[2]));
			if (m.hemi != 0.0 && (double)d.y * m.hemi < -diag) return false;
			return std::fabs((double)d.length() - m.r) - diag <= m.t;
		}
		case Mask::TORUS: {
			Vector3 nv = Vector3((real_t)m.n[0], (real_t)m.n[1], (real_t)m.n[2]).normalized();
			Vector3 d3((real_t)(cx - m.c[0]), (real_t)(cy - m.c[1]), (real_t)(cz - m.c[2]));
			real_t hh = d3.dot(nv);
			real_t rad = (d3 - nv * hh).length();
			real_t q = Vector2((real_t)((double)rad - m.R), hh).length();
			return (double)q - diag <= m.r;
		}
		case Mask::RIBBON:
			return std::fabs(cx) - h <= m.amp + m.width && std::fabs(cy - m.y) - h <= m.width;
		default:
			return true;
	}
}

static double mask_value(const Mask &m, const D3 &p) {
	switch (m.type) {
		case Mask::UNIFORM:
			return 1.0;
		case Mask::SLAB:
			return std::fabs(p.y - m.y) < m.half ? 1.0 : 0.0;
		case Mask::SPHERE: {
			double len = (double)Vector3((real_t)(p.x - m.c[0]), (real_t)(p.y - m.c[1]), (real_t)(p.z - m.c[2])).length();
			return len < m.r ? 1.0 : 0.0;
		}
		case Mask::SHELL: {
			Vector3 d((real_t)(p.x - m.c[0]), (real_t)(p.y - m.c[1]), (real_t)(p.z - m.c[2]));
			if (m.hemi != 0.0 && (double)d.y * m.hemi < 0.0) return 0.0;
			double v = 1.0 - std::fabs((double)d.length() - m.r) / m.t;
			return std::min(1.0, std::max(0.0, v));
		}
		case Mask::TORUS: {
			Vector3 nv = Vector3((real_t)m.n[0], (real_t)m.n[1], (real_t)m.n[2]).normalized();
			Vector3 d3((real_t)(p.x - m.c[0]), (real_t)(p.y - m.c[1]), (real_t)(p.z - m.c[2]));
			real_t h = d3.dot(nv);
			real_t rad = (d3 - nv * h).length();
			real_t q = Vector2((real_t)((double)rad - m.R), h).length();
			double v = 1.0 - (double)q / m.r;
			return std::min(1.0, std::max(0.0, v));
		}
		case Mask::RIBBON: {
			double wx = m.amp * std::sin(p.z / m.wave);
			double v = 1.0 - (double)Vector2((real_t)(p.x - wx), (real_t)p.y).length() / m.width;
			return std::min(1.0, std::max(0.0, v));
		}
	}
	return 0.0;
}

static void gen_objects(const ForgeMapData &md, int level, int64_t kx, int64_t ky, int64_t kz, std::vector<Obj> &out) {
	const double cs = cell_size(level);
	const double g = std::pow(FACTOR, (double)level);
	const double kp = std::pow(FACTOR, -3.0 * (double)level);
	const D3 origin = { (double)kx * cs, (double)ky * cs, (double)kz * cs };
	int64_t cseed = (md.seed ^ ((int64_t)level * 2654435761LL) ^ (kx * 73856093LL) ^ (ky * 19349663LL) ^ (kz * 83492791LL)) & 0x7fffffffLL;
	Rng rng(cseed);
	for (const Field &f : md.fields) {
		if (!mask_overlaps(f.mask, origin, cs)) continue;
		if (f.kind == K_LATTICE) {
			double sp = f.spacing * g;
			int64_t i0 = (int64_t)std::ceil(origin.x / sp), j0 = (int64_t)std::ceil(origin.y / sp), k0 = (int64_t)std::ceil(origin.z / sp);
			for (int64_t i = i0; (double)i * sp < origin.x + cs; ++i) {
				for (int64_t j = j0; (double)j * sp < origin.y + cs; ++j) {
					for (int64_t k = k0; (double)k * sp < origin.z + cs; ++k) {
						D3 node = { (double)i * sp, (double)j * sp, (double)k * sp };
						if (mask_value(f.mask, node) <= 0.0) continue;
						for (int axis = 0; axis < 3; ++axis) {
							if (lattice_hash(md.seed + (int64_t)level * 977, i, j, k, axis) < 0.38 && (int)out.size() < MAX_PER_CELL) {
								double th = (f.rmin + (f.rmax - f.rmin) * lattice_hash(md.seed + 7 + (int64_t)level * 977, i, j, k, axis)) * g;
								Vector3 sc((real_t)th, (real_t)th, (real_t)th);
								sc[axis] = (real_t)sp;
								Vector3 cen((real_t)(node.x - origin.x), (real_t)(node.y - origin.y), (real_t)(node.z - origin.z));
								cen[axis] = (real_t)((double)cen[axis] + sp * 0.5);
								out.push_back({ f.kind, cen, sc, Basis(), f.color });
							}
						}
					}
				}
			}
			continue;
		}
		const double sub = cs / (double)SUB;
		const double sub_km = sub / 1000.0;
		const double per_unit = f.density * sub_km * sub_km * sub_km * kp;
		struct Cell { int ix, iy, iz; double m; };
		std::vector<Cell> cells;
		double total = 0.0;
		if (f.mask.type == Mask::UNIFORM) {
			total = (double)(SUB * SUB * SUB);
			cells.reserve(SUB * SUB * SUB);
			for (int ix = 0; ix < SUB; ++ix)
				for (int iy = 0; iy < SUB; ++iy)
					for (int iz = 0; iz < SUB; ++iz) cells.push_back({ ix, iy, iz, 1.0 });
		} else {
			for (int ix = 0; ix < SUB; ++ix)
				for (int iy = 0; iy < SUB; ++iy)
					for (int iz = 0; iz < SUB; ++iz) {
						D3 p = { origin.x + (double)(real_t)((ix + 0.5) * sub), origin.y + (double)(real_t)((iy + 0.5) * sub), origin.z + (double)(real_t)((iz + 0.5) * sub) };
						double m = mask_value(f.mask, p);
						if (m > 0.0) {
							cells.push_back({ ix, iy, iz, m });
							total += m;
						}
					}
		}
		if (total <= 0.0) continue;
		double budget = (double)(MAX_PER_CELL - (int)out.size());
		double scale_down = std::min(1.0, budget / std::max(per_unit * total, 1e-9));
		for (const Cell &cl : cells) {
			double e = per_unit * cl.m * scale_down;
			double fl = std::floor(e);
			int n = (int)fl + (rng.randf() < e - fl ? 1 : 0);
			for (int q = 0; q < n; ++q) {
				double ox = ((double)cl.ix + rng.randf()) * sub;
				double oy = ((double)cl.iy + rng.randf()) * sub;
				double oz = ((double)cl.iz + rng.randf()) * sub;
				Vector3 off((real_t)ox, (real_t)oy, (real_t)oz);
				double r = (f.rmin + (f.rmax - f.rmin) * std::pow(rng.randf(), 2.2)) * g;
				double e1 = rng.randf() * TAU_D;
				double e2 = rng.randf() * TAU_D;
				double e3 = rng.randf() * TAU_D;
				Basis rot = Basis::from_euler(Vector3((real_t)e1, (real_t)e2, (real_t)e3));
				double sa = rng.range(0.7, 1.4);
				double sb = rng.range(0.6, 1.1);
				double sc2 = rng.range(0.7, 1.4);
				double tint = rng.range(0.8, 1.15);
				D3 pa = { origin.x + (double)off.x, origin.y + (double)off.y, origin.z + (double)off.z };
				bool blocked = false;
				for (const auto &ko : md.keep) {
					double len = (double)Vector3((real_t)(pa.x - ko[0]), (real_t)(pa.y - ko[1]), (real_t)(pa.z - ko[2])).length();
					if (len < ko[3] + r) blocked = true;
				}
				if (blocked) continue;
				Vector3 scale((real_t)(r * sa), (real_t)(r * sb), (real_t)(r * sc2));
				Basis basis = rot;
				switch (f.kind) {
					case K_SHARD:
						scale = Vector3((real_t)(r * 0.35), (real_t)(r * 1.6), (real_t)(r * 0.35));
						break;
					case K_MONOLITH:
						scale = Vector3((real_t)(r * 0.35 * sa), (real_t)(r * 5.0), (real_t)(r * 0.35 * sc2));
						basis = Basis(Vector3(0, 1, 0), (real_t)(rng.randf() * TAU_D));
						break;
					case K_WRECK:
						scale = Vector3((real_t)(r * sa * 1.6), (real_t)(r * sb * 0.7), (real_t)(r * sc2 * 3.0));
						break;
					default:
						break;
				}
				const Color &c = f.color;
				out.push_back({ f.kind, off, scale, basis, Color((float)((double)c.r * tint), (float)((double)c.g * tint), (float)((double)c.b * tint), 1.0f) });
			}
		}
	}
}

// ============================================================================ ForgeMapGen
ForgeMapGen::ForgeMapGen() { d = new ForgeMapData(); }
ForgeMapGen::~ForgeMapGen() { delete d; }

void ForgeMapGen::set_map(int64_t seed, const Array &fields, const Array &keep_out) {
	ForgeMapData *nd = new ForgeMapData();
	nd->seed = seed;
	for (int i = 0; i < fields.size(); ++i) {
		Dictionary fd = fields[i];
		Field f;
		f.kind = kind_of(String(fd["kind"]));
		f.density = dget(fd, "density", 0.0);
		f.rmin = dget(fd, "rmin", 1.0);
		f.rmax = dget(fd, "rmax", 1.0);
		f.spacing = dget(fd, "spacing", 0.0);
		f.color = fd.has(String("color")) ? (Color)fd["color"] : Color(0.5f, 0.5f, 0.5f);
		Dictionary md = fd.has(String("mask")) ? (Dictionary)fd["mask"] : Dictionary();
		Mask &m = f.mask;
		String t = md.has(String("type")) ? String(md["type"]) : String("uniform");
		if (t == "slab") m.type = Mask::SLAB;
		else if (t == "sphere") m.type = Mask::SPHERE;
		else if (t == "shell") m.type = Mask::SHELL;
		else if (t == "torus") m.type = Mask::TORUS;
		else if (t == "ribbon") m.type = Mask::RIBBON;
		else m.type = Mask::UNIFORM;
		m.y = dget(md, "y", 0.0);
		m.half = dget(md, "half", 0.0);
		m.r = dget(md, "r", 0.0);
		m.t = dget(md, "t", 1.0);
		m.R = dget(md, "R", 0.0);
		m.hemi = dget(md, "hemi", 0.0);
		m.amp = dget(md, "amp", 0.0);
		m.wave = dget(md, "wave", 1.0);
		m.width = dget(md, "width", 1.0);
		aget3(md, "c", m.c, 0, 0, 0);
		aget3(md, "n", m.n, 0, 1, 0);
		nd->fields.push_back(f);
	}
	for (int i = 0; i < keep_out.size(); ++i) {
		Array k = keep_out[i];
		if (k.size() >= 4) nd->keep.push_back({ (double)k[0], (double)k[1], (double)k[2], (double)k[3] });
	}
	ForgeMapData *old = d;
	d = nd;
	delete old;
}

Array ForgeMapGen::gen_chunk(int level, int64_t x, int64_t y, int64_t z) const {
	std::vector<Obj> objs;
	gen_objects(*d, level, x, y, z, objs);
	std::vector<float> bufs[K_COUNT];
	std::vector<float> col;
	for (const Obj &o : objs) {
		Basis bs = o.basis.scaled(o.scale);
		std::vector<float> &b = bufs[o.kind];
		b.push_back(bs.rows[0][0]); b.push_back(bs.rows[0][1]); b.push_back(bs.rows[0][2]); b.push_back(o.pos.x);
		b.push_back(bs.rows[1][0]); b.push_back(bs.rows[1][1]); b.push_back(bs.rows[1][2]); b.push_back(o.pos.y);
		b.push_back(bs.rows[2][0]); b.push_back(bs.rows[2][1]); b.push_back(bs.rows[2][2]); b.push_back(o.pos.z);
		b.push_back(o.color.r); b.push_back(o.color.g); b.push_back(o.color.b); b.push_back(o.color.a);
		if (level == 0) {
			col.push_back((float)o.kind);
			col.push_back(o.pos.x); col.push_back(o.pos.y); col.push_back(o.pos.z);
			col.push_back(o.scale.x); col.push_back(o.scale.y); col.push_back(o.scale.z);
			for (int r = 0; r < 3; ++r) { col.push_back(o.basis.rows[r][0]); col.push_back(o.basis.rows[r][1]); col.push_back(o.basis.rows[r][2]); }
		}
	}
	Array out;
	auto to_packed = [](const std::vector<float> &v) {
		PackedFloat32Array p;
		p.resize((int64_t)v.size());
		if (!v.empty()) std::memcpy(p.ptrw(), v.data(), v.size() * sizeof(float));
		return p;
	};
	for (int k = 0; k < K_COUNT; ++k) out.push_back(to_packed(bufs[k]));
	out.push_back(to_packed(col));
	return out;
}

PackedFloat64Array ForgeMapGen::wanted_level(int level, double cx, double cy, double cz, double slack) const {
	PackedFloat64Array out;
	const double cs = cell_size(level);
	const int64_t c0 = (int64_t)std::floor(cx / cs), c1 = (int64_t)std::floor(cy / cs), c2 = (int64_t)std::floor(cz / cs);
	const double ring = LOAD_R * cs;
	const double outer = ring * slack;
	const double inner = level > 0 ? LOAD_R * cell_size(level - 1) * 0.55 : -1.0;
	const int r = (int)std::ceil(LOAD_R * slack) + 1;
	for (int dx = -r; dx <= r; ++dx)
		for (int dy = -r; dy <= r; ++dy)
			for (int dz = -r; dz <= r; ++dz) {
				Vector3 ctr((real_t)(((double)(c0 + dx) + 0.5) * cs - cx), (real_t)(((double)(c1 + dy) + 0.5) * cs - cy), (real_t)(((double)(c2 + dz) + 0.5) * cs - cz));
				double dd = (double)ctr.length();
				if (dd - 0.87 * cs > outer) continue;
				if (level > 0 && dd + 0.87 * cs < inner) continue;
				out.push_back((double)(c0 + dx));
				out.push_back((double)(c1 + dy));
				out.push_back((double)(c2 + dz));
				out.push_back(dd / ring);
			}
	return out;
}

void ForgeMapGen::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_map", "seed", "fields", "keep_out"), &ForgeMapGen::set_map);
	ClassDB::bind_method(D_METHOD("gen_chunk", "level", "x", "y", "z"), &ForgeMapGen::gen_chunk);
	ClassDB::bind_method(D_METHOD("wanted_level", "level", "cx", "cy", "cz", "slack"), &ForgeMapGen::wanted_level);
}

// ============================================================================ ForgeGrid
static inline uint64_t cell_key(int64_t x, int64_t y, int64_t z) {
	const int64_t O = 1 << 20;
	return (uint64_t)(x + O) | ((uint64_t)(y + O) << 21) | ((uint64_t)(z + O) << 42);
}

int ForgeGrid::build(const PackedFloat32Array &boxes, double p_cell) {
	n = (int)(boxes.size() / 6);
	cell = (float)std::max(p_cell, 0.001);
	box.assign(boxes.ptr(), boxes.ptr() + (size_t)n * 6);
	alive.assign(n, 1);
	stamp.assign(n, 0);
	tick = 0;
	cells.clear();
	items.clear();
	std::vector<std::pair<uint64_t, int>> ent;
	ent.reserve((size_t)n * 2);
	for (int i = 0; i < n; ++i) {
		const float *b = &box[(size_t)i * 6];
		int64_t lo[3], hi[3];
		for (int a = 0; a < 3; ++a) {
			lo[a] = (int64_t)std::floor(b[a] / cell);
			hi[a] = (int64_t)std::floor(b[a + 3] / cell);
		}
		for (int64_t z = lo[2]; z <= hi[2]; ++z)
			for (int64_t y = lo[1]; y <= hi[1]; ++y)
				for (int64_t x = lo[0]; x <= hi[0]; ++x) ent.push_back({ cell_key(x, y, z), i });
	}
	std::sort(ent.begin(), ent.end());
	items.resize(ent.size());
	for (size_t k = 0; k < ent.size(); ++k) items[k] = ent[k].second;
	size_t k = 0;
	while (k < ent.size()) {
		size_t e = k;
		while (e < ent.size() && ent[e].first == ent[k].first) ++e;
		cells[ent[k].first] = { (int)k, (int)e };
		k = e;
	}
	return n;
}

void ForgeGrid::set_alive(int i, bool on) {
	if (i >= 0 && i < n) alive[i] = on ? 1 : 0;
}
void ForgeGrid::set_all_alive(bool on) { std::fill(alive.begin(), alive.end(), on ? 1 : 0); }

void ForgeGrid::collect(int64_t x, int64_t y, int64_t z, std::vector<int> &out) {
	auto it = cells.find(cell_key(x, y, z));
	if (it == cells.end()) return;
	for (int k = it->second.first; k < it->second.second; ++k) {
		int idx = items[k];
		if (stamp[idx] != tick) {
			stamp[idx] = tick;
			out.push_back(idx);
		}
	}
}

void ForgeGrid::gather_along(const Vector3 &a, const Vector3 &b, std::vector<int> &out) {
	if (++tick == 0) { std::fill(stamp.begin(), stamp.end(), 0); tick = 1; }
	Vector3 d = b - a;
	int64_t c[3], ce[3];
	int st[3];
	float tmax[3], tdelta[3];
	for (int ax = 0; ax < 3; ++ax) {
		c[ax] = (int64_t)std::floor(a[ax] / cell);
		ce[ax] = (int64_t)std::floor(b[ax] / cell);
		st[ax] = d[ax] > 0.0f ? 1 : -1;
		tmax[ax] = INFINITY;
		tdelta[ax] = INFINITY;
		if (std::fabs(d[ax]) > 1e-9f) {
			float nb = ((float)c[ax] + (st[ax] > 0 ? 1.0f : 0.0f)) * cell;
			tmax[ax] = (nb - a[ax]) / d[ax];
			tdelta[ax] = cell / std::fabs(d[ax]);
		}
	}
	int guard = 0;
	while (guard++ < 16384) {
		collect(c[0], c[1], c[2], out);
		if (c[0] == ce[0] && c[1] == ce[1] && c[2] == ce[2]) break;
		int axm = (tmax[0] <= tmax[1] && tmax[0] <= tmax[2]) ? 0 : (tmax[1] <= tmax[2] ? 1 : 2);
		if (tmax[axm] > 1.0f) break;
		c[axm] += st[axm];
		tmax[axm] += tdelta[axm];
	}
}

PackedInt32Array ForgeGrid::along(const Vector3 &a, const Vector3 &b) {
	std::vector<int> out;
	if (n > 0) gather_along(a, b, out);
	PackedInt32Array p;
	p.resize((int64_t)out.size());
	if (!out.empty()) std::memcpy(p.ptrw(), out.data(), out.size() * sizeof(int));
	return p;
}

PackedInt32Array ForgeGrid::near_point(const Vector3 &p, double r) {
	std::vector<int> out;
	if (n > 0) {
		if (++tick == 0) { std::fill(stamp.begin(), stamp.end(), 0); tick = 1; }
		int64_t lo[3], hi[3];
		for (int a = 0; a < 3; ++a) {
			lo[a] = (int64_t)std::floor((p[a] - r) / cell);
			hi[a] = (int64_t)std::floor((p[a] + r) / cell);
		}
		for (int64_t x = lo[0]; x <= hi[0]; ++x)
			for (int64_t y = lo[1]; y <= hi[1]; ++y)
				for (int64_t z = lo[2]; z <= hi[2]; ++z) collect(x, y, z, out);
	}
	PackedInt32Array pa;
	pa.resize((int64_t)out.size());
	if (!out.empty()) std::memcpy(pa.ptrw(), out.data(), out.size() * sizeof(int));
	return pa;
}

Array ForgeGrid::segment_hits(const Vector3 &a, const Vector3 &b) {
	std::vector<int> cand;
	if (n > 0) gather_along(a, b, cand);
	const Vector3 d = b - a;
	const float len = d.length();
	std::vector<std::pair<float, int>> hits;
	for (int idx : cand) {
		if (!alive[idx]) continue;
		const float *bx = &box[(size_t)idx * 6];
		if (a.x >= bx[0] && a.x <= bx[3] && a.y >= bx[1] && a.y <= bx[4] && a.z >= bx[2] && a.z <= bx[5]) {
			hits.push_back({ 0.0f, idx });
			continue;
		}
		float t0 = 0.0f, t1 = 1.0f;
		bool ok = true;
		for (int ax = 0; ax < 3 && ok; ++ax) {
			if (std::fabs(d[ax]) < 1e-12f) {
				if (a[ax] < bx[ax] || a[ax] > bx[ax + 3]) ok = false;
			} else {
				float ta = (bx[ax] - a[ax]) / d[ax], tb = (bx[ax + 3] - a[ax]) / d[ax];
				if (ta > tb) std::swap(ta, tb);
				t0 = std::max(t0, ta);
				t1 = std::min(t1, tb);
				if (t0 > t1) ok = false;
			}
		}
		if (ok) hits.push_back({ t0 * len, idx });
	}
	std::sort(hits.begin(), hits.end());
	PackedInt32Array pi;
	PackedFloat32Array pd;
	pi.resize((int64_t)hits.size());
	pd.resize((int64_t)hits.size());
	for (size_t i = 0; i < hits.size(); ++i) {
		pi[(int64_t)i] = hits[i].second;
		pd[(int64_t)i] = hits[i].first;
	}
	Array out;
	out.push_back(pi);
	out.push_back(pd);
	return out;
}

void ForgeGrid::_bind_methods() {
	ClassDB::bind_method(D_METHOD("build", "boxes", "cell"), &ForgeGrid::build);
	ClassDB::bind_method(D_METHOD("set_alive", "i", "on"), &ForgeGrid::set_alive);
	ClassDB::bind_method(D_METHOD("set_all_alive", "on"), &ForgeGrid::set_all_alive);
	ClassDB::bind_method(D_METHOD("count"), &ForgeGrid::count);
	ClassDB::bind_method(D_METHOD("along", "a", "b"), &ForgeGrid::along);
	ClassDB::bind_method(D_METHOD("near_point", "p", "r"), &ForgeGrid::near_point);
	ClassDB::bind_method(D_METHOD("segment_hits", "a", "b"), &ForgeGrid::segment_hits);
}

// ============================================================================ ForgeUtil
PackedFloat32Array ForgeUtil::nearest_dist(const PackedVector3Array &points, const PackedVector3Array &sources) const {
	const int64_t np = points.size(), ns = sources.size();
	PackedFloat32Array out;
	out.resize(np);
	if (ns == 0 || np == 0) {
		for (int64_t i = 0; i < np; ++i) out[i] = 0.0f;
		return out;
	}
	Vector3 lo(INFINITY, INFINITY, INFINITY), hi(-INFINITY, -INFINITY, -INFINITY);
	for (int64_t i = 0; i < ns; ++i) { lo = lo.min(sources[i]); hi = hi.max(sources[i]); }
	Vector3 span = (hi - lo).max(Vector3(1, 1, 1));
	double cellsz = std::max(std::cbrt((double)span.x * span.y * span.z / (double)ns) * 1.5, 1.0);
	std::unordered_map<uint64_t, std::vector<int>> grid;
	for (int64_t i = 0; i < ns; ++i) {
		const Vector3 &g = sources[i];
		grid[cell_key((int64_t)std::floor(g.x / cellsz), (int64_t)std::floor(g.y / cellsz), (int64_t)std::floor(g.z / cellsz))].push_back((int)i);
	}
	// beyond this ring every source has been scanned
	Vector3 plo = lo, phi = hi;
	for (int64_t i = 0; i < np; ++i) { plo = plo.min(points[i]); phi = phi.max(points[i]); }
	Vector3 ext = phi - plo;
	const int max_ring = (int)std::ceil((double)std::max(ext.x, std::max(ext.y, ext.z)) / cellsz) + 2;
	for (int64_t i = 0; i < np; ++i) {
		const Vector3 &p = points[i];
		const int64_t c0 = (int64_t)std::floor(p.x / cellsz), c1 = (int64_t)std::floor(p.y / cellsz), c2 = (int64_t)std::floor(p.z / cellsz);
		float best = INFINITY;
		for (int r = 0; r <= max_ring; ++r) {
			for (int dx = -r; dx <= r; ++dx)
				for (int dy = -r; dy <= r; ++dy)
					for (int dz = -r; dz <= r; ++dz) {
						if (std::max(std::abs(dx), std::max(std::abs(dy), std::abs(dz))) != r) continue;
						auto it = grid.find(cell_key(c0 + dx, c1 + dy, c2 + dz));
						if (it == grid.end()) continue;
						for (int gi : it->second) {
							const Vector3 &g = sources[gi];
							float ex = p.x - g.x, ey = p.y - g.y, ez = p.z - g.z;
							float d2 = ex * ex + ey * ey + ez * ez;
							if (d2 < best) best = d2;
						}
					}
			float bound = (float)(r * cellsz);
			if (best <= bound * bound) break;
		}
		out[i] = best < INFINITY ? std::sqrt(best) : 0.0f;
	}
	return out;
}

void ForgeUtil::_bind_methods() {
	ClassDB::bind_method(D_METHOD("nearest_dist", "points", "sources"), &ForgeUtil::nearest_dist);
	ClassDB::bind_method(D_METHOD("version"), &ForgeUtil::version);
}
