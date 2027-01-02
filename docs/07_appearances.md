# 07. Appearances: meshes, skeletons, materials

Stage S5. An appearance is a SNO of group 9 (`AppearanceDefinition`). It is the model of an actor, a prop, a piece of terrain or a tree. Checked on build 3.3.1.74542.

Modules:

- `core/src/game/appearance.*` reads appearances;
- `core/src/game/model_export.*` loads, exports to glTF and renders previews.

They follow arpg-engine's `d3/appearance` and `d3/gltf`.

## A1. Buffers live in the payload

The record holds the structure. Vertex bytes (`ptChunkVertices`), indices (`pdwChunkIndices`), bones (`ptBoneStructure`), collision meshes and similar large arrays are external arrays (04, R3): `{offset, size}` into the SNO's **payload**.

- Offsets count from the payload's first byte. The payload has no SNO header; it starts with the SNO id.
- Checked on the barrel `ScosglenHU_Blacksmith_Barrel_01`: the buffers fill the payload end to end, 16-aligned.
- **R3a.** `RecordReader::external` makes the reader take external arrays of structs from the payload. Arrays of plain values stay ranges.

## A2. Vertex buffers

A chunk has vertex buffers with these fields:

- `eVBFormat`;
- `dwVertStride`;
- `fOptional`, set on the high-detail buffer that LOD 0 uses;
- `ptVertexElems`, each element holding `eSemantic`, `eFormat` and `nOffset`.

Semantics, checked against the shapes of the data:

- 0 position;
- 1–6 UV0–UV5;
- 7–8 colours;
- 9 normal;
- 10 tangent;
- 11 blend indices;
- 12 blend weights.

Formats (the DXGI names):

| Code | Format | Bytes |
|---|---|---|
| 0 | RGBA32F | 16 |
| 1 | RGB32F | 12 |
| 2 | RG32F | 8 |
| 3 | RGBA16 snorm | 8 |
| 4 | RGBA8 uint | 4 |
| 5 | RGBA8 unorm | 4 |
| 6 | R32F | 4 |
| 7 | RG16F | 4 |
| 8 | RGBA8 snorm | 4 |
| 9 | R32 uint | 4 |
| 10 | RGBA16F | 8 |

Layouts measured over 602 appearances (X5) and 1,349 buffers:

| `eVBFormat` | Stride | Elements (semantic/format) | Buffers |
|---|---|---|---|
| 4 (static) | 36 | 0/1, 9/8, 7/5, 8/5, 1/7, 2/7, 10/8 | 886 |
| 6 (skinned) | 44 | as 4, plus 11/4 and 12/5 | 419 |
| 29, 30 (SpeedTree) | 24, 28 | 0/10, 1/10, 2/4, 3/5 (and 4/5) | 36 |
| 27 | 44 | as 4, but UVs as RG32F | 6 |
| 19 | 52 | as 6, plus UV2 and UV3 | 2 |

**A2a.** SpeedTree buffers (29, 30) pack differently.

- The UV is (position.w, UV0.w).
- Byte 0 of UV1 indexes a spherical Fibonacci set of 256 normals.
- UV0.xyz is a LOD-collapse target, not drawn.

Checked: the dead pine `Frac_Foliage_Tree_Pine_Dead_Snowy_Large_01` is textured correctly with this rule, and was not before.

**A2b. Tangents.** Semantic 10 is a tangent: xyz plus a sign in w. Measured over 602 appearances (3,040,259 triangles with a usable UV area):

- T runs along +U in 99.7% of triangles;
- w · (N × T) runs along −V in 98.8%.

This is glTF's own convention, so the export passes the tangents through and does not flip the normal map's green channel. It assumes the game's shader builds the bitangent the same way; nothing visible in Godot contradicts that (X8).

**A2c. The normal maps' green points up (OpenGL), checked against ambient occlusion.** The maps themselves can be read without any model: where the surface bulges, AO is bright, and the slope of the normals there says which way green points. Over a normal map and the AO map of the same stem, at 256 px, we take the correlation of AO with

- `cx`: d(red)/d(column), which is positive on a bump whatever the green convention (the check that AO follows the relief at all);
- `cy`: d(green)/d(row, downward), which is negative on a bump if green points up (OpenGL) and positive if it points down (DirectX).

Over 40 random pairs (both above 0.05 in size): **19 OpenGL, 0 DirectX**, 21 too weak to say. In all 19, `cx` is positive and `cy` negative, e.g. `scos_terrain_rocky_scree_a` +0.373 / −0.421, `sightless_skovos_terrain_alluvials_dry_01` +0.447 / −0.499, `offhandssorc_stor022` +0.202 / −0.255. So the export keeps the green channel as it is, as A2b found from the tangents.

## A3. Levels of detail, sub-objects, segments

`ptLODs` is a list of LODs, each with `flLODDistance` and `ptSubObjects`. A sub-object has:

- `nMaterialIndex`, an index into `ptAppearanceMaterials`;
- `nVertBufferIndex` and `nIndexBufferIndex`;
- `nSubObjectBoneParentIndex`;
- `ptSegments`.

A segment has `pBoneIDs`, `nVertCount`, `nVertOffset`, `nIndexCount` and `nIndexOffset`:

- `nVertOffset` is in bytes; divided by the stride it gives the first vertex. Measured: always a whole vertex.
- Indices are 16-bit and count from the segment's first vertex. Measured: no index outside its segment in the sample (X5).

The barrel shows the scheme. LOD 0 uses the optional buffer pair (1,180 vertices). LODs 1–4 share one buffer pair and differ in segment offsets.

## A4. Skinning

Blend indices (RGBA8 uint) index the segment's bone palette `pBoneIDs`, which indexes the skeleton. Blend weights (RGBA8 unorm) sum to 255.

- A segment with an empty palette is rigid: it follows `nSubObjectBoneParentIndex`, else bone 0.
- Measured: no palette entry outside the skeleton (X5).

## A5. Skeleton

`tStructure.ptBoneData[0].ptBoneStructure` (external, A1) lists the bones. Each bone has:

- `dwHash`;
- `nParentIndex`, where 0xFFFF means a root;
- four transforms (`PRSTransform`: quaternion x, y, z, w, then position and scale): `transform`, `transformInv`, `transformParentRel` and `transformSkinningInv`.

**Measured:** in every bone of the sample (33,037 bones), composing `transformParentRel` from the root gives `transform`, the bone's model-space bind pose, to 1e-3. Quaternions use the usual convention (the matrix of `q` rotates column vectors).

The glTF export builds the bone nodes from `transformParentRel`, and the inverse bind matrices as inverses of the composed matrices. Godot then shows the skinned goatman in its bind pose without distortion (X6). The comparison with `transformSkinningInv` is not made yet.

## A6. Looks and materials

- `ptAppearanceLooks` lists look name hashes.
- `ptAppearanceMaterials[i].ptSOAs[look]` gives, for sub-objects with material index i, the material SNO (group 57) of each look. Bit 0 of `dwFlags` means the sub-object is drawn in that look. The goatman has 23 looks over 25 sub-objects, and look 0 draws only a few of them.
- **A6a.** A sub-object whose material is empty in a look is not drawn. Measured:
  - among 602 appearances at LOD 0 and look 0, 116 sub-objects have no material and 173 are hidden by bit 0;
  - the horse's three such sub-objects carry `ptClothData`, so they are cloth simulation proxies;
  - before this rule they drew as grey slabs by the mane.

  The GLB leaves both kinds out.
- A material (`MaterialDefinition`) lists its textures in `tUberMaterial.ptMatTexList`: `eShaderTex`, a slot, and `tMatTex.snoTex`. Slots read from texture names: 1 colour, 3 normal, 62 roughness, 63 metalness, 81 ambient occlusion.

## A7. Exports

- **GLB.** One LOD and one look; sub-objects not drawn are left out (A6a). It holds:
  - positions, normals and tangents (A2b);
  - UV0;
  - the material's images as PNG (A9);
  - for skinned models, joints, weights and a skin.

  Z-up turns to Y-up at the root node.
- **A7a. Cut-out (superseded by A9a).** The first rule: a colour texture with more than 0.5% of its pixels below alpha 128 made its material MASK. `is_cutout()` keeps it for tools.
- **Software preview.** An orthographic view from the front-left and above, with the colour texture, an alpha test at 128 and simple lighting.
- Texture levels missing locally fall back to the largest stored level (05), so textures are often low-resolution without the HD pack.

## A8. Material parameters

`tUberMaterial` holds three things.

- **Shader:** `snoShaderMap`, a SNO whose name says what the shader is.
- **Textures:** `ptMatTexList`, each texture in a slot (A6).
- **Values:** `ptRunTimeMaterialValues[].arMaterialScalarValues` and `arMaterialVectorValues`. Each entry is `{snoMaterialValue, value}`. The SNO names the value (e.g. "Hair Root Color"); the value is a float or an RGBA vector. Markers lay others over them (docs/09 W3x), and films by keys (docs/10).

