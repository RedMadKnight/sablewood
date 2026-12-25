# 00. Plan

File formats and behaviour are described in `docs/`.

## Rules

1. **Code only.** The repository holds code and descriptions, never game files, exports or keys.
2. **Read only, from disk.** The engine reads the installed game's files. It never writes to the game folder, never touches the running game (no memory reading, no injection) and never contacts the game's servers.
3. **No decryption.** Encrypted content (unreleased) is skipped.
4. **One pinned build.** Formats change with patches. Every description names the build it was checked on.
5. **Sources.** Public specifications and write-ups are listed in `SOURCES.md`, third-party notices in `THIRD_PARTY.md`.
6. **Core and engine apart.** `core/` is plain C++17 with no Godot, so it can be tested alone and could later serve another engine. `native/` is a thin GDExtension over it. `viewer/` and later the game are Godot scenes.

## Stages

| Stage | Content | State |
|---|---|---|
| S0 | Storage: `.build.info`, build config, index files, archives, BLTE, encoding, TVFS; SNO paths, header, CoreTOC, shared payloads; `swprobe`; a browser scene | **written, tested on synthetic data** |
| S1 | Check S0 on the installed game; correct the HYPOTHESIS rules (T3, T6, S2, B3, L3) | **done on build 3.3.1.74542** (2026-12-16): T3, T6, L3 confirmed; S2 corrected (one more per-group array); L5 and P1a added; B3 not met yet |
| S2 | Type definitions: a generic record reader driven by a type table (types, fields, offsets, DT_* kinds) | **working** (2026-12-16): table from the public d4data export. See `04_records.md` |
| S3 | Texts (StringList), GameBalance tables, a link graph between SNOs | **working** (2026-12-16), on S2's reader. See `06_texts_balance_links.md` |
| S4 | Textures: BC1/3/4/5/7 into Godot images; atlases | working (05); all formats of X1 decode, atlases (ptFrame) still unused |
| S5 | Appearances: meshes, skeletons, skinning, materials; model viewer | **working** (2026-12-17): GLB export, previews, checked in Godot, model viewer `viewer/models.tscn`. See `07_appearances.md` |
| S6 | Animations; cloth; attachments | **skeletal animations working** (2026-12-17): decoding, binding, GLB export, playback in the model viewer. See `08_animations.md`. Cloth, hardpoints, actor add-ons, weapons and NPC bodies from components read, with a simple cloth simulation, weapons in hand and dressed NPCs in the viewer (`07_appearances.md` A10–A14). Skin and hair colours, dyes (A15, applied in the model viewer as our reading) and the game's own cloth solver are still to do |
| S7 | World: scenes, tiles, markers, navigation, collision; one scene first | **started** (2026-12-17): scenes with their props (instances, looks, nested marker sets, actors), terrain (heights, layer masks, water) and worlds' fixed layouts, in `viewer/scenes.tscn`. See `09_world.md`. Lights and effect particles (W7, W8) and collision meshes and height fields (W9) are read and drawn. The navigation grid (W6) is measured, not decoded; actor looks are still to do |
| S8+ | Actors, powers, effects; game logic (approximated: the game runs it on its servers) | **started** (2026-12-17): a model runs a found path with its clip looping (`10_actors.md`) |

## Next: S8, actors that move (plan of 2026-12-17, about 8 hours)

Each step ends with a check on the game's files or in Godot, a section in `10_actors.md`, a commit and a push.

| Step | What | Done when |
|---|---|---|
| M4 | Root motion: decode the per-keyframe arrays `pwvNonlinearOffset`, `pflFacingYaw` and `pflRootScale` (08). Apply them to clips that move: turns, attacks, knock-backs. | **Done** (decode + `Permutation::sample_root_motion` + `Clip::sample_root_motion` + test; `viewer/models.gd` applies it). Verified on the game: run = 4.4 m, turn = 4.712 rad (−90°). Axis convention is our reading (not visually confirmed). |
| M5 | Animation sets: how an actor picks its clips (idle, walk, run, attack) from its definition, by tag, not by name. | **Done** (10: `actor_animations` + `AnimKey_Run`/`AnimKey_Neutral`; `--actor=111886` runs clip 119429 as `AnimKey_Run` says). |
| M6 | Click to move in the scene viewer: a click on the ground finds a path from the walker and it runs there. It plays idle when it stops. | **Done** (10 M6/M7: `--play` + `--goto`; `--goto=60,30,1` → 47 pts, 12.6 m, running). |
| M7 | A follow camera at a fixed angle, looking down from behind like the game's. A player body built from components (07 A14) as the walker. | **Done** (10 M6/M7: camera follows at 11 m, 54°; hero body from parts A14). |
| M8 | Actors placed by scene markers (W3b) stand idle at their places. Some wander on short paths around their spot. | Tristram's placed creatures move; none walks off the navigation. **Done** (10 M13). |
| M9 | Actors keep apart: a simple separation that steers each walker around others, on top of its path. | Two walkers on crossing paths do not overlap. **Done** (10 M13). |

