# 10. Actors in motion

Stage S8, first step: a model that moves through a scene along a found path. Everything here is our own design, built on S6 (animations, 08) and S7 (paths, 09 W6n–W6r). Nothing of the game's movement rules is decoded yet.

## M1. A walker on a path

`viewer/scenes.gd`, with `--path=x,y,z:x,y,z --walker=<appearance>[:<clip name part>]`:

- **Model.** The appearance is loaded like a scene prop: its GLB, in the scene's Z-up space.
- **Clip.** It comes from `model_animations` and `animation_clip`. The clip's name must contain the given part (default `run`). Among those that do, the one with the fewest words wins, and names with `attk`, `attack`, `stunned`, `injured`, `spawn` or `death` count as worse. The bones are bound by `viewer/clip_anim.gd`, the same code the model viewer uses, and the clip loops.
- **Motion.** The model moves along the path's floor points at a constant speed, looping at the end. The speed is the clip's own (M2). `--walk-speed=` sets another.
- **Facing.** The model turns about Z to face a point 0.75 m ahead on the path (M3). The model's forward is +X: on Tristram the goatman faces the way it goes. This was checked by eye only.
- **Pictures.** `--walk-time=<s>` with `--shot` poses the walker at that time and aims the camera at it.

The goatman (appearance 111885) has no plain run clip. Its locomotion clips are named `goatman_melee_attk_run`, `_run_left`, `_run_right`, `_running_loop`, and the same for `walk`. So `run` picks `goatman_melee_attk_run` (119429, 0.67 s). It drives 83 bones.

Checked on Tristram (2591584), on the path from (8, 88, 1) to (88, 8, 1), 118.8 m. At 3.3 s and 6.2 s the goatman stands on the path, mid-stride, facing along it.

## M2. Speed from the clip

The clips play in place: no bone travels over the run clip except one small bone. Each permutation's `wvAvgVel` (08) is the speed the actor moves at, along the model's +X. `animation_clip` now returns it as `velocity`, and the walker moves at its length.

| Clip | `wvAvgVel` | Length | Distance per cycle |
|---|---|---|---|
| `goatman_melee_attk_run` | (4.14, 0, 0) m/s | 0.67 s | 2.8 m |
| `goatman_melee_attk_walk` | (2.05, 0, 0) m/s | 0.97 s | 2.0 m |

That the velocity points along +X agrees with the facing found by eye in M1.

## M3. Straighter paths

`NavGrid::smooth(path)` is our own design. From each point it takes the farthest later point, up to 80 ahead, that can be walked to in a straight line. Along that line there must be a standing place every quarter voxel, each within `climb` of the last, and diagonal column changes need both side columns. That point replaces the points between. The result is sampled again every 0.5 m, each sample on its floor, so slopes are still followed.

`find_path` and `find_path_chunks` in the native module return the smoothed path.

| Path | Grid path | Smoothed | Smoothing time |
|---|---|---|---|
| World 69068, (−1392, 144) → (−1380, 205) | 135 steps, 76.9 m with height | 113 points, 69.4 m across | under 1 ms |
| Tristram, (8, 88) → (88, 8) | | 117.6 m, drawn as straight runs | |

Unit test: on flat ground, a smoothed path is shorter than the grid path and within 0.2 m of the straight line, with the same ends.

## M4. Root motion

`AnimPayloadData` (08) holds per-keyframe arrays beside the curves. `swprobe animroot <defs> [limit] [name part]` sweeps them. Of the 519 goatman animations, 32 have `pwvNonlinearOffset` (and the two unnamed arrays beside it) and 8 have `pflFacingYaw`. The rest have none: they play in place.

- **`pwvNonlinearOffset`**: one vector per keyframe. It is the actor's offset from where the clip started, in model space (+X forward). It starts at (0, 0, 0). The last value divided by the clip's length is `wvAvgVel`:
  - running loop: 2.759 m over 20/30 s = 4.138 m/s;
  - `GoatMan_Abom_attk_10m_dash`: 12.02 m over 50/30 s = 7.21 m/s;
  - backpedal: −2 m;
  - get-hits: 0.25 m away from the blow (backward −X, left +Y, right −Y).
- **`unk_5cd81c8`, `unk_fa7ecfb`** (HYPOTHESIS): the offset still to come, split by sign. The first holds the positive parts and the second the negative ones. A forward clip starts the first at its total and runs it down to 0. A backward clip does the same in the second.
- **`pflFacingYaw`**: radians per keyframe, from 0, counter-clockwise:
  - `TurnL_90` ends at π/2;
  - `TurnR_90` at 3π/2, which is −π/2;
  - `navi_turnL_180` at π.

  The melee goatman's own `navi_turn_left/right` have no yaw array. They turn some other way, still open.
- **`pflRootScale`**: empty in every goatman clip.

The clip (`make_clip`, native `animation_clip`) now carries `velocity`, `root_offset` and `facing_yaw`, one per key. In the viewer, a walker whose clip has root motion plays it from the path's start, facing the path's first step, with the clip's offset and yaw on top. Checked from above on Tristram:

- **Brute, `goatman_brute_attk_turnl_90`:** at 1.8 s the body is turned a quarter from its start. The bones do not turn it a second time.
- **Abomination, `goatman_abom_attk_10m_dash`:** at 1.66 s it is about 12 m along the path from where it started.

## M5. Clips from the actor's anim sets

An `ActorDefinition` (group 1) lists `arAnimSets`: `AnimSetDefinition` SNOs, in order. Each set's `ptPowerEntryList` pairs a power (`snoPower`) with an animation (`snoAnim`); `snoFemaleOverrideAnim` is null in the goatman's. The movement and pose keys are powers named `AnimKey_*`. Other entries are real powers (attacks, deaths by element, get-hits).

`Goatman_melee_cold` (111886) has appearance 111885 and three sets: `Goatman_melee_death` (293629), `goatman_melee` (111935) and `Events_goatman_melee` (513139). Together they give 84 keys. From `goatman_melee`:

| Key | Animation |
|---|---|
| `AnimKey_Neutral` | 116412 `GoatMan_Melee_attk_idle` |
| `AnimKey_Walk` | 116368 `GoatMan_Melee_attk_walk` |
| `AnimKey_Run` | 119429 `GoatMan_Melee_attk_run` |
| `AnimKey_Sprint` | 119429 (the same) |
| `AnimKey_Backpedal` | 207968 `…attk_backpedal` |
| `AnimKey_Walk_Strafe_Left` / `Right` | 275273 / 275271 |
| `AnimKey_Run_Left` / `Right` | 364319 / 364318 |
| `AnimKey_Neutral_TurnLeft` / `Right` | 435188 / 435187 |
| `AnimKey_Dead` | 283311 `…dead_pose` |
| `Goatman_melee_attk` | 124132 `…attk_basic` |

The set also has `ptPowersOverrideList` (8 blend overrides, `snoPowerFrom` → `snoPowerTo` with `flBlendTimeOverride`) and an empty `ptPowersToMovementOverrideList`.

- Core: `ActorInfo::anim_sets`, `anim_set_entries(set)`, `actor_animations(store, defs, actor)` (power name → animation; the first set that names a power wins).
- Native: `actor_animations(actor)`.
- Viewer: `--actor=<id>[:<key>]` takes the appearance and the clip (default `AnimKey_Run`) from the actor.

Checked: `--actor=111886` runs Tristram's path with clip 119429, as `AnimKey_Run` says.

## M6, M7. Play: a hero you steer

`--play[=x,y[,z]]` in the scene viewer puts a hero on the floor nearest (x, y, z) (default: the middle of what was loaded, z = 1). The hero is an actor (`--actor=<id>`, default `Goatman_melee_cold` 111886, until a player body is built). It plays its `AnimKey_Run` while it moves and `AnimKey_Neutral` when it stands. It runs at the run clip's `wvAvgVel` (4.14 m/s for the goatman). The rules are our own, not the game's.

- **Left click** on the ground: the click's ray is walked in 0.5 m steps until it meets a floor. The hero runs there along `nav_path` (found and smoothed, W6n and M3).
- **W, A, S, D** (or the arrows): run that way, relative to the camera. Each frame the hero steps only onto a floor within 0.6 m of its own height. If the step is blocked, it tries the x part and the y part alone, so it slides along walls. Keys cancel a click's path.
- **Camera:** it follows the hero from 11 m away, looking down at 54°. The right drag turns it and the wheel zooms.

The native module now keeps one grid between calls:
- `nav_build(chunks)` reads the cells and terrains once: 0.9–1.3 s for a scene, 11 s for 4 world chunks;
- `nav_path(from, to)`;
- `nav_floor(p, reach)`: the floor in p's column nearest p.z, or null.

`find_path_chunks` uses the same grid. `swprobe navscene <defs> <scene> <from> <to>` checks a path in one scene.

Checks without a person use `--goto=x,y,z` (a scripted click), `--hold=<keys>:<s>` (scripted keys) and `--play-time=<s>`, then the picture. On Tristram (2591584), from (40, 50):

| Input | After 3 s |
|---|---|
| `--goto=60,30,1` | path of 47 points; 12.6 m from the start (4.14 m/s × 3 s), running |
| `--hold=w:2` | 8.4 m, then standing with the idle clip |

A first start took the floor nearest z = 200. That was an 18-place top of a prop at 9 m, from which no path leaves. The start now looks for the floor nearest z = 1.

`launch.ps1 -Extra "<args>"` passes viewer arguments; the desktop shortcut "Sablewood - gra" opens Tristram in play.

## M8. A player hero's body

Each class has a player actor per sex (group 1), with `ptPlayerData` (class, 32 skin colour choices, passives) and about 50 anim sets. Its `snoAppearance` is the class's bare body `<prefix>_base00`, and `arAppearanceSets` lists one appearance set (group 152, e.g. `BarbM_Armor`: 843 appearances). The look of a real hero lives on the account, not in the files.

| Class | Male | Female | Prefix |
|---|---|---|---|
| Barbarian | 176832 `barbarianM` | 232657 `barbarianF` | `barM`, `barF` |
| Druid | 338122 | 421560 | `druM`, `druF` |
| Necromancer | 430081 | 502576 | `necM`, `necF` |
| Rogue | 486910 | 223602 | `rogM`, `rogF` |
| Sorcerer | 220940 | 72908 | `sorM`, `sorF` |
| Spiritborn | 1256872 | 1241729 | `spiM`, `spiF` |
| Paladin | 2081670 | 2131351 | `palM`, `palF` |
| Warlock | 2212714 | 2257570 | `warM`, `warF` |

The group 9 names of a class's parts are `<prefix>_P##` (face), `_H##` (hair), `_B##` (beard, men only), and armour pieces `_<set>##_TRS|LEG|GLV|BTS|HLM`. The sets include `base`, `sets`, `crft`, `stor`, `uniq` and `gnrc`.

**Our rule** (`hero_body`): base00, P01, H01, B02 and the base01 armour (TRS, GLV, LEG, BTS); a missing part is left out.
- The barbarian has 8 parts.
- The paladin has 3: base, face and hair. It has no base01 armour and no beard B02.

`swprobe hero <defs> <actor> [key part]` lists the parts and keys. In the viewer, `hero_body.gd` draws each part's GLB, and its skeleton follows the base's (A14).

The movement keys come from the first set that has them. For the barbarian:
- `AnimKey_Neutral`: `barM_DW_nav_idle`;
- `AnimKey_Run`: `barM_DW_nav_run`, 4.50 m/s.

The front-end set `bar_ui_frontEnd` (365851) has:
- `AnimKey_FrontEnd_Create_unalert_idle`: `barM_ui_create_idle`;
- `…_look_intro`, `…_look_idle`, `…_look_outro`: hover;
- `AnimKey_PaperDoll`;
- `AnimKey_Selection_Screen_waiting`.

`--play` now uses `barbarianM` by default. Checked: the barbarian runs 9.0 m in 2 s on Tristram's path.

## M9. The start menu and the class choice

`viewer/menu.tscn` is our own screen, not the game's: a title menu (new character, the model and scene viewers, quit), then the class choice.
- **Class list:** all eight classes, male or female. The titles are the game's own, from the `FrontEnd` string list (477790, `<Class>Title`) in the opened locale. In Polish: Barbarzyńca, Druid, Nekromanta, Łotr, Czarodziej, Spirytysta, Paladyn, Czarnoksiężnik.
- **Preview:** the hero's body in 3D, playing its `AnimKey_FrontEnd_Create_unalert_idle` (else `…_look_idle`, else `AnimKey_Neutral`).
- **Play:** sets `Game.extra_args` (`--scene=2591584 --play=40,50 --actor=<id>`) and opens the scene viewer, which reads them like its command line.

The desktop shortcut "Sablewood - gra" opens the menu. For checks: `--menu-class=<n> [--menu-female] --menu-shot=<png> [--menu-play]`.

The game's own class choice screen is `Frontend_Character_Selection` (1698080, docs/11_ui.md); drawing it is the next step for the menu.

## M10. Skin and hair on hero bodies

**Skin.** Every class's base body has some meshes with stand-in material 399607 (`hero_opaque`, colour texture `black`, "Enable Recolor Chr" 0). The rest of the skin comes in one of two ways:
- In the barbarian, the base body itself has a skin material: 664835, `hero_opaque_skin` with `barM_P00_BOD_*` textures.
- In the others, the face part has it on a quad of 2 triangles, 4 vertices:
  - Spiritborn: 1656778, `spiM_P00_BOD_*`;
  - Sorceress: 668252;
  - Paladin: 2230234;
  - Warlock: 2264301.

The skin material has these slots:
- colour (1), normal (3), roughness (62), AO (81);
- translucency (104);
- skin mask (145);
- a second colour (234), freckles (235), vitiligo (236).

Our reading: the game puts the skin material on the stand-in meshes. `hero_skin` finds both (a part's carrier wins over the base's own skin), and the viewer gives the stand-in surfaces the carrier's material and hides the quad. The 32 `arSkinColorChoices` are applied from M11 on, when one is picked.

**Hair.** A hero's hair and beard (`hero_hair` shader) have no colour texture and no root or tip colour of their own; the player picks them. They have:
- the strands' alpha in slot 19 (red channel);
- the root-to-tip gradient in slot 96.

The choices are `HairColorDefinition` (group 134, 32 records, e.g. 1292297 `001DeepBrown` … `015White`). Each record has `fUsableByClass[8]`, `rgbaColors[3]`, `rgbaColors2[3]` and `flHairColorInfluence`.

The exporter colours such hair along the gradient with `rgbaColors` in sRGB (`rgbaColors2` unused). The three colours are stored dark, brightest, middle: over all 32 records, by luminance the order is item 0 < item 2 < item 1 in 30 and 0 < 1 < 2 in 2. So root, mid and tip are items 0, 2 and 1 (`HAIR_STOPS`); before, the brightest colour was in the middle of the strand. The default is `002DarkBrown`; native `set_hair_color(id)` picks another.

**Parts, refined.**
- Names are matched without case: the paladin's faces are `palM_p00…p03`.
- A class with no `base01` armour takes its first full set (lowest SNO). The paladin has `PalM_base01`, under a capital P.

Checked in the class choice: the barbarian with no black patches, the Spiritborn with skin, the paladin in armour, all with dark brown hair and beards.

Not done here: makeup and markings (`GlobalCustomizationData`). Skin and hair colour choices: M11.

## M11. Skin and hair colour choices

**Skin colour.** A player actor's `ptPlayerData[0]` holds `ePlayerClass`, `eGender` and 32 `arSkinColorChoices`. Each choice has:
- `eBase` (0 to 3);
- `flHue`, `flSaturation`, `flValue`, `flDarken`;
- `rgbaUIDisplayColor` (the swatch);
- `szLabel`, a designer's label, e.g. `5-Ivory STANDARD-European`, `10-Freckle STANDARD`, `VirtiligoDark`.

The labels run from light to dark. `eBase` groups them: 0 for the light ones, 2 for the freckled ones, 1 for the dark ones, 3 for the vitiligo ones.

**HYPOTHESIS (our own reading), applied by the exporter to every `hero_opaque_skin` material:**
1. `eBase` picks the colour texture:
   - 0: slot 1;
   - 1: slot 234, a darker body (`barM_p02_BOD_color`);
   - 2: slot 235, freckles;
   - 3: slot 236, vitiligo.

   A missing texture falls back to slot 1.
2. Each texel is shifted in HSV (sRGB):
   - hue + `flHue` turns (1 is a full turn, so no change);
   - saturation + `flSaturation`;
   - value + `flValue`;

   each clamped to 0–1.
3. The linear colour is multiplied by `flDarken`.
4. The skin mask (slot 145, red) blends the result over the base texture.

A check on the barbarian: for all 32 choices, we compared the median of the recoloured skin (where the mask is white) with `rgbaUIDisplayColor`. They differ by about 9 of 255 on average, and the order and trend match. The alternatives fit worse:
- saturation times (1 + `flSaturation`): 9.6;
- `flDarken` on the sRGB colour: 16.4.

`SkinTint` / `hero_skin_tint` in `model_export.h` hold the choice. Native:
- `skin_colors(actor)`: the choices, each with its swatch `color`, `label` and values;
- `set_skin_color(actor, index)`: picks one; -1 leaves the textures as they are, the default.

**Hair colour.** Native `hair_colors(actor)` lists the `HairColorDefinition` records:
- in `nSortOrder`;
- only those whose `fUsableByClass[ePlayerClass]` is set;
- each with `id`, `name`, and `root`, `color` (mid), `tip`.

`set_hair_color(id)` (M10) picks one.

**Menu.** `viewer/hero_colors.gd` adds two rows of swatches at the bottom left of the class choice: skin, then hair.
- Picking one re-exports the hero's GLBs.
- A second click on the chosen skin swatch goes back to the textures as they are.
- For checks: `--menu-skin=<index> --menu-hair=<id>`.

Checked: `--menu-class=0` (barbarian), with no choice and with choices 5 (Ivory), 27 (Expresso) and 9 (FreckleLight). The skin changes from pale to very dark, and the face and body stay alike. The Spiritborn (skin carried by the face part) with choice 24 and `009SunflowerBlonde`: dark skin, blond hair and beard.

Not done: `rgbaColors2` and `flHairColorInfluence` of hair colours; eye colour.

**Hair strands, sharpness and drawing.**
- The colour of a hero's hair is baked at the larger of the gradient (slot 96, often 256²) and the strands' alpha (slot 19, often 1024²). At the gradient's size the thin strands broke into specks.
- `hero_body.gd` draws alpha-tested hero materials (hair, beards, lashes) with Godot's alpha hash, a dithered alpha like the game's (its hair materials carry `Dithered Alpha Noise Range Scale`). Blending them out of order made the dreadlocks of `barM_H11` (`rogF_H11_mat`, `hero_hair_2uv`) blotchy, with the scalp showing through.
- The second UV set of `hero_hair_2uv` meshes (vertex element Uv1) reads as zero in every vertex we looked at, so it is not exported.

