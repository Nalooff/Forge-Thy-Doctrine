# Optimisation notes - huge maps and huge ships

What was researched, what is implemented, what is not (yet). Numbers come from `tests/bench_ship.gd` and the tests named below.

## Principles (kept from the research)
1. **The scene graph is not the world.** Positions in the scene stay small (floating origin); the real world lives in 64-bit numbers. (Game Developer, "A Real-Time Procedural Universe, Part Three: Matters of Scale"; Unity forum "Techniques for a Large Space Game".)
2. **Describe, do not store.** Content is a function of (seed, coordinates): chunks are generated where the camera looks and dropped after.
3. **Detail follows distance, and the transition must be invisible.** Rings of LOD with dithered cross-fade (Godot "Visibility ranges (HLOD)" docs, dither/fade modes), far objects replaced by fewer, bigger, simpler ones (impostor / instancing threads on gamedev.net for asteroid fields; layered impostors, Jeschke et al.).
4. **Pay per active thing, not per thing.** Time-slice, aggregate, make updates incremental, sleep what nobody looks at.
5. **Few nodes, few draw calls.** MultiMesh for anything repeated; one node per moving ship part type, not per module.
6. **Depth precision:** near plane proportional to the view distance, far plane covering the last ring (reverse-Z in Godot 4.3+ Forward+; logarithmic depth buffers are the fallback elsewhere).
7. **Native code only for a proven hot loop** (GDExtension: godot-cpp / godot-rust). See "Native bridge" below.

## Implemented
| Trick | Where | Effect |
|---|---|---|
| 64-bit absolute positions (`Vec3D`) | `scripts/world/vec3d.gd` | a plain Vector3 loses a 10 m offset at 900,000 km; Vec3D keeps it |
| Floating origin (rebase every 4 km) | `WorldSpace` | scene coordinates always small; physics unchanged |
| Dormant far ships | `FarSim` | ships > 120 km are a point + velocity |
| Chunks from (seed, coordinates) | `MapStreamer.chunk_objects` | map size costs nothing |
| **Rings of detail, no render edge** | `MapStreamer` (4 levels: 5/15/45/135 km chunks, 27x fewer objects that are 3x bigger per level) | far field has the same rock volume; `tests/lod_test.gd` checks volume, coverage, overlap |
| Dithered fade in the shader (opaque, no sorting) | `MapStreamer.FADE_SHADER` | rings cross-fade into each other and the last one into the fog |
| Simpler meshes per level (10x5 -> 6x3 -> 5x2 -> 4x2 sphere) | `MapStreamer.setup` | far geometry ~16 triangles |
| Coarser lattice at distance (scaffold lattice) | `chunk_objects`, lattice branch | no weird edge when zoomed out |
| Fast rejection of empty chunks | `MapDefs.mask_overlaps` | most chunks of a ring/shell/slab map cost nothing |
| Mask-guided sampling (not rejection sampling) | `chunk_objects` | thin rings stay dense at every level |
| Time-sliced loading queue | `MapStreamer.pump` (3 ms / frame) | no hitch when the camera moves or zooms |
| **Chunks generated on worker threads** (`WorkerThreadPool`, 6 in flight) | `MapStreamer._job`, `pump` | the main thread only builds a MultiMesh from a finished buffer |
| **Chunks as packed MultiMesh buffers, no Dictionary per object** | `MapStreamer.chunk_buffers`, `ForgeMapGen.gen_chunk` | same data layout in GDScript and C++ |
| **Native chunk generation** (GDExtension `forge_native`) | `native/src/forge_native.cpp` | ~0.03 ms per chunk instead of ~3 ms (~100x), same objects float for float |
| **Native visibility query** | `ForgeMapGen.wanted_level` | 4 levels in ~0.2 ms instead of ~2.6 ms |
| **Native module grid + segment hits** (alive flags kept natively) | `ForgeGrid`, `Ship._segment_hits` | grid walk, box tests and sort in one call |
| **Native nearest-generator priority** | `ForgeUtil.nearest_dist`, `Ship._assign_groups` | exact, replaces the 40 ms rebuild loop |
| Collision bodies a couple per update, nearest first | `MapStreamer.MAX_BODIES_PER_UPDATE` | no spike when a ring of chunks gets physics |
| MultiMesh buffers written in one call | `_load_chunk` | much faster than per-instance setters |
| Physics only around the ship | `COLLIDE_R` | visual rings have no colliders |
| Camera planes follow distance and the last ring | `cam_rig._fit_planes` | no clipping, depth precision kept |
| Far bodies as impostors with true direction / size | `FarBackdrop` | planets / stars cost 1 mesh each |
| A sun on every map, readable ambient | `MapDefs._m` | no unreadable map |
| Power in <= 64 priority groups, cached priority, aggregated thrust | `Ship._allocate_power` etc. | per-frame cost independent of module count |
| Time-sliced heat (~150 modules / frame) | `Ship._thermal_step` | |
| Incremental update on module death | `Ship._on_module_died` | no 40 ms rebuild per kill |
| Spatial hash for hits / rays, **built on the first hit** | `Ship.modules_along`, `_ensure_grid` | no cost until something is hit |
| **Detail simulation sleeps** when far from the camera and untouched; a hit wakes it | `Ship.lod_far`, `recently_hit` | "do not think about thousands of modules until you hit something" |
| Ship LOD by the renderer: flames/guns -> bodies -> hull -> beacon | `Ship._build_lod` (visibility ranges + dither fade) | a far ship is a >= 3 px glow, never a hole |
| MultiMesh ship visuals | `Ship._build_batches` | 8,000 modules = 7 scene nodes |
| O(1) module lookup, link index, spatial-hash overlaps, per-z hull cache | `ShipData` | validation 10.9 s -> 0.4 s for 3,000 modules |
| Editor handles as one MultiMesh, constant 6 px, LOD | `ship_editor._update_handle_lod` | same handles at 18 m and 90 km (checked under a renderer) |

