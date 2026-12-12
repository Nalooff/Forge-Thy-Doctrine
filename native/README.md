# forge_native - native acceleration (GDExtension, C++)

Optional. The game runs without it (every call has a GDScript fallback, see `scripts/world/accel.gd`); with it
map streaming and big-ship hit tests are much cheaper. Modelled on the Colossus core (`D:\Godot\colossus\native`).

## What it contains
| Class | What it does | Used by |
|---|---|---|
| `ForgeMapGen` | `set_map`, `gen_chunk(level, x, y, z)` (MultiMesh buffers + level-0 colliders), `wanted_level(...)` | `MapStreamer` |
| `ForgeGrid` | hash grid over module boxes: `build`, `along`, `near_point`, `segment_hits`, `set_alive` | `Ship` (hits / rays on > 64 modules) |
| `ForgeUtil` | `nearest_dist(points, sources)` (exact) | `Ship._assign_groups` (generator priority) |

Chunk generation is the same algorithm as `MapStreamer.chunk_objects` (same integer random numbers, same float
steps), so both paths produce the same objects. `tests/world_test.gd` compares them when the library is loaded.

## Install a prebuilt binary
Put the file for your platform in `bin/` (next to `forge_native.gdextension`, which is in the project root):
- Windows: `bin/forge_native.windows.template_release.x86_64.dll`
- Linux: `bin/libforge_native.linux.template_release.x86_64.so`
- macOS: `bin/libforge_native.macos.template_release.framework` (build it yourself, see below)

Then open the project once (or run `godot --headless --path . --import`). The arena prints
`map generation: native C++` or `GDScript` in the log when it starts. The same `template_release` binary is used
for editor and exported builds.

## Build it yourself
Needs Python, `pip install scons`, a C++17 compiler (Linux: g++, Windows: MSVC or MinGW-w64, macOS: Xcode tools).
```
git clone --depth 1 -b 4.4 https://github.com/godotengine/godot-cpp native/godot-cpp     # once
cd native
scons platform=windows target=template_release optimize=speed build_profile=profile.json
scons platform=linux   target=template_release optimize=speed build_profile=profile.json arch=x86_64
scons platform=macos   target=template_release optimize=speed build_profile=profile.json
```
Cross-compile the Windows DLL from Linux with `platform=windows use_mingw=yes`. The output goes to `bin/`.
The first build compiles godot-cpp (a few minutes); `profile.json` keeps it small.

## Rules that keep it correct
- `-ffp-contract=off` / `/fp:strict` (see `SConstruct`): no fused multiply-add, so C++ and GDScript agree.
- If you change `gen_objects` in `forge_native.cpp`, change `MapStreamer.chunk_objects` the same way, and re-run
  `tests/world_test.gd`. The two are one algorithm in two languages.
- Queries are read-only on immutable data (`ForgeMapGen`), so `MapStreamer` calls them from `WorkerThreadPool` tasks.
  `ForgeGrid` has per-instance scratch state: use it from one thread only (the ship's physics thread).
- Multiplayer: every client must use the same generator (all native, or all GDScript); they match, but only to float rounding of `sin` / `pow`.
