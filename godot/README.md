# ColdShore — Godot port (phase 1)

The browser prototype (three.js, `public/index.html`) is moving to **Godot 4.6** so it can use the open-source engine parts behind
AAA-style games. Phase 1 is a playable vertical slice: Greywater and Checkpoint Bravo in a 1 km square of Calder County.

## Run it

1. Install **Godot 4.6** (4.6.3 tested) from godotengine.org.
2. Open this folder (`godot/`) as a project, let it import (first time takes a few minutes), press **Play** (F5).

The title screen offers **Play solo**, **Host co-op** (gives you a 4-letter room code) and **Join** (type a friend's code).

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

## Story (phase 3): The Cordon, Part One, "Day Six"

Pick **STORY · New game** on the title screen. It's one continuous stretch with no levels: the game autosaves at checkpoints
and dying puts you back at the last one (**Continue** resumes there).

1. **The drive.** Night, rain, Hart's quarantine broadcast and Sam's voicemail; a woman waving in the road turns; you hit a tree.
2. **The wreck.** Hurt and limping; a pistol with four rounds and a torch in the glovebox; the woman comes for you.
3. **Hollow Road.** Sneak through yards toward an SOS light: crouch (Ctrl) and keep the torch off near the dead.
4. **Eli.** A scared kid on his porch; his grandfather turned inside. You decide who does what has to be done (off-screen).
5. **Dawn.** Into Greywater with Eli: optional talk (E), a note, scarce ammo, a pack feeding at the crossroads.
6. **Checkpoint Bravo.** A lieutenant orders a father and his nine-year-old daughter shot; Sgt. Reyes refuses, then shoots him
   when he raises his pistol at the girl. Hold the checkpoint for a minute with Reyes; he gives you the shotgun.
7. **Greywater Clinic.** Dark, rain outside, the dead inside. June upstairs with Tom, who was bitten at the checkpoint, and Mia.
   Sam's badge, note and tape. Tom asks you to take Mia to her aunt Dara at the harbor; Mia says goodbye.
8. **Dusk.** Eli, Reyes, June and Mia with you on the harbor road. End of Part One.

Under it: a director for letterboxed cutscenes with camera shots, voiced lines with subtitles (radio and phone filters), choices
on 1-3, title cards and notes (`scripts/story/director.gd`); story characters who follow, keep quiet while you sneak, fight
when a fight starts, go down and wait to be picked up, and (June) patch you up (`scripts/story/npc.gd`); stealth with an
awareness ring (the dead notice you gradually, crouching and darkness hide you, sprinting is heard, a lit torch at night is
seen); night, dawn, day and dusk lighting; rain; step-climbing for kerbs and stairs. The chapter itself is
`scripts/story/day6.gd`. 100 lines: 52 reuse the web game's recordings, the rest are voiced with the same Kokoro voices
(`tools/day6_lines.py`). Run `-- --story --storytest` for an automated run-through of every beat.

## Harbor assets (real models, no blocks)

Everything at the harbor is a real model or real modelled geometry with PBR textures:

| Piece | Source | License |
|---|---|---|
| Lighthouse | "LightHouse" by ripunjoyk, BlendSwap #28579 | CC0 |
| Fishing trawler | "Fishing trawler...?" by Linkridge, BlendSwap #27785 (sci-fi thrusters removed) | **CC-BY 4.0**, credit Linkridge |
| Sport-fishing cruiser "Miss Limbo" | "Sport Fishing Boat" by asterlil, BlendSwap #20591 (exterior only) | **CC-BY 4.0**, credit asterlil and the parts she credits in her upload |
| Shipping containers (5 paints) | "Shipping Container" by Neobox, BlendSwap #28632 | CC0 |
| Pier, quay wall, chain-link gate, fire pit, picnic tables, benches, Union hall, store shed, tents | Modelled in Blender by `tools/blender/harbor_kit.py` | Ours |
| Wood, concrete, asphalt and painted-metal PBR sets on those | ambientCG Wood065, Concrete025/026, Asphalt014, PaintedMetal002 (packed in the CC0 lighthouse file) | CC0 |

How the downloaded models were made game-ready: `tools/blender/bake_asset.py` strips helpers and interiors, joins, decimates to a
face budget, and Cycles-bakes the high-poly source onto the low-poly as albedo, normal and roughness (the container's corrugation
and the boats' panel detail live in the normal maps). Container paints are hue shifts of the blue original that leave the rust
alone (`tools/recolor_glb.py`). `tools/lookdev.tscn` renders every model in `assets/models/harbor` for review.

## Characters (new generation, in progress)

Eli is the first character rebuilt; the rest of the cast follows the same pipeline.

- **Body and face:** MakeHuman/MPFB2 (github.com/makehumancommunity/mpfb2, CC0 assets) with the CC0 asset packs from
  makehumancommunity.org: system assets (eyes, teeth, tongue, lashes), natural male skins (Eli: freckled light skin),
  short03 hair, the mechanic's work suit and boots.
- **Face:** the 52 ARKit blendshapes (faceunits01 pack, CC0) on the body, carried onto lashes, brows, teeth and tongue
  with a surface-deform bind so they move together. In game: random blinks, eye darts, and a syllable-paced jaw and lip
  shapes while speaking (`npc.gd`); proper lip sync from the voice files comes next.
- **Rig:** MPFB's 53-bone game-engine skeleton (fingers included). The old 11 clips are retargeted onto it
  (`tools/blender/build_character.py`, armature-space rotation deltas), fingers rest in a relaxed curl.
- **Materials:** `scripts/char_look.gd` makes skin/cloth opaque, hair and lashes alpha-cut, adds subsurface scattering and a
  pore-detail normal to the skin, and applies wardrobe tints.

Rebuild a character: `python3 -I tools/blender/build_character.py -- tools/chars/eli.json assets/models/chars/eli.glb assets/models/people_ELI.glb`
(needs Blender's `bpy` module and MPFB installed as an add-on with the asset packs in its user-data folder).

## Co-op (phase 2)

Up to 6 players over the internet through the existing ColdShore server on Render (`wss://coldshore-online.onrender.com/godot`,
handled by `godot_relay.js` in the repo root). No port forwarding.

- **Host-simulated zombies.** The player who hosts runs the zombie AI and streams positions and states 10 times a second;
  everyone else shows them smoothly about 110 ms in the past, timed against the server's clock. The world itself is built from the
  same files and seeds on every machine, so houses, props, zombies and runners match without being sent.
- **Shooting a zombie** on a guest's screen sends the hit to the host, who applies it; kill and headshot credit goes back to whoever
  fired. Zombies attack whoever is nearest, on any machine.
- **Teammates** show as their chosen survivor with a name tag, walk/run animations, their gun in hand, muzzle flashes and positional
  gunfire. Their shots alert zombies on the host.
- **Going down.** At 0 health you go down and bleed out in 45 s (20 s if nobody is within 150 m). A teammate holds **E** beside you
  for 2 s to pick you up with 40 health. Bleeding out puts you back at Checkpoint Bravo after 8 s.
- **Barrels and ammo.** The host decides when a barrel goes up and tells everyone; picking up an ammo crate removes it for everyone.
  Someone who joins late gets the full zombie state, spent barrels and taken crates.
- **Host leaves:** the server hands hosting to the longest-connected player and their game takes over the zombies where they were.
- Loose crates and barrels you shove around are not synced yet (each screen has its own), and neither are torches or reloads.

Tested with two headless games against a local copy of the server: replication, a guest killing the host's zombie and getting
the credit, a zombie downing the guest, a revive, and host migration (the guest took over all 142 zombies).

## Regenerating the world

```
pip install pyfastnoiselite numpy pillow
python3 tools/gen_world.py     # terrain/height.bin, control.bin, mask.bin, layout.json
python3 tools/gen_audio.py     # assets/sfx/*.wav (all sounds are synthesised)
```

## Not yet ported (later phases)

Story campaign and cutscenes, co-op operations and Haven (co-op is free-roam for now), driving, Haven, the rest of
the county and towns, weapons beyond the three, first-person arms, inventory/crafting, saves, day/night.

## Notes

- Tested headless on Linux with Mesa's software renderers. Terrain3D renders and collides in the Compatibility renderer there;
  Forward+ on the software Vulkan driver (lavapipe) crashes on the first frame with Terrain3D present, which is a known llvmpipe
  problem with Godot 4.6. On a real GPU use Forward+ (the default). Run with the environment variable `CS_MESHTERRAIN=1` to use the
  plain heightmap mesh fallback instead of Terrain3D.
- A web build is not provided: Godot's engine wasm and the 150 MB game pack exceed the artifact host's 32 MB per-file limit.
