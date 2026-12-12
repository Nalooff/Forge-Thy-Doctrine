# Forge Thy Doctrine - handoff

Where the project stands, what was being done when this chat stopped, and where it was going.
Engine: Godot 4.4.1 (GDScript). Design doc: `docs/Forge_Thy_Doctrine.md`. Per-feature status list: `docs/STATUS.md`.

## How to work on it
- Open the folder in Godot 4.4. Run tests headless: `godot --headless --path . --script res://tests/<name>.gd`
  (`run_tests`, `editor_ui_test`, `waypoint_test`, `weapons_test`, `tuner_test`, `preview_test`, `heat_test`,
  `interior_test`, `network_test`, `world_test`, `scale_test`, `menu_test`, `editor_scale_test`).
- A few checks need a real renderer (the headless one keeps no MultiMesh data): run the same script with
  `xvfb-run -a godot --rendering-driver opengl3 --script res://tests/scale_test.gd`.
- Benchmark: `tests/bench_ship.gd` (physics frame cost by module count). Screenshots: `tests/*_shot.gd` (need xvfb).
- After adding a `class_name` script run `godot --headless --path . --import` once.
- Nothing was pushed to GitHub (no credentials in the sandbox): the commits are in the `.git` folder of the zip.

## What was built in this session (newest last)
1. **Panel 1 ship model** (`scripts/arena/ship_preview.gd`): glass hull with modules inside + hover/click info cards,
   real exploded view, onion deck slices, Systems tab (links / power / heat), expandable inspector, thin gauges.
2. **Heat system** (`Ship._thermal_step`, `ShipData.HEAT_*`): per-module waste heat, conduction to hull, hull radiates,
   output loss above 80 %, burning above 100 %, HEAT gauge, warnings, heat map, editor estimate.
3. **Interior / corridors** (`scripts/ship/interior.gd`, editor step 4): entrances on module faces, A* routed corridors
   (smooth rounded tubes, whole tube validated inside the hull), bends, widths up to x4.5 (rooms), doors, slope / stairs /
   ladder by steepness, **junctions (T-piece, 4-way) and rooms** (a corridor can be joined to another corridor), saved in
   `bp["interior"]`, shown in Panel 1 (Onion / Basic).
4. **Large worlds** (`scripts/world/`): `Vec3D` (64-bit positions), `WorldSpace` (floating origin, rebase every 4 km),
   `FarSim` (ships > 120 km go dormant: a 64-bit point, wake inside 90 km), `MapDefs` (**four playground maps**, one per size: 100 km, 1,000 km, 10,000 km,
   1,000,000 km; the real maps of the GDD are not built yet; each playground has eight fields around the spawn - rocks, ice + shards, crystal shards,
   monolith forest, wreck yard, scaffold lattice, a rock belt above, a hollow shell below - as density fields: slab, sphere, shell, torus, ribbon, lattice + far bodies), `MapStreamer`
   (deterministic chunks of 5 km generated from absolute coordinates, MultiMesh visuals, physics only within 1.5 cells),
   `FarBackdrop` (stars / planets / nebulae as impostors with true direction and angular size, sun light direction).
   Map cube edge pushes ships back. Map chooser in the Freematch and Sandbox screens.
5. **Km-long ships** (`scripts/ship/ship.gd`): power allocation in <= 64 priority groups (O(groups) per frame instead of
   a sort + modules x generators loop), cached generator priority (spatial hash), aggregated thrust per direction, heat in
   time slices (~150 modules per frame), incremental update when a module dies (no full rebuild), spatial grid for hits and
   rays, only barrels / flames are iterated, **MultiMesh visuals** (a ship with > 24 external modules has ~7 scene nodes).
   Ships with <= 64 modules keep the exact per-module path (behaviour unchanged).
   Camera near / far planes and zoom limits follow ship size.
