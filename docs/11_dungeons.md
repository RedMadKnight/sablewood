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

**What the tile's map says.** Every tile has a map of where one walks (texture `mmap_<scene name>`). HYPOTHESIS: a side of such a larger tile that the record gives as an exit, but whose map is open nowhere within 2 m of the edge, is no exit. Two examples from the Monastery (539728):

- `Zak_Mona_FLEX_POI_IGC_FIG_InariusChamber_01` (96 x 32 m) has type 15, all four sides. At x− it has a wall with a mural; its map shows only the last 32 m.
- `Zak_Mona_NS_POI_MonasteryHallway_02` (128 x 32 m) has type 3. Its floor and its map end at 97 m, and past that there is only a backdrop 23 m down.

**Which part of a long edge is the exit.** On an edge of 64 m or more, the exit is the 32 m part with the most floor of the tile's largest region. Where that region does not come to the edge at all, the part whose map is open there is taken: the way into the Necropolis of the Firstborn (`Ancients_Blood_POI_Entrance_CSD_Frac_Underworld_AncientMausoleum`, x-) lies at 44 to 52 m, not in the first 32 m.

**A one-cell tile's exits by its map.** Of the 2,015 one-cell tiles 1,880 have the exits their minimap mask shows open. 23 show fewer than the record says, and their names agree with the map: `Raid_Khazra_POI_EndCap_N_01` (type 15) shows N alone, two of the three rooms of `CSD_Scos_Hills_WeepingCairns` (type 15) show E and W. HYPOTHESIS: 15 is what the field holds when nobody set it. A side the map shows shut is no exit (`tileexits` of `swsurvey` prints both).

**The exits' heights.** A tile's floor at an exit is found on its walk grid. The standing places are joined into regions, and only places where the map shows the tile count. HYPOTHESIS: tiles are built with their exits at height 0, and a transition tile (`TR8`) is left 8 m higher or lower. So of the regions at the exits, the one nearest to 0 is the floor. This leaves out the Monastery's backdrop and the walkable roofs 8 m over the halls of Kor Valar, both larger than the floor itself. For the exit of a transition that its floor does not reach (the way there is a climb), the region nearest to 8 m off counts. A side the chosen region does not touch belongs to another floor. There, a proper region at a height near 0 goes first, then a gallery above 0, then a scrap near 0 (a porch behind a closed door), and what lies below comes last (OURS). `Ancients_Blood_FLEX_POI_CentralChamber_01` shows why: it is entered at 0.5 m from x-, at 13 m from x+ and at 8.5 m from both other sides, over a hollow 4 m down. The quest's own trigger stands on the 12 m gallery.

**Two floors at one exit.** The streets of Temis (`Askari_City_...`, 32 m) have a quay at 1 m and a canal at -3.5 m along the same edge. Of the corner tiles and crossings some open on the quay alone, some on the canal alone (`CN03_01`, `CN06_01` to y-), some on both with steps between. One number for an exit lifted and sank whole tiles by 4 m where a quay met a canal: the tiles of 2387946 lay at ten heights, with gaps between them. So every floor at the edge is kept with its place along it, and a tile stays at its neighbour's height where both have a floor at the same place (a metre and a half of the edge or more, half a metre of a step: OURS). The quay and the canal of one tile may have no way from one to the other (`CN03_01`, `CN05_02`), so what can be come to is followed by the parts of the tiles one walks between, from each way in of its own (2387946 has two). No record says which exit goes beside which. OURS: where tiles are cut off, a corridor tile at the edge of what is come to gives its place to another of its set with the same openings (`Params.mend`), kept only where more is come to in the end; and of the layouts looked at for a quest's rooms one where a part cannot be come to counts less. With no such rooms the first lot a way in leads all through is taken, or the best of a dozen. Nine seeds of 2387946, walked from the start to every tile: all of them come to.