Order: M4 and M5 first (data), then M6 and M7 (interaction), then M8 and M9 (crowds). If a step stalls on undecoded data, it is written up as open and the next one starts.

## Next: S9, the campaign from its first scene (plan of 2026-12-20)

The game starts a new hero in one scene: the hero walks by script, without control, and control comes later. Everything below is read from the client files; the game runs its scripts and quest progress on its servers, so where a script is not in the files, our stand-in is said to be ours.

What the files give for the start (10 M17):
- the campaign's first quest `QST_Frac_Prologue_Taiga_00` (449536), first step of the chain `Frac_Prologue_Taiga`; its start: world `Sanctuary_Eastern_Continent` (69068), marker 35 of `Frac_Taiga_S (Game)`, (−923.2, 71.2, 81.3), level area `Frac_Taiga_S_Prologue_Village`;
- the subzone `Frac_Taiga_S` (445427) lists its marker layers: `(Game)`, `(Frac_Prologue_Base_Markers)`, `(Frac_Prologue_Villagers)`, `(Frac_Prologue_BarnCultists)`, …; the quest's markers are in them (Vani and Oswen in `(Frac_Prologue_Village_A)`, the villagers, doors, trigger spheres);
- the quest's phases: reach the trigger sphere 111 by the village, then the door or sphere 45, then the conversation `Frac_Prologue_Monk01a` with Oswen, then Vani to the fireplace, then `Frac_Prologue_Village_08`.

| Step | What | Done when |
|---|---|---|
| G1 | The opening scene: the open world's chunks round the start and the village, with the subzone's marker layers: NPCs, doors, triggers at their places, standing in their idle clips. | Vani, Oswen and the villagers stand in the village. |
| G2 | Ground to walk on in the open world: terrain heights with the navigation voxels (09 W6, open). | A path from the start marker to the village is found. |
| G3 | The scripted opening: no control; the hero walks from the start marker to the first objective (sphere 111), the camera following. The game's own script for it is not in the client files: this walk is our stand-in. Control then. | The walk ends at the sphere and the keys work. |
| G4 | A quest runner: the phase graph of the quest record; events raised by play (reach a marker, enter a level area, interact, a conversation ends, a named script message); the objective's text on screen. | The first quest's phases advance in order to its end. |
| G5 | Conversations: lines as subtitles with the speaker's name, the speaker turned to the hero. | `Frac_Prologue_Monk01a` plays. |
| G6 | Single Player → a new hero starts at G3. | From the menu to the village. |
| G7 | In-game cutscenes (10 M18): their objects, clips, lines, fades and the camera on its rig; the game's opening before the first quest. | The opening and the tavern scene play with their camera. |
| G8 | Which actors show, and where the hero may walk: markers' visibility conditions decided from quest progress (10 M19); collision meshes of scenes and props as obstacles in the path grid (09 W6q). | At the start, Lorath and the monk are hidden, cutscenes hide the wargs by the road, and paths keep out of rocks and logs. |
| G9 | The prologue's quest chain (QuestChainDefinition 449532) in order: progress for conditions, the next quest in the loaded world or a new one. | The seven prologue quests run one after another with `--auto`. |

## Checking on the game (S1)

After installing the game:

```
cmake -S core -B core/build
cmake --build core/build --config Release
core/build/Release/swprobe "C:/Games/<game folder>" info
core/build/Release/swprobe "C:/Games/<game folder>" roots 100
core/build/Release/swprobe "C:/Games/<game folder>" ls base/ 50
core/build/Release/swprobe "C:/Games/<game folder>" verify 5000
core/build/Release/swprobe "C:/Games/<game folder>" toc
core/build/Release/swprobe "C:/Games/<game folder>" sno <id>
core/build/Release/swprobe "C:/Games/<game folder>" where <path>
```

Each command opens the whole storage first, which takes one to two minutes on the full install.

Each HYPOTHESIS rule in `docs/` names the command that confirms it.
