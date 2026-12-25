# 11. File survey, part 10: a dungeon generator of our own

The game builds its dungeons on the server. The client files hold the tiles, each tile's exits, and the pools of tiles each dungeon draws from (`11_worlds.md` WD3), but not the rules that join them. This part measures where the exits lie and describes the generator we wrote over those pools. The layout rules in DG3 are our design, not the game's.

Measured on build 3.3.1.74542 with these `swsurvey` commands, reading from disk only:

- `tileexits` (DG2);
- `dungeon <world>`;
- `dungeons` (DG4).

Code: [`core/src/game/dungeon.h`](../core/src/game/dungeon.h), header-only: the generator, which does no game I/O, and the reader of pools and tiles (`dungeon_edges`, `dungeon_pools`, `SceneTileCache`, `tile_edge_contact`). It needs nothing beyond `swcore`, so the viewer can generate in-process. `core/tools/swsurvey.cpp` has the commands and the text map.

## DG1. Inputs

**A dungeon world's pools.** These are the group 83 ids the world depends on in the DependencyTable, plus the ids those pools depend on. Each pool's scenes are its tiles.

**A tile** has:

- its exit mask (`eDRLGTileType`);
- its footprint in 32 m cells (`flTileX`, `flTileY`: 32 × 32 m in 3,671 scenes, also 64 and 96 m, up to 160 m);
- a role. The role comes from the names of the pool's tiles, in this order: `boss`, `arena`, `entrance`, `tr8` (transition), `poi` or `flex`, else filler. A tile whose own name has a role keyword keeps that role; some arena pools list an entrance. A tile with mask 0, or named `…Filler…` or `…Perimeter…`, is a perimeter piece: a closed block placed around the dungeon.

Counted per world over the 804 dungeon worlds, the pools are:

| Role | Pools |
|---|---:|
| filler | 3,504 |
| arena | 651 |
| entrance | 562 |
| poi | 410 |
| boss | 314 |
| transition | 129 |

These counts are for the pool roles; perimeter tiles are counted per tile.

## DG2. Which side each exit is on

The mask bits are named in scene names (`…_NSE_01` has 7), but the names do not say which axis is north. We measured it from navigation.

For every tile we joined the standable columns (`09_world.md` W6) into regions. For the largest region we counted the columns within 1 m of each edge of the tile.

Over the 2,015 tiles of 32 × 32 m with navigation, each exit bit raises the contact on exactly one side. The table gives the mean columns in contact, for tiles with the bit and tiles without it:

| Bit | x− | x+ | y− | y+ |
|---|---|---|---|---|
| N = 1 | **29.8 / 19.9** | 26.7 / 24.2 | 25.1 / 26.2 | 26.5 / 27.4 |
| S = 2 | 26.9 / 23.5 | **29.9 / 20.4** | 25.8 / 25.3 | 27.1 / 26.7 |
| E = 4 | 25.6 / 25.0 | 26.4 / 24.7 | 26.5 / 24.4 | **32.0 / 20.9** |
| W = 8 | 25.8 / 24.8 | 26.5 / 24.5 | **31.1 / 19.0** | 28.8 / 24.6 |

So N is x−, S is x+, E is y+ and W is y−. Of the 24 ways to assign the bits to sides, this one agrees best with contact at every threshold tried.

Per tile the signal is noisy. Many closed edges are also walkable, because the floor runs under walls the navigation does not separate. The direction is therefore settled only over all tiles together, and the joins were then checked in the viewer (DG6).

For a tile larger than one cell, the exit on a side is put on the cell-sized segment of that side with the most contact.

## DG3. The generator (our design)

A grid of 32 m cells. Cell (i, j) lies at x = 32 i, y = 32 j, and tiles are placed unrotated with their corner on the cell. A layout is built in six steps:

1. **Entrance** at cell (0, 0): an entrance tile with the fewest exits. A dungeon with no entrance pool (most story dungeons) starts in a one-cell dead end of another pool. One exit starts the main path; any other exit gets a reserved cell.
2. **Main path**: a self-avoiding random walk of 10 cells.
3. **End room** on the last path cell: a boss room if the dungeon has one, else an arena. Any of the room's exits may be the door; its other exits get reserved cells. A 64 × 64 m boss room fits where its whole footprint is free.
4. **Branches**: 3 side walks of 1–3 cells from main path cells. Half of them end in an arena when the dungeon has one.
5. **Fill**: every reserved cell gets a one-cell tile whose mask is exactly the set of its links. A straight cell (mask 3 or 12) is a transition tile 30 % of the time, and any cell is a POI tile 20 % of the time, when the pool has one with that mask; otherwise it is a filler.
6. **Perimeter**: perimeter tiles on every empty cell next to the dungeon.