Bullets: a projectile only meets the hull's convex shapes (physics); module-level work (grid lookup, damage) happens on contact. Distant ships are not simulated in detail, so the "fake render" is: the visual is a cheap stand-in, and the detailed answer is computed only when a hit lands.

Measured: 3,000-module ship 338 ms -> ~2.4 ms per physics frame; 8,000 modules ~2.3 ms median; arena startup streams only the 40 nearest chunks synchronously.

## Not done (ideas, in order of value)
1. **Truly lazy module records**: today every module has a runtime dict at spawn (8,000 modules = 1.3 s, a lot of memory x 80 ships). Next step: keep modules as packed arrays (struct of arrays) and create a dict only for a module that is hit, damaged, inspected or is a gun / thruster. Internal pristine modules would exist only in the group aggregates.
2. **GPU culling / occlusion** for map chunks (Godot occlusion culling needs baked occluders; not suited to generated content). Frustum culling is already free for MultiMeshes.
3. **Impostor billboards for the farthest ring** (one quad per cluster instead of boxes): another 5-10x on level 3.
4. **Sector interest management** for 80 players (send only what is in range; each client runs its own floating origin).
5. **Slice `_assign_groups`** (the 40 ms priority rebuild after a generator dies on an 8,000-module ship).

## Native bridge (GDExtension `forge_native`) - implemented, modelled on the Colossus core
What was taken from Colossus (`D:\Godot\colossus\native`): data in / data out as packed arrays, immutable data so queries can run on worker threads, a hash grid over module boxes with the alive flags kept natively, deterministic maths (`-ffp-contract=off`, `/fp:strict`), a build profile with only the classes needed, a GDScript fallback for everything, and CI builds.
- Classes: `ForgeMapGen` (chunks, visibility), `ForgeGrid` (module grid, segment hits), `ForgeUtil` (nearest distances). Wrapper with fallback: `scripts/world/accel.gd`. Build and install: `native/README.md`.
- **Chunk generation is the same algorithm in both languages**: the random numbers are integer-only (xorshift32 + hash, `MapStreamer.ChunkRng` / `struct Rng` in C++), and the float steps copy the GDScript Vector3 maths. A parity test (`tests/world_test.gd`, when the library is loaded) compares the buffers float for float; 9,964 chunks of the four playgrounds matched when it was written.
- Not native yet (candidates, in order): `Interior.route` (A* on 30k cells, editor only), the per-module sim loops for 50,000+ module ships, the physics bodies of near chunks (PhysicsServer3D instead of nodes), RenderingServer instances instead of chunk nodes.

## Sources
- Godot docs, Visibility ranges (HLOD): https://docs.godotengine.org/en/stable/tutorials/3d/visibility_ranges.html
- Game Developer, A Real-Time Procedural Universe, Part Three: Matters of Scale: https://gamedeveloper.com/programming/a-real-time-procedural-universe-part-three-matters-of-scale
- Game Developer, Logarithmic Depth Buffer: https://gamedeveloper.com/programming/logarithmic-depth-buffer
- Unity forum, Techniques for a Large Space Game: https://discussions.unity.com/t/techniques-for-a-large-space-game/523582
- gamedev.net, billboarding / impostors for asteroid fields: https://www.gamedev.net/forums/topic/679684-proper-billboardingimpostors-for-asteroids-fields-where-object-instances-are-re-scaled/5298384/
- Jeschke et al., layered impostors: https://www.cg.tuwien.ac.at/research/vr/layeredimpostor/jeschke_gi2002.pdf
- Godot forum, performance of native code vs GDScript: https://forum.godotengine.org/t/performance-implications-of-using-native-code-instead-of-gdscript/120365