Not done:
- turning in place for clips with no yaw array; (`pwvNonlinearOffset`, `pflFacingYaw`): used by clips that do move, such as turns and attacks;
- slopes (the model stays upright);
- other actors and their movement data.

## M12. The game's class choice screen

The class choice is the game's own screen, `Frontend_Character_Selection` (UI dialog 1698080), read from its data (docs/11_ui.md) and drawn over the 3D hero. `--menu-own` keeps our own list.

**Reading** (`core/src/game/ui.h`; native `SwUi`):
- `load_ui_dialog` gives the control tree: name, type, the style's optional fields flattened (numbers, image handles, SNOs, colours, `tMargins.*`), the text in the store's locale, the parent style, template handles and overrides.
- `ui_frame_index` maps image handles to atlas frames. It covers the frames of the textures named `2D*`: 29,820 frames. 11 handles of the dialog are not among them.
- `load_tiled_style` reads the first piece of a group 103 style.
- `SwUi.font` cuts the TrueType file out of a font's payload. The file starts at the first sfnt header whose `numTables` and `searchRange` agree; the payload has its own short header before it, which also starts with 0x00010000. SansSerif 1300 and Serif 1302 load in Godot.

**Drawing** (`viewer/ui_dialog.gd`). Our own rules, HYPOTHESIS until checked against the game:
- Units are pixels at 1920×1200, scaled to the window height and stretched in width.
- Anchoring (UI3): 0 left/top, 1 centre, 2 right/bottom, 3 stretch with the `n*` values as insets.
- A missing size is the content's: text by its font, stacks by their children, windows by their largest child.
- `StackPanel` children follow each other along `bHorizontal`, with `nStackSpacing` gaps and `tMargins` padding.
- Template instances in the same dialog take the template whose tree holds every override path; the instance's own position and size win.
- Atlas frames are `AtlasTexture` regions.
- `NSlice` is a nine-patch. Its two arrays are the cuts in the frame's pixels, rows first (`unk_da48774`), then columns (`unk_c69f784`): so it fits 299 of 300 pictures, the other way round 78; `eSliceStyle` 1 has the rows alone, 2 the columns alone; and the image is drawn at `flImageScale`. A plate with less room than its corners take together shows them from the outer edges in when it is tiled or cut along one axis, and is drawn smaller whole when it is stretched (HYPOTHESIS: 28 styles in 559 places of the windows; check `check_ui_fields`).
- `TiledWindowPieces` are corners, edges and background; `Vert/HorizontalTiledWindowPieces` draw their middle piece.
- Text markup tags and icons are dropped.

**Not followed:**
- parent styles and templates in other dialogs (their name hash is unknown, UI5);
- data bindings and visibility conditions;
- movies.

**Filled at run time, as the game does.** The menu (`viewer/menu.gd`):
- shows the chosen class's selection frame, large icon (`Class_Icon_<Class>`) and detail icon (`ClassDetail_<Xyz>`);
- writes the title into `Class_Name`;
- fills the "Playstyle" panel from the FrontEnd texts (477790): `<Class>Overview` in `Overview_Text`, then one `Class_Skill_Template` entry per `<Class>Playstyle<n>Title`/`Desc`, with the icon hidden.

States the game shows only sometimes are hidden: locks, offers, trailers, gamepad prompts, the class movie.

**Our own fixes:**
- the legend (its template is in `ButtonLegend`) goes to the bottom right as a row of Confirm and Back;
- the playstyle text column is 360 wide.

The class buttons pick the class, Confirm opens the body type and Back returns to the title menu. ESC goes back one screen.