**A quest's world whose big rooms have one place.** The marker set 2401650 of "The Queen's Castaways" (1949827) hangs on one tile of 2387946, `Askari_City_POI_DrownedBridge`, and has its things over 190 by 130 m round it: all 19 in the cells south of the bridge stand on the floor of `Askari_City_FLEX_POI_BossRoom` at (-1, -2), at the bridge's own height, the 11 in cell (1, 2) on that of `Askari_City_CN00_Flex_POI_Drowned_2x1`. So the rooms of two cells and more are laid first where the most things stand on them (a fit at another height goes after these), then the streets to the other cells with things in them. Two rules were added for it, OURS: where the set has no blind alley the streets are led on until they meet; and a joint with a room laid so is good where the floor goes on, whatever one opening a side its record knows (the arena is open along all 64 m). 88 to 91 % of the things stand on a floor then, 35 to 42 % with the rooms drawn by lot.

**Which layers a tile is measured with.** A tile lists the layers of every dungeon and quest that uses it; those carry an `nLabel` in their marker set, the tile's own do not. Before the layout is drawn only the labels of this world's rooms and of the sets its quests name are on, and no other world's plan (`world_gates.gd` `_measured_by`). Measured with all of them, `Askari_City_CN05_01` was shut by an unseen box of 4 by 8 m that the smugglers' run `(CSD_Skov_SmugglersRun_01)` puts in its exit, and the exits' heights were those of roofs.

**How much of a dungeon can be walked to** (13 dungeons, 2 seeds each, from the entrance to every tile): all tiles in 9 of them, and all but one to three in the others.

## DG3. The generator (our design)

A grid of 32 m cells. Cell (i, j) lies at x = 32 i, y = 32 j, and tiles are placed unrotated with their corner on the cell. A layout is built in six steps:

1. **Entrance** at cell (0, 0): an entrance tile with the fewest exits. A dungeon with no entrance pool (most story dungeons) starts in a one-cell dead end of another pool. One exit starts the main path; any other exit gets a reserved cell.
2. **Main path**: a self-avoiding random walk of 10 cells.
3. **End room** on the last path cell: a boss room if the dungeon has one, else an arena. Any of the room's exits may be the door; its other exits get reserved cells. A 64 × 64 m boss room fits where its whole footprint is free.
4. **Branches**: 3 side walks of 1–3 cells from main path cells. Half of them end in an arena when the dungeon has one.
5. **Fill**: every reserved cell gets a one-cell tile whose mask is exactly the set of its links. A straight cell (mask 3 or 12) is a transition tile 30 % of the time, and any cell is a POI tile 20 % of the time, when the pool has one with that mask; otherwise it is a filler.
6. **Perimeter**: perimeter tiles on every empty cell next to the dungeon.