6. **Workshop scale**: `ShipData.validate` was O(n^2) / cubic (10.9 s for 3,000 modules): now 0.4-0.65 s (spatial hash
   for overlaps, O(1) `get_module`, link index, per-z hull cache). Editor: vertex handles as one MultiMesh with constant
   pixel size and a level of detail (far rings thinned, small rings keep fewer vertices), modules as one MultiMesh when > 48.

### Measured (headless, one ship thrusting; `tests/bench_ship.gd`)
| modules | before | after |
|---|---|---|
| 3,000 (2.2 km) | 338 ms / frame | ~2.4 ms median |
| 8,000 (4.5 km) | did not finish | ~2.3 ms median (worst frames up to ~75 ms: see "Known issues") |
Setup of an 8,000-module ship ~1.3 s. A plain Vector3 loses a 10 m offset completely at 900,000 km; `Vec3D` keeps it.

## Test status at the end of the session
All 14 suites pass: run_tests, editor_ui_test, waypoint_test, weapons_test, tuner_test (slow, ~170 s), preview_test, heat_test,
interior_test, network_test, world_test, scale_test, lod_test, menu_test, editor_scale_test.
Some checks read MultiMesh data back and are skipped under the headless renderer; they pass with
`xvfb-run -a godot --rendering-driver opengl3 --script res://tests/<name>.gd` (scale_test, editor_scale_test).

## Latest work: tactical view rebuild (M)
- `scripts/arena/tactical_view.gd` (preloaded by the arena, switched by `CamRig.map_mode_changed`). Off = not processing, scene restored.
- Black background, no sky / sun / far bodies; chunks dim flat gray (`tactical` uniform, `MapStreamer.set_tactical`); ships are flat
  unlit silhouettes. Friendly green (also everywhere else, `Ship.TEAM_COLORS`), enemy red, wreck / misc gray, unidentified amber.
- Detection: hot ships within min(radar zoom, `radar_range()`); missiles, cold ships (`Ship.is_cold`: heat < 25, no thrust, no fire)
  and identification within half of that; without a radar room 400 m for everything. An enemy seen further out is UNKNOWN until it
  comes close or is locked. Ghosts last 30 s and are only recorded while the view is open.
- Hot modules are solid opaque marks (no glow, no transparency). Projectile meshes are hidden in this view; explosions and beams are not.
- Test: `tests/tactical_test.gd`. NOT RUN against the project when it was written (only the new script and the rock shader, against
  stand-in classes, Godot 4.4.1 opengl3): run it, and `world_test` / `waypoint_test` / `heat_test`, then look at it in the game.
- Not changed: the round radar keeps its own rule (all ships within range); `T` can still lock a ship the view does not show.

## Earlier work: playground maps and native acceleration
- The 39 old maps were removed (a previous pass had built the maps too early). `MapDefs` now has only `playground_100`, `playground_1000`,
  `playground_10000` and `playground_1m` (default `MapDefs.DEFAULT_ID`). The arena starts at the map's spawn point, which is far from the
  absolute origin on the two biggest maps (floating-origin test at every start).
- **GDExtension `forge_native`** (`native/`, `forge_native.gdextension`, binaries in `bin/`): native chunk generation (~100x), visibility query,
  module grid with segment hits, nearest-generator priority. Everything has a GDScript fallback (`scripts/world/accel.gd`), so the game runs
  without the library. Chunks are also generated on worker threads. Details in `native/README.md` and `docs/OPTIMIZATION.md`.
- The chunk random numbers changed (integer xorshift, identical in GDScript and C++): old chunk contents are not reproduced. `chunks[key]` now holds
  `{node, n, col, body}` (count and collider records instead of an object list).