**The backdrop.** Every class stands in the same 3D scene, `FrontEnd_CharacterCreate_X2_N01_W01` (2400335), a rocky gorge:
- The view is camera marker 2 of its Camera marker set (2400329, the same markers as X1's 1788399): at (85.36, 46.85, 1.07), looking down the gorge.
- The hero stands at the Game layer spot (79.48, 47.95), facing the camera.
- Not drawn: the cloud cards `FrontEnd_CharacterCreate_Clouds_A` (582077) and the level-building shape `UberKit_Cylinder_Str_4m` (38590). As plain models, both block the camera.
- Our own choices (the scene's weather is not read): a 26° view, so the hero fills the height as in the game's pictures; grey-blue fog; warm ambient light.
- A terrain sample far outside the others' range (raw 1.57e7 in the X1 and X2 terrains) takes its row neighbour's height.
- The hero stands in `AnimKey_FrontEnd_Select_idle`. The `FrontEnd_Create_*` clips (`unalert_idle`, `look_idle`) sit by the fire.
- A druid's base model (`druF_base00`, `druM_base00`) also holds its animal forms (`druid_wereform_*` shaders) and death shells (`*_deathMesh_*`). Model export leaves them out (`is_shape_form`); the game shows them only when the druid shapeshifts or dies. The forms are exported by themselves and take the druid's place while he is in one (`hero_form.gd`, `11_powers.md` "The hero's forms and Berserking").
- The druids' skin shader is `hero_opaque_alphatest_skin` (body `DruF_P00_BOD_Color`), not `hero_opaque_skin`. Both count as hero skin, for the skin carrier (M10) and for skin colours (M11). Without this, the druid's black stand-in kept its black patches.

The other scenes: `FrontEnd_Character_Select_*_Background_Scene` (2120927, 2120944) hold only a lighting layer. X1 (1683591) is an older jungle path.

**Our own fixes, from the game's pictures:**
- class and section titles in capitals;
- class buttons are toggles; the chosen one is tinted red;
- buttons with no image get a red box;
- labels measure their text in the game's font and wrap within their own width.

**Check:**
- renders of the paladin (M) and the sorceress (F), `--menu-class=<n> [--menu-female] --menu-shot=<png>`;
- the barbarian (M) and the druid (F) on the X2 backdrop. `--menu-dump` prints the layout of the details panel.
- Dialog and frame index take 3–15 s on the laptop.

### Title and character select

**Title screen:** four modes.
- DevTools: the model and scene viewers, and "Dane gry i eksport" (the data browser, below); import is still to come. The switch "Godmode" goes through the values of the rule `fight.godmode`: 0 none; 1 the hero loses no life, but all that is laid on him works (stuns, slows, poisons); 2 he loses no life, nothing takes hold of him, and his things do not wear. The bot (`--bot`) has 2 on for its own run (`Rules.for_now`, nothing is written) unless `--bot-mortal` is given.
- Single Player: the character select, with the character creation behind "Stwórz nową postać".
- Adventure Mode: still to come.
- Exit.

Its picture is the game's login screen:
- The login dialog (`Login`, 51689) gives the logo and vignette. Its sign-in parts, version lines and publisher's mark are hidden: we sign in nowhere.
- Behind it, the character select dialog (477785) is built with only its Lord of Hatred splash (`X2_SplashContainer`: sky, island, statues).
- The splash's six VFX windows have no image, only a material each, all on the shader map `vfx_ui_glow` (1942499): clouds 2448879, water 2448663 and its front 2543487, fog 2449042 and its front 2543455, lighting 2543682 (`hOptionalUIWindowStyleFields.snoMaterial`).
  - We do not read the game's shader. `viewer/ui_glow.gd` reads each `MaterialDefinition` and drives our `viewer/ui_glow.gdshader`, additively.
  - Our reading of the slots: 108/109 are the two layers' shapes (alpha, or red when the image has none); 97/98 their noise; 105/106 their distortion; 19 a mask with Mask 1 Min/Max.
  - Each noise and distortion moves by its `TexAnimTranslation`: UV scale `flUScale`/`flVScale`, velocity U `unk_803e8a7[0]`, V `unk_42b1708[0]`. Our reading of the speeds' unit (per 5 s, `time_scale` 0.2) is a guess.
  - The values used, per layer n: Alpha, Scale UV, Distortion Map Global/Noise/Mask Mul, Noise Color/Alpha Contribution, Gradient Color Bottom/Mid/Top and Mid Pos, Layer 2.
  - Each noise is turned by its `aRotationInitial` about the centre (the water's first layer by 90°).
  - The clouds seemed to change direction: measured frame to frame, their drift went from −17 px to +10 px per 0.5 s. The cause is their distortion map, which scrolls five times faster than their noise and pushes the shape and noise back and forth. Our fix: the distortion field rides with the noise, at its speed on screen (velocity ÷ UV scale), and its own scroll is a share `dist_evolve`, 0 for the clouds. The drift is now 0 to −3 px, always the same way. The water keeps its own scroll, which is what makes it shimmer.
  - The water, as read, adds at most about 0.1: its noise lies between 0.36 and 1, its colours are dark and its alphas are 0.3 and 0.2. The game probably brightens it with bloom. Ours draws both water windows 4× (`gain`, `SPLASH_VFX_TUNE` in `menu.gd`).
- Centred windows (`eVerticalAnchoring` 1) with a negative `nBottom` are offset by `nTop` alone. The water's (nTop 385, nBottom −1800, 4800 high) then meets the water line of the picture.
- The buttons wear the game's `LargeFramed_Button` look. It is in StyleButtons (3944) `ptStyles`: `snoBtnTiledStyle{Normal,MouseOver,Pressed,Disabled}`, tiled styles 606807/606808/606809/606810. Each is one NSlice image, drawn at its `flImageScale` (`UiDialog.tiled_stylebox`).
- The login's own buttons point to `SmallFramed_Secondary_Button` there: `hParentStyle.szControlName` is the style's `nKey`, not a control's name.

**Gates loading picture:** in the game it is still, and nothing in its files moves it. Ours brings it to life in `viewer/loading_fx.gdshader`, on the picture's own pixels, with noise textures from the game's files (`curlyFire_noise` 138116, `weatherVFX_heatDistortion_UVDistortion` 440728, `uvDist_noise_softClouds_24_Color` 40617):
- the flames of the two braziers and of the two lights in the statues rise and sway (pushed by a rising fire noise), flicker, and light their surroundings with a warm pulse;
- below the water line (picture y 0.845) the picture ripples sideways, more toward the bottom, and the light on the water shimmers;
- the gate's crack breathes;
- a faint mist drifts over the ground.

The places were read from the picture by eye, in its UV. Frames 0.15 s apart differ at the fires, lights and water and not in the sky.

**Start:** black while the game's files open, then the login dialog's logo alone on black, static, while the dialogs, the title's background and effects and the loading picture are read (at least 2.5 s). The title then fades in. `LoadingScreen_D4Logo` (367035) would be the game's own, but its logo comes with a storyboard we do not play. `--menu-film=<prefix>` saves a picture every 1.5 s for 30 s and one of the logo (`<prefix>_boot.png`).

**Machine check:** the start's first screen checks the machine once (`Game.check_hardware`): the current screen's and the window's size, the GPU and whether it is integrated, memory and cores. It fits the reading to them, and its status line says what it found and chose.
- Hero textures: up to 512 px for a screen up to 900 high, 1024 up to 1600, 2048 above (a hero fills at most the screen's height).
- Scene textures: 512.
- An integrated GPU or under 8 GB of memory halves both.
- `--hero-tex=N` and `--tex=N` set them; 0 is full size.

**Options** (title, "Opcje"), kept in `user://settings.cfg`:
- Text language: the game's files hold the texts of 14 languages (plPL, enUS, deDE, frFR, esES, esMX, itIT, ptBR, ruRU, trTR, koKR, jaJP, zhCN, zhTW); the speech is only the installed one (`.build.info`). A new language opens the menu again in it.
- Hero and scene texture sizes: Auto (the machine check's choice), 256 to 2048, or full.

**Model cache:** each model's GLB, once built, is kept zstd-compressed in `user://cache/<game version>/` (`Game.glb_cached`), keyed by appearance, look, LOD and texture size for scenes, and appearance, actor, colours and texture size for hero parts. The next run reads it instead of building it again. A game update has a new version, so it gets a new folder. On the laptop (Intel UHD 620): crypt scene 504482 took 5.4 s on the first run and 1.0 s from the cache; gorge 2400335 took 15 s and 1.9 s; a hero took 2.7 s and 1.0 s. All the menu's models take about 240 MB. The class choice's gorge is read only when that screen is shown, not at the start.

**What Single Player reads first:**
- The loading screen stands until the saved heroes (in their looks) and their select scenes are read. With none saved it waits for the class choice's scene and the shown class's hero, so the class choice opens with its hero standing. It has no time limit: it ends when all is read on this machine, after at least 3 s.
- Then, behind the list, each class's woman and man in its first look are read, with armour (class and body type screens) and without (customization).
- The class choice's scene is read right behind the saved heroes' scenes and goes before the heroes read ahead. The other creation scenes (customization, body type stages, about 5 s each on the worker) wait until every class's hero for the class choice is read. Before, they took the worker first, and a class clicked meanwhile waited up to 8 s; now about 1 s.
- A scene waiting for the worker goes first: heroes read ahead wait while any scene is pending, and a menu scene that finds the worker busy tries again (`scenes.gd`).
- Each part's GLB is kept per actor, colours and texture size, and the pose clip per actor. The hero with and without armour shares its body.
- A hero already standing in place with the same look is not built again.
- The body type screen shows the class's first look per gender. The customization starts from the same look, so the hero is read once.

**Read ahead, in the order asked for:** after the saved heroes, each class's hero of the chosen body type (the class choice), then the other body type (the body type screen), then both without armour (the customization). They are read behind the loading screen too; only the scenes someone waits for go first. Scenes read ahead share the worker with the heroes.

**The other body type:** both body types show the class's look with the same number among their gender's looks (the first until another is chosen). Going to the other body type takes that look and resets the other picks (they index other lists).

**Beard:** FacialHairDefinition `unk_2ab2122` names the hero's beard part `B##` (2 to 9; 0 none: Clean, Average_Stubble, the face's own shell). Before, every hero had B02 (Fu Manchu). 

**Jewelry:** JewelryDefinition `dwSubObjectStyle` nn names the appearance `jwl<nn>_<prefix>` (group 9: 32 per class and body type, e.g. `jwl00_rogF`; the name puts the number first). Its sub-objects have `tNameInfo.eType` 6 (and 7 on some) and `dwStyle` nn. Sub-object types seen on hero parts: 1 hair (style H##), 2 beard (B##), 3, 4, 9, 10 the face part's pieces, 5 the body, 6 and 7 jewelry. The empty record ("Axe Bad Data") has style 0 too, but no icon: none. Almost every class template wears jewelry (Global_NN).

**Eyes, makeup, markings** (our own reading; the shaders are not followed, the result is baked into the colour textures):
- Hero_Eye: the iris (slot 1, its alpha the disc) over the sclera (slot 11). EyeColorDefinition `rgbaIrisInner` → `rgbaIrisOuter` colours the iris's grey along `base_eyes_irisMask` (392603, white at the rim).
- MakeupDefinition `snoMakeup`: a colour texture in the head's UVs, laid over the `_HED_` skin material by its alpha times `flIntensity`.
- MarkingShapeDefinition `snoMaskFace` / `snoMaskBody`: masks (red) for the `_HED_` and `_BOD_` skin materials (a 4 × 4 texture: none there). The paint is MarkingColorDefinition `arPaintColorSamples` (three linear colours, taken along the mask's value); with no colour chosen, the shape's `snoDefaultColor`.
- Native `set_hero_looks(eye, makeup, marking, marking_color)` takes the record ids; the hero's cache keys carry them.

**Play:** the world (Tristram) is read under the loading screen. The scene viewer runs in `--game-view` (the 3D view only, no lists or panels) and sends `world_shown`; the loading screen then fades. The hero's parts keep their GLB Y-up turn, so the viewer turns them back (before, the world's turn tipped the hero over).

**Loading:** Single Player first shows the game's loading dialog (`LoadingScreen_Default`, 394611), with its tip, over `2DUI_LoadingScreen_Rivergate` (2105201, read at level 1: 3840×2160). The picture is our choice among the game's loading pictures. The picture is read at the start. The screen stays at least 3 s and until the select scene and its heroes stand, then fades.

**Character select** (`viewer/hero_select.gd`), as in the game's pictures. The game's dialog `FrontEnd_CharacterSelect` (477785) lays its stacks out badly in our reading, so we draw our own in its texts (FrontEnd list 477790: `NavCharacterSelect`, `NavShop`, `NavGame`, `CreateNewCharacter`, `CharacterListSlots`, `StartGame`, `NoCharactersCreated`, `DeleteCharacter`, `SkipCampaign`, `Seasonal`, `Eternal`, `Hardcore`).
- Top bar: Graj, Sklep (off), Gra. Gra (or ESC) opens the game menu: Wróć do gry, Opcje (off), Wyjdź z Diablo IV.
- Left: the Lord of Hatred logo, "Stwórz nową postać", the slots used (n/16) and the hero list.
- Bottom middle: the chosen hero's name, realm and campaign, class (per gender, from the General list 4118, `PlayerClass<Class>` "|5male:female"), level and difficulty. Bottom right: Graj. Legend: D deletes the hero.
- The heroes: the game keeps them on its servers, which we do not contact. Ours are our own, in `user://heroes.json`: the customization's Start adds one (name, class, gender, look, options) and plays. `--menu-heroes=<file>` reads another file (for pictures).
- The 3D view: the hero in its class's select scene (`snoCharacterSelectUIWorld`) on the Game layer's hardpoint 3376031437, seen from the class's `szCharacterSelectCameraName` camera. Its aFOV (0.42–0.45) fits the game's pictures as the height's angle (the whole hero), unlike the customization camera's.
  - Spiritborn, Paladin, Warlock and Druid have the camera on the Game layer.
  - Barbarian, Necromancer, Rogue and Sorcerer have it in a nested set, `FrontEnd_CharacterSelect_<Class>_CameraRig`.
- With no hero yet, the class choice's gorge stands behind the list.
- Play: the hero keeps its look in the game (the exporter's face, hair, skin and hair colour stay set) and wears its armour.

### Body type and customization

As in the game's pictures, gender, skin and hair are chosen on the screens after the class, not on the class choice.

**The dialog.** Both screens use `FrontEnd_CharacterCreate_Overlay` (479521) and its texts, `FrontEnd_CharacterCreate` (479540).
- Shown from it: the body type's heading `BodyTypeInfo` ("Wybierz i spersonalizuj typ sylwetki.", label `BodyText_Info`), its two halves `BodyTypeFemale/Male_Rotate_DummyWindow_KBM` (0–960 and 960–1920), and the logo on the customization.
- Hidden: the templates screen's own controls (`Character_Presets_Left/Right`; we draw our own in its texts `Presets`, `CharacterPresetsInfo`, `Finalize`, `Customize`, `BackButton`), the top menu (its radio buttons take their look from other dialogs), the difficulty and realm modals, the start queue.
- The panels of the customization (`Customization_Face`, `Customization_Hairstyles`, `Customization_Accessories`) are the template `FrontEnd_CharacterCreate_Tab_Container`. Their sizes and looks come from other dialogs, so we draw our own panel with the game's texts: `ColorSkinTone`, `ColorHair`, `Appearance`, `Hair`, `Accessories`, `Finalize`, `TutorialAccept` ("Dalej"), `BackToClassSelect`, `BackToBodyType`.
- The texts say the female body type is on the left and the male on the right (`SelectBodyType`, `BodyTypeA/B`).

**The scene.** Both screens stand in `FrontEnd_CharacterCustomization_New_N01_W01` (603625), the swamp.
- Its Game layer (603618) holds one marker set, `FrontEnd_CharacterCustomization_ClassTemplate_Master` (665089), at (79.96, 48.07).
- In it, each base class has a marker set at (−1.13, 0.14): Barbarian 665097, Druid 665098, Necromancer 665103, Rogue 665096, Sorcerer 665099. Spiritborn's (1779561) is not in the master. The later classes use the Barbarian's.
- A class set holds camera markers (eType 10) and spots (eType 13). We use camera 101, the whole body, for the body type and camera 96, close up, for the customization.
- The heroes: the male stands at the class set's origin (our reading). The female stands mirrored across the camera's line of sight, which puts the two the same distance left and right of the middle. Both face the camera.
- The swamp's own spots and the spots of eType 13 are not used yet.
- Spiritborn, Paladin and Warlock stand in their own class-select scenes (PlayerClassDefinition `snoCharacterSelectUIWorld`: `Character_Select_Spiritborn` 1769092, `Character_Select_Knight` 2178599, `Character_Select_Warlock` 2301388; the warlock's is the red one of the game's pictures).
  - Body type: the `BodyType_Screen` layer's hardpoints 3161717080 (female) and 2527281869 (male) and its camera 2628699608.
  - Customization: the hero at the Game layer's hardpoint (80, 48); the camera is the class's `szCharacterCustomizationCameraName` marker (Paladin 2802817861, Warlock 3260681663, both at (83.04, 47.78, 1.64)). The spiritborn's comes from its customization set (1779561, nested at (80, 48), turned 0.019).
  - The camera marker's `MarkerCameraData`: `aFOV` 0.593 (34°), which we read as the picture's width angle (it fits the pictures), and `flFocalPlane` 2.65. At the marker's height (1.64) the face is in the picture's middle; in the game's pictures it is in the upper third, so our camera stands 0.24 lower (the game's camera paths, `snoCharacterCustomization_*`, are not read).
- Our own choices: green-grey fog, thicker than on the class choice (0.09), as in the game's pictures; the Vessel of Hatred logo (`X1Logo`, as in those pictures) moved to the bottom right, since its stack's own place covers the hero.

**The flow.** Class (Confirm) → body type (click the left or right half) → templates → customization.
- Templates: the chosen hero alone; on the other side the class's eight looks (PlayerClassDefinition `tIconicLooks.arCompleteLooks[].tIconicLook`), Finalizuj (to the last tab), Personalizacja (to the first), Powrót. The tiles show the look's skin and hair colour; the game's face portraits are not drawn.
- The customization starts from the class's first look for the body type, as the game does.
- Tab 1, face and body: face variants (stepper `n / 4`), skin colours (31), eye colours.
- Tab 2, hair: hair style (stepper with icon and name), facial hair, hair colours.
- Tab 3, accessories: makeup, jewelry, markings (steppers with icon and name), marking colours.
- Tab 4, finalize: the recommended campaign, the gameplay options (seasonal, solo, hardcore), the name (at most 12 characters; the random button takes one from the class's name lists `snoNamesMale/Female`) and Start, which plays.
- Wróć and Dalej move between the tabs. ESC and the red button at the top right go back one screen.
- Legend: zoom, `E` armour on/off, `R` random everything, ESC. The finalize tab shows only zoom and ESC.

**The options** (`viewer/hero_custom.gd`), from the game's lists:

| Option | Group | Kept for the class |
|---|---|---|
| Face | FaceDefinition (140) | `dwSubObjectStyle` 0..3 → the hero's `<prefix>_P00..P03` |
| Hair style | HairStyleDefinition (138) | `fUsableByClass`; `dwSubObjectStyle` → `<prefix>_H<nn>`; icon per gender `tIcons[class]` |
| Facial hair | FacialHairDefinition (139) | `fUsableByClass`; the name `male : female` |
| Eye colour | EyeColorDefinition (131) | `fUsableByClass` (14 for the warlock); `rgbaUIDisplayColor` |
| Makeup, jewelry | MakeupDefinition (132), JewelryDefinition (119) | `fUsableByClass` or `eClassRestriction`; 23 and 33, as in the game |
| Markings | MarkingShapeDefinition (115) | `eClassRestriction`; no store items (`_stor`, `_lte`, unnamed) |
| Marking colour | MarkingColorDefinition (133) | the base set (before the list's placeholder) and the class's markings' `snoDefaultColor` |

- Each list has one empty record (no mesh, mask or icon; the toc names it "Axe Bad Data"): the "none" choice, shown first ("Brak", "Usuń: Wzory"). With it the counts are the game's: 20 hair styles, 11 facial hair, 23 makeup, 33 jewelry, 26 markings, 15 marking colours. The eye colours' empty record is not offered (14).
- The game's order within a list is not known: we sort by `nSortOrder`, else the style number, else the SNO.
- Names come from each option's string list (label `Name`).
- On the hero (native `set_hero_style(face, hair, armour)`, `set_skin_color`, `set_hair_color`): face, hair style, skin, hair colour, and the armour. Without armour the hero wears only its body (`b02`, the underclothes of the game's pictures).
- All choices are drawn: face, hair style and colour, skin, beard, jewelry, eye colour, makeup, markings and their colour. ↑ ↓ or the wheel zoom toward the face (`--menu-zoom=0..1` for pictures).
- The skin list is the player actor's 32 `arSkinColorChoices` without the last, `HairStylePreviewColor`; the pale `0-dead` is the first of the game's 31.

The 3D view loads each hero once per actor and colour choice, on the worker thread, one after another. The scene viewer's backdrop camera can move to another marker (`backdrop_view`).

**Druid hair.** The druids' hair material (`hero_hair`, e.g. 1449031 of `druF_H01`) has grey strands and no `Hair Root/Tip Color` of its own (the barbarians' has). Model export now tints such strands with the chosen hair colour along the gradient (slot 96), as for materials with their own root and tip. Before, the strands stayed white.

**Not yet:** the templates' face portraits; the class emblem on the panel; the campaign choice; emissive markings and eyes (`flEmissiveStrength`).

**Check:**
- `--menu-screen=title|title-dev|title-loading|heroes|body|presets|custom[0-3]` with `--menu-shot` takes the picture of those screens: the barbarians (F and M) on the body type, the druid (F) on the customization.
- `--ui-dump=<dialog>` prints a dialog's control tree and its templates.

## M13. The markers' actors come alive (plan M8, M9)

In play (`--play`, and the menu's Play), the actors that a scene's markers place (W3a) are no longer still models. The rules are our own; the game runs its creatures on its servers.
- **Which:** an actor placed as its own appearance (`snoAppearance` equal to the instance's; "Arrangement" actors place other models and stay still). Native `scene_layout` now gives `instance_actors`, the actor of each instance (-1 for none). At most 60 distinct actors are read.
- **The limit (ours):** past 60 kinds of actors read (`AMBIENT_MAX`; a walk of two minutes reads some 740) an actor is placed as a body alone, with no clips and no use. Left out of the limit: people, monsters and whatever the player uses, that is every actor with `ptGizmoData` of a type other than `DestroyableObjectGizmoData`, `TriggerGizmoData` and `SpawnerGizmoData`. Before, of the gizmos only doors were, and an altar, a lever or a sign met after a longer walk could not be used (`Step_Volcano_Shrine_Altar_01`, quest 449510, phase 12).
- **Idle:** an actor with an `AnimKey_Neutral` clip plays it, looping, each copy from its own random moment.
- **Wander:** one that also has `AnimKey_Walk` and a floor under it rests 3 to 9 s. Then it walks to a floor point 1.5 to 6 m from its home, along `nav_path`, at its walk clip's `wvAvgVel`. Paths longer than 12 m are refused.
- **Apart (M9):** each frame a wanderer within the sum of two radii of another actor or of the hero (0.45 m) is pushed out, only onto a floor within 0.6 m of its height. A radius is half the model's widest ground side, 0.2 to 1.5 m.
- `--no-ambient` leaves them still.

In Tristram (2591584) there are 27 marker actors:
- animals with Neutral, Walk and Run: cows, frogs, a dog, rabbits, a raven, cats;
- banners and crop bundles with Neutral alone (they sway);
- props with no clips.

Townsfolk are not among them: the game's server places them.

Check, `--play=40,50 --play-time=20`:
- 26 actors placed, 23 posed, 17 wander;
- after 20 s, 16 had left home (farthest 6.2 m);
- the closest two walkers stayed 0.26 m apart beyond their radii, so none overlapped.

With `--play=12,66` the picture shows the cows standing and walking on the field.


**Things and one who leads (ours, 2026-12-30).** A thing, too, carries `wcylBounds` (0.38 m on every skull and scrap of Hell), and its `ptCollData` flags stop walkers (`uDynamicMyFlags` 529). A person's settings `NPC_Moving` (1052118) have `uDynamicMyFlags` 0: people so set stop nobody. How the game brings a leader through a heap is not in the records. Ours: things do not push one who leads or follows (rule `play.leaders_pass_things`); Donan stood in such a heap for good (quest 1120730, phase 355).

**Bodies (ours, 2026-12-20).** The hero keeps out of every actor's body as walkers do (`hero.gd`). A step that would end inside two radii (the hero's 0.45 m plus the actor's) is pushed out round the actor, a little to the side, so that an actor standing on the path is walked round. A path whose end lies inside an actor ends once the hero stands against it. Resting actors are not pushed. The radii are the actors' own: `ActorDefinition.wcylBounds.wdRadius` (equal to `ptCollData[].wcylCollision.wdRadius` when `eCollisionShape` is 1, a cylinder), times the marker's scale. Examples: barbarianM 0.38 m, high 1.5 m; the prologue's NPCs 0.30 m, 1.7 m; a goatman 0.65 m. Actors without one keep the model's bounds. Which actors pass through which is in `ptCollData[].tCollisionSettings.tCustomCollFlags` (`uDynamicMyFlags`, `uDynamicFlagsNoOverlap`; player 1 / 0x223b, prologue NPCs 0 / 0x2230); they decide since 2027-01-01 (docs/16_small_groups.md SG1): the hero walks through most people of the towns. Checked: the first quest still runs to its end (`--igc=0 --auto`).

## M14. DevTools: the data browser and exports

`viewer/browser.tscn` ("Dane gry i eksport" in DevTools) shows what the game's files hold, with an export for each. Exports go to `--export-dir=<dir>`, else `user://export`; the top bar shows the folder and opens it.

| Tab | Shows | Exports |
|---|---|---|
| Pliki | the CoreTOC groups (with the record type of each, read from its first records) and their SNOs, filtered by name or wildcard; a SNO's record as JSON | the record, or every listed record, as JSON |
| Teksty | the string lists (group 42) in any of 14 locales; search over labels and texts | the list, or all lists of the locale, as TSV (sno, list, label, text) |
| Tekstury | any texture at a chosen mip level, its format, full size and atlas pieces (`ptFrame`); one channel at a time (R, G, B, A, or RGB without alpha) | PNG; the atlas pieces as separate PNGs; every listed texture as PNG. A BC5 texture named `*normal*` gets its Z back, `sqrt(1 − X² − Y²)` (as model export does, 07 A9c) |
| Mapa świata | the map backgrounds: textures `zmap_<map>_<x>_<y>` laid out by x and y, 32–256 px per tile; zoom and drag | the whole map as one PNG |
| Wyzwania | the challenge trees (group 114, `ChallengeDefinition`): categories named by the challenge's own string list (`Challenge_Category_<dwID>`), achievements with their name and description | the record as JSON |
| Katalog | 32 groups as lists with their name and description in the chosen locale: powers, aspects, affixes, items, item types, quests and quest chains, actors, monster families and affixes, recipes, achievements, player titles, Paragon nodes, boards and glyphs, emotes, seasons, skill kits, store products, dyes, emblems, the character creator's choices and mount profiles. A SNO without texts of its own takes those of the first SNO its record names in `snoAffix`, `snoPower`, `snoItem`, `snoActor`, `snoQuest`, `snoSkill` or `snoPlayerTitle` (an aspect's name is its affix's). The first 3,000 entries of a large group get their texts at once; the rest show their file name | the listed entries as TSV (sno, file, name, description) |

The model viewer has "Eksport glTF": the shown model as glTF 2.0 binary (GLB), with meshes, skin, materials and textures as `SwStorage.model_glb` makes them. `--export` with `--model=` does it from the command line.

**Checked** (laptop, `--tab= --select= --export --shot=`):
- the 2DUIBreathMeter atlas (400×32, BC2 sRGB) exports, and so do its 2 pieces;
- `Sanctuary_Eastern_Continent`: 4,096 tiles, 64×64, make a 2048×2048 map at 32 px per tile with no seams between tiles;
- the challenge tree "Global": 86 categories and 982 achievements, in Polish;
- Lilith (622477) exports as a 23.9 MB GLB, which reads back with 12 meshes, 9 materials, 17 images and 1 skin.

Tiles named `zmap_<map>_<x>_<y>_cc<n>` (or `_ccnot<n>`) are left out: they swap in for a tile under a condition.

## M15. DevTools: the wardrobe

A hero's armour is five parts, named `<prefix>_<family><nn>_<slot>`: slots HLM, TRS, GLV, LEG and BTS, families `base`, `sets`, `crft`, `uniq`, `gnrc`, `pvpa`, `dlux`, `test` and `stor` (store cosmetics). The barbarian (`barF`) has about 150 of each.

**Item to part.** An armour item (`ItemDefinition`, group 73) says its slot by `snoItemType` (Helm, ChestArmor, Gloves, Legs, Boots) and its part by `dwComponentStyle`: the number `nn` alone. For `barF` each style number names exactly one family: of 3,774 armour items, 3,246 have their part and 528 name a style this hero does not have; none is ambiguous (2026-12-19). Its actor's name agrees (`TRS_base02` for style 2), and store items name theirs (`Chest_Cosmetic_Rogue_150_stor`). An item also lists its starting dyes (`ptInitialDyes`, four after an empty first).

**Engine.** `wardrobe()` (core `actor.h`, native `SwStorage.wardrobe(actor)`) lists per slot one item for each style the hero has, with the part's appearance; `HeroStyle.armour_style` (native `set_hero_armour`) picks a style per slot: 0 the class's default set (no helm), below 0 nothing. `set_hero_style` resets it to the defaults. An item counts as armour also when a mark of an expansion or a season stands before its kind (`X2_Boots_Generic_base17`, 298 names): those styles were missing, and the hero wore the default part.

**Screen.** DevTools → Przebieralnia (`viewer/wardrobe.tscn`): class and body type, the five slots with the items' names in the chosen locale, a dye (07 A15), and an export of every part as its own GLB (`<export dir>/wardrobe/<hero>/`). Command line: `--class=<0-7> [--male] [--styles=h,c,g,l,b] [--gear=<main>,<off>,<back>] [--dye=<SNO>] [--yaw=<degrees>] [--export] [--shot=<file>]`. Viewed: the barbarian in `stor150` with Red, the male paladin in `sets51`.

**Held and worn items.** `wardrobe_gear()` (native `wardrobe_gear(actor)`) reads every item once per storage (12,501 records: type, actor, `fUsableByClass`) and lists, for the hero's class (`ePlayerClass`, the index into `fUsableByClass`: 0 sorcerer, 1 druid, 2 barbarian, 3 rogue, 4 necromancer, 5 spiritborn, 6 paladin, 7 warlock), one item per item actor: main hand (one- and two-handed weapon types), off hand (Shield, Focus, OffHandTotem, FocusBookOffHand, DaggerOffHand and the one-handed types) and back (`CosmeticBack`, 129 items, actors `trophy_<class><nn>_stor` and the like). Swords are usable by every class but the spiritborn.

Placing them (our reading, 2026-12-19):

- The back item goes at `hp_chestback` (bone 5), with the hardpoint's own place and turn; the barbarian's `trophy_bar005_stor` sits on the back (picture viewed).
- The weapon hardpoints (`hp_rightweapon` on bone 109, `hp_leftweapon` and `hp_shield` on bone 142) are on weapon bones that rest at the model's origin, under the hands. Only clips made for a weapon move them to the hands: in the barbarian's `DW` clips bone 109 sits 0.1 from the hand in every key; in the character select clip it is parked 1.3 away.
- **The game's wardrobe poses.** Each class has AnimSetDefinitions `<cls>_<code>_ui_wardrobe` (48 sets: `bar_dw`, `bar_2hs`, `pal_1hsOh`, `rog_bow`, `sor_stf`, …). Each lists `ptWeaponClasses` and a `ui_wardrobe_idle` entry with `snoAnim` and `snoFemaleOverrideAnim`. An item type has `eWeaponClass`: 1 one-handed (sword, axe, mace, flail, scythe), 2 dagger, 3 two-handed sword, 4 polearm, 5 staff, 6 bow, 7 crossbow, 8 wand, 13 two-handed mace and axe, 14 shield, 15 Amazon shield, 16 hand-to-hand shield, 31 focus, 32 totem, 33 glaive.
- **Things with bones of their own.** Of the 821 things the barbarian may hold, 46 weapons have more than three bones of their own, 44 of them flails (the bones of the chain); the hero has none of the flails' bones. Such a thing hangs at the hardpoint like one without bones (`pose_follower.gd` `shares`); made to follow the hero's bones by name it stayed at his feet. The chain does not swing yet.
- **The clips in play are those for what he holds.** `AnimSetDefinition.ptWeaponClasses`: the barbarian's stand, run, blow, evade and skills come from the set of the pair's class (`combat.gd` `hand_classes`, `held_clips`; `scenes.gd` `take_in_hand`), read again when he changes his weapon. A key the set has not keeps the bare hands' clip. Rule `look.clips_by_weapon`. Checked by `check_in_hand.tscn`.
- **The pair's class (our reading of which set lists what).** 0 nothing; one item alone, its own class; 9 two one-handed weapons (`bar_dw`, `rog_dw`); 14/15 a one-handed weapon with a shield (`pal_1hsOh` lists 14 and 15, `nec_1hsShd` 14, 28 and 15); 16 a shield alone (`nec_hthShd`, `pal_oh`); 25 an off hand alone (`sor_oh`, `nec_hthOh`); 26, 30 and 27 a sword, dagger or wand with a focus or totem (`sor_1hsOh` 30 and 26, `sor_wndOh` 27). `wardrobe_pose()` (native `wardrobe_pose(actor, main, off)`) picks the first set of the class listing the pair's class and returns its clip.
- With that clip the weapon bones are keyed, and an item is placed on its hardpoint as in the model viewer (A13b); a bow goes in the left hand. Viewed: the barbarian with two swords (`barF_DW_ui_wardrobe_idle`) and with a two-handed sword (`barM_2HS_…`), the paladin with sword and shield (`palM_ui_wardrobe_1hsShd`), the rogue with a bow and the sorcerer with a staff. Without a fitting set (a class with no set for the pair), the hero takes the class choice's pose and the items hang from the hands as a stand-in.

- **The dyes an armour item lists.** `ptInitialDyes` is not one starting dye but a short pool: 3 to 5 DyeDefinitions (Green, Blue, Purple, Red, Yellow on the generic rares). Of the barbarian's 719 wardrobe items, 102 have one and 617 none. Our reading: the colours a dropped item may come in. The wardrobe keeps one chosen dye for all parts.

## M16. DevTools: the stable (mounts, their armour and trophies, companions)

DevTools → "Stajnia" (`viewer/mounts.gd`) shows a mount in its armour with a trophy, or a companion, from the items. `mount_gear()` (native `mount_gear()`) reads them in one pass over the items (the same cached rows as the wardrobe's gear):

- **Mounts.** A `MountItem` (the reins) names its mount in `snoMount`: an ActorDefinition of type 14 with its own appearance (`mnt_base00_horseNN`, `mnt_storNNN_horse`, …), the anim set `mount_horse` or `mount_cat` and the anim tree `Mount_AnimTree`. The body (horse, cat or chimera) is read from the appearance's name. 161 mounts: 103 horses, 44 cats, 14 chimeras.
- **Armour.** `HorseArmor` and `CatArmor` items: their own actor shows only the dropped item (a saddle on the ground). The model worn is the appearance named as that actor (`mnt_amor01_horse`: actor 426371, appearance 425533). It has its own skeleton with the mount's bones (the same name hashes), so it follows the mount's pose by bone names, like a hero's armour parts. 176 armours: 138 for horses, 38 for cats. An armour is listed only for its own body.
- **Trophies.** `Trophy` items, 347: the appearance named as the item's actor, with 2 bones and its own `hp_attach`. A horse has three trophy points (`hp_trophy1`–`3`, on bones behind the saddle, along the back and at the neck). The viewer hangs a trophy at `hp_trophy1`; which point the game uses for which trophy is not read yet. Looked for and not found: every mount but one has the same three points (`hp_trophy1`–`3`, 160 of 161); the trophy items, their item type (`Trophy`: `tHardpointOffsetsForMounts` empty) and their actors name no point, and the trophy models are centred on their own origin (no shared placement, their hardpoints vary: some carry the horse's own set). Three armours (of 176) carry their own trophy points (two `hp_trophy1`, one all three), which suggests the armour can move them.
- **Companions.** `CompanionItem` items, 64, name their actor in `snoCompanion` (type 1, `cmp_base000_dogLarge` with the anim set `CMP_dogLarge`).
- **Pose and gaits.** The mount's anim set (`mount_horse`, `mount_cat`, `mount_chimera`) keys `AnimKey_Neutral`, `AnimKey_Walk`, `AnimKey_Trot`, `AnimKey_Cantor` and `AnimKey_Gallop` (with `_Left`/`_Right` turns) to `mount_<body>_nav_idle`, `_walk`, `_trot`, `_cantor`, `_gallop`. The viewer plays a chosen gait in place; a companion stands in `AnimKey_Neutral` (`CMP_dogLarge_nav_idle`).
- **The rider.** A hero has its own riding clips: `AnimKey_Neutral_Mount`, `AnimKey_Walk_Mount` (with `_Left`/`_Right`), `AnimKey_RunStop_Mount`, `Mount_MountUp_Right`, the dismounts and `Mount_Traversal_Jump`, paired with the mount's `AnimKey_Neutral`, `AnimKey_Walk`, `AnimKey_Trot`, `AnimKey_Cantor` and `AnimKey_Gallop`. The rider clips are keyed for a hero standing at the mount's origin: played there, the hero's pelvis lands in the saddle (about 1.5 m up on a horse, where the mount's `hp_attach` is). So the viewer puts the hero (its class's default armour) in the mount's frame and runs both clips together.
- **The rider's clips per kind of mount.** Each class has riding AnimSetDefinitions `<cls>_mount` (or `pal_mount_horse`), `<cls>_mount_cat` and `<cls>_mount_chimera`, `eAnimsetType` 2, told apart by `eActorMountType`: 0 horse, 1 cat, 2 chimera. Each keys the same powers as the mount (`AnimKey_Neutral_Mount`, `AnimKey_Walk_Mount`, `AnimKey_Trot`, `AnimKey_Cantor`, `AnimKey_Gallop`, turns, run stop, jump, dismount) to `<cls>M_mount_<body>_nav_<gait>` with a female override (`barF_mount_horse_trot`, `rogF_mount_cat_nav_gallop`). `rider_anims()` (native `rider_anims(actor, mount_type)`) reads the set; the viewer pairs the mount's gait key with the rider's.
- **Riding along: the gait's pace.** The mount's gait clips have no root motion (in `mount_horse`, `mount_cat` and `mount_chimera` only the jumps and `mount_horse_nav_gallop_carrot` carry one), and the mount profiles (group 143, `MountProfileDefinition`) hold only the type and the default carrot power. So the viewer reads the pace from the clip: over one cycle (64 samples) it takes the limb tips that move (bones with no children, not the root; helpers and hardpoints stay put), at each sample the lowest of them, and where that tip stays the lowest and stands at the ground (within 5 cm of the lower quartile of those heights; a swinging claw may dip lower for a moment), its backward speed under the body is the pace. The median of those speeds is the pace and the opposite of their direction the heading. Measured: horse walk 1.2 m/s, trot 4.0, canter 6.7, gallop 8.8; cat 1.8, 5.3, 8.3, 11.5; chimera (no walk of its own: trot) 4.0, 6.8, 9.1. With "jedzie" on, the mount (and its rider) moves at that pace over a checkered floor (2 m squares, at the soles) and the camera follows. The game's own movement table agrees: DynamicMovementData (GameBalance `DynamicMovementData`, 163 rows) has `MOUNT_UPDATED` and `Cat_Mount` with `tDynamicRunSpeeds` 0.1 to 8.9 m/s (the horse's gallop measured 8.8), a sprint of 9 m/s; `NPC_Mount_Trot` 5.4. The class's own run speed (PlayerClassDefinition `flAttributesRunSpeed`) is 4.5, its walk 1.2 (as the horse's walk). No link from the mount actor, profile or carrot power to a row was found; the viewer uses `MOUNT_UPDATED`.
- **Turning.** Each gait has turning clips: the mount's `AnimKey_<gait>_Left`/`_Right` (`mount_horse_nav_gallop_L`; standing `AnimKey_Neutral_TurnLeft` → `mount_horse_nav_turn_L`), the rider's the same for trot, canter and gallop, `AnimKey_Walk_Left_Mount` at a walk and `AnimKey_Neutral_Mount_Left` standing. They bend the neck and lean the body; the feet keep going straight (a fit of the planted feet for a turn about the up axis gives the same small value, about -0.45 rad/s, for left and right), so the turn's speed is not in them. It is in the movement row: `tDynamicTurnSpeeds` over `tDynamicFacingTolerances`, for `MOUNT_UPDATED` 18.85 rad/s at no facing error down to 0 at pi (read here as linear between). In the viewer, A/D (or the arrows) swing the way to go at 90°/s (the viewer's own input, at most a quarter turn ahead), the mount turns after it at that speed, and mount and rider switch to the turning clips (crossfaded at the same point of the cycle) while it turns faster than 0.3 rad/s.
- **Cloth while riding.** The mount's cloth pieces and the rider's (each hero part's, on its own skeleton) run in the viewer's cloth simulation (`cloth_modifier.gd`, docs/07 A10) with their tuning: the dark horse has `mnt_mane` (112 particles) and `mnt_base00_tail` (24), the chimera `chestLeath`, `cloth` and `crown`, the base cat none; a paladin seven (`palm_base01_TRS_cape`, skirts, chainmail, loincloth). New in the simulation: the tuning's `flActorTrackingFactor` (tail 0.3, mane 0.5, cape 0.6, skirts 0.7-1.0) is the share of the actor's move in the world its free particles take; the rest they keep where they were, so at a gallop the tail and mane stream back and a cape swings out in a turn. The pieces called `*_BDY_globalCapsule` (4 particles, a small quad on a spine bone, no capsules) are left out: whatever body collision they stand for is not read, so the rider's cloth would fall through the mount's back. The viewer gives it its own stand-in instead: a capsule along the heading under the saddle (`hp_attach`), 1.2 m long, as thick as 0.4 of the mount's width there, on the saddle's bone.

Viewed: the dark horse bare and in `mnt_amor01_horse` with `mnt_uniq01_trophy`, the albino cat in `mnt_amor01_cat` with `mnt_chal003_trophy`, the large dog; a barbarian sitting the horse, a paladin riding it at a walk (`palM_mount_horse_nav_walk` with `mount_horse_nav_walk`) and at a gallop, a barbarian at a trot (`barF_mount_horse_trot`) and a rogue galloping on the cat (`rogF_mount_cat_nav_gallop`). For checks: `-- --mount=<actor> --armour=<appearance> --trophy=<appearance> --pet=<actor> --rider=<class> --male --gait=<0 stand, 1 walk, 2 trot, 3 canter, 4 gallop> --still --ride-time=<seconds ridden before the shot> --turn=L|R --yaw= --shot=`. A paladin galloping on the dark horse, seen from the side after 0.5 s and 0.75 s (6.5 m and 8.8 m ridden), keeps its hooves at the floor and goes head first. With cloth, a paladin's cape at a gallop lies on the horse's back and streams behind the rider, the tail lifts and streams back, the mane flows (standing, the cape hangs down the rider's back onto the saddle). Galloping with `--turn=L` for 1.5 s it turns 158° at 90°/s with the neck bent to its left; standing with `--turn=R` it turns on the spot (`mount_horse_nav_turn_R`).

Not yet: which movement row the game gives a mount, the mount's own body collision for its rider's cloth (and the game's cloth solver: no wind, lift or bending here), the mount dyes and the trophy point per trophy.

## M17. The campaign from its first scene (plan S9 G1-G5)

`viewer/prologue.tscn` starts the campaign: `--quest=<id>` (default 449536), `--actor=`, `--auto`, `--female`, and the scene viewer's `--shot= --play-time=` for checks.

What the files give:
- **The first quest.** `QST_Frac_Prologue_Taiga_00` (449536, "Dusk on the Mountain" / „Zmierzch nad Górą") is the first step of the chain `Frac_Prologue_Taiga` (group 96, 449532). Its record gives:
  - the start: `snoWorldStartLocation` 69068 `Sanctuary_Eastern_Continent`, `tMarkerHandleStartLocation` (marker set 487411 `Frac_Taiga_S (Game)`, nID 35) and `vecStartLocation` (−923.2, 71.2, 81.3);
  - the level area `Frac_Taiga_S_Prologue_Village`.
- **The world's layers.** A marker set named `<subzone> (<layer>)` belongs to the subzone of that name: `Frac_Taiga_S` (445427). Its `arWorldMarkerSets` lists 30 (world, marker set) pairs, the layers placed in the open world: `(Game)`, `(Frac_Prologue_Village_A)` (Vani, Oswen, the door), `(Frac_Prologue_Villagers)`, `(Frac_Prologue_BarnCultists)`, lighting, props, …. Their positions are world positions. `SwStorage.marker_sets_layout(ids)` lays them out like a scene. Markers now carry `id` (nID) and `layer` (their set), because quests name markers by (set, nID). We leave out the layers named `X1_` (an expansion's variant of the area), `Uber` and `VistaTest`: that choice is ours. The quest's own people are in layers the subzone does not list, e.g. `(Frac_Prologue_Village_A)`. Every marker set the quest record names is loaded too.
- **Not drawn in play (W3c).** ActorDefinition `dwFlags` bit `0x01000000` is set on all 24 actors of the prologue's layers that the game does not draw: trigger spheres and boxes (`Symbol_TriggerGizmo`), start locations, spawners (`Symbol_SpawnerGizmo`), location gizmos and invisible collision cubes. It is set on no visible actor there. Scene layouts no longer place a model for such actors; their markers stay.
- **Generated NPCs.** The village's people (`NPC_Frac_Prologue_Vani`, `…_Masha`, the vendors) have an invisible base appearance (`npcF_base_invisible`, `npcM_base_invisible`): a skeleton and no body. Their bodies are their NPC parts (`SwStorage.npc`, docs/07 A14). In play, each part wears the base's skeleton pose (`ambient.gd`).
- **Phases.** `arQuestPhases` holds phases; each has callback sets:
  - a set with `ptLink.dwDestinationPhaseUID` moves the quest on once each of its callbacks has had `nNeeded` matching events;
  - sets without a link are what the objective shows.
  - A callback is `tScriptMessageMap`: `eEventType` plus filters (a marker handle, a level area, a conversation, a script string, the player).
  - Event types seen: 52 reach a marker, 50 enter a level area, 32 interact, 11 a conversation ended, 36 a named script message, 74 (no filters), 84, 49, 2, 60, 75, 13.
- **The first quest's phases:**
  - 103: shown, "reach marker 111" (a `Trigger_Sphere_8m` by the village); moves on with "enter the level area" + the script message `VoiceDone`;
  - 130: shown, the door 48; moves on with "reach sphere 45";
  - 133: the conversation `Frac_Prologue_Monk01a` at Oswen's marker;
  - 145: `VaniReachedTheFireplace`;
  - 142: the conversation `Frac_Prologue_Village_08` at Vani.
- **Texts.** The quest's string list holds `Name`, `BreadcrumbHeader`, `Phase<uid>Description`, `Phase<uid>OutsideSubzoneHeader` and `Callback<uid>Header`; the objective is the phase's `Callback<uid>Header`.
- **Conversations (group 12).** A chain of `ConversationLineSetNode` (`dwNodeID`, `dwNextNodeID`, `snoSpeaker`, an optional `snonameAnim`) with `ConversationLineNode` children (`tDisplayTimes`). The texts are `Line<node>.<hash>`, with `.F` for the female hero's form and `.<Bar|Dru|Nec|Pal|Rog|…>.<M|F>` for the hero's own lines. The hero's speaker is named `Player`.

Ours (the game runs these on its servers):
- **The opening.** The hero walks without control from the start to the first phase's marker (`hero.controlled` false), then gets control.
- **Raising events.** Event 52 fires within 8 m of a `Trigger_Sphere_8m` and within 3 m of other markers. Event 50 fires for the quest's own level area as each phase starts. Event 74 fires as each phase starts. Each event 36 message is sent once the phase's walk target is reached, or 4 s after the phase starts when it has none.
- **Conversations.** A conversation starts when the hero comes within 4 m of its speaker's marker and plays as subtitles at 14 characters a second. The records' display times are not understood yet.
- `--auto` walks every phase's target, for checks.

Checked (`--auto --play-time=150`): the whole first quest runs in order, 103 → 130 → 133 (`Frac_Prologue_Monk01a`, 5 lines) → 145 → 142 (`Frac_Prologue_Village_08`, 3 lines) → done, its Polish texts on screen. Eight village NPCs are dressed from their parts. They stand indoors under roofs, so the camera above does not show them yet.

Not yet:
- roofs cut away over the hero (the conversations happen in a shed);
- per-place level areas;
- interactions (doors);
- what event 84 is (Vani's walk to the fireplace);
- the NPCs' own scripted moves (the in-game cutscenes: M18);
- voice;
- the conversation's speaker turning to the hero.

## M18. In-game cutscenes and their camera (plan S9 G7)

`viewer/igc_player.gd` plays an in-game cutscene (IGC) in the prologue. `viewer/prologue.tscn --igc=<id>` plays a chosen one before the quest. The first quest plays the game's opening by default; `--igc=0` plays none.

What the files give:
- **An IGC is an `EffectGroupDefinition` (group 14).** Its main group is `IGC_<code>_Main` or `Conv_<conversation>`. Each entry of `ptEffects[].tMsgTriggeredEvents.ptTriggerEvent[]` is a `TriggerEvent*` item that starts at `tConditions.tDelay`. `AddEffectGroup` starts a shot group (`IGC_<code>_<shot>`), whose own times are added to its start.
- **The opening.** `IGC_POP_Main` (1039727, 211.6 s, 40 shots) is the game's opening: a rider in the snow, and the narrator's lines from the conversation `QST_Frac_Pro_Taiga_Cine_POP` (990263): „Sanktuarium nie było przeznaczone ludzkości…”. It ends at the locator `pop_origin`, the first quest's start (−923.2, 71.2, 81.3).
- **Cutscenes with a conversation.** For example `Conv_QST_Frac_Pro_Taiga_Cine_CPD` (957326, 248.5 s) is the tavern scene. The quest `QST_Frac_Prologue_Taiga_02` (449858) waits for event 73 with `snoEffectGroup` 957326, the end of that cutscene. The conversation is named by the group (`Conv_` + its name) or by `snoConversation`.
- **Objects.** `AddObject` places `dwID` at `szSpawnLocatorName` with its own local transform. `eAddType` 1 is the player's hero and 3 is an actor already in the world, for example `NPC_Frac_Prologue_Vani`. With no `eAddType`, a new object is made from `snoname`. Later shots reuse the object numbers.
- **Scenery.** A shot also adds marker sets (group 24) as objects: `BG_POP_Mountains`, `POP_8510_Rocks`, `POP_8560_Cave`, the shots' lighting prefabs. Each is laid out with `marker_sets_layout` and its models are placed at the object's locator. The horse rides on that scenery, not on the stage world's own ground.
- **The shot's origin.** An object with no `szSpawnLocatorName` stands at its shot group's `szOriginLocatorName`.
- **The hero's cutscene clips.** The hero plays `AnimKey_IGC_<code><shot>` keys (group 29, e.g. `AnimKey_IGC_pop1010`). The hero's anim set does not map them; the clip is named for the class and sex: `IGC_POP_t3barbarianm_1010`, `IGC_POP_t3roguef_1010`, …. With it the hero sits on the horse.
- **Clips.** `ActorPlayAnimation` (`dwActorID`, `snonameAnim`, `eAnimLoopMode`, `flOverriddenBlendTime`, `flAnimSpeedScale`). The hero's clips are named `AnimKey_IGC_*` and resolved through the hero actor's animation map.
- **Locators.** A `sz*LocatorName` is a `gbid_hash` of the lowercased name, for example `pop_origin` = 1064635158 and `cpd_origin` = 1817322206.
  - They are markers with `eType` 10 and no actor. `dwHash` is the name hash and the position is in the scene's own space.
  - They are in the scenes' `(Cameras)` and `(IGC)` layers, for example `Sanctuary_Eastern_Continent_N11_E02 (Cameras)`.
  - Scene layouts now list them (`locators`: hash, layer, position, rotation; 09).
  - **The stage world.** The opening's shots 1010 to 5630 stand on locators `pop_origin_<shot>` that are only in the world `IGC_POP_Temp` (741094, 16 scenes; for example `pop_origin_1010` at (50, 50, 0) in `IGC_POP_Temp_S01_E01 (Game)`). That world is the opening's stage: mountains (`BG_POP_Mountains`), sky planes and snow. The prologue loads it in a second, hidden scene viewer, the world `IGC_<code>_Temp` of an `IGC_<code>_Main`. Objects whose locator is there are placed there, the hero included, and while the camera is on the stage, the stage is shown instead of the game's world. Only the last shots (7010 onwards) stand on `pop_origin` in the game's world.
- **The camera.**
  - `AddObject camera_rig` (actor 214045, appearance 214044) is a model with one bone and no mesh. `ActorPlayAnimation IGC_<code>_camera_<shot>` moves that bone at 30 fps.
  - `AttachCamera` (`dwObjectID`, hardpoint 775886752 on bone 0, `fUseAnimationFieldOfView`) puts the camera on it.
  - We measured the hardpoint's axes: the camera looks along its **+X**, with its +Z up. In the first CPD shot, +X points from the camera to `cpd_origin`, where the people stand.
  - `CameraChangeFieldOfView` gives `aBeginFOV`/`aEndFOV` in radians, for example 0.314 (18°).
- **Between shots.** The game cuts: each shot has one camera and lasts until the next one starts. At 201.7 s `PlayMovie` plays `RTC_POP_insert` (group 102, 1246701): a Bink 2 video in `base/child/1246701-0` (11 G102). We cannot play it yet.
- **Fades.** `ScreenFade` (`tDuration`, `rgbaFadeColor`): with `dwTriggerFlags` 32 it fades to the colour, otherwise it fades back from it.
- `CameraTransitionToObserver`: the film's camera goes over into the play camera (docs/14 E10).
- **Values of materials by keys.** `ObjectKeyFrame` moves an object by keys (`_key_pose`), and by `EffectGroupMaterialValueKeyData` its materials' values: 739 in 338 effect groups, 177 of them films and talks. `snoMaterialValue` names the value, `snoMaterialFilter` the one material it is for (none in 686), `arKeyItems` the times and `flValue`, or `rgbaColor` where `eEffectGroupKeyDataType` is 2. HYPOTHESIS: the last key holds until the object goes. Drawn are those a marker may lay as well (docs/09 W3x): the glows, "color", "Color Global Tint", "Alpha Brightness Global", the ghosts' shifts. Not: "Alpha Dissolve" (55), "Bloodiness ..." (77), `IGC_...` and "Highlight ...": what they do is in compiled shaders. Effect groups outside films do not play them yet. `LaidValues.keys_of`, `play_keys`.
- **Not yet read:** `ObjectFollowSpline`, `Fade` (one added object: `dwObjectID` is the `dwID` of a `TriggerEventAddObject` in the same shot group, in all 27 `TriggerEventFade` events of the 640 shot groups read, for example 684558), `SetIGCMusic`, `IGCLightMode`, `PlayMovie`, `ShowCaptionUI`, `ObjectLookAt`.

Ours:
- **Hidden parts.** HYPOTHESIS: the game hides the parts of buildings in a shot's way by fade group. What the records hold: a shot group's `TriggerEventFadeGroup` names an `nFadeGroup` (620 events in the 640 shot groups read), and a prop's `tPrefabData` holds `eFadeMethod` and `nFadeGroup` (in `Frac_Buildings_Nevesk_Chapel_01`, 691392: method 4 and group 10 on 26 markers; also `Scos_Buildings_Tavern_01`, 623095). We read method 4 as "fades with its group"; the inn's walls and roof are group 10, 32 props. A layer's placed instance (`InstanceGroupInstance`) names the marker it was made from: `snoDebugMarkerSet` and `nDebugMarkerIndex`. `load_layout` reads that marker's `tPrefabData`, and layouts give `instance_fades` (and `instance_hides`, its `tIGCHideSettings.nHideGroup`).

  The scene viewer keeps the placed props by group (`fade_nodes`). The cutscene player runs `TriggerEventFadeGroup {nFadeGroup, eBehavior}`: 0 hides the group, 1 shows it. Both take effect at once, which is our choice. Everything shows again at the end. In the tavern scene, group 10 goes out at 0.1 s, and groups 19 and 3443 have no props in the loaded layers.

  The snow lying on the inn's roof is in no group, and the camera looked through it. So our own cut stays as well: the world's meshes that start more than 2.2 m above the cutscene's origin, within 14 m of it, are hidden while it plays. What hides such pieces in the game is OPEN.
- **Cards.** `igc_snow_planeDrift_*` are drawn see-through (alpha 0.15) and `IGC_POP_Sky_Plain` is left out until their materials are read: drawn opaque, they hid the shot.
- **Order.** Events are played in frames of 1/30 s, objects first, so that a clip or the camera finds the object added in the same frame.
- **Lines.** A line is shown for `tDuration`, at least 1.5 s. A speaker without a name takes the last part of the conversation node's name.
- **After the cutscene.** The hero's place and control are restored, and the quest starts.

Checked:
- **CPD (`--igc=957326`).** 263 events, 35 actors, 34 clips.
  - The camera rides the rig's clip.
  - At 14 s the picture shows the hero and Vani in the inn, from above, with the roof hidden.
  - The Polish lines show, with Vani named.
- **POP (`--igc=1039727`).** 887 events, 38 actors, 50 clips.
  - The narrator's lines show in Polish.
  - The camera changes with each shot.

**A film while it is read.** A film (group 102) is read by threads of its own (`viewer/movie.gd` `Maker`) and shown from the file being written, once 2 s of it stand and the reading runs 1.3 times as fast as the playing (OURS). The film of 8 minutes 821947 begins after 0.8 s; it stood 531 s before. What is written whole is kept for the next time. Its sound and subtitles: docs/16_small_groups.md SG2.

**Particles that change the picture.** A material whose `snoShaderMap` is `vfx_particle_post_distortion` or `vfx_particle_post_motionBlur_uvDist` holds no picture: slots 105 and 106 bend what stands behind, 12 or 108 is the mask. Such particles are not drawn; the bending is still to be made. The shut ways of 593914's nightmare (`QST_Hell_Sightless_Nightmare_Blocker`, 742867) are made of them, with a wall's sweeping mesh, stone chips and a light.

Not yet:
- the stage's sky planes and snow drift planes are drawn white or grey: their materials are not read;
- the hero riding the horse (`ObjectFollowSpline`, the horse's clips with the hero on it);
- sky planes, snow particles, music and voice;
- the game's own fade groups;
- what starts the opening in the game;
- the field of view from the camera clip.

**M18a. A shot's weather.** A weather change (`WeatherDefinition`, group 47) gives the fog: `pathFogColor`, `pathFogStart` (m), `pathFogExponent` (density per m), `pathFogMaxOpacity` and `pathHeightFogStart` (m). In `IGC_POP_Weather_1010` (1197720) these are (156, 186, 202), 40, 0.004, 1 and 0. HYPOTHESIS: the game's fog thins with height (the record's only sign of it is `pathHeightFogStart`), so valleys are misty and peaks stay clear. Godot's own fog cannot do that, so the player draws it in a full-frame pass from the depth buffer (`viewer/height_fog.gdshader`). The fog builds up as exp(−d · exponent) from the start distance, times the mean of exp(−h / 100 m) along the ray, where h is the height above the height-fog start. The 100 m falloff is ours: the weather has no such value.

**M18b. Vertex animation textures.** The opening's torch fires (`IGC_POP5510_torchFire_optimized_mesh` and its kin in shots 4030 to 6570) are meshes animated by textures (VAT), not particles. The player recognises them by their material: a lookup in slot 97, positions in slot 149, the value `Vert Anim VAT Use Auto Playback`. It draws them with `viewer/vfx_vat.gdshader`. What the data showed (1272004, 1272005, mesh 1271993):
- each vertex's UV is the centre of its texel in the lookup (2048 × 702);
- one frame takes ceil(vertices / 2048) rows, here 3, so the lookup holds 234 frames;
- a lookup texel gives the data texel: u = (R · 256 + G) / 65535, v = (B · 256 + A) / 65535;
- the position texel (RGBA16F, 1024 × 224) is the vertex in model space, in centimetres; the colour texel (slot 17) is HDR orange;
- the mesh's last two triangles (UV (0, 1), at its box's corners) are not in the lookup; they are collapsed.

Ours: 30 frames a second, additive blending, brightness = emissive multiplier × 0.001.

**M18c. Rigid pieces moved by textures.** 628 materials play or stand for a motion kept in textures, of 304 appearances. Those of the shaders named `..vat_rigid_body_dynamic..` (the plain one, 1076290, is used by 143 materials of 85 appearances) move whole pieces: the stone gates of the dungeons, floors and props that break. `core/src/game/vat.cpp` reads them. What the data showed on ProtoDun_South_Blocker_Dyn (1247414) and 17 other models:
- slot 149 holds the positions, slot 150 the turns, both RGBA16F with a column for each piece and a row for each frame (137 × 240);
- the second UV of a vertex is the texel of its piece in the first row; six vertices at the box's corners have none and are left out;
- a position is where the piece's middle stands, in centimetres, as (y, x, z) of the model. The third and fourth UV give its middle in the mesh as it is, in metres; the first row is nearly always the same point. Where they differ (1077644 by its UVs, 2448519 by its first row) the one nearer to the middle of the piece's points is taken;
- a turn is three parts of a quaternion; the alpha of the position (0, 0.25, 0.5, 0.75) says which part is left out: w, x, z, y. As x and y change places, the turn goes the other way round. The leaves of 1247414 then turn by 102 and 109 degrees about hinges that stay within 15 mm;
- the looks Closed, Opening and Open of a stone gate share their surface textures and differ in `Start Frame` (0, 0 and 1000, past the end: the last row) and `Use Auto Playback`. The effect group of the clip `AnimKey_Opening` changes the look to Opening, that of `AnimKey_Open` to Open.

Each piece becomes a bone of the model and its motion a track of the opening (or death) clip, so the gate ends as its look Open shows it. HYPOTHESIS: 30 rows a second at `Playback Speed` 1; the clips have 30 frames a second and one key more than the textures have rows (241 and 240). Ours: between two rows the motion is even, and one may pass once no piece goes faster than 0.5 m/s (`world.vat_still`). The shaders named `..vat_soft_body_deformation..` (43 appearances) move single vertices: M18d.

**M18d. Soft bodies moved by textures.** Read on 1086083, 2164553, 1929297 and the textures of 23 materials:
- slot 149 holds how far each vertex has gone from its place in the mesh, in centimetres, as (y, x, z) of the model; the first frame is zero. With it the vines of 2164553 keep the lengths of their edges within 1 to 2 %;
- the second UV of a vertex is its texel in the first frame; a frame takes as many whole rows as its vertices need (1024 a row, or fewer in a narrower texture). The run of zeros at the texture's start ends where the vertices end, so its length, rounded up to rows, is a frame: 5 rows and 12 frames for 1086093, 18 and 31 for 1931430, 16 and 181 for 1739108. 1334130 (a blood splash) does not fit this;
- slot 150 holds a whole quaternion: it turns (0, 0, 1) into the normal and (1, 0, 0) into the tangent, both as (y, x, z) of the model;
- what a material does not say has the shader's default: speed 1, plays by itself, no loop, from frame 0 to the end.

Each frame becomes a shape (glTF morph target) of the meshes and the motion the shapes' weights in the opening or death clip. Ours: a frame whose vertices are all within 1 cm, or a twentieth of the way gone, of the even motion between its neighbours is left out; between two frames the motion is even, whatever `Use Interframe Interpolation` says.

Who wears them: the sac of Kor Dragan 688557 (its model is Vampire_Blocker_Dyn 1086083; it has a life, and bursts as it dies), walls of vines that are struck down, a bat, a blood splash. The vines that fall off the walls are actors of their own (`.._Attach`), whose only look plays from the start: "What a death puts out" below. The look a vine wall's death names (99) has nothing to draw, so the wall is gone and they are seen in its place.

## M19. Which actors show: visibility conditions (plan S9 G8)

A marker can name a condition in `ptBase[].ptServerData[].snoPhasingVisibilityCondition` (a ConditionDefinition). The actor shows only while the condition holds. A condition's `ptRootCondition` is a tree:

- `AnyLogicSubcondition` (or), `AllLogicSubcondition` (and), `NotLogicSubcondition`, each with `bNegate`;
- leaves `QuestSubcondition {snoQuest, eState, nStepUID, eStepComparison}`;
- leaves `QuestCallbackSubcondition {snoQuest, nStepUID, nCallbackUID, eComp, nCount}` (293): how many events the callback `nCallbackUID` (`QuestCallback.dwUID`) of a step has had. `eComp` compares as `eComparisonOp` elsewhere: 0 equal, 1 not equal, 2 less, 3 greater, 4 at most, 5 at least. `QST_Frac_KorValar_Vigo_Start` 981908 hides one Vigo and `..._Vigo_Pyre_End` 1439847 shows another by the pyre once the talk with him has begun (callback 211, event 10, step 172). HYPOTHESIS: it holds in its own step alone; the conditions name the other steps beside it one by one, also where the count asked for is 0 or below 3. `CampaignCallbackSubcondition` has the same eight fields and is read alike (HYPOTHESIS): with it the way into the vision of Lycander (2402788, quest 2401841) stands while the quest is under way.

The other leaves (season, events over the world, coop and so on): `11_conditions.md`.

HYPOTHESIS: `eState` 1 is not started, 2 is in progress, at step `nStepUID` (-1 for any step), and 3 is completed. No field says so; the reading rests on counts over the 8,315 `QuestSubcondition` nodes of all 7,476 ConditionDefinition records (group 51):

- states 1, 2 and 3 occur 433, 6,377 and 1,505 times, and 0 never does;
- state 2 names a step in 5,652 of its 6,377 nodes, state 3 in 360 of 1,505, state 1 in 129 of 433;
- of the conditions that are one un-negated quest leaf, those named "complete", "finished" or "done" use state 3 in 90 of 95, those named "active" or "in progress" use state 2 in 47 of 52, those named "available" use state 1 in 18 of 30.

HYPOTHESIS: with state 3 the step means nothing, it is left over from the editor. In 260 of 358 nodes no phase of that number ends the quest, and `QST_Scos_ASoddenPact_DruidSite` asks for step 53 of three quests at once. Not explained: what a step means with state 1. `eStepComparison` is 0 (7,987 times): the step is that one; or 1 (328 times): it is another one. `QST_Scos_TendingNature_FollowerPhase` asks for steps 3, 8, 14, 51 and 60 at once, each with 1, which only "another than" can meet; the chapel's door (`Frac_Prologue_ChapelDoor`) stands in every step of quest 652901 but 77.

`condition_holds` (core `game/condition.h`) decides a tree from quest progress (quest -> state, step). Leaves of any other type count as false and are counted as unknown.

`SwStorage.set_quest_progress({quest: [state, step]})` makes layouts leave out the actors whose condition does not hold. An empty dictionary turns this off, which is what the viewers use. The prologue sets its quest in progress at its first phase.

The prologue's layers name 11 such conditions:

- Lorath at the gates, at the cross and in the house (`QST_Frac_Prologue_Ridge_02` at steps 20, 39, 170 or 174);
- the monk after the barn;
- the tower gate and portal;
- herb and ore nodes for later tutorials;
- penitent knights (`Campaign_Hell_NotComplete`, which holds: `QST_Hell_Lilith_01` not completed).

At the game's start, the 3 Loraths, the monk and the tower gate are gone.

`QST_Frac_Prologue_VaniCorpse` (1230326) has no condition. What keeps it out of view is its appearance: the actor's `snoAppearance` is `npcF_base_invisible` (471726), a blockout stand-in (its material is `Character_Blockout_Example_DUPLICATETHIS`, 425467). HYPOTHESIS: quest 449860 swaps in the corpse later (in the record, its third phase only names the actor as the target of an interaction, callback 122). Actors with an `*_invisible` appearance are not placed (W3d). **W3v.** But one whose `ptNPCData.tGeneratedLooks` gives it a person's parts is that person lying there (47 of the 206 corpses on such a base; the one with the key of quest 2401326, 2554833): it is placed where its marker or its actor has a visibility condition. HYPOTHESIS: one without, like Vani's, waits for a script. An actor's own `ptServerData` condition counts when its marker names none.

**Wargs.** The 30 `wildlife_warg_frac_prologue` markers in `Frac_Prologue_Base_Markers` have no condition: monsters by the road (team 19), there from the start. We place 28 of them in the walk's area. In the game they would attack. We have no fighting yet, so they stand or wander.

Several opening shots (7xxx) are set in the world at `pop_origin`, by that road, so the wargs stood in every one of them. Now the world's actors are hidden while a cutscene plays, except those the cutscene takes itself (eAddType 3); they show again when it ends. The opening's only wolf-like creature is its own `IGC_POP_HeraldOfHatred` (object 8018, clip `IGC_POP_t3wolf_6550`, shot 6550 only).

**Walk or run.** Nothing in the data forces walking at the start. The reverse links of all records that can be read (`swprobe refs`, 869,460 records scanned) say: no record points to `Player_Force_Walk` (652677), and only that power points to `Player_Walk` (139109). The player runs: `PlayerClassDefinition.flAttributesRunSpeed` is 4.5 m/s, and walking is 1.2 m/s.

**Phases and the chain (G9).** Conditions are decided again at each quest phase (`SwStorage.condition_holds`, `scenes.gd show_conditions()`). Actors and props whose condition fails are placed hidden rather than left out, so that a later phase can show them. Hidden actors do not wander and do not block the hero. A cutscene hides only the world actors that were visible, and shows only those again.

The prologue runs the chain `Frac_Prologue_Taiga` (QuestChainDefinition 449532, `arSteps`):

449536 → 449539 → 449858 → 449860 → 652901 (`_03b`) → 449862 (`Ridge_01`) → 669615 (`Ridge_02`).

A finished quest counts as completed (state 3) in the conditions.

When the next quest's objective and the hero lie inside the loaded world, and the quest names no new layer, it goes on there. Otherwise the world is loaded again round the new quest's start; that is our simplification, since the game streams its world. A cutscene plays only once.

**Teams (`eDefaultTeam`).** 19 is the monsters': all 135 foes taken at random have it, five of them with `fIsNPC`. Townsfolk and town horses have 0; dogs, cows, chickens, mounts and companions 1; a few allies 2. A foe is an actor of team 19.

**The side a marker gives (`MarkerActorData.ptMonsterActorData[0].eTeamIndex`).** It goes before the kind's own: 19 the hero's foes, 0 and 1 nobody's, 2 those at his side. In 360 marker sets with 452 such rows (kind's team / marker's): 19/19 177, 0/0 171, 0/1 42, 2/1 19, 2/2 12, 19/1 12, 2/0 9, 0/19 3, 19/2 3, 19/0 1. The knights of the escort through Caldeum (610819, 610820 in 764964) are foes by their kind and have 2. Read into `SceneMarker.team` and `SceneInstance.team`; the layout's `instance_teams` names those that are not 19; `ambient.gd` keeps it as `team` with `peace` (rule `fight.marker_sides`). One whose marker says he is no foe becomes one when a phase waits for his fall and that leads on (OURS, `quest_runner.gd _turns_on_him`).

**A foe's role.** `MonsterFamilyDefinition.arArchetypes[].unk_301c43c`, read over all 149 families by the archetypes' names (HYPOTHESIS): 64 those that come in swarms (mini, grunt, lunatic, bats, flies), 1 the big ones (brute, champion, miniboss), 4 those who strike from afar, 32 those who strike near, 128 the harmless.

**Closed doors in a fight.** A monster neither notices nor strikes the hero through a closed door (`combat.gd barred`; rule `fight.doors_every`). HYPOTHESIS for the game; without it the ghosts behind a quest's door shot the hero, who could not reach them. Walls are not looked at yet. So does a wall: solid in the walk grid from 1 to 2.5 m over the line between the two (`_walled`, rule `fight.walls`), for the hero's blows too; he goes round to the foe. `PowerDefinition.eLOSCheck` is the records' word on it and does not tell the powers apart (of 451 looked at -1 on 109, most of them the classes' own, 0 on 341, the monsters' blows among them, 1 on `drowned_seahag_attk_melee_right`), so the rule is OURS. On the ground of the penitents' camp a wall is seen in 2 of 678 pairs of places 2 to 14 m apart with a straight way between them, in 405 of 746 without one.

**A monster's own life and blow.** `ptMonsterData.flHPScalarOverride` and `.flDamageScalarOverride` hold 4.75 and 1.33 in every record nobody filled in (a warg, a villager, but also Andariel and Duriel), and other numbers on some two hundred bosses, minibosses and named elites: 30 on most minibosses, Lilith's second turn 60, Malnok 7.5, the prologue's great demon 35 with half a blow. HYPOTHESIS: they are times a plain monster's life and blow at that level, and are applied so (`fight.own_shares`). OURS: a boss without a number of his own (`eOverriddenMonsterRarity` 4) has 30 lives (`fight.boss_life`), a unique elite (2) 4.75 (`fight.elite_life`). Before this Andariel fell to six blows.

**Ranks.** `LevelScaling.tEntries[].flMonsterRarityHPScalar[8]`, by rank, is how many plain monsters' lives one has: ranks 1, 2 and 5 five at level 1, 14 from level 15 on; 6 and 7 three, then 6.7; 3 one at every level; 0 and 4 (the boss) hold 0, no number. `flMonsterRarityDamageScalar` holds 1 for rank 3 and 0 for the rest: not used. A monster's rank is its spawner's `SpawnerGizmoInstanceData.eSpawnMonsterRarity` (54 of 407 spawners looked at name one: 1 on 23, 5 on 20, 6 on 9, 2 on 2), else `ptMonsterData.eOverriddenMonsterRarity`; a life of the record's own goes before the table (`fight.rank_life`; without it a unique elite has `fight.elite_life`). What the numbers mean is told by the conditions of group 51 (`MonsterExtRaritySubcondition.eRarity`): 0 plain, 1 elite, 2 unique elite, 4 boss, 5 super elite, 6 champion, 7 minion; `Monster_is_Champion_or_Elite` 2569279 says which of them are "an elite" for lines and powers (`viewer/ranks.gd`). No record names 3. Up to January 2027 the code took 1 for a champion and 5 for a world boss, and gave the aura, the experience, the traits, the drop and the lines "to Elites" to the wrong ones.

**An elite's 14 lives are the game's.** An elite `drowned_melee` (197194) of level 70 has 290,131: the level's 50 x 414.47 of a plain one, 20,724, times 14 (`flMonsterRarityHPScalar[1]`, 5 at level 1, 12.47 at 10). No other record has another number for it: his `flHPScalarOverride` is the untouched 4.75, his archetype (`MonsterTags`, family) holds no life, the affix 1094179 speaks of champions alone and holds no number. On top of it comes the difficulty's own (`DifficultyTiers` `flMonsterHPScalar`, `flMonsterDamageScalar`: 1 and 1 at the first tier, 5 and 2 at the fifth, 18.56 and 5.75 at the eleventh), now applied by `fight.difficulty_tier`. A fight of minutes is the hero's: blows of some 3,500 at level 70 make 80 of them. Not understood and not applied: `flMonsterHPConvertedToDamageReduction` (0.8 up to level 70, 0.96 to 2.25 above). `fSpawnedMonstersGiveLoot` 0 (45 of 407) and `fSpawnedMonstersGiveXP` 0 (39): those it puts out leave nothing, give no experience (`fight.spawner_says`). Not read yet: `snoTreasureClassOverride`, `arMonsterTagOverride`, `eFacingType`, `hFlavorTextOverride`, `snoEffectGroupSummoned`.

**Traits of champions and elites** (`viewer/monster_traits.gd`, rules `fight.trait*`, `hud.traits*`; check `viewer/checks/check_traits.tscn`). A trait is a `MonsterAffixDefinition` (group 107, 145 of them).

| What | Where from |
|---|---|
| name | the string list `MonsterAffix_<record's name>`, "Name"; there are no descriptions |
| picture, whether shown | `hIcon`, `bShown` |
| what it does | `snoSpawnPower`, the power its bearer has from the start; by `base/DependencyTable.dat` that power -> AI states (group 4) -> the powers it casts: `MonsterAffix_Frozen` 179737 -> 179740 -> `MonsterAffix_Frozen_Cast` 179745. `snoOnDeathPower` is empty in all |
| not given now | `snoDisabledCondition`: its `BuffSubcondition`s on the hero, each a power of a season |
| the fixed ones of a monster | `ptMonsterData[0].tFixedAffixData[4]` {`snoAffix`, `nMinLevelReq`}: 694 monsters, one to four each; forbidden: `snoDisallowedAffixes`; by a tag: `arForcedMonsterTags` with `arForcedAffixes`, `arDisallowedAffixes` of GameBalance `MonsterTags` (entries with a condition are left out) |
| the fixed ones of a spawner | `SpawnerGizmoData.snoSpawnFixedAffix[4]`, `nSpawnAdditionalAffixCount`, `arDisallowedAffixes`; none of the spawner actors looked at fills them, a marker may |
| the most of a category | GameBalance `MonsterAffixCategories`, `arAllowedCount[16]` for champion, elite, super elite |
| the clip of a cast | `AnimKey_MonsterAffix_Cast` in the monster's anim sets (60 of 61 looked at) |

**HYPOTHESIS:**

- *Drawn at random:* one that is shown, has `unk_84d27a` 0 and a part of an elite's name for it alone (GameBalance `MonsterNames`, `bSingleAffixElitePrefix`). With our leaving out by name (`_DEPRECATED`, `Test_`, `S0x_`, `X1_`, `FYM_`, `proto`) 49 stay.
- *How many:* three numbers without a name in GameBalance `DifficultyTiers` grow with the tier: `unk_44d698c` 2 to 4 (elite), `unk_5438619` 1 to 3 (champion), `unk_d0623fd` 1 to 4 (super elite). The fixed ones count among them. The tier is our `fight.difficulty_tier` 1: a champion has one, an elite two.
- *The 16 places* of `arAllowedCount` are `nMonsterIntensityLevel` of the tier, 0 to 9.
- *The category:* **no record says which one a trait is of**; the powers' `arSkillTags` are empty. Read off what the powers do: holds the hero, CrowdControl; hurts him or calls, Offensive; spares its bearer, Defensive; else Passive.
- *How wide:* a formula that is another's square ("SF_4 * SF_4") is a distance the script compares; the least of them is the width (3.5 m the Teleporter's, 6 the Terrifying's, 2 the Explosive's).
- *How it acts*, as the scripts are not read: a cast with a missile is a shot; a cast without one a place under the hero that warns and then strikes; the bearer's own power a burst or an aura round it. What the bare numbers mean comes from the name: resist (0.2 or 0.25 less of its kind), fleet (0.25 quicker), commanding (no control holds it), suppressor (blows from afar do nothing), summoner (those of the monster's own `arSummonActors`, else three of its kind), splitter (two of its kind as it falls), avenger and soul eater (stronger with each death near it, to `tMaxStackCount`).

**Not in the files, OURS:** when a trait is used (every `tCooldownTime` is 0), how long a place warns, widths where no formula tells; that those of one kind and rank from one spawner share theirs; how far the suppressor's shelter reaches and how near a death must be.

**What is put down.** By `base/DependencyTable.dat` a cast names an actor with monster's data and no missile's: it is put down with its model, clips and the effects its record gives it at message 1000.

| Trait | From the records | HYPOTHESIS | OURS |
|---|---|---|---|
| Waller | the wall 716038, its box 0.25 x 2.55 half, `eNavBehavior` 1: it shuts the hero's way | stands for the 5 s of the cast's finite buff | three, as sides of a square round the hero (`fight.trait_walls`); foes go round them by the corners (`viewer/box_way.gd`) and do not strike through them, followers still pass |
| Earthquake | the orb 2445778, its effects, the share 0.25 of the power its AI leads to | 6 m wide | stands 6 s (`fight.trait_stands`), strikes every 2 s (`fight.trait_stand_every`) |
| Lightning totem | 751658, its model and effects, the share 0.06 | 9 s by the buff, 8 m wide | every 2 s |
| Hellfire orb | 808949, 5 s, the share 0.3 | strikes once at its end, as its effect is called an explosion | |
| Tempest | the numbers 15, 1.7 and 0.35 of the power | pulls the hero from within 15 m to 1.7 m in 0.35 s | the warning before it |
| Shielded | 2, 4, 1, 1.6, 15, 20; the effect "InvulFX" | 4 s without harm for it and its side within 15 m | every 8 s after (`fight.trait_every`) |
| Life Link | 0.1, 20, 10 | its side within 20 m shares the damage in equal parts | |
| Restorative Fountain | 7, 4, 0.1 | heals a tenth of the life every 4 s within 7 m | |
| Shield Breaker | nothing but a buff without numbers | | its blows count twice against the hero's barriers (`fight.trait_breaks`) |

**The name and picture alone** (11 of the 49, by the record's name): Shadow_Enchanted, Tether, DarkShroud, Debilitate, Berserker, Veiled, CracklingSoul, Unique, Legendary, Gilded, SapperV2. Their power holds no number that says what it does.

**Ropes between bodies** (`monster_traits.gd` `_tie`, `_chains`). A trait's power depends on an effect group whose events add a rope (14 E4): Life Link 582031, Shielded 1573356, FireChains 2476140. They are drawn from a link's bearer to those who share, from a shielded one's to those it covers while it does, and between those who bear chains; two who both have the trait are tied once. They hold at the hardpoints the event names; without one in the model, `fight.rope_height` 1 m up (OURS). HYPOTHESIS: of the chains' bare formulas (0.3, 0.3, 3, 0.25, 0.35, 0.1, 25, 20, 15) the 15 is how near two must be for a chain to begin, the 25 how far it holds, the 0.3 s how often it strikes who stands in it, with the payload's 0.1. OURS: a chain is `fight.chain_wide` 0.5 m wide to either side.

**Tags** (`monster_traits.gd` `tagged`, rule `fight.tag_bonuses`). `arForcedMonsterTags` names GameBalance `MonsterTags` entries by the hash of their name (823 actors). Beside the traits they force or forbid, `flHealthBonus` and `flDamageBonus` count: HYPOTHESIS, added as shares (10: eleven times the life). Entries with `snoCondition` (world tiers, seasons) are left out; few of the rest carry a bonus (`EGB_FrostMegaDemon_Summon2` 20, `S02_BloodSeeker_Council_Ambush` 10 and 0.5).

**Numbers of the fight in GlobalData** (1360; check `viewer/checks/check_fight_globals.tscn`). What steers a rule:

| Field | Value | What it does here |
|---|---|---|
| `flTargetAbandonTime`, `flBossTargetAbandonTime` | 5, 10 s | a foe whose target is out of its notice, or behind what no way leads round, gives up after so long without coming nearer or being struck (`combat.gd _abandons`, rule `fight.gives_up`). HYPOTHESIS: what the time counts. OURS: half a metre nearer starts it anew. Not in a placed fight, nor one that was called |
| `flRetreatRadius`, `flDungeonRetreatRadiusOverride`, `flWorldBossRetreatRadiusOverride` | 75, 90, 40 m | how far from its place it follows (`_leash`). Up to now only the first reader of the globals had them; the play's own fell back on 30 m |
| `flRetreatSpeed`, `flRetreatTeleportTime` | 7 m/s, 8 s | as before |
| `flCombatRadius`, `flOutOfCombatTransitionTime` | 8 m, 4 s | the hero is in a fight while a foe is after him so near, and so long after that or the last blow (`fighting`: rune words). Who goes with him returns to his place after the same 4 s. HYPOTHESIS |
| `tSlowAmountSettings` | 0.3, 0.5, 0.7 | the share of a slow whose buff has `bUseGlobalSlowAmount`, by `eGlobalSlowAmountType` 0, 1, 2 (HYPOTHESIS: in that order). 29 of 137 slowing buffs looked at; their own `tSlowAmount` is 0, and they did nothing before |
| `snoLocalPlayerHitEffect` | 366166 | seen and heard on the hero at every blow he takes |
| `flChampionMonsterXPScalar`, `flEliteMonsterXPScalar`, `flSuperEliteMonsterXPScalar`, `flMinionMonsterXPScalar` | 3, 6, 5, 2 | for ranks 6, 1, 5 and 7: times a plain one's experience (`stats.gd kill_xp`, rule `fight.rank_xp`) |

What does not, and why:

| Field | Value | Why not |
|---|---|---|
| `flMountedTargetAbandonTime` | 2 s | nobody rides in the play; the stable of the DevTools alone has mounts |
| `flMountFearDecayRate`, `flMountFearMaxRadius`, `flMountKnockbackDistance`, `flMountKnockbackDuration` | 0.12, 7 m, 2.5 m, 0.5 s | the same |
| `flCampRetreatRadiusOverride` | 100 m | no record read says that a place is a camp: the level areas' `dwFlags` have no bit the strongholds alone have (0, 16, 2052, 8592 among them), their names differ ("Frac_Camp_03", "Scos_TurDulra", "Hawe_Camp_SnakeCultists"). To be told by name would be a guess for each |
| `flEventRetreatRadiusDistance` | 10 m | the name says a distance and not an override; from what it is counted is not told, and events have no edge in our scenes |
| `tProjectileAssistanceData` | 0.1, 2.5, 0.6, 18, 2.5, 0.52 | it bends the flight of the player's own missiles towards a foe. Ours do not fly freely: the hero's blow is given to the foe he aims at, and the missile goes straight to it |
| `flMaxPlayerInteractDistance`, `flPlayerInteractAngle`, `flGizmoMinOperationRadius`, `flGizmoMaxHeightOperationDistance`, `flNPCInteractDistance`, `flNPCInteractHeight` | 8 m, 2.09, 1, 4, 2, 5 m | dealings with things and people, not the fight's: `17_globals.md` G2 and G3 |
| `nCorpseResurrectionMaxCharges`, `nCorpseResurrectionChargeRegenTime`, `gbidDefaultActorResurrectData` | 3, 120 s | other players raise a fallen one ("You can revive other Players by clicking on their fallen spirits"); there are none |
| `flGoldLossPercent` | 0.5 | no text of the game tells of gold lost; at death it speaks of durability alone. Half of his gold on a name is not taken |
| `flShapeshiftFormScaleBonus` | 0, 0.1, 0.1 | how much larger the druid stands in his form (`hero_form.gd`) |
| `flMonsterCritDamageScalar` | 0.5 | USED as the size of a foe's critical blow (`stats.gd foe_crit`); no record of a monster, a power, an affix or a difficulty and no text of the game tells the chance, so it is ours: rule `fight.foe_crit`, 0 until somebody sets it |
| `flFlatDamageOnHitChance`, `flProcHitpointsOnHitChance`, `flProcResourceOnHitChance`, `flProcResourcePetOnHitChance`, `flProcHealAbsorbOnHitChance`, `flHitpointsOnHitCooldown`, `flHealAbsorbDuration` | | which affixes they belong to is not told |
| `flWorldBossXPScalar`, `flDungeonBossXPScalar` | 1, 1 | they change nothing |
| `*MonsterPerPlayerScaling` | | for several players |

**Fields of monsters and spawners.** `ptMonsterData[0].bDoesRetreat` (1 on 140, 0 on 75 of 215 looked at: bosses, minibosses, traps, structures). HYPOTHESIS: 0 never lets go for the distance (rule `fight.some_never_retreat`); all four world bosses have 0, so their 40 m only waits for one that has 1. `bForceLootDropOnDeath` (23 actors, the treasure goblins among them): a thing falls for certain. Of a spawner, or of the marker in its place:

| Field | On how many of 2573 | What it does here (HYPOTHESIS) |
|---|---:|---|
| `arMonsterTagOverride` | 92 | these tags in place of those the monster's own record forces; its second field (`unk_209e228`, 0 or 1) is not understood |
| `snoEffectGroupSummoned`, `snoSpawnEffectGroup` | 146, 57 | seen on each one as it comes out. OURS: for `fight.summoned_seen` 3 s |
| `snoTreasureClassOverride` | none of the actors; 13 markers of a part looked at | the class is the server's; that one is named means they leave things even if their own record names none |
| `snoSpawnEffectGroupActorToActor` | 16 | not played: portals of dungeon affixes and war plans, between a spawner without a body and the one who comes |
| `flSpawnerPlayerRange` | 2 | not used: 2 m beside a trigger of its own |

`ptMonsterData[0].snoTreasureClassSummoned` is empty in all 62,623 actors.

**Heavy blows from afar.** A power's `tHitpointScalar` is written per monster (the ghost's blow 0.03, its circle 0.13, the skeleton boss's bone wall 0.2), so the "big" role no longer adds to the blow (`fight.big_blow` 1). OURS: a blow of 0.1 and more with a reach of 3 m and more falls where the hero stood when it began; 3 m from there it misses (`fight.area_from`, `fight.area_radius`). The powers' own shapes (the script graph) are not read.

**How they move and what they do between blows:** 11_behaviours.md (`viewer/monster_ways.gd`).

**What monsters cast.** `viewer/monster_casts.gd`, read by `combat.gd monster()` ("casts", "summons"). Of 3653 actors of the foes' team 2812 have a blow; 688 of these also do something else (`viewer/checks/census_casts.gd`; one foe may be in several rows):

| Cast | Foes | Powers | What the records give | What they do not |
|---|---|---|---|---|
| shield | 84 | 10 | `arBuffs[].bHasDamageShield`, `tDamageShield.tHitpointScalar` (1 the knight's), `tDuration`, `bInfinite` | what the share is of (HYPOTHESIS: the bearer's whole life); no time for the next: OURS, `fight.cast_every` from when this one is broken or over |
| heal | 81 | 3 | the payload without a kind of damage (`knight_caster_heal` 0.17), HYPOTHESIS: of the healer's own whole life, as the shares of blows and shields are the caster's; `tHeal` is used by one power only | `vampire_caster_healing` has no amount (OURS 0.2) |
| buff | 150 | 17 | how long it lasts | what it gives (OURS: 1.25 times the blow, 1.2 times the pace) |
| curse | 138 | 16 | a payload without damage that applies a harmful buff: its control and time | |
| summon | 240 | 63 | `ptMonsterData[0].arSummonActors` {`snoSummonActor`, `dwMaxConcurrentCount`, `dwWeight`, `tSummonRange`}, `nSummonMaxConcurrent`, `nSummonMaxTotal`, `flSummonLifetime`, `bKillSummonsOnDeath` | which power calls whom |
| raise | 44 | 4 | `bAllowsDeadTargets` | |

- **HYPOTHESIS:** no field says that a power heals, strengthens, calls or raises; the words of its name do. 2305 foes name whom they may call, but most have no power for it (the trait "Summoner" uses the list, HYPOTHESIS: see "Traits"). `arPetSpawns` is filled on two of the foes' powers and is not read.
- **Which of them it casts** (`viewer/depends.gd`, `fight.casts_by_ai`). An anim set only holds clips, and many actors share one. What a foe uses of its own will is named by its AI: `ptMonsterData[0].arAIBehaviors` are ids of group 3 without records in the client, but `base/DependencyTable.dat` has behaviour -> states (group 4) -> powers. `spider_adult` (159858): 156785 -> 156786 -> its attack, web shot and cold barrage. `Spider_SpiderHost_Summon` (202890) is named by no AI; powers depend on it (`spider_host_explode`, 198625, which also depends on the adult), so it belongs to an adult that comes out of a host. Before this every adult called without end (31 calls in 4 minutes). Its record has no cooldown (`tCooldownTime` 0) and no condition; the limits are the monster's (9 at once, 100 in all, 6, 3 and 3 of each kind) and were kept. HYPOTHESIS: a cast is taken away only when the AI names other blows or casts of that foe and not this one. It stays when the AI leads to it (behaviour, states, powers and two steps on: `vampire_brute_attk_impale` -> `vampire_brute_blood_frenzy`), or when the foe's own record, a spawner's or that spawner's AI does. OURS (`fight.casts_by_name`): it also stays when it is called after the foe or after the anim set its clip is in: nothing in the table names `skeleton_boss_summon_skeletons` for `skeleton_boss`. Of 102 foes with casts (a sixteenth of the actors twice) 28 lose something and 23 all of it; 11 of the 28 are spiders and maggots with the host's call, most others have a clip lent by another kind. The bosses among them: `cannibal_brute_unique_desert_tyrant_capstone`, `BSK_cannibal_brute_boss`, `S01_boss_uber`, `goatman_sorcerer_unique_CMP_Frac_Tundra_Miniboss_02`, `S09_QST_Astaroth_Boss_Amalgam`, `S09_HoradricSecret_Amalgam`, `S15_Nihlathak_Boss`, `S15_TriadA_Butcher_Boss_F1`. The blows are not held to it: nearly half of those read are named by no AI. The counts in the table above are from before this. `viewer/checks/census_casts.tscn casts=all part=0/16` lists who loses what.
- **A story's own powers.** A name with "npc" or "qst" was no cast at all, so Valtha (1043093) called nobody: her call is `QST_Hawe_Verge_npcF_Valtha_Boss_summon` (1081452). The words say whose the power is; such a one now counts when her AI names it (HYPOTHESIS). 13 foes have one, 7 of them by their AI (Valtha, the Skeptic, Alcarnus' necromancer, the Oracle's ghost, a warlock miniboss, two of Mephisto's); the others share an anim set with one who does.
- **Where the called stand** (`monster_casts.gd spawner_links`, `_places`; `quest_runner.gd called_places`). Valtha's marker (1032772:1) has `ptMarkerLinks` to seven `Spawner_*` markers. HYPOTHESIS: they are the places of those she calls; they stand there in a chance order, else on the ring round the caller. What these spawners put out by themselves is not made. OURS: only places within `fight.cast_ground` 30 m that can be walked from.
- **How many at once.** `nSummonMaxConcurrent` holds alone (18 for her, 9 for most who may call); our `fight.cast_summons_most` 6 stands only where the record has 0. The whole number (`nSummonMaxTotal`) and each kind's hold as before.
- **Who calls is struck first** (`combat.gd comes_first`, OURS, `fight.callers_first` 14 m): a follower and the bot take a fighting foe that calls or raises others before nearer ones, unless it was called itself or has called all it may.
- **OURS** (rules `fight.cast*`): the time between two casts (`tCooldownTime` is 0), when one is worth it (a heal only when somebody near is below 0.7 of his life), that those called call nobody themselves (`fight.cast_summoned_call`: the maggots, 351937, name themselves, and with that their young went on without end), and that they give no experience and no loot.
- **Further payloads** (`fight.later_payloads`). HYPOTHESIS: a power's damaging payloads land in order on its clip's `arContactFrames`. Of the 649 foes' powers with more than one, 378 further payloads have a frame and 624 have none; these are not counted, as they belong to the script (pools, bursts, choices). A power whose first payload does no damage strikes with its first one that does (42 powers).
- **Phases** (`viewer/clip_phases.gd`, `combat.gd phased_timing`). `PowerDefinition.arPhases` gives the order and `flSeconds` a loop's time, `ptPermutations[].tPhaseName` the clip of each: `knight_caster_heal` 1.2 s, a loop of 5 s, 1.4 s. The foes' blows go by the same; contact frames count over all phases, so more blows of several payloads land than before (1280 foes, 696 without phases). HYPOTHESIS: a jump with `bEnd` ends the power, one with conditions is not taken. OURS: a loop only the script ends lasts `fight.phase_loop` 2 s. The blows of those who go with the hero still play one clip.
- **What is seen** (`shows_of`, drawn by `viewer/state_looks.gd`): the effect group of each phase's clip and `snoCastingEffectGroup` for `flCastingEffectGroupDuration`. `arActorVariantTypes` is matched with the actor's `eVariantType` (the plain, cold and lightning shaman). 49 of the 115 casts read have particles or a flash to show, the others (the knight's shields, `wildlife_bear_enrage`) only their clip. No payload names an impact and no buff an effect, so a standing shield or buff and a healed friend look as before. A curse shows on the hero as the control it lays.
- **Coming in** (`combat.gd entrance`, `scenes.gd _entrances`). A raised one plays `Resurrect`. A called one plays the first of `fight.enter_keys` it has (OURS: `Summoned_Special`, `..._Magical`, `..._Ground`, `..._FadeIdle`; no record says which a call uses); of the 815 kinds that may be called 741 have one. One without such a clip simply stands there.
- **Shots:** a blow from `fight.ranged_from` on leaves at the contact frame and lands after its flight, even if who shot has fallen. Its speed is a formula of the power, where one names `NonTrackingProjectileSpeedMultiplier` or `TrackingProjectileSpeedMultiplier` ("30 * NonTracking...", the archer's; 7 to 15 the casters'). HYPOTHESIS: the multiplier, which no record holds, is 1, and the greatest of several counts. Where no formula tells: `fight.projectile_speed` (OURS).
- **Where a missile ends.** `PowerDefinition.arProjectileOverrides[]` (35 overrides in all 10,321 powers name an effect for the one struck) has an effect for the one struck (`tHitTargetEffect`), for the wall (`tHitSceneEffect`) and for the open (`tExpiredEffect`), each with `flEffectDuration` (2 s), by `tOverrideName`, the hash of an element ("cold" is 3682306): `vampire_caster_attk` has one for each. All three are seen (`missiles.gd hits_of`, `ended`); `flTargetImpactHeight`, `flTargetImpactPitch` are 0 in those read and not used.
- **The missile** (`viewer/missiles.gd`). No field of the power names it; `base/DependencyTable.dat` does (a power depends on its actors: 187952 on 298523 `skeleton_ranged_bolt`), and `ptProjData` tells which of them is a missile. It is seen by the effect groups its record puts on it as it is made (message 1000) and by its model, if it has one, and turns as `fProjectileMatchYawToVelocity` and `..Pitch..` say. Of 377 far blows read 225 have one; the others are mostly sweeps, leaps and beams. HYPOTHESIS: of several (the shaman's fire, cold and lightning) the one of the element in the shooter's name, else of `eDamageType`. OURS: of several those with an effect come first, then the first; the height `fight.missile_height`; it flies straight, a lobbed one too. Its sounds, lights and trails are not played. Check: `viewer/checks/check_missiles.tscn`.
- **What leaves nothing** (`combat.gd gives`, `loot.by_record`): one whose record names no treasure class: `ptMonsterData[0].snoTreasureClass`, `..Elite`, `..SuperElite`, or for a thing that breaks `ptGizmoData[0].snoTreasureClass`. Weak walls and barricades (976098, 1005874, 1185647) name none, nor gold (`nGoldGranted` 0). HYPOTHESIS: none named is nothing left. 463 of 499 fighters read name one; without one are followers, a boss's helpers and some minibosses of events (`BSK_hellfire_butcher_miniboss`), which now leave nothing either. The classes are the server's: what is in them is not known. 1041 actors, barricades among them, name 3857, on which nothing depends in the game's table (perhaps an empty class); they still leave things.
- **Whom a foe fights** (`combat.gd _foe_of`): the hero, or one who goes with him and can strike. The records only point at the answer: `eAITargetStyleNormal` is a number without a name (9 on the archer 187942), its table (balance type 42) and `arAIBehaviors` (group 3) are not in the client, and no field read is a threat or a distance of notice. So OURS (`fight.target_*`): once a second the nearest, a follower counting 2 m farther, who struck the foe in the last 5 s 4 m nearer, the present one 2 m nearer, and followers only while the hero is within 24 m. A follower bears the blows: no record says what life he has. He shows no reaction to them.
- **The barrier of a boss's hall** (`viewer/barriers.gd`). (A door may be one too: 1009019, the wall of fog in the crypts of quest 567862, has `eType` 2 and `DoorGizmoData` without `fGizmoPlayerOperable`, an empty mark for a model, the same kind of effects at message 1000, and an actor group on its marker 674294:108. The door the scene puts down there is put away.) From the records: where it stands (a marker with `arActorGroups` whose actor has `eType` 4), its box (`ptCollData[0].aabbCollision`, `eNavBehavior` 1) and its effects (message 1000; its model is an empty mark). Nothing names when. OURS (`fight.barrier*`): it stands while a foe of rarity 4 or more within 45 m fights, from when the hero is on that foe's side and 1 m clear of the doorway, until none fights: the boss or the hero has fallen, or got away. It ends the hero's way; foes and followers pass, and the walk grid does not know of it. Check: `viewer/checks/check_barriers.tscn`.
- **Who fell stays fallen for a while** (`viewer/felled.gd`, `ambient.gd`, `population.gd`). No file says when the game brings one back (its server does), so all of it is OURS. A foe or a thing broken is known by its record and its marker's place; when its part of the world is left it is noted, and read again, or in a save, it lies there until its time is over: `world.foes_back_after` 600 s, `world.things_back_after` 600 s, `world.bosses_back_after` 3600 s, counted in seconds played. Nobody comes back before the hero's eyes. A foe whose death the quest's phase waits for and who fell before that phase stands again at once. The groups of the open world keep their dead by world and place, across a change of world and in the save (part `population`), and are whole `population.back_after` 600 s after the last death. Those a spawner, a quest or a monster puts out are not kept. Check: `viewer/checks/check_felled.tscn`.
- **Foes on slopes** (`combat.gd _off_slope`, `viewer/reach.gd`). Two causes. (1) Some places the files give foes lie 1.0 to 1.4 m under the walk grid's floor (4 of 76 round (-1776, 432) in 69068, 2 of 52 in Kehjistan); a way that starts more than 1 m from the feet is refused, so they never came. OURS: such a one first steps to the nearest place of the grid (`fight.slope_reach`, `fight.slope_steep`). (2) The reach of a blow was measured in a straight line, while the hero ends his way by the distance on the ground: with a metre between their heights he stood beside a foe out of reach, and it out of his. OURS: `fight.reach_height` 1.5 m of height count nothing, for the hero, foes and followers. Check: `viewer/checks/check_slopes.tscn`.
- **Not done:** `dwShaderMapOverride` of a few buffs (`vampire_brute_blood_frenzy`) names a compiled shader that is not read; effects made of models, lights and trails are not drawn; the entrance clip's voice and foley are not played.

The check is `viewer/checks/check_monster_casts.tscn`.

**Steps and ground.** A foe goes at its archetype's `flSpeedWalking` or `flSpeedRunning`, which often is not what its clip does: the goatman archer's run is 5.5 m/s in the clip and 4.5 in the record, the hollow spitter's 3.4 and 4.0. The clip is played as much faster or slower, within its own `flMinimumAnimationScale` and `flMaximumAnimationScale` (0.1 and 1.2 in all 509 animation records read). `ambient.gd _tempo`, rule `fight.steps_by_speed`. A foe whose marker gives it a stance (`snoStartingAnimSetOverride`) stands as itself once it fights (OURS: for good).

**How a struck foe winces.** The game has two sets of clips for one who is hit. `GetHit` (33472, with `_Back`, `_Left`, `_Right`, `_Quick`, `_Knockback`) lies on `eAnimationLayer` 0 and takes the whole body; `AnimKey_Flinch_Forward` (311416, with `_Right`, `_Left`, `_Back`) lies on layer 12. Of 249 kinds of body with a flinch clip in group 6, by the clips' names, 204 have a hit clip too. The flinch clips last 0.7 to 1.1 s as a rule and name no interrupt frame. HYPOTHESIS: a blow makes one flinch, and what he does goes on; the layer adds, so `viewer/flinch_modifier.gd` turns each bone by as much as the clip has turned it since its first key. Before, each blow played `GetHit` and broke off the foe's swing: under a quick hero's blows an elite never struck.

- **Not known:** which blows ask for `GetHit`. Those with a flinch clip only flinch now (rule `fight.flinch_by_files`); those without one are stopped by a hit as before, bosses not.
- **Not used:** the flinches to the sides; `ActorCombatData.arJitterJoints` and `arRotationJoints` (bones that shake or turn when hit), empty in the four foes read.

The check is `viewer/checks/check_flinch.gd`.

**A boss's stagger.** `viewer/stagger.gd`, read by `combat.gd monster()` ("stagger"); the bar is drawn by `hud.gd _draw_stagger`.

- **Who.** `ptMonsterData[0].snoStaggerPower`: 553 of the 3653 foes, 535 of the 538 of a boss's rank among them. HYPOTHESIS: only these. `snoStaggerSettings` is the only field that names a record of group 130, on every actor with a monster's data (7,707; 7,481 of them `Boss_Default`), and says nothing: `StaggerDefinition` has no fields, all 80 records are empty. So none of the numbers below could be taken from them. The attribute table has a threshold and a loss a second (`Stagger_Threshold_*`, `Stagger_Decay_Rate_*`), 0 by default, and no record read sets them: the numbers are the server's. One record's name holds a time (`Instantaneous_8s`, on actor 677943 alone); not used. HYPOTHESIS, by its name: `Boss_No_Stagger` is never staggered (4 of the 553).
- **What fills it.** The game's texts: "When you Crowd Control an enemy or apply any Stagger to a Boss", and a fully staggered boss counts as under every kind of control for that time. So a control laid on him does not take hold; it fills the bar, also when he is immune to it (HYPOTHESIS: most bosses have all bits of `dwCCImmunityFlags`). The hero's power may say how much more it gives (`arBuffs[].tCrowdControl.tStaggerMultiplier`). OURS, as no file tells: a bar of 100 (`fight.stagger_full`), 10 for a second of control (`fight.stagger_second`; a slow and a chill by their strength), 1 a second lost (`fight.stagger_fades`). These are the proportions of the one such bar the client describes, a warlock's own (2215096, SF_22 to SF_24); whether a boss's are alike is not known.
- **The state.** What he was at is broken off and he does nothing; for every line of damage "against ..." he is under all 14 kinds of control; the bar does not fill meanwhile. The power's phases give his clips: falling, one that only the server ends (it goes on), getting up. Of the 549, 522 have such clips and 26 no clip (they stand `stunned` or still); one has a clip without phases.
- **How long.** On 141 of them the power has a buff that stuns or throws down for a time: 7 s on 72, 6 s on 35, 10 s on 24. HYPOTHESIS: the stagger lasts as long (the buff may be for those he called). OURS for the rest, Valtha too: 7 s (`fight.stagger_seconds`). The getting up comes after it.
- **The bar.** The dialog `Nameplate` (57449), `StunContainer`: pictures, sizes, the sign, two halves that grow from the middle and shrink while he is staggered; its storyboard names the sound 216526. Not drawn: its frame, backing and flicker. Rule `hud.stagger_bar`.
- **The effect** seen while it lasts is `global_state_actorIsStaggered` (186161), a HYPOTHESIS by its name.
- **Two sets of clips** on the Harbinger (`PowerConditionHasHealth`, 50 %): chosen by his life when the bar fills.
- **Not done:** the powers' further script (what falls or bursts when he is staggered), a bar in several parts, the parts of the body that some bosses' powers name.

The check is `viewer/checks/check_stagger.tscn` (Valtha for both: her call and her stagger).

## M20. Chests, shrines, wells, waypoints

`viewer/devices.gd`. `ActorDefinition.ptGizmoData[0].__type` names the family and `eActorGizmoType` its number:

| Type | Number | What it is |
|---|---|---|
| `ChestGizmoData`, `PvPChestGizmoData`, `QuestChestGizmoData`, `UniqueOperatorChestGizmoData`, `EventRewardChestGizmoData` | 1, 88, 105, 106, 19 | a chest; `eChestGizmoType` 1: herbs and ores |
| `ShrineGizmoData` | 11 | a shrine; with the power `Healing_Shrine_Gizmo` a healing well |
| `WaypointGizmoData` | 4 | a waypoint |
| `HiddenCacheGizmoData` | 24 | an altar of Lilith |

- **When it can be used:** its `snoGizmoCondition` and its marker's hold, its lock is paid for, and it is not used up. HYPOTHESIS: `fGizmoStartsDisabled` (of its marker, 1,848 in 479 sets, or its actor) and `fQuestRestricted` leave it to a quest. A spawner that starts disabled (991 markers, 293 actors) puts nobody out when a quest's group is called, unless the group has no others. Breakables (73) and portals (14) that start disabled are not told apart here.
- **What use does:** it plays `AnimKey_Opening` and stays open. A shrine casts `snoActivationPower`. A quest hears of it as event 32.
- **OURS** (rules `devices.*`): what a chest holds and how much a well heals, as the client's files do not say.
- **Not done:** herbs and ores give nothing, and a shrine's gift does not change the fight. Travel between waypoints: `11_worlds.md` WD7.

The check is `viewer/checks/check_devices.gd`.

## The camera at a boss

`ptMonsterData` holds the camera of a fight with him (`viewer/boss_camera.gd`, rule `play.boss_camera`): `flBossCameraActivationRadius` 40 m and `flBossCameraDectivationRadius` 45, `snoBossObserver`, whose `flCameraOffsetScalar` says how far off it stands (the play camera's 0.9; `observer_world_boss` 185952 1.5, Andariel's 489459 1.25, 714189 of Lilith's second form 1.3; her first form has none), `flBossCameraZoomIntroTime` and `OutroTime` 3 s, `flBossCameraBiasFromPlayerMin` / `Max` (0.25 on most, 0.5 on Andariel, 0.25 to 1 on Lilith's second form) between `flBossCameraBiasDistanceMin` 5 and `Max` 15 m (30 there), `flBossCameraSmoothing` 0.5, `flBossCameraMaxMoveRatePerSecond` 5 (20 on `andariel_boss_storm`). Every monster's record holds the default numbers, the smallest goatman's too, so HYPOTHESIS: they count for boss rank (`eOverriddenMonsterRarity` 4) and `bIsWorldBoss`, once he fights; the bias is the share of the way from the hero to him, of no more than `BiasDistanceMax`; the smoothing is a time.

## How a body falls

- **By its clip, then by physics.** Most death clips' effect groups hold `TriggerEventEnableRagdoll`: from there the body is the ragdoll's (`viewer/ragdoll.gd`). Of 515 foes looked at 82 % have it.
- **Without the event.** Most of the others lie down by the clip itself. The spider host (219031) does not: its clip leaves it on its feet, though its record has the message of striking the ground (25) and the clip a contact frame with the sound of a fall. OURS: a body that stands at the clip's end with more than `ragdoll.stands` of its height, and has both, falls by physics from the contact frame on.
- **How fast it sets out.** `EnableRagdollParams` has three factors: `flRagdollVelocityFactor`, `flRagdollMomentumFactor` (both 1 in the 48 events read) and `flRagdollActorMomentumFactor` (1, or 0.5). Many deaths are a clip of a few frames with the event at its start; the drowned's bones go 5.4 m/s and the goatman brute's 3.8 from the first frame to the second and stand after it, while others' (the goatman warrior's) do not move. HYPOTHESIS: those two frames are the bones' speed, times the first factor; the second is for the blow's push (its size OURS: `ragdoll.hit_speed`), the third for the actor's own steps as it dies. `ragdoll.gd _clip_speeds`, rule `ragdoll.speed_by_clip`; at most `ragdoll.clip_speed_most` (OURS).
- **Which joints let go.** A death's effect group names joints by their hash (`TriggerEventDisableConstraint`), each with a chance of its own (`tConditions.flChance`: 0.2 and 0.06 for the adult spider's 16 joints, 0.4 to 1 for skeletons and for the frozen). Each is drawn at each death (`ragdoll.gd`); an event with `bMute` is switched off. Read without the chance, every spider and skeleton fell into all its pieces.
- **A trunk of two halves.** Some bodies have two or more solids with no joint in the record: the spider's thorax and abdomen, the knight's hip and chest, the succubus's, the brutes'. Neither hangs on the other's bone and their solids overlap. OURS (`ragdoll.weld`, `ragdoll.weld_gap`): such a body is held fast to the nearest solid it touches in the pose at rest. What stands off (the archer's quiver) and things with no joint at all (pieces) fall by themselves.
- **A joint of kind 3** (snakes' spines, tails) has a cone's angle, and alone a frequency and a damping. HYPOTHESIS: a cone with a spring; the spring is not made.
- **The engine's solver.** Godot's own threw bodies apart with these joints (a bandit's arm 142 m off within 3 s), so the project uses Jolt (`project.godot`). OURS: `ragdoll.mass_ratio_most` 10, four position steps. Of 104 foes of the first two acts, one of each model, no joint that holds stands open by more than 0.1 m after 3 s; before, 55 did. Checked by `viewer/checks/check_ragdoll.tscn`.
- **What its physics record says** (`PhysicsDefinition`, group 28; 270 read side by side; `ragdoll.gd terms_of`). Friction, bounce, damping and fall as before. HYPOTHESES, by records that differ in one field:
  - `dwFlags` 4: it falls. 8: the wind moves it (`Ragdoll_Ambient` and `Ragdoll_Ambient_NoWind`); OURS how hard, `physics.wind_pull`;
  - `wCollisionMask` with nothing but bits 14 and 15: it meets no floor (`Ragdoll_NoCollision`, `Ragdoll_ghost`). One simulated only in part (`dwFlags` 2) keeps its floor with us, for we give physics the whole body;
  - `flAirBuoyancy`: bears it up, in m/s²: the 58 ghosts of `Ragdoll_ghost` do not lie down, they rise (2.5 m in a second). `flDragCoeff`: the air's hold, by the square of the speed. Rule `physics.air`.
  - The same goes for debris (`actor_particles.gd`) and hanging ropes, whose solver's rounds follow `nMaxIterations`; the weather's particles go with the wind only by flag 8. `flAirBuoyancy` of the weather's particles is not used: the rain's -100 and the embers' 5 would be too much as m/s².
  - Not used: `flRollingResistance` (the engine has none); flag 0x400000 with `unk_7b327fe` (a speed limit by one name, but 0.3 on the flails, whose bodies would sink like feathers); flag 0x40000, floating (our bodies know no water); `flAccelerationMax`, `flSpeedMax`, `tRandomAccelRange` and the rest of the flags, not understood. Check: `check_physics_terms.gd`.
- **Those a monster calls** stand where one can walk back to the one who called them.

## What hangs

Lanterns, chimes, signs, chains and banners' ropes sway (`viewer/hanging.gd`). `ptPhysData[0].snoPhysics` names a PhysicsDefinition; HYPOTHESIS: its `dwFlags` 0x80000 means that physics holds the thing all the time and not only once it breaks (302 actors, every "..._Ambient" record among them). Its solids and joints are those of a falling body, and HYPOTHESIS: a solid of `flDensityFactor` 0, or one with no joint, is held fast. `flWindFactor` is its share of the wind, `flExplosionFactor` of a blast's push. They go as a cloth's points do.

OURS (`world.sway_...`): the gusts, the loss of swing (the records' is mostly 0), the 8 nearest within 25 m. Cost: 55 to 80 microseconds a thing a frame, nothing without wind. Check: `check_hanging.gd`.

## Things in their hands

A body's model has no weapon. The actor's `ptMsgTriggeredEvents` entry with `dwMsgKey` 1000 puts it out: a `TriggerEventAddObject` whose `snoname` is an actor (group 1), with the hardpoint in `tHardpointLinks[0]` (DJB2 of its name), a transform, `flScale` and the look in `tLookLink`. Of 4203 foes 1567 have one, 333 different things; most are at `hp_rightweapon` (1288 uses), `hp_leftweapon` (364) and `hp_leftshield` (81). The clips key those bones. A person who fights has his in `ptNPCData.ptLoadOuts` as items (`snoMainHand`, `snoOffHand`). The viewer (`combat.gd carried`, `ambient.gd _in_hand`) hangs them on the bone of the hardpoint; those with no hardpoint are left out. Some clips leave the bone lying: the shield of `skeleton_melee_shield_*` is at his arm in the blow, and on the ground in the clips he stands and walks with, which are the plain skeleton's. OURS (`held.gd`): such a thing is kept to the hand in all of them as the blow has it (`play.held_near`, `play.held_loose`). One who goes with the hero has his weapon in his hands in a fight alone, and stands then with `AnimKey_Neutral_Combat`.

## What a death puts out

A thing that is struck down or opened is often replaced by another actor: the vines that fall off a wall (1929300 puts out 1930966), the broken pieces of a rack, a mast. `viewer/thrown.gd` reads and shows them.

- **Where it is said.** The effect group of the death's or the opening's clip (`AnimationDefinition.ptPermutations[].snoEffectGroup`), and the groups it adds, have a `TriggerEventSpawnObject` or a `TriggerEventAddObject` whose `snoname` is an actor (group 1). It comes after `tDelay`, at `transform` from the owner's place or from the hardpoint of `tHardpointLinks[0]`, `flScale` as large, in the look of `tLookLink`.
- **How long it stays.** `dwSpawnedActorLife`. HYPOTHESIS: seconds; it is 1 on vines that fade from 0.25 s for 0.75 s by their own record, 8 on pieces that fall. Without it, ours: `world.thrown_life`; none longer than `world.thrown_longest`, and no more than `world.thrown_most` at once. They go with their world.
- **What it does.** Its neutral clip once, the motion of its material (M18d), and what its own record's message 1000 says: `TriggerEventFade`, `TriggerEventEnableRagdoll`.
- **Who does not come so.** Living beings (`eType` 1): they are the spawners' matter. Of the 5146 effect groups whose names speak of a death, a breaking or an opening thing, about 1100 events put out an actor, 41 of them a living being (cutscenes).
- **The look with nothing to draw.** When the look a death changes to (`TriggerEventChangeLook`) has no mesh, the body is not seen from then on.

Ours: all this and the model of the look a death changes to are made on the worker, but not with the world: a foe's once he fights or was struck, a thing's once the hero is within `world.apart_within` m. All of a kind share them, and they are let go with the last one. A thing struck down before that is gone at once, and its pieces come as soon as they are read, `play.break_wait` s later at the most.

The check is `viewer/checks/check_thrown.gd`.

### Going to pieces by and by

A cauldron, a wagon, a pillar or a blocker with `ptMonsterData[0].fConvertsDamageToDamageStates` 1 has stages in `unk_6bce993` (`MonsterDamageStateThresholds`): `unk_e714dff` the share of its life (0.66 and 0.33 on the cauldron 1859517, 0.75, 0.5 and 0.25 on a mine's pillar 669977) and `snoEffect` the effect group that plays. About 150 of 2600 actors with such names have them. HYPOTHESIS: a stage comes as its life falls under the share. The group changes the look (`TriggerEventChangeLook`: the cauldron 7 meshes, then 5, then 3), puts out pieces, sounds and particles, all read as those of a death. Several stages passed at one blow: the last one shows (ours). Those with a share of 0 (an egg) are not played apart from the death.

`combat.gd` `stages`, `ambient.gd` `_stage`, rule `fight.stages`; the check is `viewer/checks/check_stages.gd`. Not used: `eBreaksOn` (1, 2, 3: which pieces fall at the stage, we think, but no record read says which piece is which), the group's `TriggerEventActorPlayAnimation` and its pushes (group 17).

## Skills that carry the hero, and skills of several phases

`viewer/hero_moves.gd`; `hero.gd` `attack` asks it for a plan and `_attack_tick` goes by it; `combat.gd` `hero_skill` reads the clips. Counted over the 943 powers with a class's name, 198 of them in the kits.

- **Which.** `PowerDefinition.ePowerTargetingType` 4 (to a place: Barbarian_Leap, Barbarian_Charge, Sorcerer_Teleport, Rogue_ShadowStep), 5 or 11 (along a way: Rogue_Dash, Druid_Trample), with `tMovementPowerData.unk_b1f0f4e` over 0. The formula is how far: 15 m the leap and the teleport, 12 the charge, 8 the dash. Neither is enough alone: plain blows have the one or the other. 13 powers of the kits have both. HYPOTHESIS: 11 is a direction (Druid_Boulder and Druid_Tornado have it too).
- **And one that goes nowhere all the same.** Warlock_DemonicSlash is to a place and has a range, but without its upgrade the clip has no way of its own and `bPassabilityDuringEnabled` is 0: he strikes where he stands. So a third thing is asked: the clip goes 0.5 m or more (ours), or he passes through foes.
- **The other words.** `bUnlockedFromNavmeshDuring`: over what lies between; `bPassabilityDuringEnabled`: through foes; `bCannotBeInterruptedDuring`: a stun does not break it off; `bAutoTargetingEnabled` 0: from the pad it goes where the stick is pushed, not to the foe; `bRequiresPathToTarget`: he comes down only where a way of the walk grid leads.
- **Phases.** `arEndingPreplayed`, then `ptPhaseInitialization`'s first jump whose conditions hold (else the first of `arPhases`), then each phase's jumps; a phase's clip is the permutation of the same `tPhaseName`. `PowerConditionHasModPoints` is decided by the upgrades bought. HYPOTHESIS: the preplayed comes first, and a condition on a buff or a thing worn does not hold (we do not ask). Ours: a loop that only a script or the end of channelling ends is played once.
- **How the way is spread.** By the clip's own root motion, stretched to the way he goes (the dash's clip goes just its record's 8 m; the leap's 5.5 m of 15). A phase that goes on (the charge, 10.9 m/s) runs at its clip's speed for what the other phases leave. A looped phase whose clip goes its way once and then stands (Spiritborn_Eagle_Focus2) ends when he has come, as its `PhaseJumpDestinationReached` says. HYPOTHESIS: a clip with no way of its own has him there at once, at its first contact frame. The height of a leap is the clip's too and moves the model alone (`feet.gd`).
- **Where he ends (ours).** On the ground he goes straight on until a ledge, a wall, a closed door, a wall of light or a body stops him. Over it he takes the farthest place of the line where he can stand, not behind a wall, a closed door or a wall of light, and with a way to it (`fight.move_way_places`, `fight.move_rise`).
- **The blow.** HYPOTHESIS: at the plan's last contact frame. Ours: it lands on the foe nearest to where he came to (on the ground: to his way), within `fight.move_blow_radius`; no record read says how wide it is.
- **The end of the clip.** The leap's clip goes on for 2.4 s after he is down. Ours: past the last phase's recover mark he goes on with what is asked of him.
- **A crash of Godot 4.7.2.** An animation taken out of a player that is still blending from it crashes the program; `hero.gd` `_drop_clips` stops the player first.

Rules `fight.skills_move` and `fight.skill_phases` put it all off. The check is `viewer/checks/check_hero_moves.gd` (with `ground`: also on a piece of the open world's grid). Not seen in the game: how the stretched clips look, how long the game's own leap takes, where its blow lands.

## Spawners that name a family

`ptGizmoData[0].eSpawnType` of a spawner's actor: 0 with `snoSpawnActor`, 2 with `snoSpawnEncounter` (its `snoSymbol` is the actor), 3 with `snoPopulation` (`DRLG_Spawner_*_Family_Population`, `*_Family_Ambush`). No record of the number a population names was found among the client's files. OURS (`combat.gd` kin_of): the family told by the spawner's name, by `viewer/population.json`, a draw for each monster.

## The colours and the steps of townspeople

A generated person's look (`ptNPCData[0].tGeneratedLooks[]`, `07_appearances.md` A14) has a `tColorSet`:

| Field | What |
|---|---|
| `arEquipmentDyes[4]` | a dye (group 122) for each type of component: head, torso, legs, helm; null leaves the texture as it is. Laid on like a hero's (A15): the clothes of townspeople have the same mask and ramp |
| `nSkinColor` | a place in `GlobalNPCCustomizationData.arSkinColorList` (group 21, "npc_customization"): seven shades from "-3 Darker" over "0 Default" to "+3 Lighter", each hue, saturation, value and darkening. Put on the `npc_*_skin` materials as a hero's shade is (M11). HYPOTHESIS, as there |
| `nHairColor` | a place in `arHairColorList` (black, brown, brunette, red, grey, blonde, three colours each). Given to the `npc_hair` materials whose value "Hair Color Source" is 1 (66 of them, 60 without colours of their own) as root, tip and middle, in the order the hero's have; 0 and 2 keep the material's own (HYPOTHESIS) |

In the sample of the check 181 of 400 townspeople wear dyed clothes and 336 have a shade other than the plain one. `arEquipmentDyes`, `arSkinColors` and `arHairColors` of the NPCComponentSet (group 2) are what the look was drawn from; the draw is done. Its three lists of what goes with what are empty in all 255 records. Rule `world.npc_dyes`; code `viewer/npc_dyes.gd`. People of crowds (`crowds.gd`) and of cutscenes (`igc_player.gd`) wear theirs too; the model viewer does not show them. Two people of one cutscene who share the invisible base body each wear their own: before, the second wore the first one's clothes.

A marker may dress a person otherwise than his record: `ptNPCActorData[0]` (48 of a sample of 2,480 sets) has a component set, components, dyes, hair and skin of its own, which go before the record's. Rule `world.placed_looks`. Not dressed by it: those whose model is not one of the `_invisible` bodies (the amazon soldiers of Skovos).

`eDefaultLegFootstepType` of the set (12 sets, 2 or 3) says what a person goes on. HYPOTHESIS: 1, 2 and 3 are the tables `snoNPCBarefoot...`, `snoNPCCloth...` and `snoNPCLeather...` of `ActorSoundTableData`, in the record's order. His clip's steps take the table "Run", those of a clip named for walking the table "Walk" (`clip_sound.gd` shod_tables). `tDefaultLegFoleyMaterialTag` (one tag in nearly all sets) is not used.

Check: `checks/check_place_fields.gd`. Not yet looked at in a window.