**Sets of tiles, and the tiles that join two.** 200 of the 804 dungeon worlds have pools of more sets than one: caves and crypts, a snowy wood and a keep. A tile's set is the `Tileset_…` its scene record names (`snoAudioContext`). 48 tiles are called `TT_<set>_to_<set>_NS|EW|NSEW_<nn>`, are of one set at one exit and of the other at the opposite one, and 49 of those worlds list theirs. OURS, the rest of this paragraph:
- The main path is a chain of parts, each of one set. It begins with the entrance's set, goes through those of the dungeon's own rooms and ends with one that has an end room. Of the chains that do, one with the fewest meetings without a tile made for them is taken, then the one with the most sets (three parts at most, three cells each at least).
- Two parts meet in a `TT_` tile on a cell whose links are its exits. Branches, end rooms and perimeter tiles take the set of the cell they stand beside. Outside of these places a `TT_` tile is not used.
- No field was found that says which exit of a `TT_` tile is of which set. Seen from above, a straight one has the first set of its name at x+ (`NS`) or y+ (`EW`), its `_02` the other way round, and `TT_Hell_Fort_to_Cave_Lava_EW` is turned. For the ones with four exits it is read from the things that stand near each exit and that only one of the two sets uses.
- A tile of no such set (`Custom_FLEX_POI_Veneration_Terror`) goes with the set it shares the most things with.
- Where no layout is found this way, the ways are laid first, whatever the sets, and the sets are given to the cells afterwards (`share_out`; the rule `world.tile_sets_apart` turns it off): of all the choices the one where the fewest ways lead from one set into another with no `TT_` tile between, and a `TT_` tile stands where its exits fit both sides. Of the layouts tried for the dungeon's own rooms the one with the fewest such meetings is taken; the least there can be is told by the sets of those rooms and the `TT_` tiles in the pools (`least_seams`). Where a meeting cannot be helped, one between two sets of a kind (`ProtoDun_Crypt`, `ProtoDun_Flooded`: the same first part of the name) is taken before any other. Before this rule the sets were mixed there, cell by cell, and the floor was cut off straight at 7 to 27 joints. It touches six worlds: 587909, 1579814, 2421998, 1612269, 2321046 and 2472057; every other dungeon stands as it stood (936 layouts compared, with the quests' rooms and without: 0 bad joints, 0 open exits, the same rooms). Example: 587909 (Zakarum fort crypts) has crypts, flooded crypts and a swamp, and of `TT_` tiles only `TT_Hawe_Swamp_to_Protodun_Flooded_NS_01`. The game has none between a crypt and a flooded crypt, so one meeting is left there; it was 11. The world's three level areas (`arDRLGLevelAreas`) name a sound for the crypts and one for the swamp, but no pool or tile refers to them, so they do not tell which part is of which tiles.
- Two sets that no tile of the world joins meet at most once or twice in a layout, and only where the quest's rooms or the end room ask for both (41 worlds, 3 seeds each). 
- A `TT_` tile of more cells than one: where a world has two sets that only such a tile joins (`TT_Step_City_to_Protodun_Jail_NSEW_01`, 64 × 64 m, the two dungeons of Guulrahn), the main path goes in by an exit of the first set and on from one of the second, and its other exits get dead ends of their own sets. The last room is then one of the second set, a room beside the path stands by cells of its own set, and a room with more exits than the path has there opens the ways it lacks. The bridge of `Sightless_Skovos` is not used yet.

**A scene's layers under another name.** A layer belongs to a scene when its name is the scene's with the layer in brackets, but a scene may have been named anew: `TT_Step_City_to_Protodun_Jail_NSEW_01` lists `TT_StepCity_ProtoDunJail_NSEW_01 (Game)`. 367 such names are among the scenes of the dungeons' pools. The scene is then the one whose own list has the layer (`renamed_layers`). Quest 449298 waits for five markers of that tile; taken for layers of the open world they lay near (0, 0).

**A room behind a portal.** A room of the quest whose layers hold both a start with an entrance name of its own and a portal into the same world is come to by portal alone. OURS: it stands four cells beside all the rest, with dead ends of its own set behind its exits, and its heights are counted from itself. So the crypt of the Illusion Woods (536086) no longer touches the snowy wood.

**A dungeon's own rooms.** Some worlds list a pool with a single tile beside the common pools: `CSD_Frac_GaleValley_OldMines` has pool 763488 (the ambush tunnel) and 787899 (the last room). Those rooms hold the markers its quest names. OURS: such a tile is always placed, and so is every tile whose layer the quest in play names (`must` of `dungeon_layout`). A room with one exit is the end room when the dungeon has no boss room, else it goes beside the main path; a one-cell room with more exits goes on a path cell with the same links. The first attempt has 400 tries. If none places them all, ways are opened for them (OURS, mode "its own rooms with ways opened"): the main path is of any length up to its usual one, a room may stand on a cell with fewer links than it has exits (new cells grow at the others), and where the filler has no dead end to a side an arena closes it. The Weeping Cairns (522978) list three rooms with exits to all four sides (two of them show E and W alone, see above), the Corrosive Swamp (600744) no filler that ends to the south: before, both were laid without the rooms their quests go through. When that fails too, corridors with more ways than a cell needs may be used; those ways are led on over free cells, or into others not filled yet, until they meet (OURS, mode "ways led into one another"). Only then is the layout made without this rule. A dungeon with no rooms of its own comes to those led ways last. With the four rooms its quests need the Corrosive Swamp is laid so as well: one of them, `Hawe_Swamp_SE_01`, is the pool's only corridor with its two ways. The Askari city tiles are made so: corners, forks and crossings, no dead end and no straight way (2236446, 2268247, 2387946). A world that is one room alone (585726, Lilith's) gives that room its number, and with it its label.

**Plans laid by hand.** HYPOTHESIS: a pool that lists a marker set of its own ("..._BPMS") beside its tiles is the plan of a part of the dungeon laid by hand. All its tiles stand in one pool, so the pool's role is not given to those whose own name tells none: they are corridors (2400353 has a boss's room and 18 plain tiles). The set's markers are in the plan's coordinates, counted from the room that lists it, and reach past that room. OURS: the cells where they stand get corridors, joined by the shortest way to one that is there already, at most `world.room_cells_beside` (40) of them, the nearest first.