Measured with `swprobe <game> materials <defs>` over all of group 57: 104,630 materials, 0 failed, and 656 unreadable (encrypted, content not yet released).

- **Shaders:** 1,442 shader map names. The most common:
  - `scene_def_global_layered_2_directional_blend` (7,683);
  - `vfx_particle_blend_uber_unlit` (6,729);
  - `hero_opaque_alphatest` (4,334);
  - `speed_tree_8_alpha` (1,715).
- **Values:** 2,614 distinct names. Layered terrain values are the most common (about 22,000 each). Then come "Color Global Tint" (7,875), "emissive color" (6,785) and the hair colours.
- **Texture slots:** 92 distinct slots. These are read from texture names and are the ones used here:

| Slot | Texture |
|---|---|
| 1 | colour |
| 3 | normal (BC5) |
| 62 | roughness |
| 63 | metalness |
| 81 | ambient occlusion |
| 86 | emission |
| 96 | hair gradient (BC4), on hair shaders |

- **`dwFlags`:** bits 11 (84,542) and 0 (62,526) are the most common. Their meaning is not known yet.

**A8a. The fields of a material, by how many of 104,630 records fill them.** Read since: `nSortPri` (19,245 are not 0): the order in which see-through things are drawn, the higher the later (`IgcMaterials.order_of`, rule `effects.order`; decals and strips had it before). `tTexAnim`, the rest of the record: where a picture begins (`flUTransInitial`, `flVTransInitial`), its turn (`aRotationInitial`, radians) and how fast that grows (`unk_e5b0c7f`, HYPOTHESIS), for effects' surfaces, strips and swipes (`_slot_from`, rule `effects.texture_begin`). `arDecalLookVariantMap` (321): docs/09 W2d. `unk_ce6fe3b` and `unk_93ea20a`: HYPOTHESIS, how many frames a vertex animation has and how many a second (30, on splashes of blood 90).

Not used:

| Field | Records | Why |
| --- | --- | --- |
| `snoMaterialValueSetOverride` | 15,280 | the set it names is empty and its type has no fields |
| `unk_a08119e`, `unk_6d58226` | nearly all | they go in pairs, 0.01 with 1 and 0.2 with 0: older and newer defaults of a tool; no meaning found |
| `tFxAnimatedInfluences` | 5,432 | `eIndices`: for each of eight places a number 0 to 3 (most often 3, 3, 3, 2, 2, 1, 1, 0); 5,159 are of the heroes' shaders (`hero_opaque...`). What the places are and what reads the numbers no record says: no value of a material is named for them; compiled shaders |
| `flStiffness`, `flGravityMagnitude`, `unk_5b1ce37` | the "..._fur_mat" ones | the swing of fur; we draw no layers of fur |
| random beginnings of a picture, `ePinTranslation`, `eOrderOperation` | few | one material is shared by all who wear it; the order is not known |
| `unk_245935` | 392 | 1 on vertex animations; not known |

## A9. Drawing a material (ours)

`draw_material()` turns a material into what glTF can carry. Every rule here is our own reading, made to look right in Godot, not taken from the game's shaders.

- **A9a. Alpha, sides and light come from the shader name:**
  - "alphatest", "_alpha", "cutout" or "hair" in the name: alpha MASK (cutoff 0.5), double-sided;
  - "_blend" in a vfx or unlit shader: alpha BLEND;
  - "twoSided", "speed_tree" or "hair": double-sided;
  - "unlit": `KHR_materials_unlit`.

  This replaces A7a's guess from the texture.
- **A9b. Hair.** In hair shaders (e.g. `mount_hair`):
  - the colour texture holds grey strands with alpha;
  - slot 96 holds a root-to-tip gradient, BC4: dark at the root, light at the tip;
  - the values "Hair Root Color", "Hair Mid Color" and "Hair Tip Color" are linear RGB.

  The colour is computed as grey × 2 × the gradient's colour (root, then mid, then tip), and stored as sRGB. The horse's mane turns light beige, as its tip colour says.
- **A9c. Normal map.** BC5 holds X and Y; Z = √(1 − X² − Y²).
- **AO, roughness and metalness apart.** All three are BC4 in the files, often of different sizes, and the metalness is often 0 everywhere. Each stays a picture of its own: the file's blocks with the file's smaller levels (which end at 4×4 pixels; ours: the last block again down to 1×1). A map that is the same everywhere becomes a number. The GLB names them in the material's `extras.sw_maps`.
- **ORM.** Where one of the three has no blocks of its own, one image packs them, the way glTF wants:
  - R: ambient occlusion (81);
  - G: roughness (62);
  - B: metalness (63).

  It also serves as glTF's occlusion texture.