**Check.** Every exit of every placed tile must open onto a tile that has the opposite exit on the same cell boundary.

**Retries and fallbacks.** A failed attempt is retried with another random stream, 50 times. If none succeeds, the generator tries again without branches, and then with the end room straight on the entrance; small dungeons have no corridor tiles. A world whose only room is one tile (e.g. a boss arena) is placed alone.

The random numbers come from a xorshift generator, so a seed gives the same layout on any compiler.

**Output** of `dungeon <world> <defs> [seed] [length]`:

- the pools with their tiles and masks;
- a text map with N up and E right, letters for roles (E entrance, B boss, A arena, T transition, P POI, # filler, . perimeter) and `|` and `-` for doors;
- the chunk list: scene, name, role, mask, position in metres.

An example from `DGN_Step_ForgottenDepths` (447131), seed 7, path length 14:

```
   .  .  .  .  .
   .  B  B--#  .
   .  B  B  .  .
      |
.  .  #  .  .
      |
.  #--#  .  .        .  .  .
   |
.  #--#--#  .  .  .  .  E  .
      |                 |
.  .  #--#--P--#--#--#  #  .
      |              |  |
   .  P  .  .  A--#--#--#  .
      |
   .  #  .  .  .  .  .  .  .
      |
   .  A  .
```

## DG4. Test on every dungeon

`dungeons <defs> 5` runs the generator with seeds 1–5 on all 804 worlds that have tile pools:

- **3,988 of 4,020 runs give a layout**, and 797 worlds succeed with every seed. Over all runs, 121,790 joints are checked: none is wrong and no exit is left open.
- Modes of the good runs:
  - full layout: 3,825;
  - without branches: 13;
  - end room on the entrance: 150;
  - single room: 10.
- In 405 of the good runs the entrance is a dead end of another pool.
- 7 worlds fail:
  - five have pools that lack some one-exit or straight masks, so a dead end or corridor cannot be closed. Examples are the Askari city tiles of `CSD_Skov_Temis_SmugglersRun_01`, which have no one-exit tile, and `QST_Class_Warlock_DGN_02`;
  - `CSD_Scos_Moors_HeartoftheMoors` has no entrance or dead-end tile at all;
  - `QST_Hawe_Verge_Taissa_01_Cellar` fails with 2 of 5 seeds.

  A generator that chose masks from what the pools hold, instead of growing a path first, would cover these.

## DG5. What is not done

- **Floors.** Multi-floor dungeons (`arDRLGFloors`) are generated one floor at a time; the stairs between floors are not joined.
- **What stays the game's.** Spawns, events and the roles of special POI tiles (holdout tunnels, cloisters) are not taken into account beyond their masks. Monster population is in server groups (84, 155).
- **Rotation.** Tiles are never rotated. Each pool has a tile per mask, so rotation is not needed.

## DG6. In the viewer

`viewer/scenes.tscn` draws a generated dungeon with `--dungeon=<world>[,seed[,length]]`:

- The native module generates it in-process (`SwStorage.dungeon_layout(world, seed, length, perimeter)`, over `core/src/game/dungeon.h`). The first call also reads the dependency table and the tiles; the layout is the same as `swsurvey`'s (23 tiles for 447131 seed 7, the same 284 m path to the far arena).
- It loads the chunks like a world's chunks (09 W5): the tile's corner at (x, y), no rotation.
- Perimeter blocks are left out unless `--dungeon-perimeter` is given.
- `--dungeon-file=<txt>` draws a list saved from `swsurvey … dungeon` instead.

**Check of the joints:** `DGN_Step_ForgottenDepths` (447131), seed 7, length 14. It has 23 tiles without the perimeter and 19,058 objects. Paths over the tiles' navigation (`--path`, 09 W6) were found from the entrance (16, 16):

| To | Path |
|---|---|
| far arena (144, −176) | 284 m |
| near arena (80, −80) | 127 m |
| boss room (−70, −150) | 295 m |
| boss room (−100, −135) | 327 m |
| boss room (−80, −180) | 302 m |

The paths cross tile joints along the main path, a branch and into the 64 × 64 m boss room. This confirms the sides of DG2 (N = x−, S = x+, E = y+, W = y−) on these joints. Two points in the boss room (its centre and (−110, −175)) are not walkable themselves.