**A world that is a plan alone.** 23 worlds name one pool, and that is a plan laid by hand (it lists a marker set); the other pools come through it. The ship to Skovos (2128109, 2246822, 2246829, 2294170) is one deck to a world, and its pool names beside the deck all the tiles of the caves (168342) and a pool of fillers: laid with those the deck stood in a cave, and the hero came in somewhere else. HYPOTHESIS: the pools such a plan names are what it was drawn from; what stands is the plan, and round it the fillers it names itself. Eight of these worlds have two to five rooms, and in all eight every opening meets another's with none left over. OURS: one room stands alone unless it is an entrance (the cellar 2395347), several where they fit together so (`plan_alone`); the other eight, whose tiles stand more than once, are laid as before.

**A plan told by who stands on it.** Eight of the 23 worlds name tiles of which the table gives neither the places nor how often they stand: the docks of Temis (2280808) name nine tiles of the city, its entrance and the room of 96 x 96 m that lists the plan's marker set 2294188. Its coordinates are the plan's, and it has people standing in six cells of 32 m beside the room. HYPOTHESIS: on the right tile they stand on a floor. Each tile of the room's set (`snoAudioContext`) is tried in each cell with eight people or more, at heights within 10 m: in cell (2, -2) 45 of 47 stand on `Askari_City_CN07_02`, in (1, -1) 32 of 34 on `CN09_01`, and the openings (`eDRLGTileType`) of the tiles found so meet each other, at one height; five of the six are tiles the plan names. People are markers of `eActorType` 1, 3 and 4. OURS: the measure (`told_by`: a tile the plan names 0.15 more, an opening onto a wall 1 less, a metre of height 0.02 less; a cell where no tile has four in ten of them stand is left), and one ring of tiles of the same set where an opening leads on. The pools' tiles of another set than the plan's own are left out (four dead ends of a cave beside the docks, 15 trial tiles beside the council's room 2475845). Rule `world.plans_by_people`; the layout is kept on the disk, for trying the tiles takes half a minute.

**Portals beside a quest's room.** Of the layouts looked at, the one with the most of the quests' things on a floor is laid (`things_beside`); the portals of their layers count as such. The one on from the second wing of 2421998 stands 13.5 m west of its room: a blind alley was laid there (2401332, phase 193), now an arena is, as the floor of `Forest_Skovos_S_Arena_01` fits it.

**A big room at another height.** The layer of the quest's room may have things standing 290 m from it, drawn for one layout of the whole dungeon (2378736, in `Sightless_Mephisto_FLEX_POI_BossRoom_InariusPrison` of world 2152924, quest 2401841). Where no big room has all the things within it on its floor at the height of the quest's room, it is also tried up to 16 m higher and lower. OURS: eight things or more, and eight in ten of those within it, must stand; the place with the most of them is taken. The hall of the Durance has 34 of 39 there, 8 m under the room, and its climbs then end where the set's things lie. Such rooms keep their heights, the corridors follow, the quest's room first. OURS: the way in is laid at the far end from the quest's room, if the pools have one. Of the layouts looked at the one with the most things on a floor is laid, the corridors at the height of the big room they may lead to (96% in 2152924).

**A room whose far things stand in the quest's room.** The portal of the Pools of Creation (2419237:9) puts the hero at `:10`, where Lilith (`:11`) waits by the portal out (`:534`): 147 m from the Pools' corner. OURS: with big rooms laid as above, such a room is laid where two or more of its far things, and two in three of those within the quest's room, stand on that room's floor. Here that is the prison of Inarius, four cells to y+; of the entrances none has a floor there.