- **Emission.** Slot 86, unless it is black, or a crystal's mask (A9i).
- **Tint.** "Color Global Tint" becomes `baseColorFactor`; so does "color" where neither slot 1 nor slot 11 holds a texture (A9l).
- **Not used yet:**
  - an emissive multiplier above 1 (glTF's factor ends there), the emissive colour gradient (slot 89) where its row is not known or the shader uses it for something else (A9m), "Emissive Color Texture UV", the emissive Fresnel values;
  - layered terrain materials (their layers, `layered_*`);
  - subsurface and translucency;
  - VFX values.

**A9e. Effect overlays.** A mesh with a `vfx_` shader and no colour texture in slot 1 (slot 11 standing in for it, A9g, does not count) is an effect overlay, unless slot 11 colours it and its shader draws it opaque ("gbuffer") and slot 12 (the shape mask) is empty: then it is a part of the thing, such as the frame of `portal_glo012_stor` (HYPOTHESIS: 17 of the 1,442 materials the rule met). Opaque ones with a shape mask come out as plain sheets without it (`S05_WellofHatred_Skull_FX` covered the whole skull). Some blended ones are parts too (the mane of `mnt_stor065_horse`, the cape of `palM_stor189_TRS`, `lycander_WNG_mat_TEMP`), but neither the light in the shader's name ("_lit"), the materials' values nor how the mesh lies against the body tells them from shells, so they are drawn by their masks and gradients (A9n), or stay out where those do not read. An overlay is e.g. `vfx_actor_weaponShell`, the enchantment shell around a weapon. The game draws it only while its effect runs. A shader may have a name of its own (`worldboss_wanderingDeath_skirt`, `DEPRECATED_scos_environment_waterfall`, Inarius's wings) while its shader map leads to one of the `vfx_actor_blend` shaders: such a material is taken for an effect when it has a shape mask (slot 12), no slot 1 and the value "zSwitch Actor Color Method" (HYPOTHESIS; 278 materials of 20 shaders). `swprobe model` cuts its picture at half opacity, so there these surfaces look torn; the player blends them.

In the sample (`swprobe attach`), 226 of 2,717 drawn meshes at LOD 0, look 0 have a `vfx_` shader, and 225 of them have no colour texture. 38 of those are `weaponShell` and 14 are weapon trails.

`appearance_glb` leaves these meshes out when the model also has ordinary meshes. A model that is all effect still draws: plain, because its look comes from shaders that are not read. Before this rule, the shell drew as an opaque white skin over the shield and the sword's blade.

**A9f. Shadow proxies.** World props often carry a second, rough hull with a `shadowProxy...` shader (material `Global_Shadow_Proxy_Shrink_70`, shader `shadowProxyIndent`). The game draws it only into shadow maps, so `appearance_glb` always leaves it out. Without this rule, every rock of a scene drew a white box around itself.

**A9i. Crystals.** 268 materials use one of six `*_crystal` shaders (hero, cloth, item, mount); 267 of them have a slot 86 texture, and 191 of those textures have one channel (BC4): white where the stone is. HYPOTHESIS: a grey one is a mask, not light. The values beside it are "Crystal Mask Bias", "Env Emissive - Inner/Outer", "Env Highlight …" (the surroundings' reflection) and "Sparkling Emissive Multiplier". We leave such a mask out, so the stone keeps its colour, roughness and metalness. A coloured slot 86 still glows. The reflection's strength and the sparkles are not drawn yet.

**A9j. Empty shells.** The rogue's heads (`rogM_P00` to `P03`) carry a shell over the cheeks, chin and neck with the material `lambert1_skin`: shader `hero_opaque_hollow`, eleven texture slots, all empty. Other heads draw the same mesh as stubble with `hero_hair`. We leave it out.

**A9k. The light's strength.** HYPOTHESIS: the factor over slot 86 is "emissive multiplier" (1 when not listed) times "emissive color" (white when not listed) times "Emissive Texture Multiplier" (1 when not listed), at most 1: over it the whole colour is brought down. "emissive color lerp" is not used: on the items' own icons the record's colour is seen at lerp 0 (`Sword_stor140`, `twoHandBow_stor045`, `offHandFocus_stor032`) as well as at 1 (`twoHandAxe_stor046`), and what it leads to is not known. The scenery's shaders (`prop_def_gbuff_basic_emissive_*`) name the strength "Env Emissive Multiplier" (`Hell_Prop_FleshContainers_01_GlowPulse_VertAnim` 0.01, `..._GlowPulse` 0.15); not read, their slot 86 shone at full white: the staked bodies of Hell. HYPOTHESIS: it counts as the others do. "Emissive Multiplier - Day" (35 beside that 0.15) and the flicker's values are not used. The spider and plague hosts have a texture multiplier of 0: their slot 86 is the skin's translucency, and taken as light it drew grey bodies with white blisters. Before it every slot 86 shone at full white: the rogue's starting clothes (`RogM_stor214_TRS_mat`, multiplier 0.13) had white bands. `vfx_` shaders are left as they were.

**A9l. The light's colour.** HYPOTHESIS, three parts:

- "Emissive Color Source" 1 with a texture in slot 11 (1,379 materials): that texture is the light's colour, repeated as its `flUScale` and `flVScale` say, and slot 86 only its strength. "emissive color" is not used beside it: under a lightning's or a poison's texture it is often a leftover dark red or near black. Example: `Raider_acolyte_mat` (the drowned), `Raider_acolyte_emissiveColor`, multiplier 0.1; before, its arms shone white.
- A material without a colour texture (slot 1) has its "color" as the light's: the mage halls' lamp glasses differ in it (blue, red, amber).
- A factor over 1 is divided by its largest part, so a strong light keeps its hue.

**A9m. The light's gradient.** HYPOTHESIS: slot 89 holds a colour gradient, read along by the grey slot 86; "Color Gradient V" is its row. `DrySteppesHUBrazierStonePillarCoal` names row 1 of `witch_fireWave_fireOrange_gradient`, whose rows brighten downwards and run black, orange, white. Where no row is named, the gradient is used only if all its rows are the same (`Step_Lava_Gradient_Emissive`); if they differ, the light stays as it was. Shaders with a dissolve, an iridescent sheen or a colour noise are left out. The mask's own brightness is multiplied in as well, as the lamp glasses' gradient is white all along.

**A9n. Effect surfaces.** HYPOTHESIS: a `vfx_` material without slot 1 holds its shape in slot 12 (a grey mask), noises in slots 97 (or 94) and 98, and its colours in slot 11. How often each repeats is the slot's `flUScale`, `flVScale`. A value the material leaves out is its shader's own default (`ShaderDefinition.ptPasses[]`: `tUsedScalarMaterialValues`, `tUsedVectorMaterialValues`, `tUsedStaticBranchMaterialValues`, each `snoMaterialValue` with `flDefaultValue` or `vDefaultValue`; the shader is the shader map's `snoHighDefault`): "Alpha Noise Multiplier" is 2 there and "Color Gradient V" 1. The mask times the noises times "Alpha Noise Multiplier" and "Alpha Shape-Noise Multiplier" is the gradient's column, and with "Alpha Brightness Global" the opacity.

- **Alpha** = mask x noise 1 x noise 2 x "Alpha Brightness Global" x "Alpha Noise Multiplier"; "Noise 1 - Alpha lerp to white" and "Noise 2 - ..." bring each noise nearer to white.
- **Colour.** With "zSwitch Actor Color Method" = 2, slot 11 is a gradient: the column is mask x noises, the row "Color Gradient V". Of 5,654 such materials 90% name a gradient there; with other values 21% of 730 do, and slot 11 is drawn as a picture. "Color Intensity" multiplies it, and over 1 the whole colour is brought down.
- `appearance_glb` puts these together into one picture, up to 256 a side, which does not move.
- In play the unlit ones (`vfx_actor_blend_uber_unlit*`) get a material that does move: `viewer/vfx_blend_unlit.gdshader`, the same rule, with each slot's speed from its `ptTexAnim[0]` (`unk_803e8a7` along U, `unk_42b1708` along V; repeats a second: HYPOTHESIS) and the UV distortion of slot 105. "Color Global Tint" multiplies the colour in both. `effects.blend_unlit_by_mask` off brings back the reading before it. The lit ones (manes, capes) stand still.
- **Blending.** The shader record says how it is mixed: `ShaderMapDefinition.hOptionalShaderMapFields.snoMedDefault` names a `ShaderDefinition`, whose `ptPasses[].tRenderParams.arAlphaBlend` holds it. All ten `vfx_actor_blend_uber_*` shaders read have `eBlendOp` 1, `eSrcBlendFactor` 5, `eDestBlendFactor` 6. We read that as ordinary transparency, not added light (the numbers are those of Direct3D: HYPOTHESIS).
- **Not used in the picture:** the scroll of the noises and the UV distortion (105). **Not used anywhere:** "Alpha Dissolve" (as a threshold it ate the mane of `mnt_stor065_horse`) and the emissive multiplier.

**A9x. Walls that show when one comes near.** The barrier walls `fxKit_harmless_barrierWall_gidbinn_*_mesh` (materials 1929376, shader `vfx_actor_playerProximityBarrier`, and 1929563) hold "Player Proximity Distance" 2.5, "Player Proximity Alpha Power" -4 and "Player Proximity Color Power" 0.1. HYPOTHESIS, by the names and the sign: the alpha is times (distance from the hero / Player Proximity Distance) ^ Player Proximity Alpha Power, at most 1. So such a wall stands in full within 2.5 m, and at 5 m a sixteenth of it is left. Of 303 materials with "barrier" in the name three have a power under 0 (-4, -4, -10, all at 2.5 m); the others have 0 to 10 at 3 to 20 m, and by the same rule they would open where he stands: not settled, so they are drawn as before. Drawn by the moving effect surface's shader, the lit ones too (rule `effects.by_nearness`). Things of one model that stand near each other are drawn as one group; such a group takes these surfaces, and the other moving ones, by a copy of its mesh. The two noise factors (2.5 and 2.25 on the red one) are left out of the level here: with them all of it lay past the end of its gradient and the wall was one flat red; without them its veins and dark rim show (HYPOTHESIS: they are named "Alpha ...", so they are no part of the colour). Not used: the colour's power.

**A9y. Liquid in bowls.** The surfaces `environmentVFX_liquidSurface*` (shader `vfx_actor_unique_worldSpaceLiquid`: the bowls and vats of the markets) hold "water translucency", "water depth override", "Water Color Opacity", "World Space Texture Scale", a picture (slot 1) with a mask (19) and two bump maps (47, 48), each with its own drift. Drawn before as one flat opaque colour. HYPOTHESIS, by the names: what is under it is seen times the translucency to the power of the depth, the picture lies over it where the mask has it, by the opacity; "Color UV Type" and "Alpha 1 UV Type" 1 are the mesh's own UVs, else the place in the world. `viewer/liquid.gdshader`, rule `water.in_bowls`. Not used: the vertices' waves (slots 94, 99, 100), the distortion, the tint's alpha.

**A9z. The edge of a shell of light.** "zSwitch Actor Fresnel Alpha Method" is 0 (no edge), 2 (most of those that have it) or 1 (rare). With it the alpha is times ("Fresnel Slope" * f) to the power "Fresnel Power", held to 0..1, where f is how squarely the surface faces the eye with "Fresnel Inverse" 1 (the shells of fire round braziers and lamps, tornados: soft at the edge), and one less that with 0 (shields, blisters: they show at the edge). HYPOTHESIS: the formula, by the names and by which effects have which value; method 1 is read as 2; "Fresnel Double Sided" and the edge of the emissive and of the colour are not used. Rule `effects.edge_fade`. Before, such a shell stood as a full bright body. The models' still pictures do not have it.

**A9p. Ghosts.** Shaders with "ghost" in the name (`monster_ghost2`, `mount_ghost`, `resurrect_ghost`, `actor_transparent_ghost`) carry `Ghost_Color`, `ramp_color_low`, `ramp_color_hi`, `ramp_color_mid_pos`, "Ghost Alpha Fresnel Power", "Ghost Alpha Scalar", "Ghost Emissive Fresnel Power" and "Ghost Emissive Intensity". How they combine is a HYPOTHESIS by these names (`viewer/vfx_ghost.gdshader`): the picture's brightness runs along the ramp, the rim shines in the ghost's colour, and the alpha is the rim's, thinned by the noise in slot 97. The most a ghost covers and how bright its body is are ours (rules `effects.ghost_alpha`, `effects.ghost_light`).

**A9v. Blocks of haze.** The shader `vfx_actor_unique_volumetric_gradient_mesh` (material 678341, the 5 m cube `environmentVFX_volumetricCube` of the mage halls) has values and no texture: `color`, `emissive multiplier`, "Alpha Brightness Global", "Alpha Soft Distance", and a contribution and a power each for depth fade, fresnel and the X, Y and Z alpha. Drawn by `viewer/vfx_volume.gdshader`. HYPOTHESIS, by the names: every term is its value to its power, lerped to 1 by its contribution, and the alpha is their product; the Y and Z terms run from 0 at the low side of the mesh's box to 1 at the high side, the X term from 0 at both ends to 1 in the middle.

**A9w. A light by the time of day.** A material's value may name a curve (`nPathValGraphIndex`, into `arMaterialScalarGraphs` or `arMaterialVectorGraphs`). HYPOTHESIS: with `dwFlags` 0x1000 (none of them has a `flDuration`) the curve is read at the time of day, from midnight, and stands in the value's place; one that ends at noon goes back in the afternoon, as the lights' do (docs/09 W7). `Frac_Buildings_Glass_Window_A`: "emissive multiplier" 6.4 in the value, by its curve 0.4 from evening to morning and 0 from 7 to 17 o'clock; `Zak_Ext_Window_Large_A`: "emissive multiplier - Sun" 4 at midnight, 22 at noon. Read for the values of A9k; the model carries the colour of each hour (extras `sw_day`), `viewer/day_glow.gd` sets it. HYPOTHESIS: under a shader with "glass" in its name slot 108 is a mask of the light: the panes, without the lead between them and the broken ones; slot 86 is plain white there. Not used: "emissive multiplier - Sun", the curves of materials without the flag (they go by a time of their own).

**A9ab. The colour a glass lets through.** The lamps of the sunken halls (`SoDun_Glass_Orange_Dyn` 688420, `SoDun_Glass_Red_Dyn`) have plain white in slot 86, a mask of panes in slot 108 and "emissive multiplier" 6.4: with A9w alone they shone as the mask itself, black and white. The colour stands in "Translucency Color" (orange 1, 0.47, 0.17; red 1, 0.02, 0). Shaders `*_def_gbuff_glass` list that colour and no "emissive color"; `..._glass_simple` list both. The same window is twice in the files with the same pictures, `Frac_Buildings_Glass_Window_A` (simple) with "emissive color" 0.4098, 0.1450, 0.0564 and `_B` with the same numbers in "Translucency Color": so it is the colour of the light in slot 86 wherever the shader has no "emissive color". The rule goes by the shader's record, not its name. 63 materials of solid shaders have a colour here that is not white (58 glasses, 5 of ice and thin skin). Not used: "Translucency Intensity", "emissive multiplier - Sun".

**A9ac. Shaders that paint nothing.** HYPOTHESIS: a shader whose passes are all of `eRenderLayer` 0 or 14 (34 aside) and name neither a texture slot (`ptResourceSlot`) nor a material value has nothing to paint with. Of the shaders worn by models these are `fxMesh` (27 materials; a mesh that effects start from, named by 3,561 appearances, where the look's `dwFlags` mostly hide it already (A7a): of 181 taken one in twenty, 3 showed it), `DoNotRender` (58 appearances), `Collection_fxMesh`, `invisibleWithShadows`, `scene_def_gbuff_emitAmbient_Sun` and the shadow proxies of A9f. Where such a part was shown it came out white over the model; they are left out. The same is done with two see-through shaders we cannot draw yet, when no colour is named: `..._Keyhole` (the faint light where a quest's thing is to be put: "Alpha Brightness Global" 0.05, "Color Intensity" 0) and `Obscurer` (a dark in the films).


**A7c. The materials of a kind.** `ptAppearanceMaterials[].ptSOAs[].arVariantMaterials` is a list by `ActorDefinition.eVariantType`: an actor of that kind wears that material in place of `snoMaterial`, where the list has one. By the names of the materials: 1 Scosglen, 2 Fractured Peaks, 3 the Dry Steppes, 4 Kehjistan, 5 Hawezar (bandits and the drowned count otherwise), 9 fire, 10 lightning, 11 cold, 12 poison, 13 shadow, 14 a spectre, 15 blood, 16 tainted, 18 to 27 the goblins of each treasure. 416 appearances have such a list, and 1,082 actors (1,060 of them living) find their kind in it: the skeletons of each element, the cultists, the goatmen and bandits of each region. All wore the first material. The kind travels in the number of the look, above its low 16 bits (`appearance.h` `look_variant`), so the kept models of two kinds have two names.

**A7e. What a look wears.** `ptSOAs[look].snoEffectGroup` (2,116 appearances: the armour of the classes, 300-odd weapons, 195 mounts, trophies, portals; 791 actors wear one, 158 of them monsters) is an effect group that plays about the model as long as it has that look: wisps, fire along a blade, eyes that glow. Only of a part that is drawn (`dwFlags` bit 0): the barbarian's bare body names an emote's effect on a part that is not. The exporter writes the groups into the root node's extras (`worn_effects`, `appearance`); `viewer/worn_effects.gd` plays them through `state_looks.gd` at the model's own hardpoints, on the hero, on what he holds, on mounts and on monsters. OURS: the 8 nearest (`effects.worn_most`) within 30 m (`effects.worn_reach`). Cost: about 1.2 to 4 ms for a choice among 320 models, twice a second; with the few a scene has, nothing to be seen. Not shown: in the wardrobe and on the inventory's doll, and on scenery drawn many at a time. Check: `check_worn_effects.gd`.

**A7d. A material laid over.** `ptSOAs[].snoOverrideMaterial` names a second material for the part: 2,542 entries on 300 appearances, 449 materials, 2,228 of the entries on parts the look draws. It is worn with its look: all but 51 entries stand in looks other than the first, which a `TriggerEventChangeLook` puts on (a death by each kind of damage, a beast that comes or goes, a boss's turn). HYPOTHESIS: what it leaves out is the first material's; its shader and every picture and value it names stand in their place (`override_death_holy` names two pictures, a light and a mask, and no skin). 17 entries name no first material and a few the same one twice: there the one of the part's first look lies under it (HYPOTHESIS).

Its values go along curves (`nPathValGraphIndex`, the curve in the value's place) over `flDuration`, 0.24 s for holy light, 2 for fire, 4 for poison, 5 for shadow. HYPOTHESIS: the time begins as the look is put on, the end stays, and with `dwFlags` 0x800 it begins again.

2,101 entries on 246 appearances are of shaders that dissolve (`monster_opaque_skin_layeredDissolve` 1,494 on 236 appearances, `monster_opaque_dissolve` 488 on 116). HYPOTHESIS, `viewer/laid_over.gdshader`:

- "Alpha Dissolve" is a threshold: what shows is where the picture of slot 94 is under it. 1 is the whole body and 0 none: it goes up in materials called `..._teleportIn` and down in `..._teleportOut`; and `fallen_lunatic_death_suicide` (0.4, standing still) has a picture that is black but for the chest and an arm, torn to threads. A picture of an sRGB format is brought to linear first (holy light: 0.70 of the skin at the start instead of 0.25).
- Inside that edge lie three bands, each as wide as its "Dissolve Layer n thickness" (below 0), one after another, of "dissolve layer n color", which shines by "Dissolve Emissive Intensity": 3.7 to 0.16 for holy light, 0 for a wound, whose bands are blood.
- "Character Dissolve" is the same threshold in the shaders without bands; the picture is then slot 46 mixed with slot 94 by "Character Dissolve Swipe" (1 in fire, which ends at 0.3 and leaves a third; 0.46 to 0.7 in deaths called `lowerBody`, where slot 94 runs from top to bottom).
- "Dissolve UV Method" 0 is the mesh's own UVs: `override_material_death_shadow_DissolveUsesUVs` differs by it from its twin, which has 1. HYPOTHESIS: 1 lays the picture by the place on the body at rest, from three sides; OURS: once a metre (rule `effects.laid_over_repeats`).

The skin is taken off what the same look switches on under it, flesh or bones. The model (`model_export.cpp lay_over`) keeps the merged material, the two pictures and 64 moments of the values in its extras `sw_over`; `viewer/laid_over.gd` starts their time where a look is put on (a death, a thing that breaks, a thing thrown out, an effect group's change of look; rule `effects.laid_over`). One whose light alone changes goes by the same shader without dissolving.

Not drawn: `dwFlags` bit 1 of the entry (665 of 2,542; not known); "Dissolve" of the see-through overlays; the changes of a look that a body wears from the start or in a cutscene (they stand in their material's strongest light); the hollow's second layer (slots 13, 48, 113, 202 by the mask of slot 221, "Hollow Mask"); "Death Darken Multiplier" 0.6 over "Death Darken Duration" 1 s, which every monster's shader has; slot 97 of the layered shader. Ten of the 449 still lie white on some part, for what is under them has no colour picture either (a knight of a cutscene, the wings of two bosses, a brute of the last dungeons). Not sure: a death by shadow begins with about a quarter of the skin, by its numbers (0.458 against a picture of 0.56 in the middle). `snoEffectGroup` of the same entry: A7e.

**A9ad. Gems and liquids.** Their shaders read no picture of colour. A gem's colour is "Gem_Color" (`VendorGem_Amethyst_mat` 0.04, 0, 0.04: nearly black), and "Gem_Translucency_Color" (0.57, 0.33, 0.54) is taken for what shows with the light behind it (HYPOTHESIS; the engine's backlight, extras `sw_behind`); so are "Liquid Color" and "Liquid Surface Color". "Gem_Roughness_Mult" goes over the roughness picture, and "Gem_Use_Roughness_Texture" 0 leaves the number alone. What a material leaves out is its shader's default. 57 gems and 21 liquids on 100 appearances were white. Not drawn: the gem's gradient and its "Env Emissive - Inner" and "- Outer", and the level, waves and glow of a liquid (the whole glass is full).

**A9ae. What bends the picture.** A pass of `eRenderLayer` 4 bends what is drawn already, one of 23 blurs it. A shader with no other pass (34 aside) has no colour: `vfx_actor_blur`, `vfx_actor_distortionSphere_singlePass`, `vfx_actor_distortion_singlePass_masked`, `vfx_actor_post_motionBlur_uvDist` and three more, 325 materials on 247 appearances, 31 placed in the world. They were opaque white wherever the model was not a particle's; now the model is made without them (as A9ac). The bending itself is NOT DRAWN.

Five shaders have a colour pass (layer 1) besides, and a strength at the edge for each, "Fresnel Color Power" and "Fresnel Distortion Power": `distortionSphere_lit`, `vfx_actor_distortionSphere`, its `_hitflash`, `particle_actor_shockWave` and its `_am2x_doubleSided`; 48 materials on 42 appearances. The wave of a barbarian's blow (`barbarian_bash_cast_distortionSphere` 219121) is one: a dim grey picture, a fifth of a second of alpha, and we drew it as a solid ball that heeded neither. HYPOTHESIS: the colour is slot 1's, its alpha is `facing ^ Fresnel Color Power` (the edge's share when "Fresnel Inverse" is 0) times "color pass alpha multiplier", and "Emissive" is how much of it shines by itself (`viewer/vfx_ball.gdshader`, rule `effects.balls_fade`). Without a picture in slot 1 it only bends. Carried by a particle, the two called `vfx_actor_distortionSphere...` stay undrawn, as before.

**A9ag. Lava and deep ice.** Shaders of several flows or depths have no slot 1. HYPOTHESIS, simplified to one layer: the colour is slot 11's or, when that is empty, slot 13's, laid as often as that slot says; the lava's normals are in 47 and 48, its light in 201 (`procgen_lava_monster_opaque_pbr_rock`), and the flow without one (`procgen_lava_monster_opaque_pbr`) shines by its own colour. The lava beings of the later dungeons (19 appearances: the woodwraith, the khazra brute, the maggot) and the ice about the soulstone were white. Not drawn: the flowing, and the mixing of the layers by noise.

**No shader at all.** 681 materials name none: 656 are encrypted and worn by nothing, and 25 readable ones (24 of them on 80 appearances, mostly `eyeShadow_mat` and `eyeLash_mat`) were drawn white over the eyes. They paint nothing now (A9ac).

**A9ah. Pictures the shader brings.** What a material leaves empty, its shader fills (`ShaderDefinition.ptPasses[].tDefaultTextures`). The ten materials of `SwarmerSeed_smp` name no picture at all: the seed is the dark of its "Color Global Tint", and now has its shader's normals (slot 47, `Hatred_Goop_normal`) and light (201, `SeedSwarmer_mask`, by "emissive color"). HYPOTHESIS. Not drawn: the rim ("Fresnel Color"), "Reveal". `waterfall_blend_...` (two materials) was solid white: it is an effect surface as in A9n, its mask in slot 12 and noises in 97 and 98, white by the shader's slot 11, as strong as "Alpha Brightness"; it stands still, and slots 94, 105 and 106 are left out. `hollow_monster_opaque` was white where it is laid over (A7d); one without a slot 1 and with nothing under it has the colour of slot 13.

**A9ai. Another shader for the whole body.** A third of the shader maps (582 of 1,446) hold `arShaderOverrides[]`: for a number, `dwShaderMapOverride`, the shader that stands in for their own. The shaders' names say what the numbers are: 0 frozen, 4 and 17 ghosts (`player_ghost`, `npc_ghost`), 7 and 45 stealth, 8 shadow-enchanted, 18 to 19 and 33 to 42 weapons by their element (the player's, then the monsters'), 23 to 26 demonic and bloody, going in and out, 44 keyhole, 46 blood rain, 47 charmed, 63 golden, 70 the spirit realm, 92 frozen ferrofluid. An actor names one in `dwDefaultShaderMapOverride` (1,616; 5 and 6, which the scenery's shaders have for themselves, on two of three; 17 on 110: the lost souls and wandering souls). We draw two sorts (`igc_materials.gd overridden`, rule `effects.shader_overrides`): the ghosts, by the ghost's material with that shader's own values, without a shadow; and `DoNotRender`. OURS: the ghost's colour, for `npc_ghost` names none. The others keep their own surfaces: how they look is in compiled code. Powers and effects name numbers too (23, 24, 1, 8, 21 the commonest; no ghost among those read): not used. `sno...BaseShader` is the shader an override was made from, `bDisableShaderEffects` (28 maps) is not used. Check: `check_shader_overrides.gd`.

**A9p. Sheets laid on the ground.** The roads of the open world are not ground layers: they are meshes of the scene's own appearance (69133 for `Sanctuary_Eastern_Continent_N07_E01`: 8 pieces of about 12 m, each with one picture from edge to edge). Their shader is `scene_def_gsoft_basic_vtex`, and slot 19 holds a mask, white along the middle and black at the edges. In a sample of 9,299 materials all 100 of this shader have slot 19 (roads, paths, deep snow, blood). HYPOTHESIS: the mask's red is the sheet's alpha; the colour texture's own alpha is something else (255 everywhere on dirt roads, the stones' height on cobbles). Drawn without it, a road was a slab with a sharp edge, cut off where one kind meets the next. The sheet's edges lie deeper than the ground (in 69133 by 0.4 m on average at the picture's sides, the middle 0.05 m over it), so it also fades out over `Env Soft Alpha Distance` metres (0.25 on most) of what is under it; HYPOTHESIS: `(distance / Env Soft Alpha Distance) ^ Env Soft Alpha Power`, drawn as the engine's proximity fade with the same middle. Not done: `Env Blend Bias` and `Power`, and the same fade of the `gsoft` materials that have no mask (heaps of rubble, snow on roofs), which stay opaque. The dissolving shaders are left out.

**A9q. See-through surfaces fade by their vertices.** The alpha of a mesh's first vertex colour (semantic 7) says how much of it shows there. `Step_Steam_A` (217314, shader `actor_transparent_fogEXT`), the steam in the hills about Clocheen, has 0 at every edge and 255 inside; drawn without it the steam was a white sheet with sharp edges. In every 24th and every 12th model of the game no see-through mesh is 0 all over: they are 255 throughout, or go down to 0 (about one in seven, armour flames and portals among them). The exporter writes that alpha as `COLOR_0`, with the colour left white, for its red, green and blue are 0 on many. HYPOTHESIS: it multiplies the picture's alpha. Only where the shader's name or the effect rules (A9n) make the surface see-through: the `gsoft` family (A9p) uses the same alpha for something else (`..._hatred_defaultGsoft` has it 0 all over a solid thing). Rule `effects.vertex_fade`.

A fog's picture is also shown by "Alpha Brightness Global" of its record (0.65 on that steam, 0.2 on `Step_Clouds_02`); HYPOTHESIS: a factor of the alpha, for `actor_transparent...fog...` shaders only (rule `effects.fog_alpha`). Not used: a fog's second picture (slot 11), the scroll of both, and the scalar called "value". Other `actor_transparent` surfaces with that value (eye shadow 0.2, eye lenses) stay as they were.

**A9o. Zones.** HYPOTHESIS: shaders with "multimat" in the name (`scene_def_gbuff_multimat`, `prop_def_gbuff_multimat` ...) keep no colours in slot 1 but a mask of five zones, with "MultiMat_Albedo_00" to "_04", "MultiMat_Roughness_.." and "MultiMat_Metallic_.." as the zones' own. Zone 00 is where the mask is black, 01 to 04 are its red, green, blue and alpha, each laid over the ones before. `Cultist_BooksCol_mask` shows it: the pages are green and 02 is a paper's beige, the fittings are in alpha and only 04 is metal. Drawn as a picture, the books were pure green, blue and red.

**A9g. Layered world materials.** Rocks and cliffs use `scene_def_global_layered_*` shaders. These have no colour texture of their own (slot 1), only:

- slot 3: the mesh's own normal map;
- slots 11, 47, 112: layer 1's tileable colour, normal and roughness;
- slots 13, 48, 113: the same for layer 2;
- slot 108: a mask.

Scalars such as `layered_tiling_1` (3 on `Scos_Rock_Large_A2`) set the tiling. Our reading: the colour is layer 1's slot 11, repeated `layered_tiling_1` times over the UVs (written as `KHR_texture_transform`). The shader never looks at slot 1 for the stone, though a few materials name one. Layer 2 is drawn over it by the player (`viewer/layered_snow.gdshader`), with its own normal (slot 48) and roughness (113).

Two sets of values look alike. `layered_directional_bias_2`, `_power_2` and `_vector_2` say where layer 2 lies: weight = saturate((dot(normal, vector) + bias) × power). The ones without `_2` are a colour laid by direction over the first layer. The one-layer shader (286042) has them alone, and in the two-layer one `Env Use Directional Color` turns them on (default 0). What a material leaves out is the default in its shader's record (227500).

HYPOTHESIS, how the rest goes together:

- the mesh's own normal (slot 3) turns the weight too and stays under the layer;
- half a weight goes by the height of layer 1 (the alpha of slot 11), by `layered_directional_height_intensity_2` and `_invert_2`;
- the mask's red is the curvature: `layered_edge_color` goes on by ramp(min, max) of it, `layered_cavity_color` by that of 1 − red, each laid over the stone by its opacity (the materials set an opacity for white too, which a product would not show);
- the mask's green is the hollows' shade, its blue holds layer 2 back by `Env Directional Blend Mask1B Influence`.

Layer 1's own normal and roughness (47, 112) and the edges' and hollows' roughness are not used yet.

**A9h. Level helpers.** Two kinds of model are never drawn:

- **Invisible materials.** Scenes ask `UberKit_Cube_4m`, a grey-box cube, for its look 8, whose material is `UberKit_WallABlue_Invisible`. A material named `..._Invisible` is not drawn. Before this rule, 226 such cubes in one town scene drew as blue grid boxes over the houses. An actor can stand for the same cube: `UberKit_Invisible_Cube_4m` (50099) names that look itself, and so does its marker (docs/09 W3b).
- **Materials with bit 8 in `dwFlags`.** HYPOTHESIS: not drawn either. Of 15041 materials (every seventh) 8 have it: `ShadowBlocker_Cube_4m`, three `Global_Shadow_Proxy_...`, `Skov_Canopy_Bare_Shadow_02`, two shells of portals, and `UberKit_WallABlue`; so have the `Nav_Collision_..._Invisible` ones. `UberKit_Cylinder_Str_4m` in look 7 wears it in the mouth of a world boss's portal at (-604, -47): it drew as a blue disc with a grid, 12 m wide.
- **Marks and rims without a picture.** HYPOTHESIS: a material that names no texture and whose shader is `..._highlight_only` is the light round a thing pointed at (`Ancients_Prop_Lilith_BloodPetal_highlight_mat`, over the petals 761337); one whose shader is `..._global_vtex_...` is a rim drawn in the picture of the ground under it (`Waypoint3_VTex`, round the waypoint 372072). Both came out white; neither is drawn, so the ground shows in the rim's place. Models with them that were kept before are made anew.
- **Shadow blockers.** An appearance named `ShadowBlocker...` only casts shadows, and one named `Ambient_Light_Blocker...` only keeps the ambient light out of a room, so both are left out whole.

## A10. Cloth

A sub-object with `ptClothData` (an external array, one entry) is a cloth proxy. It is not drawn: rule A6a hides it, because it has no material. It holds particles for a cloth solver.

**Particles:**

- `clothDataMirror.vertexCount` and `kinematicCount`, and `name` as bytes, e.g. `goatman_melee_loin`;
- `ptBindVertices` are model space, xyz plus w (unused); `ptInvMasses` is 0 for kinematic particles;
- the arrays are `vertexCapacity` long: only the first `vertexCount` are used.

**Kinematic particles** come first and follow the skeleton:

- `ptDriverMap[skeleton bone]` gives a driver index, or 0xFFFF for none;
- `ptDriverInfluences` gives 4 drivers per particle, with `ptWeights` (4 per particle).

**Constraints:** `ptConstraintIndices` holds pairs of particles, with `ptConstraintLengths` one length per pair. The warp, weft, shear and bend clusters (`start` and `endIndex`) cut that list into groups. Each group is filled up to a multiple of 8 with the pair (vertexCount, vertexCount). These padding pairs are skipped. The goatman's loin has 37 of 96, its skulls 10 of 16.

**Skeleton bones that follow particles:**

- `ptFollowerIndices[particle]` is the bone, or 0xFFFF for none; these bones skin the visible cloth;
- `ptTangentIndices[particle]` is a neighbouring particle, which gives the bone's direction (our reading).

**A10c. Tethers.** Each simulated particle has a chain:

- `ptParentIndices[particle]` is the next particle towards the kinematic ones, or 0xFFFF;
- `ptKinematicRoots[particle]` is the kinematic particle at the end of that chain;
- `ptAttachmentLengths[particle]` is the length of that chain at bind;
- `ptLevels` counts the steps.

This holds for 7,780 of 7,780 particles with a root in the sample. Our reading: the particle may not move farther from its root than that length. That is a long-range tether, and it keeps a long skirt from stretching under the game's strong gravity: Lilith's skirt has gravity −25 and stretching stiffness 0.25.

**Collision:** `ptCapsuleDefs` and `ptPlaneDefs` sit on skeleton bones (`boneIndex`, `localTransform`, radii, height). **A10b. Capsules.** In `localTransform` the two fields are stored the other way round:

- `q` holds the centre in the bone's space (xyz, w = 0);
- `p` holds the rotation, a unit quaternion.

The capsule is a segment along its local X, `height` long. `radius1` is at its −X end and `radius2` at its +X end.

On Lilith's skirt, the thigh capsules show this:

- the centre sits half way down the 1.0-long thigh bone;
- X points down the bone;
- `radius1` = 0.25 is at the hip and `radius2` = 0.2 at the knee.

Over the sample, X lies along the bone (|cos| > 0.9 towards its longest child) for 796 of 1,100 capsules on bones with children. The other 304 were not looked at one by one; on Lilith, the misses are on bones whose only children are short helper bones.

**Tuning:** the sub-object's material, for a given look, names a `snoCloth`. That is a ClothDefinition (group 11), holding only `tClothTuning`: gravity, stiffnesses, iterations, damping, drag and wind. The goatman's loin cloth has gravity (0, 0, −31), 1 iteration, drag 0.2 and stretching 0.72.

Measured (`swprobe attach`, a sample of 1,490 appearances; 14 unreadable):

- 132 have cloth: 223 pieces, 10,123 particles;
- in all 223, the kinematic particles are exactly the first `kinematicCount`, the ones with inverse mass 0;
- 27,189 of 29,018 constraint lengths equal the bind distance of their pair (within 1%); the rest are rest lengths that differ from the bind pose;
- 6,969 of 7,048 follower bones sit on their particle at bind;
- 19,932 of 19,932 weighted drivers and 1,144 of 1,144 capsules name skeleton bones;
- all 223 proxies have a ClothDefinition in at least one look (276 look slots in all).

On the goatman (`Goatman_melee`):

- the 18 bones that no animation drives (`nClothBoneCount` 18, indices 83–100) are exactly the follower bones of its two pieces;
- the loin piece drives 15 of them and the skulls piece 3.

SOURCE: definitions.json field names. The meanings are ours, from these measurements.

**A10d. The cloth's own terms.** 17,052 ClothDefinitions read whole, and 525 pieces of 314 models. `cloth_modifier.gd` and the native module (`sw_pose.h`) do the same by them; the rule `cloth.by_record` puts back the hard threads from before. HYPOTHESES, by the names and by how the numbers go together:

- `flStretchingStiffness` (warp), `flHorizontalStiffness` (weft), `flShearStiffness`, `flBendingStiffness`: the share of an error mended in a sixtieth of a second, each for the constraints of its cluster (commonest .8, .5, .1, .1); `flAttachmentStiffness` the same for the tethers. By these alone a thread grew to 3.4 times its length on our solver, so OURS: `cloth.stretch_most`, no warp or weft thread is left longer than 1.1 times (after the rounds of a step a few are still up to 1.7);
- `flBlendHertz` and `flBlendDampingRatio`: a spring to the place the animation has for the particle, times `ptBlendWeights`; `flBlendHertzAdd` more of it next to the held particles, by `ptLevels`;
- `flAnimBlendFraction` or `ptAnimBlendFractions`, the greater: how much of the animation is in where the cloth ends; `fIsStatic` (3 records): all of it;
- `flSkinOffset`, `flSkinExponent`, `flSkinStiffness` (1,394 records): how far from that place it may go, and how hard it is pulled back;
- `flBoneTrackingFactor`: the share of its bones' way it goes along with, as `flActorTrackingFactor` is of the actor's;
- `vSelfWind` a wind of its own in m/s, `tSelfWindAmplitudeRange` and `tSelfWindFrequencyRange` the gusts on top, `flWorldWindStrength` its share of the weather's, `flWindFactor` and `flLiftFactor` the air's hold along its way and across it, `flDensity` the weight against it (OURS: our air is meant for the commonest, 2);
- `flFrictionScale` times the friction of the capsule or plane, `fUseShapeCollision` 0 (204 records): no capsules; `ptPlaneDefs` (62 pieces, 45 on the first bone): the cloth stays on the side of the plane's Z, which is the ground under a skirt;
- `flExplosionFactor`: its share of the forces of effects (docs/14 E6).

Over 60 real models at a run of 6 m/s with a turn, old and new: jitter .084 and .071 m at most, farthest from rest 1.37 and 2.0 m, threads 1.14 and 1.28 times as long in nine of ten pieces.

**A10e. Other terms at other times.** The same piece goes by another ClothDefinition for the viewer's large pictures (`snoHighQualityClothOverride`), on a mount (`arMountedClothOverrides`, by its kind), while a clip plays (`arAnimClothOverrides`, blended over `flBlendTime`) and by two events of effect groups: `ChangeClothParameters` (367; a part by `szSubObjectName`, the hash of its `dwSubObjectHash`, 0 for all; without a record it goes back to its own) and `RelaxCloth` (237: so many steps at rest, so that a cloth does not flap after a leap to another place). The cloths of cutscenes' actors move by the same code. Cost: a film with 11 pieces, 1.5 to 2 ms a frame; a relaxing 38 ms, spread over 5 frames. Check: `check_cloth_events.gd`.

Not used: `eSolverOverride`, `eBendModel`, `fFlatten`, `flImpulseCap`, `flImpulseFactor` (the same in all), `dwFlags` and the eight `unk_...`, whose meaning is not known; `snoAmbientSound` is empty in every record. Check: `check_cloth_terms.gd`.

**A10f. What else an appearance says.** `tFoliageSettings`: the rush of trees (`snoAmbientSound`, 426) and the rustle of a bush one walks into (`snoSoundDisturbed`, 474), `viewer/foliage_sound.gd`. HYPOTHESIS: one rush for each kind of tree, from the nearest; a bush is as wide as `flRadiusRatio` of its `wsBounds`. OURS: two kinds at once (`sound.foliage_kinds`). `snoSoundImpact` (450, all one sound): HYPOTHESIS: the hero's blow on the nearest plant before him, as it lands; OURS: half a metre of trunk, no blow from afar (`sound.foliage_struck`). Its spring (`flFrequency`, `flDampingRatio`, `flMaxOffsetFactor`, `flRadiusRatio`, `flExplosionFactor`): docs/09 W7k. `flMinimumImpactThreshold` (5 in nearly all) is not used: in what measure it is given is not told. Cost: a tenth of a millisecond four times a second; a chunk's settings are read once, 0.2 to 0.5 s on the worker, and kept on the disk. About one loop in eight does not play: its sound names no bank of media. Check: `check_foliage_sound.gd`. `arLookVariantMap`, `dwLookVariant`: docs/09 W2d. `ptSpeedTreeWind` (2,360): docs/09 W7j.

Not used: `flLODDistanceMultiplier` (10,302; the world has no levels by distance to stretch); `snoFusedPrefab` (501: which prefab the model was made of); `arBaseAppearanceTextureOverrides` (35: masks of fur); `flDeformationScale` (4).

## A11. Hardpoints

`tStructure.ptBoneData[0].ptHardpoints[]` holds:

- `tInfo.dwHash`: the name's hash;
- `nBoneIndex`;
- `transform` (`q`, `wp`) in model space at bind;
- `bIgnoreParentOrientation`.

Of the 964 hardpoints in the sample that sit on a bone, 871 lie within 0.5 of that bone's bind position. Model space fits that; bone-relative space would not.

**A11a. Names.** The hash is DJB2 of the lower-cased name, as for GBIDs. 118 known `hp_` names, kept in `core/src/game/hardpoint_names.h` (names only). In the sample they name 2,654 of 3,981 hardpoints. The most common are `hp_chest`, `hp_ui`, the weapon's blade and handle points (base, centre, tip), `hp_head`, `hp_center`, the hands, feet and weapons. Some distinct hashes stay unnamed (57 in a first sample of 1,361). On the goatman, 47 of 52 are named.

## A12. Actors and add-ons

An actor (group 1, ActorDefinition) shows `snoAppearance`. `arActorAppearanceAddOnEntries[]` (`gbidAddOnType`, `snoAppearance`, `dwShaderMapOverride`) adds further appearances. Measured on the goatman's add-ons (`_malignant`, `_hatred`, `_brambles`): each has a skeleton of 101 bones, so it is drawn on the model's skeleton. In `_malignant`, 18 of them have other names than the model's cloth bones (83–100). Its mesh is an effect shell around the body; with our material it draws as an opaque white overlay.

Over all of group 1 (`swprobe attach … actors`, 40 s):

- 61,821 actors over 31,639 appearances;
- 1,212 actors have add-ons, 2,865 add-ons in all;
- `Goatman_melee` is shown by 31 actors.

The actor also has `flAttachmentScaleFactor`, and its trigger events carry `tHardpointLinks`: that is where effects and attachments meet hardpoints. Not read yet.

SOURCE: definitions.json field names; the measurements are ours.

## A13. Weapons

**A13a. From item to model.** An item (group 73, ItemDefinition) names:

- `snoActor`, its actor (group 1);
- `snoItemType`, e.g. `Sword` or `Shield`, with `eWeaponClass`.

That actor's `snoAppearance` is the weapon's model.

NPC actors list what they hold in `ptNPCData[0].ptLoadOuts[]` (`snoMainHand`, `snoOffHand`). Over all of group 1 (`swprobe attach … actors`):

- 787 actors have loadouts, naming 174 distinct items;
- all 174 resolve through their actor to an appearance.

Most of these NPCs show `npcM_base_invisible`: their body is built from NPC components (A14). Monsters such as the goatman have no loadouts.

**A13b. Where a weapon is held.** A weapon model has no skeleton of its own: 2 bones on the staff, 0 on the shield. Its hardpoints sit along +X from the origin, which is the grip. For example, `2HStaff_Unique_AF_001` has `hp_handlebase` at x = −1.33 and `hp_bladetip` at x = 0.95.

The weapon is placed with its origin and axes on the holder's hand hardpoint:

- the main hand on `hp_rightweapon`;
- the off hand on `hp_leftweapon`, then `hp_lefthand`.

The goatman's `hp_rightweapon` and `hp_leftweapon` sit on weapon bones (68, 43) with an identity local transform. Those bones rest at the origin; the animation brings them to the hands.

`hp_shield` exists too. Placed there, the goatman's shield (`1HShield_Rare_Generic_004`) turns its straps outward; on `hp_leftweapon` its face (+Z) looks outward. So shields go on `hp_leftweapon`, with `hp_shield` only as a fallback. This was checked on two models:

- the goatman;
- the Scosglen guard (A14) in `npcM_combat_1HSSHD_attk_idle`, where the shield sits on the left forearm, face out.

Weapon bones move only in animations made for that weapon. In the one-handed sword idle (`npcM_combat_1HS_attk_idle`), the guard's left weapon bone stays at the origin, so the shield lies at his feet.

The item type and the item's actor have hardpoint offsets (`tHardpointOffsets`, male and female per class). For the staff and shield types and the shield's actor they are empty, so they are not applied yet.

## A14. NPC bodies

An NPC actor's `snoAppearance` is often a bare skeleton, e.g. `npcM_base_invisible` with 186 bones and nothing to draw. `ptNPCData[0]` holds:

- `snoNPCComponentSet`: group 2, NPCComponentSetDefinition;
- `tGeneratedLooks[]`: each look has `arComponents`, one component id per type.

A set with components whose single appearance has no type in its name (npcF_valtha, set 1043097: one component id for all four types) is a whole person too: that appearance is worn as it is.

The set holds:

- `arAppearances`: the parts, named `<set>_<NN>_<TYPE>`, e.g. `npcM_scos_hunter_01_HED`;
- for 4 component types, `arNPCComponentIdsPerType` and `arNPCComponentStylesPerType`, in step.

**Types.** 0 is the head (`HED`), 1 the torso (`TRS`), 2 the legs (`LEG`) and 3 the helm (`HLM`). Measured over all 255 sets (`swprobe npcsets`): where exactly one part's set of `NN` numbers equals a type's styles, the match is

- type 0 → `HED` 30 times (2 others);
- type 1 → `TRS` 17 times (1 other);
- type 2 → `LEG` 9 times (1 other);
- type 3 → `HLM` 28 times (2 others).

The other sets are ambiguous: many have only style 1 for each type.

**A body:**

- for each type, take the look's component, or with no look the type's first one; a component of 0 means none;
- its index in the type's id list gives its style;
- the part is the appearance of that type whose `NN` is the style, else the first of that type.

Measured on 600 NPC actors (`swprobe attach … actors`):

- 2,099 parts (heads 524, torsos 549, legs 516, helms 510);
- every component id is in its set;
- for 2,082 parts the `NN` is the style.

Over all of group 1, 3,405 actors have a component set, and 1,435 of them generated looks (2,195 looks, all with 4 components).

**A7a.** A model with bones and nothing to draw still gets its glTF skin (and a non-empty buffer), so a reader builds its skeleton.

**Parts on the skeleton.** A part does not always have the same bones as the skeleton: the guard's legs bring 99 bones of their own, a coat's. Each part therefore keeps its own skeleton, and its bones follow the model's by name (`viewer/pose_follower.gd`).

## A15. Dyes

NPC and hero armour materials (`npc_opaque_alphatest`, `hero_opaque_alphatest`) carry a dye mask (slot 54, BC4) and a dye ramp (slot 56, BC4) next to their colour texture. A generated look's colour set names dyes (group 122) and skin and hair colour indices.

A dye (`DyeDefinition`, 92 records) holds:

- 30 colour samples (`arColorSamples`, linear RGB);
- 8 roughness values (all 0 in the records read);
- 4 wardrobe swatches (`rgbaWardrobeColorSwatch`, 8-bit sRGB);
- `fHiddenFromUI`.

**Masks.** On the Scosglen guard's torso the mask has five flat levels: 0, about 20, 51, 76 and 112 of 255. On the barbarian's `barF_base01_TRS` they are 0, 51, 87, 153, 184 and 212. Times 10/255 these are 0, 2, 3.4, 6, 7.2 and 8.3: a zone number 0–9, rounded. Zone 0 is not dyed.

**Samples (our reading, 2026-12-19).** The 30 samples are 10 zones of three colours, dark, middle and bright. Grouped this way, 833 of the 920 triples (92 dyes × 10) rise in luminance; grouped as three blocks of ten only 482 do. The hue spread within a group is 0.12 against 0.27.

**Ramp.** The ramp follows the colour texture's luminance within a zone (correlation 0.83–0.97 on the larger zones of `barF_base01_TRS`; 0.27 on zone 6, a grey zone). It is the place along the zone's three colours: 0 dark, 0.5 middle, 1 bright.

**Applied.** `chosen_dye` (`model_export.h`) replaces the colour texture where the mask names a zone: the zone's three samples, blended by the ramp, to sRGB. The roughness values and any colour the shader keeps from the texture are not used. Fitting each dye to `barF_base01_TRS`'s stored colour gave a mean error of about 0.10 per channel at best (`X1_Jungle`), so the stored texture is not one of the dyes as read, or the shader mixes in more than the ramp. With Red and Green the leather turns red and green and the chain takes the dye of its own zone (picture viewed).

## X5. Measurement

`swprobe <game> models <defs> 600 <out_dir>` (an even sample of group 9):

- 602 appearances tried: 575 built meshes (214 skinned), 25 had no meshes at LOD 0, 2 had no payload here, 0 failed;
- unknown formats 0, bad ranges 0, bad indices 0, bad bones 0;
- bones: 33,037, all A5-consistent.

Previews viewed, all right:

- the barrel;
- the goatman (`Goatman_melee`);
- Lilith with wings;
- a horse;
- the dead pine (SpeedTree);
- terrain pieces (`Sanctuary_Eastern_Continent_*`).

## X6. Godot

`viewer/checks/check_native.gd` runs in Godot (allowed on the laptop since 2026-12-17):

```
Godot --path <repo> --script res://viewer/checks/check_native.gd -- <game dir> <definitions.json> <out dir> [model id]
```

It checks:

- a texture (S4);
- a Polish text and the links of a record (S3);
- `model_info`;
- `model_glb` read by `GLTFDocument` (mesh instances, a skeleton with the right number of bones);
- a render of the model to PNG.

On Godot 4.7.2 (Vulkan, Intel UHD 620): 13 checks, 0 failed. The goatman renders textured and undistorted.

## X7. Model viewer

`viewer/models.tscn`, reached from the storage browser's Models button, is laid out like this:

- **Left:** the list of group 9, searchable by name. There are 69,177 entries; 388 whose names are only spaces are listed at the end as "(no name)".
- **Middle:** the model, through `model_glb`, with an orbit camera (`viewer/orbit_camera.gd`, by analogy with arpg-engine's).
- **Right:** the level of detail and look, a "Show bones" overlay of the skeleton (its current pose), a screenshot button, and facts: LODs, looks, bones, meshes, vertices, size, load time and material names.

The game folder is opened once, on a thread, by the `Game` autoload (`viewer/game.gd`). Loading a model also runs on a thread, so the window does not freeze.

```
Godot --path <repo> res://viewer/models.tscn -- --game=<dir> --defs=<definitions.json> [--model=<id> [--lod=N] [--look=N] [--bones] --shot=<file.png>]
```

With `--shot`, the viewer saves the model view to `<file.png>` and the whole window to `<file>_window.png`, then quits. Checked this way:

- the goatman with bones (a model loads in about 1.4 s);
- the horse (the mane cuts out, A7a);
- the dead pine.

## X8. Materials in Godot

The viewer's "Material maps" switch (`--flat` turns it off) chooses between full materials (A9) and colour only. Viewed with full materials:

- **goatman:** skin with normal detail, metallic chains, the skull, horns;
- **horse:** coat with normal detail, a tinted mane, no cloth proxies;
- **Lilith:** dress, gilded fittings, wing membranes;
- **dead pine:** as before.

## X9. Hardpoints, cloth and add-ons in the viewer

**Show hardpoints.** Draws each hardpoint as a dot with its name, or its hash if unnamed. A `BoneAttachment3D` keeps it on its bone, so it follows the animation.

**Simulate cloth** (`viewer/cloth_modifier.gd`, a `SkeletonModifier3D` run after the animation):

- kinematic particles are skinned from their drivers;
- the rest fall under the ClothDefinition's gravity, with its drag, and keep their constraint lengths (Verlet);
- simulated particles keep their tethers (A10c) and are pushed out of the capsules (A10b);
- each kind of constraint is as firm as its record says, warp and weft within our limit (A10d);
- each follower bone is placed on its particle and turned towards its tangent particle.

It is on by default. Without it, cloth bones stay at their bind pose relative to their parent, so the legs pass through a long skirt.

Checked on Lilith (`lilith`, walk `Lilith_p1_nav_walk`):

- with capsules alone, the skirt particles drifted up to 1.4 from their skinned place, and a calf came through the back of the skirt;
- with tethers they stay within 0.77, and at 0.84 s and 1.25 s into the walk the skirt lies over the legs. It is not the game's solver, which we do not know.

**Find add-ons** lists the add-on appearances of the actors that show the model, their weapon loadouts, and their NPC bodies (one entry per generated look). Each add-on or body part keeps its own skeleton, which copies the model's pose bone by bone name. A part's extra bones follow their parents. Godot's skins bind by bone index, so moving the meshes onto the model's skeleton breaks when the bones differ.

`--npc=<actor> [--npc-look=N]` opens the actor's skeleton and puts on its body and its first loadout.

**Weapons.** A field takes an item SNO or name, with buttons for the main hand and the off hand (A13b). Loadouts of NPC actors also appear in the add-on list, after "Find add-ons".

From the command line: `--hardpoints`, `--cloth` / `--no-cloth`, `--addon=<appearance>`, `--weapon=<item>` and `--offhand=<item>`, and `--wait=<s>` (play the animation that long before the screenshot).

## Use

- `swprobe <game> model <id> <defs> <out_prefix> [lod] [look]` writes `<out_prefix>.glb` and `<out_prefix>.png`.
- `swprobe <game> models <defs> [count] [out_dir]` runs the measurement of X5.
- In Godot: `SwStorage.model_glb(id, lod, look, pbr=true)` returns the GLB bytes, and `SwStorage.model_info(id)` returns a summary.
