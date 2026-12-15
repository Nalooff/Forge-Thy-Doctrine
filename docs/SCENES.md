# Scene structure

The game is built from scenes; scripts only drive them. Everything below can be opened and edited in the Godot editor.

## Autoloads (project.godot)
| Name | Kind | Role |
|---|---|---|
| `Game` | script | session data handed between scenes, `goto_scene()` |
| `Settings` | script | assist / shake / mouse sensitivity, saved to `user://settings.json` |
| `ShipLibrary` | script | premade + user ships (JSON), last used ship |
| `SceneFader` | **scene** `scenes/autoload/scene_fader.tscn` | black fade used by every scene change |

The input actions are defined in Project Settings > Input Map (not in code).

## Screens
- `scenes/main_menu.tscn` - menu (titles, 4 buttons, hull preview, detail panel). Forms: `scenes/ui/menu/*.tscn`.
- `scenes/ship_editor.tscn` - editor (top bars, left/right panels, timeline, load dialog, 3D guide nodes). The per-step tool pages on the left are still built by `ship_editor.gd`.
- `scenes/arena.tscn` - the match:

```
Arena
├─ WorldSpace          floating origin
├─ WorldEnvironment    sky shader: assets/shaders/space_sky.gdshader
├─ Sun
├─ MapStreamer / FarBackdrop
├─ CamRig/Camera3D
├─ TacticalView, WaypointViz, OrderTuner     (each owns a "Lines" mesh)
├─ Ships               every Ship (scenes/ship/ship.tscn) is spawned here
├─ Projectiles         every round (scenes/ship/projectile.tscn)
├─ Effects             bursts and beams (scenes/fx/*.tscn)
└─ Hud                 scenes/ui/hud.tscn
```
`Ships`, `Projectiles` and `Effects` are in group `world_container` (the floating origin moves their children).
`Projectiles` is also in group `projectile_root` and `Effects` in `effects_root`; `Fx.container()` finds them.

A ship: `Ship (RigidBody3D) > HullMesh, Modules, Turrets, Flames, Batches, Beacon` (+ hull collision shapes).

## HUD
`scenes/ui/hud.tscn`; widgets in `scenes/ui/widgets/` (console panel, round panel, radar, module row);
mode pages `scenes/ui/sub_*.tscn`. Looks come from `assets/ui/*.tres`.

## Tools
- `tools/lint.sh [godot]` - compiles every script; shadowed variables are errors (Project Settings > Debug > GDScript).
- `godot --headless --path . res://tools/bake_themes.tscn` - regenerates `assets/ui/*.tres`.

## Rendering
Nearest filtering everywhere (project default + SubViewports), pixel snapping on, fonts imported with full hinting and no subpixel positioning.

## HUD layout notes
- Text sizes: nothing below 12 px in the HUD (the condensed font falls apart at 9-10 px, especially at fractional stretch scales).
- The mode "sub panel" opens docked on the right, scrolls when a page is long, and can be dragged by its title bar.
- The Modules panel (left) has an Expand / Shrink button like the Ship Status panel (right).
- To preview in a real renderer on a headless box: `apt-get install xvfb mesa-vulkan-drivers`, then
  `VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json xvfb-run -a godot --rendering-driver vulkan --script res://tests/shot.gd -- res://scenes/arena.tscn out.png`
