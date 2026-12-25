# 11. Load lists and other `base/misc` files

Three files in `base/misc/` are not SNO records:

- `loadlists.dat`: which SNOs belong to which load bucket;
- `2d_table.dat`: an index from image handle to texture and frame;
- `preloadhelpers.dat`: 30 sections, mostly sorted SNO indexes.

Measured on build 3.3.1.74542. The reader is `swsurvey <game> misc`, and `swsurvey <game> loadlist <n>` prints one list with SNO names.

## LL1. `loadlists.dat`

All values are little-endian, 4 bytes each.

| offset | content |
|---|---|
| 0 | magic `0xAABB0008` |
| 4, 8 | 0, 0 |
| 12 | list count *n* (823) |
| 16 | *n* list headers, 24 bytes each |
| 16 + 24*n* | items, 8 bytes each: group, SNO id |

A list header is: kind, *a*, *b*, *c*, first item, item count. The lists are stored back to back: each list starts where the previous one ended, and the counts add up to the item count (900,900). Every item belongs to exactly one list. 900,898 SNO ids are distinct, so the lists split the game's SNOs into separate buckets rather than repeating them.

| kind | lists | items | *a*, *b*, *c* | content |
|---:|---:|---:|---|---|
| 0 | 1 | 1,250 | −1 | 146 groups, mostly 81, 42, 63, 103 |
| 1 | 1 | 1,101 | −1 | groups 37 and 44 (713 and 362) |
| 9 | 1 | 546 | −1 | mostly group 44 and 57 |
| 2 | 1 | 221,192 | −1 | 121 groups; mostly 40, 42, 11, 73, 8, 110 |
| 3 | 1 | 423,791 | −1 | 43 groups; mostly 44, 57, 27, 9, 6, 1 |
| 5 | 1 | 31,127 | −1 | 21 groups; mostly 44, 6, 57, 71 |
| 4 | 11 | 152,689 | *b* = region | per region (see below) |
| 6 | 40 | 48,823 | *a* = world, *b* = region, *c* = subzone or −1 | per open-world part |
| 7 | 766 | 20,381 | *a* = world, *b* = region, *c* = subzone or −1 | per world |

**Region.** In kinds 4, 6 and 7, *b* is a number from −1 to 10. The world names in each value agree:

| *b* | worlds, e.g. |
|---:|---|
| −1 | shared: `Sanctuary_Eastern_Continent` (whole), paper dolls, lobbies |
| 0 | `DGN_Scos_*` (Scosglen) |
| 1 | `DGN_Frac_*`, `CSD_Frac_*` (Fractured Peaks) |
| 2 | `DGN_Step_*` (Dry Steppes) |
| 3 | `DGN_Kehj_*` (Kehjistan) |
| 4 | `DGN_Hawe_*` (Hawezar) |
| 5 | `*_Naha_*` (Nahantu) |
| 6 | `*_Skov_*` (Skovos) |
| 7 | one world (`S07_QST_Main_05b_Ouna_Hideout`) |
| 8 | Hell and season-15 worlds |
| 9 | season-3 vaults and town |
| 10 | `X1R_*` raid worlds |

Kind 4 has one list for −1 (136,436 items, the shared part) and one per region. Its actors start with that region's prefix, e.g. `ScosglenHU`, `Druid` for 0, `Hawe` for 4.

Kind 6 cuts `Sanctuary_Eastern_Continent` into subzones (*c* is a subzone SNO, e.g. `Scos_Coast`, `Scos_Hills`). The first kind-6 list holds the whole world (22,562 items). Kind 7 has one small list per dungeon or other world (26 items on average).

**Groups only.** An item is only a group and an SNO id. There is no order or size inside a list, so the lists say what belongs to a place, not in what order to load it.

HYPOTHESIS for the plain kinds:
- 0 is what the game needs at start;
- 1 is the front-end (groups 37 and 44);
- 2 is UI and text;
- 3 is the general game content;
- 5 is extra content.

This follows from their groups only.

## LL2. `2d_table.dat`

| offset | content |
|---|---|
| 0 | magic `0xBBCC0005` |
| 4 | entries, 12 bytes each: image handle (u32), texture SNO (group 33), frame index |

There are 32,614 entries, sorted by texture SNO (6,527 textures, 32,613 distinct handles). This is the index that resolves an image handle, as used in UI records and item icons (`11_ui.md`), to a texture and a frame within it. It was compared with the frame handles read from all group-33 textures:

- 29,824 entries match a texture frame with the same handle;
- 2,484 point at a frame whose own handle is 0;
- 306 point at a frame the texture does not have.

None disagree. 640 frames with a handle are not in the table. So the game can find an icon by handle without opening every texture.

## LL3. `preloadhelpers.dat`

| offset | content |
|---|---|
| 0 | `0x8A168E37` (no magic shared with the other two; HYPOTHESIS: a format hash) |
| 4, 8 | 0, 0 |
| 12 | 30 sections, 16 bytes each: offset, size, 0, 0 |
| 496 | section data |

The sections follow one another, with gaps at 5 joins, and end at 8,480,296 of 8,560,812 bytes. The last 80,516 bytes are outside every section.

The content was profiled as u32 values: the share that is ascending, and the share that is a known SNO id with its group. Four sections are fully ascending SNO lists of a single group:

| section | values | group |
|---:|---:|---|
| 2 | 4,901 | 73 |
| 3 | 249 | 73 |
| 26 | 4,041 | 9 |

Others are half SNO ids, half other values, which suggests (SNO, value) pairs:

| section | values | SNO share | most common groups |
|---:|---:|---:|---|
| 27 | 14,638 | 0.50 | 24 |
| 29 | 69,890 | 0.50 | 1, 8, 12 |
| 28 | 787,193 | 0.80 | 57, 9, 80 |
| 24 | 172,248 | 0.32 | 1 |

The rest carry few SNO ids (e.g. 13, the largest, 3.1 MB with 4 % SNO ids).

HYPOTHESIS: precomputed lookups that save the game from opening records, such as which actors use which appearance. The layout inside each section is not yet worked out.

The second file of this kind, listed as `_zhhm` in F11 (8.4 MB), was not compared.

## LL4. What this gives the engine

- **Streaming.** A world or subzone can be loaded by its kind-6 or kind-7 list, plus the region list of kind 4 and the shared lists. The lists are exact sets, not guesses from dependencies.
- **Icons.** The `2d_table` index finds an icon's texture and frame from its handle directly.
- **Preloading.** `preloadhelpers` is not needed to read the data; everything in it seen so far can be rebuilt from the records.