**Exits the record gives wrongly.** That hall has `eDRLGTileType` 4 (y+), where it has no floor; its map is open at x- and x+, as its name (`_NS_`) says. HYPOTHESIS: of a tile bigger than a cell whose recorded exits are all shut on its map, the open sides of the map (4 square metres or more within 2 m of the edge) are the exits.

**Plans of other worlds, and halls with two ends.** A tile's `arLayers` lists the plans of several worlds: the hall `Cave_Tomb_FLEX_POI_BossRoom` (2135753) has 2241606, which only the pools of world 2236453 name. A listed set that another world's pools name, and neither this world's nor a quest here, is not laid. The same hall has two forms, `..._BPMS_DeadEnd` (listed: a blocked door and an invisible cube before the passage in its north-west) and `..._BPMS_Passthrough` (not listed: starts and a portal behind it). OURS: where this world's own plan holds a portal to a world it names, the dead end is not laid; so the smugglers' run leads on to the square of Temis (1940583 phase 74). The dead end's two `MapSecret_Volume` are kept: the baked map leaves the passage out. (`world_gates.gd` `_not_here`, rule `world.plans_of_own`.) The sets of tiles named `zzCUT_Tileset_...` count as sets too (the sewers, 401288), and the tiles of a plan that is known lie as high as most of its people stand (8 or more in a cell, 40 % at one height).

