# 09. World: scenes, props, terrain (S7)

Checked on build 3.3.1.74542. Every rule here is our own reading of the records, measured with `swprobe`; the commands are named with each rule.

## W1. Groups

| Group | Type | Count |
|---|---|---|
| 24 | MarkerSetDefinition | 69,437 |
| 33 | SceneDefinition | 4,044 |
| 48 | WorldDefinition | 882 |
| 22 | LevelAreaDefinition | 2,732 |

A scene (`SceneDefinition`) has:

- `snoAppearance`: its own appearance. On `Scos_RockyPine_NSEW_01` this has no chunks, so it draws nothing;
- `flTileX`, `flTileY`: the tile size, 32 × 32 m for dungeon tiles;
- `aabbBounds`;
- `ptAIPathData`: navigation cells, not read yet;
- `arLayers[].snoLayerMarkerset`: one marker set per layer. The layers are named after the scene: `(Merged)`, `(Terrain)`, `(Lighting)`, `(Game)`, `(Theme_Druid)` and others. Some layers named in the TOC (`(Props)`, `(Population)`) are not in `arLayers`.

Scene space is Z up, in metres; the origin is the tile's corner.

## W2. Instances

A marker set's `ptChunks[]` (an external array, read from the payload, 04 R3a) hold `ptInstanceGroups[]`. Each group has an appearance (`snoAppearance`), a look (`szLookName`, a hash) and `ptInstances[]`. Each instance has a transform `{q {x,y,z,w}, wp, vScale}` in scene space. These are the props: trees, bushes, rocks, cliffs.

Measured over 800 scenes (`swprobe scenes <defs> 800`):

- all 800 read, 799 with an appearance;
- 5,898,116 instances, all inside the scene's bounds (+1 m) and all with a unit rotation;
- 17,906 distinct appearances; 2,000 of them checked, all stored.

**W2a. Looks.** An instance's `szLookName` is one of its appearance's `ptAppearanceLooks[].szLookName` hashes. Its index there is the look to draw. On `Scos_Rock_Large_A2`, look 0 draws only a shadow proxy (A9f), and the scenes ask for look 2. Foliage uses 0 (default).