- Tests changed for the new maps: `world_test`, `lod_test`, `menu_test`. Run them with and without the library (`Accel.enabled = false`) to cover both paths.
- **Maps are the same look at every size**: a playground is one *tier* (fields 14 km from the spawn, 6 km zones: the layout of the 100 km map) and the bigger
  maps repeat it at 3x / 9x / 27x with the same density and objects (`MapDefs._playground_fields`), so every ring of detail has a field to show and a
  big map looks as full as the small one. Tried and removed: a bigger-objects / lower-density scaling (only a few rocks visible), a white glow over
  the fields, a minimum on-screen size for far objects, and a hatched "radar estimate" of the far fields (`field_haze.gd` is now an empty stub, delete it).
- **Level of detail never hides anything**: the chunk shader no longer dithers / discards. An object shrinks to nothing at the outer edge of its ring and grows in
  at the inner edge of the next (vertex shader, distance of the object), so nothing is transparent or half-there. Camera zoom-out is limited by the ship:
  orbit max = max(120 m, 12 x ship length), tactical map max = max(2.5 km, 40 x ship length) (`CamRig`). Checked with software renders of the 100 km and
  1,000 km playgrounds, not in the running game.

## Earlier work: optimisation (see docs/OPTIMIZATION.md for the full list, sources and the native bridge)
- Map content is now **rings of detail around the camera** (no render edge): 4 levels, each 3x coarser, 27x fewer objects that are 3x bigger,
  simpler meshes, dithered cross-fade in the shader, last ring fades into the fog. Camera far plane covers the last ring.
  Loading is time-sliced (`MapStreamer.pump`), empty chunks are rejected cheaply, MultiMesh buffers written in one call.
- Every map has a lit star and a readable ambient light.
- Ships: LOD by the renderer (visibility ranges + dither fade, far ships are a >= 3 px beacon), hit grid built on first hit,
  detail simulation sleeps when far from the camera and untouched (a hit wakes it).
- Editor: the earlier "handle" test failures were test problems (headless MultiMesh read-back); handles are exactly 6 px under a real renderer.

## Known issues
- Worst-frame spikes on 8,000-module ships remain possible (the generator-priority rebuild, ~40 ms, at most every 4 s).
- Per-module runtime dicts are still created for every module at spawn (8,000 modules ~1.3 s); the "lazy records" design is in OPTIMIZATION.md.
- Far ships (`FarSim`) only drift or head for the player: no combat, orders or AI while dormant.
- Map mechanical effects of the GDD are not implemented (visuals and density only); radar / HUD ranges not retuned for 10,000 km+ maps.
- Premades: Dart is too narrow for a corridor tube; Lance / Anvil have a 2-corridor network.
- `tuner_test` takes ~170 s (many arenas).

## Where it was going (suggested order)
1. Lazy module records (struct of arrays) and slicing the priority rebuild; only then consider a GDExtension for 20,000+ module ships.
3. Radar and tactical map zoom levels for 1,000 km - 1,000,000 km maps; show absolute distance / map position in the HUD.
4. Far-sim: let dormant bots keep orders, fight in coarse mode, and be seen on the tactical map.
5. Multiplayer (GDD 4): sector interest management on top of `WorldSpace` / `FarSim`, then lobby and server list.
6. Map mechanical effects (toggle "effects on / off" from the GDD) and the remaining game modes (Zone Control, Base Defense).
7. Remaining modules: Defense Bay, Communication Room / Dish, Breach Doors / Pods, Hangar.
8. Hidden systems still missing: Oxygen, Crew, AI cores, Communication delay. Corridors + doors are the base for Oxygen and Crew.
9. Cosmetics step (props, camo, decals), more hull tools (boolean, array, bridge loops, cross-section slices).

## Design decisions worth keeping
- Never let a node hold a big coordinate: positions in the scene are local to a floating origin; absolute positions live in `Vec3D`.
- Content is described, not stored (density fields + seed): cost depends on what is near the player, not on map size.
- Per-frame work must be O(active). Derived per-module values (demand, frac, heat) are refreshed in time slices and on events.
- A change that touches many modules (death, overheating) must be incremental; full rebuilds only on rare structure changes.
- Visuals of many identical things go through MultiMesh; the headless renderer does not store MultiMesh data (tests skip those).
