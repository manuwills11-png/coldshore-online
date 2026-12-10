# ColdShore — Godot port (phase 1)

The browser prototype (three.js, `public/index.html`) is moving to **Godot 4.6** so it can use the open-source engine parts behind
AAA-style games. Phase 1 is a playable vertical slice: Greywater and Checkpoint Bravo in a 1 km square of Calder County.

## Run it

1. Install **Godot 4.6** (4.6.3 tested) from godotengine.org.
2. Open this folder (`godot/`) as a project, let it import (first time takes a few minutes), press **Play** (F5).

Controls: WASD move · Shift sprint · Ctrl crouch · Space jump · LMB fire · RMB aim · R reload · 1-3 / wheel switch gun ·
F torch · E pick up ammo · F1/F2/F3 low/medium/high graphics · Esc frees the mouse.

## What's in the slice

| Piece | From | What it does here |
|---|---|---|
| Physics | **Jolt** (built into Godot 4.4+, switched on in `project.godot`) | Player, zombies, 46 crates/barrels you can shove and shoot around, red barrels that explode and chain |
| Terrain | **Terrain3D** 1.0.2 (`addons/terrain_3d`) | 1 km clipmap terrain, 6 Poly Haven PBR ground textures, slope auto-shader, painted roads/shoulders/town dirt/beach |
| Heights | **FastNoiseLite** (`tools/gen_world.py` via pyfastnoiselite) | Rolling hills and ridges, a flat town basin, road cuts, the coast |
| Enemy AI | **Recast/Detour** (Godot's navigation server) | Navmesh baked at load over 620 m around town; zombies path around houses and cars with RVO avoidance |
| LODs | **meshoptimizer** (Godot's importer uses it) | Automatic mesh LODs on every imported model |
| Look | Godot Forward+ | SDFGI global illumination, volumetric fog, SSAO/SSIL, AgX tonemapping, an HDRI overcast sky, wind-blown grass, a shoreline sea shader |

Models are the same ones the browser game uses (BlendSwap CC0/CC-BY, re-encoded by `tools/fix_glb_images.py` so Godot can read
their textures): stone houses, the Hartwell house, checkpoint kit, cars, trees, the four zombie bodies with their animations,
and the real M9, AKM and Remington 870.

Zombies: shamblers and runners; idle, feeding, wandering; they see you (line of sight, 38 m) and hear gunshots (55-110 m) and
explosions (160 m); stagger when hit; 4x damage to the head; sleep beyond 140 m and wake as you approach.

Guns: hitscan with spread that opens when moving or jumping, recoil that recovers, aim-down-sights, reloads, muzzle flash light,
tracers, impact dust/sparks, bullet-hole and blood decals.

## Regenerating the world

```
pip install pyfastnoiselite numpy pillow
python3 tools/gen_world.py     # terrain/height.bin, control.bin, mask.bin, layout.json
python3 tools/gen_audio.py     # assets/sfx/*.wav (all sounds are synthesised)
```

## Not yet ported (later phases)

Story campaign and cutscenes, online co-op (Godot's high-level multiplayer replaces the Node server), driving, Haven, the rest of
the county and towns, weapons beyond the three, first-person arms, inventory/crafting, saves, day/night.

## Notes

- Tested headless on Linux with Mesa's software renderers. Terrain3D renders and collides in the Compatibility renderer there;
  Forward+ on the software Vulkan driver (lavapipe) crashes on the first frame with Terrain3D present, which is a known llvmpipe
  problem with Godot 4.6. On a real GPU use Forward+ (the default). Run with the environment variable `CS_MESHTERRAIN=1` to use the
  plain heightmap mesh fallback instead of Terrain3D.
- A web build is not provided: Godot's engine wasm and the 150 MB game pack exceed the artifact host's 32 MB per-file limit.