**W2b. A look forced by the marker.** `tPrefabData.szLookOverride` is a look for everything the marker puts down, to any depth; it is worn by what has a look of that name, the rest keeps its own. In one marker set of twelve 831 markers have one: 477 groups, 310 prefabs, 31 actors, 13 decals (the decals' is not done). The walls of Lut Bahadur, the siege of Zarbinzet and the snowed-in sledges of Kyovashad are dressed so.

**W2c. A size of its own.** An actor's `tScaleRange` multiplies what its marker says (17_actor_marker_fields.md F2).

**W2d. The look of the tile's own set.** `globals.arLookVariants` names the sets a dungeon is built of (Cave_Ice 0, ProtoDun_Keep 1 ... Zak_Dark 29). The appearance of a tile's scene says which it is (`dwLookVariant`, 1,598 appearances); a thing's `arLookVariantMap` (11,459) gives for that number a look in place of another, and a decal's material another material (`arDecalLookVariantMap`, 321). So one bone pile is frozen in the ice cave and sandy in the desert's. Rule `world.look_variants`; in 60 tiles, 37 of them with a set, 12,409 of 91,404 things change; the tiles load in 11.2 s in place of 10.9. Not done: the same in height fields (`arLookVariantMaterialMap`). Check: `check_look_variants.gd`.

## W3. Markers

`tMarkerSet[]` holds markers: `eType`, a `PRTransform`, `vecScale`, `snoname` (group and SNO) and polymorphic `ptBase` data. In the 800 scenes, 180,100 markers name an SNO, among them:

| Group | Markers |
|---|---|
| 57, materials | 62,888 |
| 24, nested marker sets | 50,799 |
| 1, actors | 37,271 |
| 14, effect groups | 14,824 |
| 23, lights | 8,236 |
| 76 | 3,860 |

**W3a. Actors.** A marker naming an actor (group 1) is drawn as the actor's `snoAppearance` at the marker's transform. Its look and animation are not applied yet.

**W3c. Actors not drawn in play.** An actor whose `dwFlags` has bit `0x01000000` is not drawn: triggers, start locations, spawners, location gizmos, invisible collision (measured over the prologue's layers, docs/10 M17). Its marker is kept and its model is not placed.

**World layers.** `SwStorage.marker_sets_layout(ids)` lays out marker sets with no scene record, such as a subzone's world layers (`SubzoneDefinition.arWorldMarkerSets`). Their transforms are world positions. Markers carry `id` (`nID`) and `layer` (their set).

**Locators.** A marker with `eType` 10, no `snoname` and a non-zero `dwHash` is a named place. `dwHash` is the `gbid_hash` of its lowercased name. Cutscenes put their objects and camera rig there (docs/10 M18). Scenes keep them in layers such as `(Cameras)` and `(IGC)`. Scene layouts list them as `locators`: hash, layer, position and rotation.

**W3e. The editor's signs.** Actors `NPC_Prop_*` stand as `Symbol_AIProp`, a green disc. Most have the flag of W3c, a few (933795, a rake) do not. An actor whose appearance is named `Symbol_*` is not drawn.

**W3a, the look of a placed actor.** An actor's marker names the look its appearance wears in `ptBase[0].szLookName`; where that is 0 or all ones, the actor's own `tDefaultLook.dwLookHash` holds. Both are hashes found among the appearance's `ptAppearanceLooks[].szLookName`. Actors put down in play (monsters of a spawner) wear their own default look.

**W3b. Nested marker sets.** A marker naming a marker set (group 24) places that set: its instances, and in turn its own markers, up to depth 4. Each placed item takes the marker's transform:

- p′ = P + R (S ∘ p);
- r′ = R r;
- s′ = S ∘ s.

Here P, R and S are the marker's position, rotation and scale, and ∘ multiplies component by component.

The same 800 scenes now give:

- 6,018,546 instances, with 58,141 nested sets and 120,430 actors placed among them;
- 6,018,442 instances inside the scene's bounds (+1 m). Before nesting the count was 5,898,116, all inside. The nested and actor items add 120,430, of which 104 fall outside;
- all rotations are unit quaternions.

These measurements back the composition rule. Markers of the other groups are not drawn: lights, effect groups, materials and sounds.

**W3c. Terrain stamps.** Bit 4 of `dwMarkerFlags` on a marker that names a marker set. Of 71,008 such markers in the 3,975 `(Merged)` layers 15 have it, and each of their 6 sets (`Scos_Ruins_Overgrown_04`, `Skov_Drown_Stamp_Small_B`, `Underworld2`) holds one height field and nothing else, in a scene with a field of its own. HYPOTHESIS: a pattern the scene's field was made with. It is not placed: `Underworld2` (128 x 112 m, in `Frac_Underworld_N02_W01`) would bury the stairs of the scene beside it under 6 m of sand.

## W4. Terrain

The `(Terrain)` layer has a marker of type 8 with `MarkerHeightFieldData` in `ptBase`. Its `vecScale` is (32, 32, 1), the tile's size. It holds:

- `nHeightSampleDensity`: 2 samples per metre;
- `snoBaseMaterial`;
- `arAtlasTextures[]`: `{nWidth, nHeight, eFormat, arTexels}`. The texels are external bytes, 4 per texel;
- `arLines[].arSections[]`: a line is a row of sections. Each section is `nWidth` × `nHeight` cells (32 × 32), with:
  - `tBakedHeightTextureInfo {nTextureIndex, nXOffset, nWidth}`: where its heights are in the atlas, side by side;
  - baked material layers (`arBakedLayers`, group 57), mask texture infos, biomes and clutter;
  - index ranges per LOD.

A height texel is a 32-bit little-endian number around 0x800000, so raw = (texel − 0x800000) / 256. On the first scene, the largest raw value (547) equals the section's `nMaxHeight`.

**W4a. Layout and unit.** A section's region in the atlas has a border of 4 samples on each side. Sample (i, j) of section (line L, section S) is at atlas (`nXOffset` + 4 + i, 4 + j), and lies at the marker's position + ((32·S + i), (32·L + j)) / density. Neighbouring sections repeat their shared edge. Height in metres = marker z + raw × 0.01 (centimetres). The height is the low 24 bits of the texel, less 0x800000, in 1/256. The top byte is 0 but for a few samples: four in the 24 tiles of a layout of world 480664 have 0xF0 there (its meaning is unknown), and without it they match their neighbours.

Both were fitted to foliage standing on the ground (`swprobe terrains <defs> 120`): 120 scenes with one terrain, 109,259 trees, bushes and grass over it. Median |instance z − ground|:

| Border | 1/64 m | 1/100 m | 1/128 m | 1/256 m |
|---|---|---|---|---|
| 3 | 37.6 | 0.180 | 14.5 | 40.5 |
| 4 | 37.4 | **0.080** | 14.6 | 40.6 |
| 5 | 37.3 | 0.181 | 14.7 | 40.6 |

With border 4 and centimetres, 62,895 of them are within 0.1 m.

**W4b. Layer mask.** Each section has its own `arBakedLayers` (in `IGC_POP_Temp_N01_W01`: 1 to 10 layers a section) and ceil(n / 4) entries in `arBakedMaskTexturesInfo`, each placing a mask in atlas texture 0 the same way: border 4, here 128 × 128 texels per section, 4 texels per cell. Mask *k* weighs layers 4k..4k+3 in R, G, B, A, the texel's bytes stored B, G, R, A: a 2-layer section weighs only byte 2 (HYPOTHESIS: our reading from the bytes). The last layer takes what the others leave of 255. Raw weights can exceed 255 together (9 layers: 255 + 6 + 37); the reader keeps each texel's four heaviest layers and rescales them to 255. The field's layers are listed once each, and the reader gives per texel their indices (`mask_ids`) and weights (`mask`).

Each baked layer is a material (shader `terrain_pbr`) with its colour and height (alpha) in slot 1, normal (BC5 X and Y) in slot 3, roughness in slot 62 and AO in slot 81, e.g. `Frac_Terrain_Snow`. Rock is its own layer (`Frac_Terrain_Rock_Height`, `MudRocks_Height`), not a slope rule. The viewer repeats a layer every 4 m (ours) times the colour's `flUScale`, `flVScale` and the material's `scale` value, and blends the four layers by weight and height (the blend width 0.25 is ours).

The weights are read as whole texels and only then blended between the four neighbours, layer by layer: a cell's four layers differ from the next cell's, so weights blended before they are matched to a layer drew the borders as squares.

**W4b2. Sections of other sizes.** A section takes 4 texels a cell, whatever its size (1,603 of 1,612 masks measured are exactly 4 x its cells + the borders; the rest are narrower sections made up to a multiple of 16 texels by repeating the edge). The last section of a row or a column is often narrower, and each mask names its own atlas texture (`nTextureIndex`). The reader first laid every section as wide as the first one and read them all from the first one's texture: in 15 of 389 fields the layers did not lie on their ground, so the two floors of one room (quest 496206's hideout) met in a straight line that did not match. A field whose sections all have one layer names no mask (68 of 389): it is that layer whole.

**W4c. Water.** A marker of type 9 with the same `MarkerHeightFieldData` is a water surface, with a water material (`S15_Tristram_River_Water_01`). Its atlas holds textures of format 42 and 9 next to format 0. The format-0 texels do not read as heights: raw values reach 1.6·10⁷. The viewer draws water flat, at the marker's height. Heights are read only from format-0 textures.

**W4c2. A water's foams.** Each section of a water surface names a part of the field's third atlas picture (`tBakedFoamMaskTextureInfo` {`nTextureIndex`, `nXOffset`, `nWidth`}, format 9, BC1), laid as the ground's masks are: 4 texels a cell, a border of 4. Read so, neighbouring sections meet without a seam (scenes 952268, 476521, 76366, 76375, 76168). Red and green are painted by hand, blue is 0, alpha 255. Every water material has two foams (slots 1 and 11, roughness 62 and 112): algae in a bog, froth in a river, scum on a pond, crust on lava. HYPOTHESIS: red lays the first and green the second, each as far as its picture's alpha covers. `tBakedFlowMapTextureInfo` (format 42, BC5) lies beside it and is not used yet. A material's roughness of its own is slot 115 ("Env Static Use Roughness Texture"). "Water Albedo - Shallow Depth" may be the greater of the two depths (628647: 1.13 and 0.76): the colours then run the other way.

**W4c3. A portal keeps nobody off.** Of 211 portal actors (`PortalGizmoData`) 140 have a `wcylBounds` circle that, with the hero's own, reaches past the 1.5 m from which we let a portal be used; the coffin 1094645 held him 2 m away. They are walked into, so they have no body (OURS).

Its look comes from its material record (`viewer/water.gdshader`): the shallow and the deep colour, how much of the bottom each lets through, the depths between which one passes into the other, and the two wave maps with their speeds. The depth is measured in the picture, straight down to what is seen under the surface. The repeat of the waves, their strength, the roughness and the brightness of the liquid's own colour are ours (`water.*` in `viewer/rules_default.json`), as is averaging the depth round a place before the colour is chosen.

**W4e. The triangles of a ground field.** A section names its triangles by `tIndicesInfo`, a range of `arIndices` (16-bit). An offset of −1 with a count of width × height × 6 means that the section has no list of its own and is drawn whole. Read as an error, one such section made the whole field fall back to its full rectangle, which put a false floor over the holes beside the ways. In a sample of 350 terrain sets, 21 of 471 fields were drawn so, mostly large rooms, with 16 % of their area false on average and up to 62 %. What `tNoFXIndicesInfo` lists beside it is not known; it is not drawn. A water surface names its triangles the same way, and a section over dry ground has a count of 0. Drawn as a whole sheet, one of them hung 3.5 m above the arena of the snakes' den (402938) and hid the fight; of its 24,576 indices 1,839 are left.

**W4f. A flat section.** A section whose `tBakedHeightTextureInfo.nTextureIndex` is −1 has no heights of its own: it lies flat at `nMinHeight`, which then equals `nMaxHeight` (3,397 of 3,400 such sections). Both are 16-bit numbers with a sign, in the marker's height unit, like the texels. Compared with the texels of sections that have them, the least height differs by 0 or by 65,536, never by anything else in the values met most. 194 of 404 fields sampled have a flat section. Read as height 0, one stood 17 m high in the middle of the Abahru rift's arena.

**W4g. What is strewn over the ground.** Grass, flowers and pebbles are not placed one by one. Each section has `arClutter`, external: (`nWidth` + 1) × (`nHeight` + 1) points, row by row, 14 bytes each (1,089 points, 15,246 bytes for a section of 32 × 32):

| Bytes | Content |
|---|---|
| 0–3 | four of {the section's own layer << 2, which of that layer's biomes (0–3)} |
| 4–7 | their weights, of 255 |
| 8–9 | the point's height, 16 bits with a sign, in the field's unit |
| 10 | flags (0 in all seen) |
| 11 | the heaviest layer |
| 12–13 | 0 in all seen |

Checked on 24 sections of five grounds: where one layer outweighs the rest, it is the layer that outweighs them in the painted mask (W4b) at the same point, and byte 11 names it in 1,586 points of 1,588.

The layer's material holds four `arBiomeSettings`, each a biome (group 77) or none, and a curve `tClutterFalloff` (0.1 at 0, 1 at 1). A biome's `arBiomeClutters` name up to four models (`snoClutter`, an appearance, group 9, and `szLookName`) with the radius each takes (`flRadius`, mostly 0.25 m), a chance, ranges of scale, height and turn written as {from, span}, a greatest tilt, and in `tParametricSettings` the slopes and the directions they grow on. A point's weights are kept for layers without biomes too: nothing grows there. A section's `arBiomes` and a biome's `arMediumBiomeObjects` and `arLargeBiomeObjects` name trees and rocks; those stand in the marker sets as instances, and nothing is drawn from these two lists.

Where each single plant stands the files do not say. `SwGround.strew` throws them by these numbers, the same at every load (ours): one place for each 2 radii squared, the biome by its weight, one of its four models evenly, upright on the ground's slope; small at the edge of a growth, by the curve. `viewer/ground_clutter.gd` draws them; rules `world.strewn_*`.

A scene can have several height fields: the terrain, a water surface under it (z −0.97 in the Tristram scenes) and small water pieces (0.5 × 1.1 m).

Not read yet: the index buffers, fog, ocean and flow maps, and a biome's larger objects.

Measured in Scosglen on a small laptop (world 69068, 1000 heaps in the picture, switched on and off by turns): 2 to 5 ms of a frame of 50.

## W5. Worlds

`WorldDefinition.ptServerData[].ptSceneChunks[]` places scenes: `snoname` (group 33), a `PRTransform` and `tSceneSpec` (level area, weather, subzones). Measured over all 882 worlds (`swprobe worlds <defs>`): all read, and 77 have scene chunks, 1,555 in all. Examples:

- `Sanctuary_Eastern_Continent` (69068), the open world: 1,220 chunks;
- `S15_Tristram`: 9 chunks of 96 × 96 m at (−96, 0, 96) × (−96, 0, 96).

The other worlds, such as dungeons (`DGN_...`), have none: their layout is built at run time.

**W5a. Level areas.** In the open world, `tSceneSpec.snoLevelArea` is empty. Each scene's `tLevelAreaGrid.arSnos` names the level areas painted on it. `swprobe areas <world> <defs> [filter]` lists them with the centre of their chunks: in 69068, 972 level areas, e.g. `Frac_Kyovashad` on 6 chunks around (−1456, 112).

## W6. Navigation (measured, not read)

A scene's `ptAIPathData[]` holds, on `Scos_RockyPine_NSEW_01`, one entry with:

- `m_cellWidth`, `m_cellHeight`: 32 × 32;
- `m_cellData[]`, 2 cells. Each cell has walkable bounds and prevent-walkable bounds, and an `m_cellId`. In these bounds Y is the vertical axis: centre (16, 1, 16), half-extent (16, 1, 16);
- `m_cellBytes[]`: 24,088 and 9,984 bytes. They begin with a table of 64-bit offsets;
- a list of detail entries. Each has `m_detailGrid`: 4,608 64-bit words of 4-bit values, mostly 0, also 1, 3, 7, 8, 12, 13, 14 and 15. It also has `m_detailGridWalkable`, `m_slicesInternal` and `m_slicesExtents`.

The grid's size and meaning are not worked out yet.

**W6a.** On a Tristram town scene (2591584) the data is laid out differently:

- `m_cellData[]` holds 18 cells with bounds only. Y is again the vertical axis, for example centre (16, 30, 16) with half-extent (16, 2, 16).
- Each cell's `m_cellBytes` blob is 5–30 KB. It starts with 17 little-endian 64-bit section offsets and a short tail (2^55, a count, −1, 2^32 + n).
- The sections hold bit fields and small integers, almost no floats. Two sections repeat 4-bit values (0x3333…), matching the detail grid above.

This looks like a packed walkable grid per cell.

**W6b. What is known of a cell blob.** These findings come from the 18 cells of scene 2591584; `swprobe navcells` checks the layout over 300 scenes.

- **Cells.** A 96 m scene has 18 cells of 32 × 32 m. The cell id's top byte (0x80, 0x7f and others) probably gives a level. On scene 2591584, the 0x80 cells lie near ground height (Y about 0.5–1) and the 0x7f cells near Y 30 m. Over 300 scenes, of 5,432 cells, 1,719 have top byte 0x80, 1,339 have 0x7f and 2,374 have other values. The rest of the id is not worked out.
- **Offsets.** The blob starts with 17 section offsets, the first always 168. This holds in 5,141 of the 5,432 cells; the other 291 do not follow it.
- **Section 10, block table.** One 64-bit record per 4 × 4 m block (64 records, 8 × 8 blocks). In ground cells it is longer (up to 81 records), and those extra records are not understood. Two fields vary:
  - bits 20–27, values like 1, 37, 37, 71, 5, 41, …;
  - bits 36–44, steps of 9 and 81.

  Neighbouring blocks share values in pairs, so these look like indices of shared corner or edge data: a 4 m block at 0.5 m has 9 × 9 corner samples, hence the 9 and 81. This reading is a HYPOTHESIS.
- **Section 11.** Groups of a 0x00ff marker followed by 8 small indices, such as 0–7 or 2, 3, 2, 3, 6, 7, 6, 7.
- **Sections 15 and 16, pattern dictionary** (confirmed on all 5,141 cells). Section 15 is a list of 64-bit words, each 16 values of 4 bits (mostly 0, 1, 3, 7 and f). Section 16 repeats each word as a 24-byte record {word, 0, count}.
  - The counts add up to far more than a cell's grid: 8,000–13,700 in ground cells, against 64 × 64 = 4,096 samples at 0.5 m.
  - So sections 13 and 14 most likely hold a stream of references into the dictionary, with the counts as frequencies for an entropy coder (HYPOTHESIS).
  - The 4-bit values looked like per-square flags, as in Diablo III (W6d). That was wrong: they are voxels (W6j).

**W6c. A tree of nodes.** Taken further on scene 2591584:

- **Section 12, node table.** Records {u16 offset, u16 child mask}. The offset counts 32-bit entries into section 13. Mask 255 means all 8 children are present (49 of 50 nodes on a small cell). Other masks occur too, such as 0x11, 0x22, 0x33, 0x44, 0x55, 0x88 and 0xcc, and then the node has fewer entries. On the small cell the entries add up exactly: 49 × 8 = 392. The table ends with {0, 0}.
- **Section 11, parents.** Groups of a 0x00ff marker and 8 indices into the section 12 nodes; the highest index is the last node. The 8 indices often repeat in pairs, such as 2, 3, 2, 3, 6, 7, 6, 7. That fits a tree where identical subtrees are stored once. Which index is which child (2 × 2 × 2 or 2 × 2 times 2 levels) is not settled.
- **Section 10's bits 20–27** point into section 11 in u16 units: for example, 37 is the first index after the marker of group 4. (Wrong: they point into section 14, W6k.)
- **Section 13, leaf entries** (u32):
  - bits 0–13: an index into section 14 as 64-bit words, always below its length on the four cells checked;
  - bits 14 and 15: flags;
  - bits 16–19: a 4-bit value;
  - bits 20–31: 0x800 plus a small number (0–12).
- **Section 14** reads best as 32-bit words in 16-byte records {previous record's last word, 0x00400801, a, b}, so each record repeats the one before it. a and b look like bit masks (for example 0x001101ff and 0x03eefe00). They are not decoded.

**W6d. The 4-bit values, compared with Diablo III (superseded by W6j).** D3CPKUnpack decoded Diablo III's navigation (`D3_opis/06_animation_navigation.md`). There, each grid square has u16 flags: bit 0 walk, bit 1 flier, bit 2 spider and so on, plus a 4-bit special-flags nibble per square. A border's sides are 4 bits too.

The D4 values fit flags better than connections to neighbours:

- the dictionary words are mostly 3, 7, 1 and f, as in 0x3333 and 0x7777;
- the leaf values are mostly 13, 10, 5 and 12.

So we now read bit 0 as walk, bit 1 as flier and bit 2 as spider, by analogy with D3. This is a HYPOTHESIS, not yet checked against D4 collision. Checking it needs the tile placement, which the sections 13 and 14 stream should give.

**W6e. Leaves point into the dictionary, not into section 14.** In section 13, bits 0–13 of a leaf entry are an index into the dictionary of 4 × 4 patterns (sections 15 and 16).

- On the small cell (0x7f801801) the 392 entries use exactly the dictionary's 52 patterns. Pattern 7 (all f) is used 268 times.
- Over the 18 cells of scene 2591584, every index lies inside the dictionary in 9 cells. In the other 9 some indices go past its end, so either the field is narrower than 14 bits or another table is involved.
- The third field of a section 16 record is not the number of uses: pattern 7 has 22 against 268 uses.

**Placement, tried and not confirmed.** We placed tiles with this guess:

1. block b of section 10 (row-major, 8 × 8, 4 m each);
2. its bits 20–27 as a section 11 index;
3. the next four u16 as the 2 × 2 quadrants, each a section 12 node;
4. the node's first section 13 entry as a 4 × 4 tile.

We scored all 9 positions × 8 orientations of each ground cell against the collision walls (W9; side-facing triangles within 3 m of the ground, rasterised at 0.5 m). The best agreement was 0.74–0.87, but for 8 of the 9 cells it was the scene's middle square, whatever the cell's id. That is the square with the fewest walls, so the score does not tell placements apart, and the guess stays unconfirmed.

Still open:

- section 14;
- how the 8 entries of a node split, whether into levels or sub-squares;
- the meaning of the cell id's x and y bytes;
- the index width in section 13.

**W6f. Further checks on scene 2591584.**

- **Cell id.** Bits 12–15 are the cell's x and bits 0–7 its y, both 0–2 on a 96 m scene. Bits 8–11 are always 8. The top byte is 0x80 or 0x7f, and each (x, y) has one cell of each.
- **The 0x7f cells look like ground walkability.** Per square, the share of f values among the tile samples of the 0x7f cells falls as the share of collision walls rises:

  | Wall share | f share |
  |---|---|
  | 0.075 | 0.684 |
  | 0.10 | 0.641 |
  | 0.152 | 0.707 |
  | 0.202 | 0.648 and 0.625 |
  | 0.243 | 0.652 and 0.598 |
  | 0.272 | 0.601 |
  | 0.284 | 0.592 |

  Apart from the emptiest square, more walls go with fewer f values. The 0x80 cells show no such link (0.67–0.74 everywhere), and about 10–14% of their values are 0.
- **Section 10 is not where the data sits.** Its varying fields (bits 20–27 and 36–44) are identical in different cells, for example in cells 7, 8 and 17. They are a fixed template, not pointers into the cell's data. Placing tiles through them gives no match with the collision walls: in 16 variants (block order row-major or Morton, tile order row-major or Morton, 0.5 m or 0.25 m, value 0 or "not f" as blocked), the mean φ correlation at the cell's own square is 0.00–0.013.

So how a cell's tiles are placed is still unknown. It has to come from sections 11–14 themselves, for example a tree with its root in section 11 or the bits 20–31 of the section 13 entries (0x800 + 0–12).

**W6g. A 3D tree (HYPOTHESIS).** On scene 2591584 the cell looks like a three-level tree:

1. **Section 10:** the first 64 records are a 4 × 4 × 4 grid of 8 m blocks, four layers deep. The 64 = 4 × 4 × 4 count fits this, and rows of B repeat where layers are empty.
2. **Bits 36–44 of a record (B):** in 5 of 18 cells every B is a section 11 group start (a multiple of 9: the marker plus 8 children). In the rest, not all are.
3. **The group's 8 children:** 2 × 2 × 2 at 4 m, each a section 12 node.
4. **The node's entries:** 2 × 2 × 2 at 2 m, each a 4 × 4 tile at 0.5 m.

Projected flat, with value 0 read as blocked, this gives a mean φ of 0.16–0.19 against the collision walls on the 9 ground cells. The earlier guesses scored 0.00–0.013. But the best orientation differs from cell to cell, and the best square is the cell's own in only 3 of 9 cells, so the bit order is still not settled.

**W6h. The tree decoded.** The axis order was found by how well tile edges continue into their neighbours, not by collision:

| Level | Bits | Size | Best order: edges that match | Next best |
|---|---|---|---|---|
| Entries of a node (section 13) | bit 1 = x, bit 0 = y, bit 2 = layer | 2 m | 88.5% | 68% |
| Children of a group (section 11) | the same | 4 m | 89% | 67% |
| 64 blocks (section 10) | bits 2–3 = x, bits 4–5 = y, bits 0–1 = layer (all 720 orders tried) | 8 m | 64% | 55% |

Inside a tile, the 16 nibbles run x fastest: 4 × 4 samples over 2 m. A sample at (X, Y) lies at the cell's origin (x · 32, y · 32 from the id) plus (X, Y) · 0.5 m, in the scene's own axes, unrotated.

**Check against collision.** We projected the layers flat and counted value 0 in any layer as blocked. On scene 2591584 the best of 9 squares × 8 orientations was the cell's own square, unrotated, in 7 of 9 ground cells; the centre cell scored φ 0.51. Drawn side by side, the map and the collision walls show the same building, posts and objects.

**Over 300 scenes** (`swprobe navgrid`): 5,141 cells decoded (the other 291 have invalid offsets, W6b).

- 8 m blocks: 303,842 read and 25,171 skipped, so 92% are read.
- Samples with a tile: 20.9 M, of which 2.02 M are blocked.
- Ground cells compared in place with the walls (no search): 939, mean φ 0.142, with φ > 0.05 in 671 (71%).

The wall raster is crude (triangle bounding boxes within 3 m of the ground, layers merged), so φ stays moderate.

**W6i. Groups have a child mask.** A section 11 group is not always 0x00ff plus 8 nodes. It is a child mask (u16) followed by one node per set bit, the same way section 12 nodes hold their entries. Masks seen include 0xff, 0x88, 0xbb, 0xaa and 0x08. That is why the earlier reading found pointers landing mid-group: those groups are shorter than 9 entries. Over 300 scenes, 328,664 blocks are now read and 349 skipped (99.9%).

**W6j. The values are voxels, not flags.** The four bits of a nibble are four voxels of 0.5 m, stacked upwards (bit 0 lowest): 1 means free space, 0 means solid. So a 2 m cube (an entry) is 4 × 4 columns × 4 voxels, and a cell is a 32 m cube of 64 × 64 × 64 voxels.

- The 4-bit values form steps: in 0x80 cells 15, 14, 12, 8 and 0 (1111, 1110, 1100, 1000, 0000); in 0x7f cells 15, 7, 3 and 1. They are solid-to-free boundaries, not independent flags. The D3 flag analogy (W6d) was wrong.
- **Levels:** the id's top byte is the vertical cell. 0x80 runs from 0 to 32 m, 0x7f from −32 to 0. On Tristram the 0x7f cells are free except their top 2 m, which is solid: the underside of the ground shell.
- **On Tristram:** in the centre cell, the lowest free voxel above a solid one lies 0.5–1.0 m above the collision ground height in most columns. The second peak, 8–8.5 m up, is the roofs. Solid voxels form a shell about 1 m thick around the collision geometry. Below the ground is free, because the height field is a surface, not a volume.
- **Over 300 scenes** (`swprobe navgrid`), 6.78 M ground columns compared with the ground height field at the same place:
  - The lowest surface lies 0.5–1.0 m above the ground in 669,356 columns, the largest bucket by far.
  - Within 0–1.5 m: 1,185,305 of 2,926,867 columns with a surface (40%).
  - The rest spread both ways. These are scenes whose walking surface is collision meshes (bridges, buildings, dungeons) or lies outside the 0–32 m cell. We did not separate these cases.
  - Columns with a solid voxel 1.5–2.5 m above the ground against the collision walls: mean φ 0.140, φ > 0.05 in 536 of 885 ground cells.

Still open:

- section 14 (perhaps links or regions between surfaces);
- the records after the first 64 in section 10, and its other fields (bits 20–27, the low 20 bits);
- the exact vertical zero (surfaces sit 0.5–1 m above the ground; this may be the agent's clearance);
- the 291 cells whose offsets are invalid.

**W6k. Section 14: how each block connects.**

- **The link.** Bits 20–27 of a section 10 record are the position of a record in section 14, in 32-bit words. On cell 0x7f800801 the pointers (1, 5, 9, …, 104) are exactly where the headers begin. This is the field W6c had pointing at section 11, which was wrong.
- **Header and count.** A record starts with 0x00400800 | (0x800 | n) in its low 12 bits. n is 1 in 783 of 877 blocks on Tristram, and 2–5 in the rest. Section 13's top bits use the same 0x800 + k form.
- **Words.** When n is 1, a record is header, links, exits and a copy of exits. When n is 2 or more, an extra word comes between links and exits (W6l).
- **Bit order of the 26-bit masks.** Bit k stands for a neighbour 8 m block in direction NAV_DIRECTIONS[k], in blocks (x, y, z):

  | Bits | Directions |
  |---|---|
  | 0–3 | (1,0,0) (1,1,0) (0,1,0) (−1,1,0) |
  | 4–8 | (0,0,1) (1,0,1) (1,1,1) (0,1,1) (−1,1,1) |
  | 9–12 | (1,0,−1) (1,1,−1) (0,1,−1) (−1,1,−1) |
  | 13–16 | (1,−1,0) (0,−1,0) (−1,−1,0) (−1,0,0) |
  | 17–20 | (1,−1,1) (0,−1,1) (−1,−1,1) (−1,0,1) |
  | 21–25 | (0,0,−1) (1,−1,−1) (0,−1,−1) (−1,−1,−1) (−1,0,−1) |

  This was solved from free blocks (≥ 99.5% free voxels) on scene 2591584. Their first mask depends only on where the block sits in the cell: low edge, middle or high edge on each axis. All 26 position classes agree with exactly one direction per bit.
- **Meaning, checked on the 783 blocks with n = 1 on scene 2591584:**
  - **links** (first word): the region reaches that neighbour block inside the cell. Where free voxels touch across the shared face, edge or corner, the bit is set in 9,662 of 9,732 cases. Where they do not touch, it is clear in 153 of 210.
  - **exits** (second word): the block is open towards that direction outside the cell. Where its boundary there has a free voxel, the bit is set in 8,953 of 9,100. Where the boundary is solid, it is clear in 1,287 of 1,316.
- **Still open:** see W6l.

**W6l. n is not a region count (checked, the hypothesis rejected).** We had guessed that n counts the free regions of a block, and that the small numbers (1–4) in bits 26 and up point at another region of the same block. On scene 2591584 this does not hold:

- **n.** We split each block with n ≥ 2 into 6-connected components of free voxels. The free space is one piece in 67 of 70 blocks with n = 2, in 17 of 17 with n = 3, in 4 of 4 with n = 4 and in 3 of 3 with n = 5. So n does not count regions.
- **The extra word.** With n ≥ 2, the second word is not an exit mask but an extra word:
  - its low bits hold 1–4 directions (one in 61 of 95 blocks);
  - its bits 26 and up hold a small number (1 in 76 of 95).

  Exits come after it. For example, 0x04000004 means "1, direction (0, 1, 0)".
- **Other records.** Not every block points at a header. In 270 blocks the word at the pointer is 0, 1, 2 or 3. Such records hold short lists such as (1, mask), (2, mask, 0x04…) and are not decoded.

**More checks on scene 2591584** (walkable surface = a solid voxel with a free one above):

| Hypothesis | Result |
|---|---|
| n ≥ 2 marks blocks with something to walk on | Mostly yes. 85 of 94 blocks with n ≥ 2 have a walkable surface; of 783 with n = 1, only 82 do. But that is a tendency, not a rule. |
| n − 1 counts the walkable patches in the block (8-connected, a step of at most 1 or 2 voxels) | No. With n = 2 there is 1 patch in 32–33 blocks and 2 in 19, the rest 0, 3 or 4. |
| The extra word's directions are where the walkable surface crosses into the neighbour block | No. The surface crosses in 21 of 133 extra directions and in 175 of 1,346 other directions (16% against 13%). |

The same check shows that, for n ≥ 2, the links and exits words are not as clean as for n = 1:

- 51 directions outside the cell have the link bit set;
- 69 directions inside the cell have the exit bit set.

So the word order for n ≥ 2 may be different from what the core reads now.

What the extra word and these lists mean is open. A guess: links that hold only partly, such as a narrow passage or a step up. That is not checked.


**W6m. Section 14 is a run of records, one per region.** This supersedes W6k's word order and W6l's reading of n.

- **Records.** A record starts with either a header (≥ 0x800) or a word count c (< 0x800).
  - A header holds three list lengths: bits 22–31 (l1), bits 11–21 (l2) and bits 0–10 (n). The lists follow in the order links (n words), exits (l1) and exits2 (l2). For example, 0x00400801 is l1 = 1, l2 = 1, n = 1; 0x00c01800 is l1 = 3, l2 = 3, n = 0.
  - A count record holds c link words.
- **Split.** Over 300 scenes the section splits into records with nothing left over in **5,141 of 5,141** cells. On scene 2591584, all 1,152 section 10 pointers land on a record start.
- **Regions.** Section 10 records 0–63 point at each block's first region. Records after the first 64 point at further regions (104,349 over 300 scenes).

  We assume a further region belongs to the block whose record comes last before it in the run. This is a HYPOTHESIS; the record's own fields that name the block are not found.
- **Words.** Every list word is a 26-bit direction mask (W6k's bit order) plus a tag in bits 26–31.
  - **Tag = position.** Word j of a list is tagged j in 407,762 of 471,914 link words (86%).
  - **Meaning.** Word j holds the directions in which this region reaches region j of the neighbour block. That neighbour has at least j + 1 regions for 3,711,418 of 3,995,328 link bits inside the cell (92.9%); 302,216 bits point outside the cell.

  So W6l's extra word is word 1 of the links list (links to second regions), and n is the length of that list, not a region count. The small numbers 1–4 are these tags.
- **Exits.** The two exit lists are equal in most blocks. What tells them apart is open.

**W6n. Paths (our own design, not the game's).** `core/src/game/pathfind.h` builds a `NavGrid` from a scene's navigation cells. The same 0.5 m voxels serve every level: the 0x80 and 0x7f cells meet at 0 m.

- **Standing place.** A free voxel with a solid voxel below and at least 4 free voxels (2 m) above.
- **Search.** A* over standing places. A step goes to one of the 8 neighbouring columns, up or down by at most 1 voxel. No corner cutting: a diagonal step needs a standing place in both side columns. The first height that stands is taken.
- **Ends.** Each end snaps to the nearest standing place within 3 m.
- **Not used yet:** the section 14 regions (W6m). They could serve as a coarse graph for long searches.

On scene 2591584, the path from (8, 88, 1) to (88, 8, 1) has 175 steps and 118.8 m and takes 107 ms. It runs almost straight and goes round a house at the end.

- The unit test covers a detour round a wall, a 1-voxel step (allowed) and a 3-voxel step (refused).
- In the viewer, `--path=x,y,z:x,y,z` draws the path in magenta.

**W6o. Several scenes in one grid.** `NavGrid::add(cells, position, rotation)` places a scene's cells as a world chunk gives them (`WorldChunk`, W5). The position is rounded to whole voxels. The rotation is taken only as a quarter turn about Z; other rotations are refused. Where chunks overlap, the column added first wins.

Two more rules:

- **Snapping.** An end snaps to the nearest standing place at any height within 3 m across, with height weighed lightly. A rough z is enough.
- **Headroom.** Voxels the data leaves out count as air above a floor. Three free voxels (1.5 m) over a floor are enough to stand there. A voxel is solid when any triangle passes through it, so a beam 1.9 m up leaves only three free ones. HYPOTHESIS, from two places in world 69068 that quest 484299 leads through and the minimap shows open, and that four voxels closed: a doorway at (−1040, −822) under fallen thatch, and a cleft under rocks at (−1045, −875).

The unit test puts two copies side by side, the second turned a quarter and raised 0.5 m, and finds a path across the seam. A 45° turn is refused.

**Open world: the voxels are not the whole floor.** In world 69068 near (−1456, 112), the 3 chunks (scenes 75520, 75718, 75727) have navigation cells on levels 1–4 (32–160 m). Only 23–56% of their columns have a standing place. Drawn (`--navigation`), the floors are scattered patches round props and buildings, not a continuous ground. Every path tried there failed; the search expanded 37 places from the start.

HYPOTHESIS: on terrain, walkable ground comes from the terrain heightfield (W4), and the voxels add only what stands on it. Paths in the open world need the two combined. Not done yet.

- Native: `find_path_chunks(chunks, from, to)`.
- Viewer: with `--world`, `--path` searches all loaded chunks.
- Probe: `swprobe navpath <defs> <world> <cx> <cy> <radius> <from> <to>`.

**W6p. Terrain as ground (our own design).** `NavGrid::add_terrain(terrain, position, rotation)` adds a scene's terrain height field (W4) under the same placement as `add`. For each 0.5 m column it makes 4 voxels solid below the ground (height rounded to a voxel face) and 8 free above it. It fills only voxels that nothing earlier has set, so navigation cells win where they speak. Water is refused. The viewer (`find_path_chunks`) and `swprobe navpath` add every chunk's terrains after its cells.

**W6q. Obstacles from collision meshes (our own design, S9).** The navigation cells leave out the props a scene's layers place, and a subzone's world layers are not in any scene's cells, so a scripted walk crossed rocks, logs and fences. `NavGrid::add_obstacles` lays a scene's own collision meshes (W9) into the grid, and `add_obstacles_placed` lays a placed prop's meshes, placed by its instance transform and then its chunk's. Only steep triangles count: |normal z| < 0.7, after placing. Of those, only triangles whose game flags carry bit 64 (solid) or bit 8 (blocking) count (W9a). Every voxel such a triangle passes through becomes solid. Upward faces are left to the cells and the terrain.

The flags matter. In the prologue's 21 layers, 815,330 steep triangles have game flags 0, against about 360,000 with bit 64 or 8. When flags 0 counted too, they closed the way to the second objective: no path, after 137,596 places were expanded.

`nav_build(chunks, marker_sets)` adds every chunk scene's own meshes, its props' meshes and the props of the world layers named, so the grid is built once. With them, the first quest's paths keep out of rocks and logs. `--path-check` lists the models whose triangles a path crosses at knee height (0.5 m) or chest height (1.2 m). It found 6 on the first path (tree crowns, a bush, a clicky) and 1 to 2 on the next ones (a hay pile, the NPC being walked to), where it found 47 boxes before. A hero held up by an actor's body for 0.6 s passes through it for 1 s.

Unit test: a flat 4 × 4 m field at 1 m gives floors at 1 m and a path across it.

Result in world 69068 near (−1456, 112). Columns with a standing place, before → after:

| Scene | Before | After |
|---|---|---|
| 75520 | 16,256 | 21,275 |
| 75718 | 18,685 | 31,605 (86%) |
| 75727 | 8,160 | 10,143 |

Paths between the scenes still fail, even with steps up to 2 m. The part reachable from (−1392, 144) has about 18,000 places, and its edge is a straight line at x ≈ −1408 m.

Column dumps (`SW_COL=x,y swprobe navpath ...`) show why. Some columns have floors where the terrain is (99–100.5 m). Others nearby are known-free from 64 m to 122 m, with one 2 m solid slab at 122 m and nothing under it, while the terrain there is about 100 m. Known-free voxels keep the terrain out, so such columns have no floor.

HYPOTHESIS: some blocks are placed at the wrong height, so W6h's layer bits are not the whole story in these cells.

A side finding from the same area: leaves whose pattern is all free all have bit 31 set (199,778 of 199,778). Mixed leaves have it in 16,736 of 17,344. Bits 14–30 vary and are not a height (cubes 8 m above the ground carry values 262–2169). Their meaning is open.

**Several height fields in one scene.** Where a scene has two fields one over the other (the threshold of the Living Gate: 1.15 m apart), the 4 m of air the lower one clears above itself took away the ground of the upper. `NavGrid::add_surface` therefore lays the top voxel of every field's drawn cells first, and no field's air clears another's surface.

**W6q. Blocks without a tree.** Some section 10 block records have nothing above bit 35: `0000000N 000000YY`, with N small (2–b) and YY rising from block to block (0x40, 0x44, 0x4f, …). Their group field (bits 36–44) reads 0. The decoder used to follow it into group 0, which belongs to another block. That copied foreign voxels into these blocks: the same surfaces repeated every 16 voxels up the layers (+3, +19, +35 above the terrain). The floating slabs and sky-high free columns of W6p came from this.

Such blocks are now left unknown (`NavCell::blocks_plain`), and the terrain fills them. Scene 75718 has 113 of them in 395 blocks. Every real record there has bits 45 and up set.

`swprobe navfit <defs> <scene>...` fits each block's surfaces against the terrain under them. Real blocks that hold the ground sit +2 or +3 voxels (1–1.5 m) above it. That is the same offset as on Tristram (W6g), not a misplacement.

Result in world 69068 near (−1456, 112):

| Scene | Columns with a standing place | Before (W6p) |
|---|---|---|
| 75520 | 35,934 of 36,864 | 21,275 |
| 75718 | 36,859 | 31,605 |
| 75727 | 36,823 | 10,143 |

- The path from (−1392, 144) to (−1380, 205) crosses from scene 75718 into 75727: 135 steps, 76.9 m, 4.4 s in the viewer.
- The part reachable from the start is now about 46,000 places. On a map its edge follows the land, a cliff line and a hill, not straight lines.
- Goals on the plateau beyond the cliff stay unreachable. That is likely right, but it is not checked against the game.
- Tristram is unchanged: 118.8 m.
- Open: N and YY in plain records. YY may be the block's section 14 record; N's meaning is unknown.

**W6r. What a plain block record holds.** A plain record (W6q) is a span of section 14: bits 32–35 are a word count N and bits 0–31 the first word. Both were measured with `swprobe navplain` on 31 scenes of world 69068 within 300 m of (−1456, 112).

- **Counts:** 30,901 real records and 6,795 plain ones.
- **Spans follow each other.** Within a cell, a plain record's start minus the previous one's equals the previous N in 6,320 of 6,349 cases.
- **They fit.** All 6,795 spans lie inside section 14. In the cell checked they start at word 64, after a first run of 64 words.
- **The words are link words** (26-bit direction mask plus tag, W6k), such as `03e00200`, `04200806`, `04000800`. So a plain block carries connectivity but no voxels.
- **N is not a fill state.** For each N, the blocks are spread alike over three cases: under the ground, holding the ground and above it. For N = 2 that is 695, 1,885 and 526. N is not "solid" or "air".

HYPOTHESIS: a plain block is uniform space with no obstacle detail (no voxel tree), described only by its links. We leave its voxels unknown: the terrain fills them, and unknown counts as air for headroom.

Over 300 scenes: 279,978 blocks read, 349 invalid, and 48,686 plain (15%). The share of columns whose lowest surface lies within 1.5 m above the collision ground rose from 40.5% (1,185,305 of 2,926,867) to 43.4% (940,237 of 2,168,886). Columns that were filled only by copied voxels now have none.

**Speed.** Each column now works out its standing places once, as one 64-bit word per level: free, solid below, no solid in the headroom. A* keeps one map for cost and parent. The 76.9 m path in world 69068 takes 13 ms. Searching all 46,131 places reachable from (−1392, 144) without finding the goal takes 93 ms.

**In code.** `core/src/game/navigation.h` (`decode_nav_cell`, `load_navigation`; per column a 64-bit free mask and known mask, `surfaces()`; `regions`, each with tagged links, exits and exits2 lists, `links_parsed`, `NAV_DIRECTIONS`); `swprobe navgrid <defs> [n]`; in the viewer, `--navigation` draws each surface (a solid voxel with a free one above) as a small square at its height: green with 2 m or more of free space above it, orange with less. The game's collision (W9) shows where things stand and what blocks movement.

**W6v. Traversals.** A way crossed by a deed, not by walking, is a marker of `eGizmoType` 30 whose actor carries `TraversalGizmoData`. Most come in prefabs (`Traversal_DuckUnder_2m_Gizmo`, `Traversal_FreeClimb_5m_Gizmo`, ...).

- **Kind:** `ptBase[0].ptActorGizmoData[0].ptTraversalInstanceData[0].eTraversalType`: 0 jump, 1 duck under, 2 climb up, 3 climb down, 4 hand over hand, 5 slide, 6 ladder up, 7 ladder down.
- **Way:** `ptMarkerLinks[].nMarkerID`, in order, name markers of the same set. The last one's actor has `ptPropData[0].fIsTraversalExit` 1. The way leads from the gizmo to that exit only; a way there and back is two gizmos. A slide has one.
- **Reach:** `flOperationRadius` of the actor (1 m; more than 0 on 216 of 851 switches, 255 shrines, 88 signs, 40 doors): the hero uses it from there where that is farther than the least reach.
- **What a use takes:** `flGizmoUseTime` s (0.1 to 6; 781 actors, among them 310 switches, 155 shrines, 36 of 41 things to carry), with a bar where `fGizmoShowProgressBar` is set (772) and the word `hGizmoChannelingLabel` names in the list `GizmoOperationMessages` ("Placing...", "Unlocking..."). He breaks it off by going, by a blow of his own or by falling. OURS: a foe's blow does not break it off; the bar's look (`hud.holding_*`); the time may be changed (`play.use_time_times`). Portals (63) are walked into and never held. `tConditionData.snoGizmoCondition` and the marker's own conditions decide whether it is there.
- **Clips:** the anim sets name a clip for each of the powers `Player_Traversal_Jump`, `_Crawl`, `_ClimbUp`, `_ClimbDown`, `_Zipline`, `_Slide`, `_LadderUp`, `_LadderDown`. It has one permutation for each stretch of the way. HYPOTHESIS: which power goes with which kind is read from the names.

`NavGrid` holds them as links. A search goes over them only when asked to (`nav_search` with `links`): the hero and a person who leads him do, all others do not. Ours: an end is the standing place within 2 m that is nearest in height, then across, nearer to its own end than to the other, and from which one can walk on to 400 places (the top of a heap to crawl under is none); one moves straight from place to place (`viewer/traversal.gd`).

**W6v2. The door of a boss's hall.** A marker of spawn type `OpenWorld_Boss_DoorClicky` (`gbidSpawnLocType` 0xc2cb6202, 102 in the game) is where the server stands the door of a boss's hall. Most are linked (`ptMarkerLinks`) to a start location (`eGizmoType` 20) within, 1.6 to 6.3 m off: 792353:2 to 19 and 1141 to 1142 for Duriel. The door is not in the client's files, nor what it does. HYPOTHESIS: it takes the hero to that start. What shuts the hall may be baked into the scene like any wall: Duriel's two gratings (set 1079838) differ from a wall in no field.

- OURS: such a marker is a traversal of a kind of our own (8, `TRAVERSAL_BOSS_DOOR`) that ends at its start. It is there once the marker is counted (`condition_counted`, the other way about of `condition_stands`), so nothing changes for a hall that nobody asks for.
- The marker may lie behind the bars (Duriel's, 5 m). So the crossing begins at the nearest roomy place up to 8 m off from which one does not walk to the start within 30 m of it (`NavGrid::door_ends`). None: no crossing.
- Once open it leads out as well (9, `TRAVERSAL_BOSS_DOOR_OUT`, the same two places the other way about): Duriel's hall has no other way, and the quest after him (579837) goes on in the palace, which one comes to round by the upper town.
- When it opens: docs/11 QD4q2. The bars themselves stay in the picture, for no record tells them from a wall: the hero runs through them.

**W6y. Undrawn helpers and the ground under the cells.** Level designers lay helpers the game never draws.

- **A plate that hangs.** `UberKit_Floor_4m` asked for in look 7, which has no material, hangs 1.5 m over the way through `Ancients_Ruins_NS_POI_HoldoutTunnel_01`. As a floor it closed the passage under it. A level face of a look that draws nothing (`look_draws`) is a floor only where no floor lies more than a step under it (`Laying.helper`). HYPOTHESIS. One that also carries an `eNavBehavior` of 3 or 4 (W6z) gives way to any floor up to a step under it as well (`Laying.yields`). OURS: such a plate at 1.47 m lies on the stairs at the opening of `Ancients_Flooded_E_Arena_01` (set 357134, value 4) and made one step of 1 m of two of 0.5 m; the map shuts the ways beside it, so no way led to the third Echo of the Temple of the Deathspeaker (world 600761, marker 1259676:1). Without the plates altogether 98 columns of 250,661 lose their only floor; so none does, and 70 have another (48 scenes of the `Ancients_` set).
- **A ramp over stairs.** At the stairs of `Ancients_Ruins_N_Entrance_01`, the only way out of the tile, the cells drop by two voxels (1 m) over the whole width. `Nav_Walkable_Ramp_A_01` and `Nav_Walkable_Cube_A_01` lie there and fall smoothly from −2.2 to −2.6 m. `NavGrid::steps` (ours) allows a step of one voxel more than the climb where the noted ground heights differ by no more than the climb.

**W6z. Helpers that leave the ways alone.** Every baked instance (`InstanceGroupInstance`) has its own `eNavBehavior`. `Nav_NonWalkable_Cube_A_01` (the actor's own value is 1) carries 1 in `Ancients_Ruins_N_Entrance_01`. All 58 of them round the gate of the Temple of the Primes (scene `Sanctuary_Eastern_Continent_N14_W05`) carry 3, as decals and portals do; they fill the archway that quest 449617 leads through. HYPOTHESIS: 3 means the thing has no say in the ways. HYPOTHESIS: 4 means the same (decorations carry both alike: scree, moss, fungus). OURS: an instance of an appearance named `Nav_...` that carries 3 or 4 is left out of the walk grid (`SceneInstance::no_ways`). For other things (trees, rocks) 3 changes nothing here: the scenes' own cells know next to none of the props of either value, so they do not tell. A placed prefab's changed markers: W3n. The way is looked for among the scenes in the oblong round its two ends and 2 more on each side; where it crosses a dark cell there, more than 30 m from either end, among 6 more on each side, then over the whole world (`far_way.gd` WIDER): from (-420, -67) in Kehjistan to the vault at (-1397, 417) 8 dark cells among 150 scenes, none among 403.

**W10b. What fades for the camera.** `eFadeMethod` of a prop's marker (the low byte; a flag 0x100 stands beside it on some). Over 16 scenes: 0 on 44,268 things of every kind; 3 with a group on 3,427, most of them walls, pillars, roots and trims of the temples of Kurast; 4 with a group on 819, buildings and their dressing; 2 on 54, 3 and 4 without a group on 197. HYPOTHESIS: 3 is that of what stands at the camera's side of a room, 4 that of a building with a fade volume. OURS: a group of method 3 goes already when one of its things covers a point of a ring of 4 m round the hero (rule `world.occlude_ring`), not only himself. One of method 3 without a group goes by itself, by the same ring (34 in 64 scenes of the open world: the pillars and corner of the broken wall at (545, 99) in Nahantu stand 1.5 m before the camera and blackened the picture).

**W10d. What else a fade volume says.** `MarkerFadeVolumeData` has five fields beside its kind: `eFadeVolumeShape`, `eBehavior` and `nFadeGroup` are used; `unk_81c0263` (1 in some) and `unk_d014f8b` have no name, and no meaning was found.

**W10c. Group 0.** "No group" is 0x7fff in a baked thing's settings; 0 is a group like another. Prefab 1669967 `Tora_Buildings_Kurast_Throne_Room_03` has a fade volume without a number (marker 9814, `eFadeVolumeShape` 1, `eBehavior` 2) and 26 markers with `eOverrideFadeSettings` 3, method 4 and group 0; the scene holds 290 such parts 10 to 16 m from the volume's middle and the next 33 m from it. They go while the hero is in the volume. HYPOTHESIS: shape 1 is a ball. Volumes with `eBehavior` 0 that name no group carry `unk_d014f8b` 1: not read.

**W6z7. A door is a plate.** Of 61 doors looked at 59 have a box in `ptCollData` (`eCollisionShape` 2, `eNavBehavior` 1), 0.25 by 1.5 m half its sides in most, 0.5 by 4 in the largest. The circle of `wcylBounds` holds the whole width (1.1 to 4.2 m). A closed door stands in the way of the hero, and of a blow, by its box; its circle still says from how far it is used.

**W6u2. Beams on a floor.** Of the helpers in 45 scenes drawn at random, all 95 `Nav_Walkable_...` carry `eNavBehavior` 0, and of 108 `Nav_NonWalkable_Cube_A_01` 98 carry 1, five 3 and five 4. HYPOTHESIS: 0 marks a thing one may walk on. OURS: the sides of a prop that carries 0 do not fill a voxel (0.5 m) whose middle lies above the prop's top (`NavGrid::Laying::walked`). Two posts laid as the sill of the hut's door in scene 808862 end 1.14 and 1.16 m high, over ground at 1.0 m; they stood there as a wall up to 1.5 m, and quest 589546 (phases 261 and 320) had no way in or out. Before and after, over 12 scenes of the outer world: of 440,211 columns of floor none is lost, 976 have a floor at another height, 3 are new. In nine points of interest (44,451 columns) 3 differ.

**W6u3. Ground over a neighbour's foundation.** A thing's floor makes the voxels over it free, as room for a head. That is a guess, and it yields to what cells and terrain say, in whatever order the chunks are laid. Before, the first one won: a foundation cube (`UberKit_Cube_4m`, its top at 27.85 m) of chunk S28_W06 reached 6 m under the terrace of Temis, which the next chunk's terrain has at 28.92 m, and the terrace was laid at 28.0. Its people (28.9 m) stood in the air, and one of them closed the only step that was left.

**W6y2. What is there for its shadow.** The appearances named `ShadowBlocker...` only cast shadows (`07_appearances.md`), but they have collision meshes. One of them, 12 m wide, filled the doorway between two halls of Kor Valar's ramparts. Their collision is left out of the walk grid. The same holds for `Ambient_Light_Blocker...` (161 in 824 scenes of `Sanctuary_Eastern_Continent`, 146 of them with `eNavBehavior` 0): hollow boxes tens of metres tall round a building, which shut the hideout of quest 496206 off from the shore and drew as black slabs beside it.

**W6s2. Where a tile's map says nothing.** The map of a dungeon tile may leave out the way to one of its exits, or be empty altogether (`Protodun_Flooded_FLEX_POI_CSD_Hawe_ZakFortCrypts_DurielRoom_DownBelow`, 4 x 4 pixels). OURS (`NavGrid::open_unmapped`): where the map ends more than 10 m from an exit's edge, that end is left to the cells, and an empty map closes nothing.

**W3j. A way out that names an entrance.** `ptPortalGizmoData.dwEntranceNameToFind` of a portal is the `dwEntranceName` (`ptPortalDestGizmoData`, `eGizmoType` 20) of the start it comes out at, in the world of `snoSpecifiedWorld`. Of the 5 such portals into world 69068 found in 4635 marker sets each name belongs to exactly one start. The back door of the Temple of the Primes (portal 809038:17) names 10989, a start in the prefab `CSD_Step_MtCivo_TempleoftheTriune_Exit` that layer 555870 places 8 m from Taissa, on a ledge no way leads up to. In code: `_leave_by` in `viewer/prologue.gd`; the start is looked for in the layers of the outer world that stood, the quest's and those its quests name. Where it is in none of them the hero comes out where he went in, as from a portal without a name.

**W6s3. A dungeon tile ends at its rectangle.** Tiles have cliffs and far scenery outside their own rectangle, to be seen from inside. `Ancients_Blood_FLEX_POI_Underworld_01` has some 50 m away, and they shut the entrance hall of the Necropolis two tiles further on. OURS: of a dungeon's tile, the walk grid keeps what lies in the tile's rectangle and 2 m beside it (`NavGrid::keep_within`); scenes of the open world are not cut.

**W6s4. Two tiles whose ways do not face each other.** The map of the Necropolis' last room begins at 32 to 42 m of the side it shares with its neighbour, whose own way ends in the middle, at 48 m. Each map shut the other's way, though the floor goes on along the seam. OURS (`join_masks` in `viewer/world_gates.gd`): where the open stretches of two maps along a 32 m side share less than 1.5 m, both maps are also opened in a strip 4 m wide along the seam, between the two nearest stretches (rule `world.mask_seam_depth`). The ground and what stands on it still decide. That dungeon has two such seams.

**W6s5. A map that fades before its own exit.** The map of the shore room (814010) of the Temple of the Deathspeaker holds 150 and more on the road to its exit at y-, but as little as 41 in the last metre, under the 77 from which a place counts as open; so that exit was shut on every layout. OURS: where two maps' ways do face each other, both are opened along the shared stretch as deep as an opening is looked for (`SEAM_LOOK`, 1.5 m). With it the three Echoes and the last trigger are reached on the layouts of seeds 1 to 10.

**W6s6. The map gives way to the quest.** The map may leave a stretch dark that a quest leads over, though the cells, the ground and the things on it let one through. Of the quests' ways that the audit (docs/11 QD4s) found shut, the map alone shut 15; on 14 of them the dark stretch is 1.5 to 15 m long, on one 35 m. Ways that end on another floor (more than 4 m over or under the goal) are not counted. OURS (`viewer/quest_barriers.gd` dark_between, rules `world.mask_yields`, `world.mask_yield_most` 16 m, `world.mask_yield_wide` 1 m): where no way leads from the hero to the quest's present goal, and no barrier and no boss's door explains it, a way is looked for that goes over dark columns too, each step on one 40 steps dearer (`NavGrid::find_path` `dark`). If its dark part is no longer than the rule allows, the columns within 1 m of it are open from the next grid on (`open_round`), until another world's ground is laid. A goal that lies in the dark itself may lie farther in (`world.mask_yield_goal_most`, 40 m), and the ground within `world.mask_yield_goal_wide` (15 m) of it is open too: the whole court of Travincal is dark on the map (1478574 phase 136), and quests fight there. Two looks must agree, and a goal is asked about once for each grid. Not where a barrier stands that the quest itself is to take away: near Clocheen 7.5 m of dark ground lead round the vines. Nothing of it is saved; it is found again.

**W6s7. A way the mask's edge pinches.** The masks' edges are soft, and their threshold is ours (`world.mask_open`): by the ruins at the docks of Temis the last column of a strip has 64 to 79 against 77, and the strip met the ground beyond at a corner, over which no step leads (quest 2540879 stood still there). OURS: where two open columns meet at a corner, the fourth has no floor beside, and the mask alone closes the one between them, with a floor a step from both, that column is open (`open_pinches`, before the grid is used).

**W3f. A foe whose looks are a prefab.** `Frac_Cursed_Tumor_01_Corner_2x2_01_Multistage` (1185647) is a monster with the appearance `MrHardpoint`, an empty mark, and with no `arAnimSets`. It wears a prefab (`snoPrefabAttachment`) of 20 things. HYPOTHESIS: the thing at the prefab's middle that has clips (`Frac_Cursed_Tumor_Core_01_Dyn`) stands for it: the foe takes that one's looks, rest and death (`prefab_core` in `scene.h`). Where nothing with clips stands at the middle, the nearest to it is taken: the weak wall of Guulrahn's jail (`Guulrahn_CrackedWall_Multistage`, 976098) is ten pieces, `Guulrahn_CrackedWall_01_Dyn` and on, the nearest 1.02 m off (times the marker's scale, 2 at one of them). The records name damage stages (at 0.75 and 0.5 of its life) with an effect group each. Here the prefab's other breakable things (gizmo type 48) go when the foe has fallen (HYPOTHESIS), in dungeons; in the open world they stay.

**W6y. Hidden places and barriers.** (1) `MapSecret_Volume` (533950, `eType` 13) is a box of one metre times its marker's `vecScale`, (its actor's `tScaleRange`, 0.5, is the model's alone: halved, the boxes no longer covered the fallen bridge of the Temple of the Deathspeaker, 952268, nor the rooms of 480669, and the mask shut both), laid over rooms the minimap mask leaves out: the three rooms behind the secret door of `Protodun_South_FLEX_POI_EavesDropTyrantKing_01`. Inside it the mask closes nothing. (2) `DRLGKit_fxKit_harmless_barrierWall_*` (`eType` 4, a box 1 x 6 x 7 m) stands in doorways. Of 40 in the 2824 marker sets of quests, dungeons and bosses 15 carry an actor group (`arActorGroups`), the one before the boss of 485695 among them; no quest or marker names the group. HYPOTHESIS: the server's script of the fight raises and takes away those of a group. OURS: a server prop with a group shuts no way but while a boss fights beside it (`viewer/barriers.gd`, [10](10_actors.md) "The barrier of a boss's hall").

**W3l. Ways and level areas in a layer with baked models.** Play reads the markers of a chunk's layers for its ways into other worlds, its level areas and its sounds, but skipped the layers that hold baked instances (some are tens of megabytes). The door of Elias's palace (portal 134 of 575424, to world 551995) stands in such a layer, so quest 574680 had nowhere to lead. The layout now counts in `ways` the markers of each layer that name a world or hold a level area, and those layers are read too.

**W3m. The level areas of a world of tiles.** `WorldDefinition.arDRLGLevelAreas` lists them (804 of the 882 worlds have one or more). The tiles serve many worlds, and their `MarkerLevelAreaVolumeData` volumes name only a stand-in, `Dungeon_LevelArea_Alternate1` (224599). HYPOTHESIS: the area named as the world is holds everywhere else (quest 574680, phase 41, asks for `CSD_Kehj_Magnus_EliasPalace` to be entered, and the palace has no volume of it), and the stand-in is the world's area whose name ends in 2. With more than two areas (109 worlds) the others have no place of their own: a phase that asks for one is answered at the phase's place.

**W3o. Baked models that are not drawn.** `ptInstanceGroups[].dwFlags` has bit 0x20 in nearly every group. Of about 1.2 million baked instances in 5,845 marker sets drawn at random, some 140 lack it: 51 `Ambient_Light_Blocker`, the three `Blockout_Cylinder` of `Scos_Hills (Game)` (they stand inside three standing stones), four `Cave_Base_Roof_01`, four `Nav_NonWalkable_Cube_A_01`, and about 80 pieces of thatch, rope and beams (`Scos_Building_*`). HYPOTHESIS: the bit says the group is drawn; the rest only takes part in the baked light and the ways. They are given to the viewer without a model (`SceneInstance::drawn`), and the walk grid keeps them, by their own `eNavBehavior`.

**W3n. A prefab's markers changed where it is put down.** `MarkerPrefabData.arPrefabCustomizations[]` {`snoPrefab`, `arCustomizedMarkers[].tMarker`} holds whole markers that stand in place of the prefab's own of the same `nID`, in the prefab's frame, for this one placing; those of an outer prefab go before an inner one's. `swprobe customs` reads them all: 27,456 in 1,535 of 69,437 marker sets. 16,203 name an `nID` the prefab does not have; they change nothing, for nothing is there to be replaced. Of the other 11,253, 7,005 have another place and 1,173 another actor; none is a height field. Where the set that holds the change is baked, the changed thing, or all that is in a changed inner prefab, is among its baked instances at the changed place already (all 90 pieces of the ten changed in `Sanctuary_Eastern_Continent_S03_W04`). Then the prefab's own goes and nothing is put down again (`scene.cpp`, ours: a baked instance of that model within 0.03 m). 660 of the 4,044 scenes have such a change in a layer of their own. In 100 of them read before and after, 15 look otherwise: 269 of 936,055 instances went, 37 came back at their changed place (`Zak_Dark_NSW_01`: 28 moved), the others were there baked; 50 scenes without a change are the same to the last instance. The parts of the walk grid kept on the disk are laid anew only for scenes with a changed actor or prefab (`SceneLayout::customized_things`); all others' are marked with the new revision when first read (`nav_store.h`, `stands_as_before`).

**W3i. The layer a scene does not list.** 1225 of the 3945 scenes with a marker set named `<scene> (Game)` do not name it in `arLayers`; 144 of these sets hold markers. Their `dwMarkerSetFlags` are 513 (0x201), those of the listed ones 66049 (0x10201). They hold portals, `Start_Location_0`, prefabs named `..._SP`, `UberKit_ServerProp_Collision_Cube_Invisible`: `ProtoDun_Jail_S_POI_TunnelExit_01 (Game)` (838642) has the way out of Guulrahn's jail, under the condition `QST_Step_Arc_GuulrahnCity_Exit`. HYPOTHESIS: the server alone puts them down. Here they are placed with the listed layers. The same goes for a set of a room under any other name when a quest names a marker on it: the petals of quest 525526 lie on `Pale_Scos_FLEX_POI_IGC_SLD_EldhaimeEstate_01 (Game_Props)` (707718, flags 513, no label), which the scene does not list either. Unlisted sets that no quest names stay out: most are populations, checkpoints and things of a season.

**W3g. A foe that shuts a way.** The marker of such a foe (`ptMonsterActorData`) is linked (`ptMarkerLinks`) to the slime (`Ancients_FleshWebbing_...`) and to the `InvisibleCollider_Box_4x8_01_Arrangement_SP` or `Traversal_Controller` that shut the ways of the hall. HYPOTHESIS: the linked things stand while the foe does. They are given one more condition, "the foe of this marker stands" (`condition_stands` in `condition.h`), so what hides them and opens the walk grid is what does it for a quest's phase. A foe linked to neither a wall nor a climb changes nothing. The fallen of a dungeon are kept in the save. The climbs themselves are open from the start (not right yet: the controller should wait for the foe).

**W3k. A cube over a door.** The layer of quest 496206 puts `UberKit_ServerProp_Collision_Cube_Invisible` (3.2 m) over the door to the back room of the hideout; no link, condition or phase names it, so the game's server takes it away by a script. OURS: such a cube is left out when its box holds a door of its own layer, for a closed door shuts the way by itself. Among 127 such cubes in 798 quest layers it is the only one.

**W3h. A wall that waits for a spawner.** The last growth of that hall is put out by a spawner (`eGizmoType` 28). The spawner's marker and the wall before the way on are both linked to the marker of a small quest (group 31). HYPOTHESIS: things linked to such a marker, when an `InvisibleCollider` is among them and exactly one spawner, stand until the spawner's foe has fallen.

**W3q. Blocking bodies are solid within.** The body of a server's prop (`ptCollData`, `eNavBehavior` 1, a cylinder or a box) is laid into the walk grid with its inside, not with its walls alone (`NavGrid::fill_placed`): the 5 m fog over the steps of Clocheen left the floor within it standing, and a hero put or led in there walked about inside. A thing felled or broken has no body left for anyone (`radius` 0 in the viewer). So do the walls of light in doorways (`DRLGKit_fxKit_harmless_barrierWall_*`, W6y) that carry no actor group: nothing in the files takes away the one in the boss's hall of the smugglers' run (2241606:4), behind which the phase's portal lies.

**W3r. A way back where the tiles hold none.** World 522988 (the Heart of the Moors) has two rooms of its own, 920739 with the start and the way out, and 559283 with the fight, and a third that joins them. Ours laid one room alone (now all three, docs/11_dungeons.md DG3), which may hold no way out. OURS: tiles with a start and no portal get one back to the world the hero came from, at the start (`world_gates.gd` way_back, rule `world.way_back`). A way out takes the hero only where he means to leave, as the ways of an open world do: not in a fight, a dodge or a run at a foe, nor while his own way leads past it. The ship of quest 2128116 (world 2128109) has its foes round that start, and he was put ashore in the midst of them, again and again.

**W3v. A plan among several pools.** World 2403840 (the Sightless Eye of 2402623) has a pool with a marker set (2289222) and two more; no file has the plan's tiles, but what the set holds stands on their floors. Of a world that is one pool alone the tiles are told so (`told_by`); here, ours: (1) a tile bigger than a cell lies where four things of the room's layer or more, in two cells or more, all have a floor of it within 1 m; of several such places the one with the most floor round them. That puts the hall 2271866 at (-4, -3) cells from the room, its first person in the middle of its round place and a trigger at the mouth of another, and the hall with the portal out at (-2, 4). (2) Corridors go to the other cells that have things, and all is joined (`dungeon.h` `by_halls`). (3) Of `world.layouts_looked_at` such layouts, or of ordinary ones where no big tile agrees, the one with the most things on a floor is laid (`liked`; 94 % there). (4) A start that lies off its own tile (the traversals' of that set, 24 m beside them) is none; with no other one comes in at the first place the quest has there, by the order of its phases (`world_gates.gd` `start_by_quest`).

**W3s. The far door.** The outer world may have two portals into one dungeon. Those of 522993: 54 of 531756 at its front (`dwEntranceNameToFind` -1) and 1 of 534643 `CSD_Scos_Eldhaime_Ruins_Exit`, a prefab of the same set, 45 m off in the ruin behind (171). Sets called `_Exit` look for the start 171 (493712, 534641, 1373230, 1580275, 1583457), fronts for 172 or none. HYPOTHESIS: 171 is the far side. OURS: a hero who goes out of the room the quest leaves by (`world_gates.gd` far_way) comes out at the portal that looks for 171; by any other way out he comes out where he went in. Measured in the walk grid of quest 532967: from the far door a way leads to the great hall (807334:8) and back, from the front none.

**W3t. What the server puts down at a bare mark.** A few prefabs hold in the client's file one `MarkerLocation` alone, linked to markers that are not in the file: names for the server, which puts the things down itself. 726695 (`Lilith_BreakbleFloor_Phase1`, marker 683693:484 in the hall 683702 of world 585726) is the upper floor of the last arena. OURS: `viewer/server_lays.json` says by the prefab what it gets (`server_lays` in `scene.h`), in the prefab's frame; the things are then read as markers of that prefab, so they are drawn and walked on as any others. `solid` makes the collision of actors' models ground (else only their own bodies count), `collision` names the model whose collision is taken where its own has none. A file `user://server_lays.json` goes before ours, the rule `world.server_lays` turns it off. When our file changes, `NAV_STORE_REVISION` is to be raised.

**W3u. What only lights the baked light.** HYPOTHESIS: bit 0x8000000 of `dwMarkerFlags` is "not seen in play". In all 69,437 marker sets 487 markers of actors have it: 441 are coloured balls, sheets and tubes (`reflectorSphere`, `reflectorQuad`, `reflectorTube`, the Sun's two; shader `scene_def_gbuff_emitAmbient`) that throw light into the baked light of a hall, the others light blockers, domes of sky, pins, marker locations and "invisible" beings. `reflectorSphere` was the even blue ball in the air of the Yshari Archive (world 2323345: 8 balls and 4 sheets). One whose actor is scenery (`eType` 3 or 5) is not placed; a being or a quest's thing with the bit keeps its place, for a script may show it. 86 such reflectors do not have the bit (`Lighting_Fire` of a few camps, some films) and are still drawn. Not read: a marker's own values for its material (`ptBase[0].ptRunTimeMaterialValues`, 1,063 markers of other things: "Env Wetness Override", "Alpha Brightness Global", "Color Global Tint" ...).

**W3x. Values laid over materials.** A marker may give the materials of its thing other values than their own: `ptRunTimeMaterialValues` (the type the materials themselves have, docs/07 A8) of `MarkerEffectGroupData` (18,344 in 2,990 sets), `MarkerDecalData` (11,367 in 537), `MarkerActorData` (1,577 in 435) and of a prefab's `tPrefabData` (223 on markers). In all 69,437 sets; in `MarkerInstanceGroup`, which has the field as well, no record fills it. An entry names a `MaterialValue` (kind 81: 2,830 records that are names and hold nothing), a number or four, a curve (`nPathValGraphIndex`, 798 markers; HYPOTHESIS: `nScalarFunction` 8 is the hour of the day) and an `eLightGroup` (989, all of "Color Global Tint", 841 of them plain white: HYPOTHESIS: the weather's `pathMaterialOverrideColor` of that group, W7i).

HYPOTHESIS: a laid value stands in place of the material's own of that name; what a prefab lays goes to all it puts down, and of one name the inner marker's stays. The layout gives them (`laid` of markers and particles, `instance_laid`); `viewer/laid_values.gd` draws them:

- effects' pictures: "Color Global Tint", "color tint", "Color Intensity", "Alpha Brightness Global", "Low" and "High EV Alpha", and where the picture adds to the light the glows ("emissive multiplier", "Emissive" and others), as so many times the material's own. OURS: no more than `materials.laid_most` times;
- decals: "color tint", "Alpha Multipler" (so the files spell it), "HSV_HueShift", "HSV_Saturation", "HSV_Value", and now the material's own of these where the marker says none. HYPOTHESIS: the hue in turns, the other two as shares. OURS: they turn the picture's mean colour, and all of it by one factor: a picture for each would fill the engine's atlas;
- things and effects' models: the same, "color", "Env Albedo Brightness", the ghosts' "NPC Ghost ... Shift". A surface gets a copy of its material, one for all that have the same values, and keeps the shared one otherwise; batches are kept apart by their values.

Not drawn: "Alpha Test Threshold" (2,480) and "Alpha Test Softness" (1,565) of decals, "Shape Mask Color Gradient Influence", "Highlight ...": compiled code; "Env Wetness Override" (2,100), "Bloodiness ...": we draw no wet and no bloody surfaces; `arPrefabDataInfo` (1,798, named by a hash of the way to a marker; nearly all wetness). Rule `materials.laid_values`. Check: `check_laid_values.gd`.

**W3w. What else a marker set says.** Read in a sample of 2,480 of the 69,437 sets, one in 28 (all of them would take four hours). Used since:

- `MarkerActorData.ptNPCActorData[0]` (48 sets): how a person placed here looks, before what his own record says (`10_actors.md`, the colours of townspeople);
- `eFacingType` and `flSpecificFacing` of a spawner (57 and 4): HYPOTHESIS: 1 those who come out face the hero, 2 the angle given, 3 any way, 0 as the marker stands. Rule `fight.spawner_facing`.

Not used, by the number of sets:

- the same in every set that has them, so nothing to tell apart: `vecMirrored` (1,852, always 1, 1, 1), seven nameless fields and `wpOrigin` of the set (2,480), of lights `flShadowFadeStartRatio` and `...EndRatio`, `unk_152a21b`, `unk_e97490d` (197), `flSystemDuration` (192);
- the makers' tools and data of the server: `unk_529dc44` (995), `arPrefabDataInfo`, `dwMarkerPathID` (353), `ptGroupData` (98), `arLODs` (173);
- what water, ocean and ground fog are baked into: `tBakedFlowMapTextureInfo`, `tBakedGroundFogMaskTextureInfo`, the index lists, `arFogMask`, `arOceanMask`, the wave lengths (192);
- lights: `pathShadowIntensity` (mostly 1), `tMatTexProjected` (few filled), `pathSourceRadius`, `flShadowZBias`, `flShadowZSlopeScaleBias`, `flShadowNearPlane`, `flSoftShadowRadius` (197), `dwAffectsFlags` (191), `eMobility` (180): W7i;
- reflection probes: `eReflectionProbeShape` (135), `unk_4f5b254` (149): the player has none;
- looked at and left (`17_actor_marker_fields.md` F6): `dwMarkerActorFlags` (346), `eOverrideFadeSettings` (277);
- not worked out: `unk_4327903` (275), `unk_114300f` (193), `bDieOverride` and `unk_3d07f2f` (83), `fSpawnTimeIsADelay` (76), `hFlavorTextOverride` (16), `flDelayBeforeDeath` (13), `eTriggerBehavior` (8), `eAmbientSoundShape` (17, always 2), and the poses of the dead `arBakedBoneTransforms` (4).

Check: `checks/check_place_more.tscn`.

**W3v. What a small quest puts in the way.** The small quests have sets of their own, prefabs that hold the quest's marker (group 31). Server's props with a body in them (`eType` 4, `eNavBehavior` 1) shut ways: 1515641, the caves of Kichuk, has rock falls in the mouths (`Tega_Stronghold_Caveblocker_*`) and seven cubes, while the stronghold's quest sends the hero into the caves one phase before that small quest begins. No condition, group or phase names them. HYPOTHESIS: they stand while the small quest goes. Each stands under `condition_stands` of the quest's marker, in the nested prefabs too; `prologue.gd` `_progress` tells that marker gone in every phase of the quest in play that does not wait for the small quest (event 41). OURS: the bare bodies (Collision, Collider, Blocker in their names) never stand, for the last foes of the waves (1572533) stand behind four of them, and nothing read says when they go. Checked in the walk grid by `checks/check_small_sets.gd`. Sets of small quests that no quest in play names stay as they were.

What lies in the arena, and where, read from the files:

- `1043103` (`Hell_Fort_Cath_Arena_States`) puts the states A, B, C and D at one origin, each turned by 45 degrees. A (1042528) is the ring outside, its face 2.9 m under the origin; B, C and D are the edges of the middle, west, north and south, at the origin's height. None of them covers the middle: together their collision has some 200 of its 740 m2. The east edge lies in the scene itself (683692).
- The middle is the actor 739237 (`Test_Lilith_BreakableArena_01`, model 739231), four pieces whose outline fills the ring. It has no collision; the model 904392 (`Test_Lilith_BreakableArena_NavProxy`) has the same outline and 590 triangles of it. HYPOTHESIS: the game shows this model, whose name says "Test"; no other in the files has this shape.
- 1439770 (`Server_Prop_..._State_A_Dyn`) is the ring again, in pieces that fall by a texture's motion (docs/10 M18c), without collision. It is not put down beside A.
- The origin: `Hell_Fort_StairsRailing_B_01_lowres` stands seven times in C and D and five times in the scene, all twelve 30 degrees apart on one circle (7.965 and 7.957 m). The two circles fall together with the origin at (26.684, 26.476, 5.065), turned by 45 degrees. The middle's face is then at 4.84 to 4.91; Neyrelle's marker is at 4.85, the start locations at 4.88. The scene's own steps end at that height, so the ways join.

Not done: the floor that breaks in the second part of the fight (effects 1204010, 1205879, 1206627 and 1332115). `viewer/checks/check_server_lays.gd` walks from the door of the hall to Neyrelle and out again.

**W3p. A barrier that no condition lifts.** A shut door that starts disabled (`fGizmoStartsDisabled` in its marker or its actor), names no condition, is in no actor group and wears a prefab (`snoPrefabAttachment`) stands under `condition_stands` of its own marker, as the things of W3g stand by their foe. It is a blocker of the walk grid, not a passage (W6t). With it go the server's props (`eType` 4) that its marker is linked to, that share its group (`unk_c339f69`) or whose body (`eNavBehavior` 1) holds its place. A breakable container that wears a prefab stands under a condition of its own too, so that its prefab goes once it is broken. When a barrier goes: docs/11 QD4q.

**W3q. A body without a picture that the server puts there.** Quest layers hold some thousand actors of `eType` 4 with a body (`eNavBehavior` 1) and no picture of their own: `UberKit_ServerProp_Collision_Cube*`, `InvisibleCollider_*`, `*Blocker*`. In 1656 quest layers no link, group or phase takes them away; most bound a place for good. But the layer of the fight at Lorath's hut (2102962) fills the hut with a cube of 6 m and stands a blocker of 1.5 m in its doorway, its condition holds through the whole chapter, and phase 16 of 1478531 wants the hero in the hut: the server takes them away by a script. OURS: each such body stands under `condition_stands` of its own marker, and `quest_barriers.gd` lifts one, for good, where it alone parts the hero from the present goal (as the barriers of W3p; rules `world.props_go`, `world.prop_near`). Known by the name (`Collision`, `Collider`, `Blocker`) or by the record of its collision (`tCollisionSettings.snoCollision`: `DRLG_ProminentBlocker_ServerProp`, `Interactives_FullBlocker` ...), also one with a picture (the dark before a memory, 2410386). HYPOTHESIS: those a switch (`eGizmoType` 57) is linked to (`ptMarkerLinks`) go together, once a phase that waits for that switch, or for an actor group it is in, is over (2378736:947 in phase 67 of 2401841); what else a switch is linked to may just as well come as go, and is left.

**W6x. Conditions in the stored grid.** A condition made of two (a layer's and a marker's) has a number of its own, given in the order they are read, so it is another in the next run. The parts of the walk grid on the disk name such a condition by what it is made of (`condition_told`), not by that number: before, a part read from the disk did not notice that its condition had changed.

**W6o2. Setting someone down.** The nearest standing place to a shut gate may be the nook behind its wing. OURS: the hero is put at the nearest place from which 400 others can be walked to (`NavGrid::settle`).

**W6t3. A door that stands open.** `ptBase[0].ptActorGizmoData[0].ptDoorGizmoData[0].fDoorOpen` 1 on a door's marker: 38 of the 342 doors in the open world's zone sets, most of them the twin of one that is shut in another set at the same place (752705:51 of quest 535877 and 583128:423 of the land after the campaign, both in Clocheen). It is put down open (`ambient.gd`). The second belongs to a public game (583129) and is never seen in the campaign; a quest that opens the door at a place means the one that is shut (`open_door_at`).

**W6p2. Ground that is not drawn is none.** A terrain field may leave cells undrawn (W4e): scene 952268, a tile of the Deathspeaker's temple, has a hole of 8 x 8 m where stairs lead down from its upper floor, and the walk cells know nothing there (a block without a tree, W6q). The field, level at 0 m, was laid as ground over the stairs and shut the only way of quest 600410, phase 121. `NavGrid::add_terrain` lays drawn cells only, as `add_surface` did. Measured: of 14 scenes of the open world 15 columns of 146,561 have no floor any more; of 19 dungeon tiles 211 of 148,156, and 7,788 have another floor. In the one looked at closer (475159) those lost lie in rubble beside the way.

**W6t4. Doors thicker than a wall.** Four `DesignKit_InvisibleDoor` of 6 m (1254477, group 0x08886ec2) stand round the pillar that falls at the entrance of that temple, on a bank that drops by 2.5 m. Opened as W6t has it, each dug a level ditch into the bank. OURS: a door whose box reaches more than 1 m to each side of its middle lays a floor only where there is none within its height (from 1 m under its foot).

**W6t2. Doors in no wall.** A quest's layer may hold a `DesignKit_InvisibleDoor` to shut a way for a while; Kor Valar's (543930:217) stands 0.9 m under the floor of the hall. Opened as W6t has it, it dug a ditch across the hall. OURS: a door opens nothing where a way 1 m wide leads through it already, on a floor from 1 m under its foot to 1.5 m over it. All doors are therefore opened last, on the joined grid.

**W6w. The floors of buildings.** A building's marker set may hold a height field of its own (a marker of `eType` 8, W4d) with materials such as `Frac_Terrain_Wood_Floor_A`: the boards of its inside. The hut `Frac_Building_Loraths_House_01` lays 11.7 x 14.7 m of them, 2.08 m over its origin, and has no other floor. `NavGrid::add_field` lays the triangles the game draws of such a field as floor, turned as the prefab is, before the walls, which win. The conditions of the prefab's marker decide whether it is there. HYPOTHESIS: what is drawn of the field is what one walks on.

A scene's own smaller field may be turned and tilted as well, without a prefab: the walk before Kyovashad's cathedral (scene 75520) is one of 32 x 9 m with the rotation (-0.07, 0.19, 0.36, 0.91). `add_terrain` lays only fields that are not turned; the others go through `add_field` by their triangles.

**W5b. A scene may reach beyond its square.** `SceneDefinition.aabbBounds` (`wp` the middle, `wvExt` the half sizes, in the scene's own space) tells what a scene's things take up, `flGridSize` the step of its grid. Of the 1,220 chunks of `Sanctuary_Eastern_Continent` 201 reach 24 m and more beyond their square, 67 of them 48 m and more. `S28_W08` (89357) takes up 160 x 129 m: the ramp to the Temple of Courage is its own, though it stands on the next square. Play therefore asks for a chunk by where its things are, and the square counts alone where they leave it by less (`world.chunk_reach_from`, OURS).

**W6z. The way over ground not read yet.** The scenes' minimap masks (`mmap_<scene name>`) hold the whole world's roads: 64 x 64 cells of 1.5 m to a scene, open where the mask is bright. OURS (`viewer/far_way.gd`): for a goal in a chunk that is not read, the shortest way over the masks of the scenes between, and two scenes round them, is found first (80 scenes: 2 s to read once, 54 ms to search); the walk grid then gives each piece of it that stands. A dark cell costs as much as 40 bright ones, so a gate or a climb the mask leaves dark is crossed only where there is no other way. From Kyovashad's cathedral to Kor Valar: 392 cells, none dark. The same map is asked when the ground that stands leads only to a place more than `play.round_from` metres off a quest's target (521681, phase 25: a ledge over the hollow, whose way in lies behind a scene not read yet). The masks are kept on the disk once cut to 64 x 64 (`way_mask_<scene>` in the folder of the game's version; another reader of ours or another `world.mask_open` makes them again): 49 of them are back in 0.2 s, made in 4.3 s. The masks know no heights: each place of the way is looked for at the height of the one before it (OURS), or a ramp with rock beneath it leads him under it (the Temple of Courage, 1933088 phase 222).

**W6z2. Ground to walk on comes first.** OURS (`viewer/scenes.gd`): when the hero comes to a chunk within `load.ahead_seconds` and its part of the walk grid is not on the disk, the chunk's layout and minimap mask are read and the part is laid before the look of any chunk is read (`load.grid_ahead`); of several the one he comes to first is the first. While the ground waits for the reading thread, each job of the cells' objects or of actors is followed by one of the ground's, and while the grid is missing on his way, or a chunk he comes to or the camera may see does not stand yet, the ground alone has the thread (`load.ground_turns`). The look of a chunk that can be walked goes before the grid of one he comes to later: with a grid laid under him he ran on over nothing. (HYPOTHESIS: the black shining strip at the edge of the last chunk was that chunk's own water, a sheet of 96 x 96 m at height 0 in every chunk read there, 2 to 48 m under its ground: seen past the edge from the slanted camera while the next chunk does not stand.) Checked by `viewer/checks/check_turns.tscn`.

**W6z4. The weather before the picture.** The light of a place (the level area's `snoWeather`, else that of the world or of its tiles' set) is read and put on under the loading picture, in every world the hero comes to (`_weather_stands` in `viewer/prologue.gd`). The plan read ahead knows only the weather of the area the quest names. A saved hero often stands in another, and a world of tiles was never asked ahead. Such a weather waited for the worker after the picture had gone, 13 to 23 s in two logs, while the world stood in the viewer's own light with no fog and no rain. In play a weather not known yet takes the worker's first free turn (`Game.first_turn`).

**W6z5. An area without a weather in a world of a fixed layout.** `snoWeather` of a level area may be null (Hell: 1089106 and 1089080). Then the world's own counts (`WorldDefinition.tEnvironment.snoWeather`: 579397 has 729135 `weather_Hell_Exterior_physical`), as it did for worlds of tiles alone before (`prologue.gd` `_weather_place`). Sanctuary's (69068) is 1068331, with no fields of its own: its parent's plain daylight.

**W6z5. Who stands at the start.** OURS (`_later_actors` in `viewer/scenes.gd`, rule `load.layers_later`): the marker sets of a subzone's quests lie over a whole region (quest 526162: 119 sets with 7,660 actors), and all their actors were read and put down under the loading picture. Now those within `LATE_WITHIN` of the hero stand at the start, and those the quest's record names in any of its phases (`_quest_needs` in `viewer/prologue.gd`): by `snoActor`, by a marker (`snoMarkerSet`, `nID`), or by an actor group (`gbidActorGroup` against the markers' `arActorGroups`). The others come in play, the nearest first, their clips and sounds with them. Whoever comes later takes the anim set their marker gives them (`snoStartingAnimSetOverride`) as those of the start do (`_folk_come` in `viewer/quest_runner.gd`). Checked by `viewer/checks/check_late_actors.tscn`.

**W6z6. What a walk reads beside the ground.** OURS. Everything read in play went through one thread, and on a walk of 1.2 km objects near the hero waited 16 to 36 s while it was at the ground and the walk grids. A placed object needs the game's files only when its model is not on the disk yet; so objects whose model is known are placed at once, and models kept on the disk are read on a thread of their own (`_side_tick` in `viewer/scenes.gd`, rules `load.second_reader`, `load.second_reader_ms`). Cells within `load.bare_near` of the hero that lack a model only the files have take every other job of the first thread, also while the ground is missing. The clips of actors who come in play are made animations of beside the first thread too (`_late_read`): with a village's people that was 9 of the 20 s a chunk waited behind them. A chunk's objects are named by the layout that is read for its ground, so they join the objects' cells with the ground (rule `load.objects_with_ground`) and not after the decals, sounds and devices of the chunk, which wait for the first thread. A model the disk does not hold is read by a reader of its own beside that thread (rule `load.models_reader`). The same walk of 676 m on a rail, objects within 15 m missing: 23.4 and 28.0 % of the time before, 4.8 and 4.8 % after; at a first visit, with nothing kept on the disk, 93 % before and 70 % after: there the making of the models itself is what is waited for.

A ground field's mesh is laid by the library (`SwGround`): 40 to 70 ms for a chunk instead of 0.65 to 0.9 s in the script. The layers' pictures lie in arrays with room for more (`world.ground_layers_room`), so a chunk that brings a new layer writes one place instead of making the arrays anew.

The ground of a chunk comes before the rest of it. Its layout, fields and layers are half a second of the 0.6 to 4.5 s a chunk takes to read, and they were shown only with the rest, up to 25 s after the read began. A second reader over the same open archives (`SwStorage.beside`: 0.4 ms to make, nothing of the archives kept twice) now reads them on a thread of its own for every chunk within `world.chunk_near`, and they stand at once; rocks, sounds, devices, objects and actors follow on the worker (`load.ground_reader`). Water, and a floor under a condition, come with the rest.

While the hero is within `load.ground_alone_within` seconds of ground that he cannot walk yet, the worker serves the ground alone and lets in one job of others every `load.ground_alone_s` seconds. The walk grid lays the world's layers in groups of eight, so layers put down in play are read and laid without the 160 that lie there (2 to 4 s each time before). The people of a village share one unseen body, and 118 of them were read as one job of 17.7 s; now each kind is a job of its own.

Ground decals (W11) are drawn by the engine out of one atlas, made anew whenever a new picture comes into use: up to 0.75 s of a standing picture on that walk. A decal's picture is now one of its own smaller levels, `decals.px_per_m` pixels to a metre of the largest box it is used on: 9.7 million pixels instead of 18.2 for five chunks that stand together.

A decal's marker says how it lies (`MarkerDecalData`, read from 160 scenes, 12718 markers): `flAngleThreshold` is in radians, pi in 12392 of them (no limit) and 0.37 to 2.94 in the others, most often 0.785. HYPOTHESIS: the largest angle between the ground's normal and the decal's own up at which it is still drawn. `nSortPriOffset` is 0 in 10764 and mostly between -100 and 119 in the others; the material's own `nSortPri` (`tUberMaterial.mat`) is -1 or 0, in one 2. HYPOTHESIS: the two are added and the higher lies on top: roads, mud and gravel hold -1, blood 0, and cobbles that lie under it are put at -50. In Kaldeum that lays the blood over the cobbles and the dust, which the engine's decals (the nearer over the farther) partly hide. The layout gives both (`sort`, `angle`); only the decals laid as patches of the ground's own triangles (`decals.patches`, off) go by them.

A decal's shape lies either in its colour's alpha or in a picture of its own (slot 19): the latter where the material's value "Use External Alpha Texture" (1357752) is 1 or the shader is `normalColorRoughAlpha_decal_pbr`. Of 15 materials with both pictures (every 24th decal material read) three have the value and two the shader; the other ten (`Emis`, `vfx`) use slot 19 in another way, not known. Drawn by the colour alone such a decal covered its whole box: the sliding sludge of the Kehjistan prologue, the sliding sand.

A decal whose shader has no colour in its name (`normalRough_`, `normalRoughAO_`, `normalBlend_`, `normalRoughBlend_decal_pbr`: footprints, ruts, sliding sand; 16 of 440 decal materials looked at) is taken to shape the ground alone. HYPOTHESIS: its picture in slot 1 is read for the alpha; painted on, its pale sand lay white on the ground. Its roughness (slot 62) is not used by any of our decals yet.

How rough a decal is stands in slot 62 (36 of 40 materials looked at), how closed in, in slot 81. With the rule `decals.rough` both are given to the engine as one picture of a quarter of the points. Off, as it comes: it is a third picture for each decal in that atlas, and what it costs has not been measured in a window.

A weather's vignette: `tColorCorrection.hOptionalColorCorrectionParamsFields` holds `pathVignetteIntensity`, `pathVignetteColor`, `pathVignetteSmoothness`, `vecVignetteCenter` and `vecVignetteAspectRatioScale` (112 of 202 weathers; the parents give the centre 0.5, 0.3 and the scale 0.5, 0.5). HYPOTHESIS: what is left of the light is (1 - r^2)^smoothness, r the distance from the centre times the scale times the intensity (`picture.vignette`). The colour-correction pictures of 281 of 297 entries change nothing.

Metal mirrors its surroundings. The game places reflection probes (`MarkerReflectionProbeData`, in 37 of 60 lighting sets looked at; the picture mostly null, so taken on the spot); we place none. OURS: a plain sky in the weather's colours that only the mirrors see (`picture.mirrored`), without which metal is black.

The monsters the layers' spawners put out are read ahead one a job, after the ground's turn. Read in one job they held the worker for half of a first visit's walk of 150 s (none of them on the disk yet), and the hero was on a chunk without its walk grid 74 % of the time; since then 0 % (one walk each).

**W6z7. What is left behind goes.** OURS. The actors of the world's layers farther than `load.actors_gone_beyond` from the hero go with their models and clips and are read again when he comes back; those the quest names, those at its places, those who fight, lead or were moved from their place stay. An actor's clips keep only the keys no straight line through their neighbours tells (`SwClip`, off by at most 1e-4), four to five times fewer numbers over 120 clips.

The kinds of actors that wait out of reach are asked again only once the hero has gone as far as they lay from the reach: a look at all of 4900 held the picture for 0.1 to 0.2 s, and does so now only the first time.

A world that is left goes in parts behind the loading picture, `load.old_world_ms` a frame (`viewer/old_world.gd`): objects, models, clips, sounds. Without a window the longest frame of the leaving was 3.8 to 4.7 s before and 0.3 to 1.1 s after; what the graphics card's share is there was not measured.

**W6z. Where monsters stand.** Marker sets named `<subzone> (Population...)` and `<scene> (Population...)` hold markers of `eType` 50 with `MarkerSpawnLocData`: 96,890 in 1,591 sets. `gbidSpawnLocType` is the hash of a name of the balance record 145011 (`SpawnLocTypes`): `World_Monster_Composition_01` to `_08`, `World_Wildlife_Composition_01`, `Dungeon_Monster` and others. A subzone's level areas are in its record (group 80, `arLevelAreas`); its population sets are not among its `arWorldMarkerSets` and are found by name. A set may have its own `snoCampaignEnableCondition`.

One marker is one monster. In 14 subzones the markers less than 4 m apart make 1,149 groups; 1,138 of them are of one kind alone, with 1 to 6 markers, and the next group is 19 m off (median). So a group of markers is a pack and the number of its kind says which of the subzone's packs it is (HYPOTHESIS). What a pack is made of is in no record we know. OURS: `viewer/population.json` gives each subzone and each tile set its families, chosen by the monsters' names in the subzone's own layers and by the family its bounties name; `viewer/population.gd` puts the packs down round the hero, and the rules `population.*` say how many, how near and when a pack comes back.

The places of a tile (`Dungeon_Monster`) lie 3 m apart over its whole floor, so they say where a monster may stand, not how many there are. OURS: groups of at most 3, at least 30 m apart.

**W6z2. Graveyards.** Actor 233126 (`Graveyard`, gizmo type 86), 309 of them in the layers `<subzone> (...Graveyards)` of two regions. OURS: a hero who falls in the open world rises at the nearest.

**W6z3. Layers of the subzones on the way.** The way into the Orbei Monastery stands in `Step_WesternFlats (OrbeiPrivate)`, which neither its subzone's `arWorldMarkerSets` nor any quest names. When the hero walks into a subzone the viewer puts down the sets its record lists for this world and those named `<subzone> (...)` whose `snoCampaignEnableCondition` holds.

## W7. Lights

A light is a marker whose `ptBase` holds `MarkerLightData`; its `snoname` is a LightDefinition (group 23). `tInstanceData` (LightInstanceData) gives:

- `eType`: 1 point, 2 spot, 3 capsule (by its definitions' name, `Default_CapsuleLight`; `pathWidth` is then 3-20 m; 2,909 of 72,178, W7g), 0 directional (18, not drawn);
- `tStateA`: curves, of which we take each one's first key:
  - `pathRadius` (metres);
  - `pathIntensity`;
  - `pathColor` (0–255);
  - `pathFalloff` and `pathHotspot` (spot cone angles, radians);
  - `pathLightFalloffExponent` (8 in 71,157 of 72,178: not the power of the distance; not used);
  - `pathFalloffBias` (metres; 0 in 49,723): the light falls as 1 / (d² + bias²), HYPOTHESIS (`lamps.gd falloff`).

Lights in nested marker sets are moved like instances (W3b).

**W7a, spot direction.** Spots point along the marker's local +Z. This is a HYPOTHESIS: in one Tristram set, +Z points down for 78 of 107 spots, the most of any axis.

Over 800 scenes there are 13,793 lights; 13,755 lie inside the scene bounds and have a radius.

All the marker sets together (69,437; `swprobe lights` writes every record whole) hold 72,178 lights.

**W7b. Curves in time.** A curve's key has a time (`tTime`, 0-1) and a value. What the time is of is told by `dwFlags` bit 0x1000:

- **With the bit, the time of day** from midnight. By reading: 92 % of the lights placed from definitions named `..._TimeOfDay` have it, and the values change at 0.25 and 0.75. 10,460 lights change their intensity so. 6,351 of these curves end by noon and are read backwards in the afternoon, as the weathers' are; the other 4,109 say the whole day, and 4,019 of them end at the value they began with. The definition 1643429 (750 at 0.222, 14000 at 0.265) is a dawn, not a flicker, though its `nSystemDuration` is 10.
- **Without it, a share of `nSystemDuration` seconds**, going round from `tLoopPointStart` to `tLoopPointEnd` of the curve's header (2,838 lights; mostly 2, 3, 4, 10 and 19 s).

`SwStorage` gives a light that changes its `intensities`, `colors` with `color_times`, `period`, `loop` and `by_day`; the first keys stay in `intensity` and `color`. Curves of the radius (175) are played too (`radii`).

**W7e. The wind.** `pathWind`, in the weather's parameters with and without rain, is a velocity (m/s, HYPOTHESIS): mostly 0 to 12 along an axis, some with a least and a most. The weather's particles go by it (`flWindFactor` of the particle), and so do the cloths (`flWindFactor` of the cloth): a cloth that loses k of its speed a second in still air is pulled by k times the wind. Rules `cloth.air`, `cloth.wind` (OURS). `vCloudWind`, `flWindIntensityScale` and `bOverrideGlobalWind` stand among the volumetric clouds' settings and are the clouds' alone. Check: `viewer/checks/check_cloth_wind.gd`. Plants: W7j.

**W7j. Plants in the wind.** `ptSpeedTreeWind` of the appearance: 2,360 of 69,177 have one (2,060 `SpeedTreeWind8`, 300 `SpeedTreeWind9`; of the oldest kind, `SpeedTreeWind`, none), in 476 different sets of numbers. What the numbers themselves show:

- Every `af...` is a curve of 20 points. Nearly all begin at 0 or little and only rise: the strength of the wind, from none to full.
- In the 8s `afBend` ends at the same value for a grass of 0.1 m and a tree of 9 m (0.3 and 0.1): a share of the size. In the 9s it grows with the plant (an oak 2.09 and 1.77, a small plant 0.03), and many are feet made metres (1.829, 3.048): metres.
- `fGlobalHeight` is the top of the plant's box (the middle ratio is 1.05).

HYPOTHESIS, by the fields' names: `sShared` moves the whole plant; `sBranch` (`sBranch1`, `sBranch2`) what is out from the trunk, wholly from `fFullBranchMove` on; `sRipple` the leaves. `afBend` is the lean with the wind, `afTurbulence` (9: `afOscillation`) the sway about it, `afFrequency` and `afTurbulenceFrequency` (9: `afSpeed`) turns a second, `afFlexibility` the angle by which the top comes after the root (mostly a twentieth of pi), `afPlanar` and `afDirectional` the leaves' move along and across the wind, `f...Independence` how unlike each other two plants or branches move. `fGust...`: gusts a second, how strong, how long, and how fast they rise and fall against `fStrengthResponse` (seconds).

The wind is the weather's (W7e). OURS: at which speed the curves end, `plants.wind_full` (12 m/s: 95 of 100 weathers with a wind have no stronger); `plants.gust_from`, `plants.leaf_m`, `plants.lean_most` (a few records say 50 times the plant's size), `plants.step`; and how the three moves are put together (`viewer/plant_wind.gdshaderinc`): the trunk by the square of the height, a branch by its distance from the trunk. In films the weather's wind is left out (as for cloths), and plants stand.

How: a plant's surfaces are drawn by a shader of ours (`viewer/plant.gdshader`) that draws what the engine's own material does and moves the points. A surface with anything more than it draws stays as it is, and still. The snow or moss over it (next pass) moves the same way. The model's file is as it was. `viewer/plants.gd`, rule `plants.wind`.

Cost: the batches stay batches, and no node does anything for the wind. A frame sets two numbers for all plants; a surface gets its own only when the wind has changed by a two-hundredth, 16 in a frame, and goes on from where it is in its swing. The time is a number of ours and not the engine's `TIME`, with which every lamp would draw its shadows anew in each frame (the sun's are drawn anew anyway). So shadows a lamp keeps do not sway. What the card needs for the points themselves, and how it looks, is not measured: that takes a window.

Not used: `fShimmer`, `fFullRipple`, `fBranchStretch`, `fIsGrass` (12), `fRefreshSecondary`, `fDirectionResponse` (the weather turns slowly itself), `afTurbulence` of the 9s, `fWindIndependence` (0.5 in all), the `unk_...`, and the 9s' `bDo...`, which do not lie where the definitions have them (where a part is off, its curves are 0). The vertices of formats 29 and 30 may hold each branch's own weight and turn; they are not read, so a branch here goes by its place. Check: `viewer/checks/check_plants.gd`.

**W7k. Plants that bend.** `tFoliageSettings`: of the 66,430 appearances without a wind 66,419 have the same numbers (1, 1, 0.3, 1, 1), so they are for the plants above; of those 414 have others. HYPOTHESIS, by the names: a spring. `flFrequency` is its swings a second, `flDampingRatio` what it loses (1: it does not swing back), `flRadiusRatio` how much of the radius of `wsBounds` a walker touches, `flMaxOffsetFactor` how far it gives way (0: not at all), `flExplosionFactor` how much of a blast it takes (0.0001 in 126: none), times the blast's `flFoliageScaleFactor` (docs/14 E6).

The hero bends them, whoever walks within `plants.bend_within` of him, his blow as it lands, and blasts. OURS: `plants.bend_share` (0.4 of the height at a factor of 1), `plants.bend_tall` (3 m: taller ones do not give way to a walker), `plants.bend_walkers`, `plants.blast_kg`, `plants.blow_speed`. Plants strewn over the ground (W4g) and those put down in batches bend; one that stands by itself only sways.

Cost: each plant of a batch has four numbers more on the card (16 bytes), its push. Only those in motion are reckoned, 48 at most (`plants.bend_most`). All plants stand on one set of squares of the ground, 2 m wide, apart by how far they reach, so a look costs by what stands at a walker's feet and not by how many batches there are (in play the woods of Athulua had 1,600 to 5,400, most of a few plants, and going through those near took 5 to 33 ms). What comes, what goes, who is near him and who stands in what are taken up a little in each frame, by the clock (`plants.bend_ms`, 0.4, OURS): the looks go round 5 to 10 times a second, and a plant that has just come bends some seconds later where tens of thousands come at once. Without a card and beside other programs, 6,000 batches of 123,000 plants, 7 walkers, blows and blasts: 0.3 ms a frame, 99 of 100 under 0.7, at most 4 of 1,200 over 1 ms and in two runs of four none. Strewn plants are given room for their push on the worker, 3 to 13 ms for 3,000. Check: `viewer/checks/check_plants.gd`.

**W7d. From one area's weather to the next.** `flBlendApproachSpeed`: 1,091 of 1,333 weathers have it, 431 of them 1, the others 0.0005 to 0.995 (two of films 100). `weather_Skov_Celestia_Physical_LongerTransition` has 0.15, `weather_Kehjistan_x1_prologue_noblend` 0.995, the open lands 0.2 to 0.3, houses and caves 0.5 to 0.9, `weather_default` 0.1. HYPOTHESIS: it is the share of what is left that goes in a second, so 0.3 leaves half after two seconds and 1 changes at once. The weather of the area the hero comes into is asked for as he comes in and goes over the last one so (`Weather.turned`, `Weather.mix`; rule `picture.weather_turn`). The wind the particles of the weather are made with is the new weather's at once: made anew at each step of the change, the rain never fell.

**W7c. The scale.** The lights' values count in stops of the weather's exposure, as the weathers' own do: by day a light by the clock is 14.8 times as strong as at midnight (the median of 9,484), and the weathers' exposure falls from 4 to 0, which is 16 times. So a light's energy is its intensity * 2^exposure * the unit of a cutscene's lamp (`Weather.LIGHT_UNIT * LAMP_SHARE`). That unit, 0.0189 at a metre, was tuned by the game's pictures of cutscenes; the hero's light, tuned by its pictures of play, comes to 25 / 1500 = 0.0167. Before, the energy was intensity / 50 held to 0.05-8, alike for the 23,891 lights whose first value is 400 or more. Seen in a window (`viewer/checks/light_shots.gd`: the old formula, this one and this one at half `lights.world_share`, at midnight and noon, in six places): the white burns at the lamps of the Hawezar fields went, nothing went out, and Ked Bardu's rocks are lit by day by the lamps whose curves rise to 2,000-4,000 there. The full share stays: half of it takes light from the middle of a lamp's reach and hardly any from its nearest things, which `lights.brightest` holds. A torch whose curve rises only 3 times by day (50 to 150) fades beside a fall of 16 times in the exposure: so the records have it. The frame took as long as before (Ked Bardu 26.8 and 27.1 ms, a cave with 40 flickering lamps near 29.0 and 29.0). A scene opened by itself (`--scene`) puts down every labelled variant of its lights at once (`Cave_Bug_FLEX_POI_BossRoom`: dark and daytime), so it is brighter than in its dungeon.

Ours, all rules: `lights.world_share` (1), and `lights.brightest` (2) at `lights.nearest` (0.3 m), the most one light gives a thing beside it. A light of 2000 with no bias, a hand from a shelf (`HaweHU_Witch_Lightsource_*`), would burn it white under any scale; `lamps.gd world_fall` bends its fall near the source and leaves it far away. Where no weather is put on, the exposure is `lights.no_weather_exposure` (4).

A frame works out only the lights that go round and stand near the camera, at most `lights.moved_per_frame`; the lights by the clock, and all of them when the weather changes, take their new value `lights.turned_per_frame` at a time. Lights for the fog alone (`eAffectsGeometry` 6, 1,909; HYPOTHESIS, 10) light the volumes of fog (W12) and nothing else.

**W7f. Flicker and dance.** `tFlickerAmount` (12,857 of 72,178 lights) is what a light loses, [least, what chance adds], anew after each `tFlickerDelay` (seconds, the same way; in 6 of 24 pairs the second number is the smaller, so it is no upper end). `flDanceRadius` (3,214) moves the light about within so many metres, anew after each `tDanceDelay`. HYPOTHESIS: between two draws it goes evenly. `viewer/lamps.gd`, rule `lights.flicker`.

**W7g. Long lights.** A light of `eType` 3 is a line of `pathWidth` metres along its X axis (HYPOTHESIS: of 146 that have a neighbour in a row, 70 have it along X, 48 along Y, 28 along Z). Godot has no such lamp: OURS, a row of up to `lights.capsule_parts` point lights that share its strength.

**W7h. The rest of a light.** `unk_56127ed`: HYPOTHESIS, 1 by day alone (3,310 of 72,178 placed) and 2 by night (4,117): rule `lights.hours`. `fUseLightSNOData` (282): the definition's data in place of the marker's. `eAffectsGeometry`: HYPOTHESIS by the names, 1 heroes, 2 monsters and people, 3 and 5 what is round them (`Lamps.lit_by`, rule `lights.by_kind`; layers, no cost). Lights on moving things, and those of effect groups and of cutscenes, play their curves as well (`viewer/effect_lights.gd`, docs/14 E12; the pictures films throw by `tMatTexProjected`, rule `cutscene.light_pictures`).

Read, not used: `dwFlags` bit 0 (shadows, 32,041) and `tMatTexProjected` of placed lights (30,618; the engine throws a picture only with a shadow): too dear for the many lamps of a place; `eAffectsGeometry` 4, `unk_383f1ce`, `unk_114300f` (5 on fires, 3 on lanterns), `unk_7f495e`, `unk_6b1c15`: not known; `pathSunIntensityFactor` (0 in all but 101).

A lamp is lit in the frames after it is made, a share of them in each (`lights.turned_per_frame`), once there is a camera. A scene shown as a backdrop (the menu, the character panel's room) has its own camera in its own viewport: that one is asked. Its lamps stayed at 0 before. Check: `viewer/checks/check_doll.gd`, without a window too.

**W7i. Groups of lights.** `eLightGroup` (5,635 of the 76,328 lights placed in all 69,437 marker sets; 28 of 3,889 definitions): 1 to 4. By the definitions that are of each: 1 the key lights, 2 glows of a colour, 3 the ambient ones, 4 bleed and fill. What is done with a group the weather says: `WeatherDefinition.lightGroup`, five places, the first empty in all 1,333 that read; a parent's word holds where the child has none. HYPOTHESIS, by the fields' names: `pathColor`, `pathIntensity`, `pathRadius`, `tFlickerAmount` and `tFlickerDelay` stand in place of the light's own, `pathIntensityScaler` and `flFogIntensityScale` multiply, `pathMaterialOverrideColor` is for the materials' values of that group (W3x). `Weather.light_groups`, `Lamps.groups`, rule `lights.by_group`. Cost: nothing but when the weather turns. Not used: `pathShadowIntensity` (our lamps throw no shadow), `pathFalloff` (2 weathers); the lights of films, whose weather does not go to the lamps of the world.

Looked at in all those lights and left: `eMobility` (1 on 69,216, 0 on 7,112; the definitions called "Dynamic" have 0): HYPOTHESIS, whether a light may move, which tells the game what it can bake or keep of its shadows; we bake nothing, and what moves is moved by its own curves. `dwAffectsFlags` (bits 1, 2, 4; 5 on 46,209, 4 on 14,664, 0 on 10,060, 1 on 5,343): what a bit stands for is not told: bleeding and highlighting lights have 4 alone, but so do 8,157 plain spots. Check: `check_laid_values.gd`.

## W8. Effects

An effect group marker (group 14) names an EffectGroupDefinition. Its `ptEffects[]` items each hold `tMsgTriggeredEvents.ptTriggerEvent[]`. A `TriggerEventAddObject` event adds a particle system (group 27) or a light (group 23, or inline `ptLightInstanceData`) at the event's `transform` and `flScale`.

When every item has `dwWeight` 0, all items play. Otherwise the items are alternatives and we take the first (HYPOTHESIS: the game picks one by weight). A campfire (`environmentVFX_fire_source_small`) has four items, one particle system each: a centre, embers, flame billboards and smoke.

Over 800 scenes, 18,643 effect group markers give 19,430 particle placements, with 331 distinct particle systems. Of 323 read:

- 171 emit by rate or count; the rest are driven by bursts or later curve keys, not read yet;
- none are mesh particles;
- 208 have a mask texture (material slot 12) and 174 a colour gradient (slot 11);
- emitters: point 197, box 91, cylinder 30, spherical cap 5.

**W8a. Particles.** From a ParticleDefinition we read the first key of:

- `pathSystemSpawnRate`, `pathSystemCount` and `pathParticleDuration`;
- `pathInitialScale` and `pathParticleScale` (first and last key);
- the highest `pathParticleAlpha` key;
- `pathParticleColorIntensity` and `pathParticleColor`;
- the initial velocities;
- the first emitter's radius and height.

**W8b. Flipbooks.** A TextureDefinition's `ptFrame[]` holds one UV rectangle per frame. Columns and rows are the distinct U0 and V0 values. For example, `vfx_smallFlameShapes_torch_Mask` is 2 × 3, with 6 frames. The material's `TexAnimFrameByFrame` gives the playback mode and the start-frame range.

**W8c. Size and motion.** Three more values change how a particle looks:

- `pathSystemScale` multiplies every particle's size. Campfire embers have 0.08, flames 0.2 and smoke 1.2. Without it the embers drew as a soft square about 1 m across.
- `unk_b92bb9a` (a vector path) is the particle's x and y size factors. Embers have about (0.6, 1.05) and smoke (1, 1.2). We take it as the width and height of the sprite, times the frame's own aspect (HYPOTHESIS).
- `pathMotionWorldVel` is a world-space velocity (Z up), a range per axis. Flames rise at 0.6–0.9 m/s, embers at 1.1–2.2 m/s and smoke at about 0.5 m/s.

A spherical-cap emitter's `pathCone` (embers: π/2) and `pathNoiseAmplitude` (embers: up to 0.6) widen the spread. The viewer has no turbulence, so noise becomes a wider cone; that is our choice.

**W8d. Marks on the ground.** `eType` 6 is a mark laid on what lies under the emitter, not a card in the air (HYPOTHESIS: of 200 systems read 27 have it, 19 of them named "decal", the rest glows and splashes on the ground; all have `nSecondaryFacing` 20). `ground_mark.gd` lays the picture as a `Decal` on the ground's render layer, as large, as strong and as old as the system's one particle; an unlit shader's picture shines by itself, a "_lit" one takes the scene's light. A system of several marks keeps its cards, laid flat. A shader that only bends the ground's light (`..._normalOnly`, `..._normalAOOnly`) is not drawn. The alpha of the `vfx_decal_...` shaders holds two noises, slots 94 and 97 with `flUScale` and `flVScale`, weighed by the material's values "Noise 1/2 - Alpha lerp to white", "Alpha Noise Multiplier" and "Alpha Shape-Noise Multiplier"; in a "polarUV" shader they run round the middle. HYPOTHESIS: shape x lerp(noise 1) x lerp(noise 2) x both multipliers, a lerp not given being 0. So the ring of a knight's heal (547291) is 12 m of thin golden veins on the ground; as a card it stood behind him like a white sun. Not drawn: the noises' motion, the dissolving, slots 98 and 105. Rules `effects.marks_on_ground`, `effects.mark_reach` (ours, 3 m). Check: `check_ground_mark.gd`.

## W9. Collision

An appearance's `tStructure` holds `ptCollisionMeshes[]` (CollisionMesh). A scene's own appearance carries the collision of the whole scene. In 300 scenes, 268 have collision meshes, and 258 of them span at least 90% of the tile.

**Meshes.** Each mesh has:

- `ptDominoVertices[]`: x, y, z, with w always 0, in scene space (Z up), the same space as the props;
- `ptDominoTriangles[]`: i1–i3 (vertex indices), w1–w3 (the neighbouring triangles' indices), `dwMaterialId`, `dwGameFlags` and `dwIncludeMask`;
- `ptDominoNodes[]`: a bounding-box tree (lower and upper corner, index, axis, triangle count). We do not need it to draw.

Over 300 scenes (874 meshes, 20.4 M triangles), the meshes' `uFlags` are 64, 96, 256, 320 and 352. The triangles' game flags combine bits 4, 8, 64 and 256. The commonest are:

| Game flags | Side | Up | Down |
|---|---|---|---|
| 72 (64 + 8) | 7.06 M | 1.77 M | 0.96 M |
| 68 (64 + 4) | 3.76 M | 2.15 M | 0.67 M |
| 8 | 2.59 M | 69 k | 68 k |

**W9a. Flags, a HYPOTHESIS.** Bit 8 alone, almost always on walls (2.59 M side against 69 k up), marks something that only blocks movement, such as an invisible wall along a path. Bit 64 is solid scene geometry. The viewer colours a triangle by its normal and flags:

- facing up: green;
- facing sideways with bit 8: red (blocks);
- other walls: grey;
- facing down: dark.

**W9b. Height fields.** `tStructure.ptSceneData[].ptCollisionHeightFields[]` (CollisionHeightField) is the ground. Each has:

- a transform (q, wp), `fWater` and `fLandscape`;
- `heightDataMirror` {countX, countY, cellWidth, scale};
- `ptDominoHeightSamples[]` {height, material, gameFlags, a byte we call sample flags}.

Sample (i, j) lies at transform · (i × cell, j × cell, height × scale), with i along x. **The file stores the samples column-major** (index `i × countY + j`, i along x), so reading them as `heights[j × countX + i]` must transpose (`heights[j*count_x + i]` = sample `i*count_y + j`); `collision.cpp` does this. A whole 96 m scene has 193 × 193 samples at 0.5 m, and scale 0.01, so heights are in centimetres. On the Tristram scene the collision ground lies within centimetres of the drawn terrain: the overlay and the terrain show through each other in patches.

Over 300 scenes there are 846 fields: 218 are water and 298 are full 193 × 193 ground. Of 18.4 M samples, 2.49 M carry bit 128 of the sample flags. On the Tristram river's water field, 32,523 of 37,249 samples carry it, and the rest trace the river. We take bit 128 as a hole, where there is no ground or water (HYPOTHESIS). Sample game flags seen are 0, 4 and 16.

## W12. Volumes of fog

65 `FogVolumeDefinition`s (group 76). Over all 69,437 marker sets 15,919 markers in 4,072 sets stand one, and every one of them carries the values itself (`MarkerFogVolumeData.tInstanceData`); what the record says is only what the marker began from. Besides, 57 actors are made with one (`ptMsgTriggeredEvents` of message 1000: braziers, camp fires, lanterns, flowers), and 28 effect groups add one (9 of cutscenes and staged talks, the rest portals, fires and lanterns).

**Read.**

| Field | What it is |
|---|---|
| `vecScale` (the marker's, or the record's) | half the size. `Sanctuary_Eastern_Continent_S27_W09` has one of 48 x 48 at (48, 48) of its 96 m |
| `eShape` | 0 a ball (5,223 of 6,126 are as wide as high), 1 a box (644 of 9,793 are) |
| `unk_56127ed` | the hours: 0 always (10,920), 1 by day (1,769), 2 by night (3,230). The records named `..._Day` have 1 (one has 0), those named `..._Night` 2, and a boil has one of each. Day is from 6:00 to 18:00, where the weathers' curves turn |
| `flDensity`, `flScatteringCoeff`, `flAbsorptionCoeff` | how thick it is, how much light it gives back and how much it swallows |
| `flInnerScale`, `flHeightScale` | HYPOTHESIS, by their names: the share of the volume where it is full; over what share of its height it thins to a third |
| `pathHeightColor` | its colour, from its foot (0) to its top (1); HYPOTHESIS |
| `flNoiseScale`, `flNoiseOffset`, `flNoiseUVScale` | HYPOTHESIS: how much a noise breaks it up, what is added to the noise, how fine it is |
| `flWindSpeedFactor`, `flFlowSpeed` | how much of the weather's wind carries the noise; how fast it turns over |
| `flEmissive` | light of its own |
| `flLightDirectIntensityScale` | how much of the direct light it takes (below 1 in the lanterns'). By full day it lessens all the light the fog gives back, for the engine has one share for all lights (OURS) |

Against `flInnerScale` as the full share speaks that on nine of the widest boxes (30 to 65 m) it times the width is 2 m: there it may be the width of the edge.

**Not read.** `bUseMask` (455 markers; no field says which mask, and they stand whole), `dwFogFlags` (1, 2, 4, 8 in all mixtures), `flFlowPower`, `unk_4d7c109` and `unk_29ac45` (two more factors, 1 in most).

**Drawing** (`viewer/fog_volumes.gd`, `fog_volume.gdshader`). The engine's volumetric fog, lit by the sun, its shadows, the lamps and the ambient light. It is on only while a volume stands near the camera, has no fog of its own, and is another thing than the weather's far fog (`height_fog.gdshader`), which lies over it. The lights for the fog alone (W7, `eAffectsGeometry` 6) now light it, and `flIntensityForFog` says how strongly each light does. OURS, the rules `weather.fog_...`: the density a metre against the record's number, the size and the turning of the noise, the reach, the number and the fineness.

**Left out.** The fogs of effect groups that an actor is made with (the portals' black fog, 383305): such groups of placed actors are not played at all. A lantern's fog hung at a hardpoint stands at the lantern's foot.

**Walls.** 235 `WallDefinition`s (group 78) say how a fence, a road or a cliff is laid along a curve: pieces bent along it, pieces strewn beside it, caps and corners. Of the 5,757,849 links among the game's 869,460 records none leads to one, and no marker has `MarkerWallData`. They are the editor's; what was laid with them is in the scenes as plain instances and terrain. Nothing is to be drawn from them.

## X1. Viewer

`viewer/scenes.tscn` (button **Scenes** in the main scene) lists group 33 by name. A scene draws:

- its own appearance;
- every instance, as its appearance's GLB at LOD 1 in its look (W2a), read once per appearance and look and copied;
- its terrain, as a grid mesh in one plain colour.

Its terrain draws as its layers blended by the mask (W4b), and water flat (W4c). The whole scene is turned once from Z up to Y up.

`--collision` draws the scene's collision over it: meshes coloured as in W9a, and height fields as a see-through grid, yellow-green for ground and blue for water, with hole cells left out.

Lights (W7) draw as Godot omni and spot lights, without shadows. The game's intensity scale is not known: energy = intensity / 50, clamped, is our choice.

Particles (W8a–c) draw as CPUParticles3D billboards with alpha blending. The sprite is the mask's red channel as alpha, tinted by the gradient's mean colour. Each particle starts on a random flipbook frame and plays the sequence once over its life. That is our approximation, not the game's shader: the game also erodes the mask with noise textures (slots 94, 97 and 105), which we do not.

Billboard particles need `billboard_keep_scale`: without it Godot ignores each particle's scale and draws every quad at full size, which made 8 cm sparks look about half a metre tall. A campfire now shows a small flame in the pot, small sparks and faint smoke. `--only-particle` also prints each emitter's settings to the log. `--only-particle=<id>` draws one particle system alone, for checks. `--night` dims the sun so lights show; `--no-effects` skips particles.

`--world=<id>` draws a world's fixed layout (W5), each scene at its chunk's transform. `--around=x,y --radius=m` keeps the chunks whose position lies within the radius.

```
Godot --path <repo> res://viewer/scenes.tscn -- --game=<dir> --defs=<definitions.json> --scene=<id> [--lod=N] [--view=top] --shot=<file.png>
Godot --path <repo> res://viewer/scenes.tscn -- --game=<dir> --defs=<definitions.json> --world=<id> [--around=x,y --radius=m] --shot=<file.png>
   camera for shots: [--aim=x,y,z] (a scene-space point) [--zoom=F] (distance after framing, times F) [--yaw=radians] [--night] [--no-effects] [--only-particle=id] [--collision]
```

`Scos_RockyPine_NSEW_01` (411491): 337 instances of 88 appearance-and-look pairs, with the terrain under them.

Scenes hold many models, so their textures are read at most 512 texels on a side (`--tex=N`, 0 for full size; `SwStorage.set_texture_max_size`). Without the limit, three scenes of the open world around `Frac_Kyovashad` ran the GPU out of memory: Vulkan error −2, then a crash. With it they draw: 79,678 instances of 2,713 models, read and placed in about 6 minutes. Snow roof edges (`Frac_Buildings_Snow_Roof_Edge_*`, shader `scene_def_gsoft_basic`) draw pale blue; this was not compared with the game.