**Where one comes in, by the name of the start.** A portal names the start it leads to (`dwEntranceNameToFind` = the start's `dwEntranceName`), and so the tiles are entered. Where the quest goes on in a world without a portal at hand, and the tiles have no plain start (172), the name is that of a portal which leads there from anywhere (`global_markers`): the ship's middle deck 2246822 has a nameless start outside the hull and 251236 within, and set 2246828 (a portal on the coast) names the latter. `enter_by_name`; the way back of our own stands there too.

**The rooms a quest leads through.** A quest may name several rooms of one dungeon, and one tile twice: 486212 goes through `Ancients_Ruins_NS_POI_HoldoutTunnel_01` with the layer of the petals, later through the same tile with that of the holdout. A room is therefore a tile with one label on. A place may also be told by an actor group alone (events 10, 11, 32, 52, 60 and 78): then the layers of the world's tiles that name the group are looked up, and the room is the first whose scene is in the world's pools. OURS: the rooms stand one after another along the main path in the order the quest's phases first name their markers. The side one comes in or leaves by is that of the edge the door named in the phase stands at (a door opened with no later marker of the room behind it is the way out). Two standings of a tile are told apart by a variant in the high byte of the scene's number, which no SNO reaches.

**Rooms that are parts of one place.** A world may have a few rooms, no entrance tile and no corridors: of 804 worlds with tiles three, and in 522988 (the Heart of the Moors) there are several rooms. 920739 has the start and the way out and one opening to y-; 930997 has one to y+ and one to x-; 559283, the fight, one to x+. Their openings meet in one way only and none is left over. HYPOTHESIS: they are one place in three parts; no field says so. OURS (`join_rooms`): the rooms of such a world are put together so that every opening meets another's. Of the ways they fit, the one with the quest's rooms is taken, then the one with the most rooms, then one by chance. A room that fits nowhere (another make of one that stands) is left out, and where no two fit, one room stands alone as before. The hero comes in at the start of the tile that holds a way out too (`world_gates.gd` entry), not at that of the fight.

**Several starts in one place.** The last arena (585726, quest 693947) is one tile with several starts: 754296:18 at its edge is named 172, as the entrance tiles' plain starts are, the others stand within the arena. OURS (`world_gates.gd` `entry`): with no entrance tile the start named 172 comes first, then one on a tile that holds a way out. It also settles two halls of the Horadric Vaults (536091 and 583825), where he used to come in inside the boss's hall.

**The entrance he leaves by.** 522993 (the ruins of Eldhaime) has a pool of four entrance tiles, one to each side. Quest 532967 names one of them, 490265 with the layer `(EldhaimeRuinsExit)`: phase 161 waits for him to come to its trigger, and the next place lies outside, in a hall the front door has no way to. Laid as the entrance the dungeon was over in a second. Eight quests name a tile, or a layer of one, called an entrance. In two of them the quest goes on by his coming there (event 52) and by nothing else at that tile: 532967 and 480289 (`Quest_FracPeaks_GV_OldMines_Exit`). In the others people stand there, or what is waited for leads nowhere; their layers are called `_Entrance` and `_Intro`. HYPOTHESIS: such a tile is the exit (`rooms` FAR, 32 in the room's side in). OURS: when it is one of a pool of entrances it is laid at the far end of the main path, or beside its last third when a boss's room is the end, and another of the pool is the entrance. A tile that a pool of rooms holds as well is a room.

**A layer its scene does not list.** 977404, `Ancients_Ruins_EW_POI_HoldoutTunnel_01 (CSD_Frac_Underworld_AncientCity_Holdout)`, holds the person and the doors of 486212 and is not in `arLayers` of scene 613452. OURS: a marker set named "<scene> (<layer>)" with the room's label is laid with the room.

**A layer that places what a quest comes to.** An event 52 or 60 may name an actor alone: `CSD_Exit_Trigger` (579840) of 523697, phase 205. It stands on the four entrance tiles of the Weeping Cairns, in layers `Cave_Root_<side>_Entrance_01 (CSD_Scos_WeepingCairns_ExitTrigger)` under one label that no other record names. OURS: when all the tiles' layers that place such an actor carry one and the same label, those layers are on (`world_gates.gd` `layers_awaited`). An actor under several labels, or on a layer without one, turns nothing on. The exits of 577793 (`CSD_Frac_GaleValley_IllusionWoods_Exit`) are found by the same rule.

**Prefabs beside their tile.** A labelled layer of a tile may put a prefab outside the tile: the avalanche that shuts a way beside Neyrelle's clearing stands 16 m past the edge of `Frac_Pine_NE_01`, where the layer was made for one fixed neighbour. OURS: in a world of tiles, a prefab of a labelled layer more than 2 m outside its tile is left out, else it may stand across the way of the tile that happens to be there.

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

- **All 4,020 runs give a layout**. Over all runs, 124,606 joints are checked: none is wrong and no exit is left open.
- Modes of the runs:
  - full layout: 3,815;
  - its own rooms with ways opened: 20;
  - without branches: 11;
  - end room on the entrance: 147;
  - ways led into one another: 27, in six worlds whose pools lack some one-exit or straight masks (1198264, 2236446, 2268247, 2387946, 2451385, 2470277);
  - single room: 15.
- In 410 of the runs the entrance is a dead end of another pool.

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

**Exits behind a closed door.** A tile's exit can open on a porch that an inner door parts from the hall (`Zak_Mona_EW_POI_HoldoutTunnel_01`, y- side, 6 by 5 m). It is a region of its own in the tile's walk grid, small beside the backdrop 15 m under the tile. Its floor is the exit's when it is within 4 m of the tile's zero and at least 2 m of the exit's edge long; transitions are left out (their second floor is 8 m off on purpose).

**Order of the quest's rooms.** OURS: a room beside the main path comes before the rooms the quest goes to after it, since a hall may be shut till its fight is over. If no layout does it, the rooms are placed in any order; only then without them.

**Portals within one dungeon.** A portal marker whose `snoSpecifiedWorld` is the world it stands in leads to the start marker (`ptPortalDestGizmoData`) whose `dwEntranceName` is its `dwEntranceNameToFind`. In the Illusion Woods (536086) the flaming portal (1245236:1, 235538) leads to the hall `Custom_FLEX_POI_Veneration_Terror` (start 1017180:329), a plateau with no way to its edges; the hall's own portal (235539) leads back, to a start of the layer `..._MephistoPortal_Exit` that stands where the first portal does. OURS: that layer is named by nothing we read, so a portal without its start leads to the place of the other inner portal. The hero rises after a fall where he came out.

**The light of a dungeon.** Of the 718 worlds of tiles, 674 name no weather or `weather_default`, which has no light at the hero. HYPOTHESIS by the names: they take the weather of their tiles' set (`SceneDefinition.snoAudioContext`, `Tileset_Ancients_Blood` gives `weather_dungeon_ancients_blood`). The set most tiles belong to counts, and a set without a weather takes that of the shorter name. OURS: 23 sets whose weather is named otherwise are in a table (`TILES_WEATHER_BY_HAND` in `viewer/prologue.gd`), and the rest take `weather_dungeonbase_x1_physical`. The weather volumes placed in some rooms are not used yet.

**Where a dungeon has nothing.** Beyond its tiles there is no ground and no sky: the background is black there, and the fog covers only a part of it (ours, `weather.underground_empty`).

**Seeing the walk grid.** `--walk-view`, or the rule `debug.walk_view`, draws the cells on which the hero can stand as a green grid round the hero, to compare the grid, the minimap and the drawn floor in one picture.

## Dungeon affixes

Code: `viewer/dungeon_affixes.gd` (what they are, the draw, what they give), `viewer/dungeon_keys.gd` (a sigil's use, the world he is in, the save), `viewer/ui_dungeon_affixes.gd` (the list), `viewer/dungeon_things.gd` (what they put there). Checks: `viewer/checks/check_dungeon_affixes.tscn`, `check_dungeon_things.tscn`, `check_dungeon_events.tscn`.

- **An affix** is a `DungeonAffixDefinition` (group 135, 750 records): `nWeight`, `eAffixCategory`, `gbidAffixFamily` (a row of DungeonAffixFamilies 354836; the number is the hash h = h × 33 + c of the lower-case name; `bIsUnique`: one of the family at a time), `arValidTierRanges`, `snoCondition`, `snoReplacementAffix`, `bIsHiddenAffix`, `bHideFromUI`. Its words are the string list `DungeonAffix_<name>` (`AffixName`, `AffixDesc`).
- **What it does** is in no field. The DependencyTable has it: powers (221 affixes), events, that is small quests (69), and monster affixes (31). The powers hold bare numbers; what they multiply only the description says, with the numbers written out. So the English description is read, as for legendary powers, whole sentences or nothing. HYPOTHESIS. 99 affixes do something so: life, barrier, regeneration, life steal, walking speed, harm dealt (of the elites, of all) and taken (of an element, over time, of distant or close ones), critical chance, gold, experience, healing received, his speed, shorter controls. "An additional x% of their Physical damage dealt as Fire damage" (or Burning over some seconds) is laid on the hero after each physical blow, by what reached him, with his resistance to that kind in place of his armour (HYPOTHESIS).
  - Of three sorts of powers the name tells what the number is (HYPOTHESIS): `...PotionDropPenalty_*` and `DisableHealthGlobeDrops` the part of the healing charges that fall less (the formula, -0.25; the title says -20%), `...BonusHealth_BonusDamage_*` both in that order, `...MonsterNoLoot...` with the bosses and goblins it spares.
  - The 31 that depend on a monster affix (Waller, Mortar, Gilded ...) give it to each elite beside its own traits (`monster_traits.gd`).
- **What it puts there** (`viewer/dungeon_things.gd`). 68 affixes depend on a spawning pool (group 84). Those records are not in the client, but the DependencyTable tells what each pool depends on: actors and spawners (group 15, `snoSymbol`). Which of them the affix means its description says: the one whose whole name is in it ("Lethal Shrines"), else the last word of a name ("Gold chests": Horadric Chest), else the most words of the record's name ("resplendent": `treasure_goblin_resplendent`). 39 affixes put something so: shrines, chests of one sort of goods, an experience well, treasure goblins, Pindleskin's echo, a trader, Horadric artifacts.
  - The places are markers of the spawn type `Dungeon_Affix_Single` in the tiles' sets "<tile> (Game)", about one in each tile; the pools depend on the table of these types (145011). HYPOTHESIS: that they are for these things; the pools' own rows are the server's.
  - OURS (`dungeons.things*`): half of the places are taken, eight at most of one affix, one alone where the words are in the single; the same ones for the same key. What an affix's chest holds beside a chest's own is what a cache of the same words holds (`caches.gd`); a stone's name gives gems of it. An artifact is taken up by going to it and gives a worn thing, each better than the last (the description: "increasingly higher quality"). What was slain, found or opened stays so in the save.
- **Which dungeon has which.** A key's: KeyedDungeonTypes (1723208) has for each kind its key, its dungeons (103 nightmare dungeons), its affixes (53) and its tiers. HYPOTHESIS: the categories 0 to 4 are the counts of a tier's row in their order, `nTrialAffixCount`, `nMajorAffixCount`, `nMinor1AffixCount` to `nMinor3AffixCount`. Its own: in the DependencyTable 145 worlds depend on affixes (the Pit, the lairs, the seasons' rifts); they always hold there.
- **A sigil.** Kinds name key 357908; the regions' sigils (`DungeonSigil_FracturedPeaks` and the like) have its type, its use (677769) and its name. Their one difference, `unk_75d565b`, is not understood, so each opens a dungeon of any region. OURS: the dungeon, the tier (within `tKeyedDungeonRareLevels` or `tKeyedDungeonLegendaryLevels`) and the affixes come from the sigil's own seed; the dungeon is entered by its usual way in and stays opened till another key is used.
- **A tribute** of the Undercity (21 items) used from the bag opens one of its nine worlds, where its recipe's condition holds. HYPOTHESIS: its affixes are those of the treasure class that has the reward named like the tribute (the DependencyTable tells what such a class hangs on): starting time, time granted, fewer healing charges, the reward. Of these only the healing charges do something; the time and the reward are in scripts. OURS: it is used from the bag, not at the brazier.
- **The list** is the stack `Dungeon_Affixes` of the Map (4015) filled with its template `Dungeon_Affix`. OURS: without a map it stands alone for some seconds after he enters, and by a key (`panel.key_dungeon_affixes`).
- **What happens in it** (`viewer/dungeon_events.gd`, check `viewer/checks/check_dungeon_events.tscn`). An event is a small quest (group 31): its phases' timers say when (event 14 `flTime`: volcanoes 10 s, shades 24 s, portals 30 s; event 13 `flTimeInterval`: hordes 10 s, the stalker's tries 20 s), the DependencyTable which powers and actors belong to it, which powers an actor's AI leads to and which monsters a power's spawner has. By that alone it is one of: a blow under the hero (Volcanic), something that goes after him (Drifting Shade, Stormbane's Wrath), a portal, a storm with a dome, a horde, one that stalks him (the Butcher). "Killing a monster..." takes the affix's powers: Death Pulse, Blood Blister, Avenger. 22 entries of 77 run (62 events, some of several affixes, and 9 of the slain); the log names the others and why. The blows, lays, warnings and looks are those of the powers' records.
  - HYPOTHESIS: the waits repeat; the formulas 30*30, near, far of a power `..._Teleport` are where a thing comes and how far it may be left behind; a power's first lasting harmless buff is the warning; its first bare number from 2 to 12 is the width in metres; the storm's 25 s; the shade's field stays 25 s; an avenger gives 10 % a slain one, ten at most.
  - OURS (`dungeons.event_*`): the chance where the text says only "has a chance", the number of a horde, how long a portal stays and how often it pours, what no record gives of width, delay and distance. Those sent by hordes and portals leave nothing.
  - Not run: elemental totems (what they give is in a script), trials, time limits, lured cultists, seasonal rifts, what belongs to one boss's place. A blister cannot be destroyed before it bursts, nor a portal closed.
- **Counted.** Of the 750 affixes 169 are in use: in a key's kind or in a world. 80 of those do what their words say or put their things there, and the 22 running events are beside them. The rest cannot be told from the files: the Undercity's time, the Hordes' waves, Astaroth's and Belial's scripts, the seasons' rifts, the offsets of the difficulty tiers (a power without a number), affixes without a word.
- **Not done yet:** of "moving and attacking faster" only the moving, reflected harm, speed and cooldowns by kills (none of these in use now), what a shrine's blessing gives the hero in numbers, the hero's resurrections, rewards of a finished dungeon, the higher monster level of a tier.
