# 11. File survey, part 9: worlds, zones, subzones, level areas, dungeon tiles

`09_world.md` describes how one scene is drawn: instances, markers, terrain, navigation, lights. This part covers how scenes make up worlds, and how worlds group into zones, subzones and level areas. It also covers how dungeons are built from tiles.

Measured on build 3.3.1.74542 with these `swsurvey` commands, reading from disk only:

- `dumpgroup <group>`, every record of a group as JSON lines;
- `shape <group>`;
- `depedges`, every DependencyTable edge.

All records of groups 22, 33, 48, 80, 86, 92 and 158 read, none fail. Enum meanings are HYPOTHESIS unless stated.

## WD1. The hierarchy

| Group | Type | Count | Holds |
|---|---|---:|---|
| 158 | `ZoneDefinition` | 13 | a region of the map: `Scosglen`, `Fractured_Peaks`, `Dry_Steppes`, `Kehjistan`, `Hawezar`, `Skovos`, `Nahantu`, `Hell`, two hubs, and `Teganze_Plains` and `Jakarta`, which have one subzone each. A zone has loading images, `snoRaid` and `snoNightmareSigil` |
| 80 | `SubzoneDefinition` | 730 | a part of a zone, or one dungeon |
| 92 | `TerritoryDefinition` | 102 | a colour only (`color`); 111 open-world subzones name one, e.g. `Frac_Glacier` |
| 22 | `LevelAreaDefinition` | 2,732 | a named area: its weather, audio, fog of war, services |
| 48 | `WorldDefinition` | 882 | a world: the open world, a dungeon, a town interior, a front-end scene |
| 33 | `SceneDefinition` | 4,044 | a scene or tile (`09_world.md` W1) |
| 86 | `WorldStateDefinition` | 868 | a name for a number the server keeps (`11_conditions.md`, world states), e.g. `DailyReset`, `DGN_DailyDungeon`, `Bounty_WE_Tier3_Step_Ashava` |

**Subzones.**

- A subzone names:
  - its zone (`snoZoneParent`): 728 of 730 do;
  - its main world (`snoPrimaryWorld`): 727;
  - its level areas (`arLevelAreas`);
  - its territory;
  - its marker sets per world (`arWorldMarkerSets`).
- Measured:
  - `eType` 0, 122 subzones: all have an open-world kind of main world (layout 1, WD2), e.g. `Scos_Strand`;
  - `eType` 2, 608 subzones: all have a dungeon main world (layout 2), e.g. `DGN_Scos_Oldstones`.
- 1,040 level areas belong to some subzone, and 262 of them to more than one. These are mostly the transfer areas between two subzones (`Frac_Transfer_Tundra_N_Glacier_01`). The other 1,692 are reached only through worlds (WD3) or scene grids (09 W5a).

**Marker set layers.** A subzone's `arWorldMarkerSets` are marker sets placed on its world. They are named `<subzone> (<layer>)`: `Game`, `Ambient`, `Events`, `Game_Public`, `Game_Private`, a quest (`QST_Frac_Ancients_Call`), a season (`S15_NightmareRifts`), a town state (`Town_Yelesna_Base`), a door state (`Frac_GV_MinesDoors_Open`). Across 730 subzones there are 917 such entries. `Game_Private` and `Game_Public` (also `PreFlip` and `PostFlip`, `ObjActive` and `Public`) are a place during the campaign and after it: `11_conditions.md`, "A private and a public game". HYPOTHESIS: the server turns layers on and off by quest, season and world state. 14 layer names equal a world state's name, and world states are named by group 21 (756 edges), group 87 (780, server) and subzones (112).

**Level areas.** A level area has:

- `dwFlags`;
- `snoWeather` (994 areas), `snoAudioContext` (1,467), `snoFogOfWar` (1,009, group 123);
- `rgbaDebugColor`, `rgbaMapTextColor`;
- `tServices.arVendors`: 20 flags for which vendor services the area offers;
- `arActorServices` (group 167, in 93 areas), e.g. `Frac_Kyovashad` lists `Stash`, `Healer`, `Vendor_Weapons`, `Crafter_Blacksmith`;
- `snoCampaignTownCondition` (a condition, group 51, in 5 areas);
- `tRequirementsToBeActive.arSeasons`.

## WD2. Worlds

`eLayoutType` splits the worlds:

| Value | Worlds | What |
|---|---:|---|
| 0 | 42 | no layout: `Limbo`, `PaperDoll_<class>` and tests |
| 1 | 36 | fixed scene chunks: `Sanctuary_Eastern_Continent` (69068), `Frac_Underworld`, the character select and wardrobe worlds |
| 2 | 804 | dungeons built from tiles at run time (WD3) |

Other world fields:

- `flGridSize` is 96 in all worlds;
- `snoSubzoneDefault`;
- `gbidDungeonArchetype` (803 worlds);
- `arDesignerFeatureFlags`;
- `nMonsterLevelOverride`;
- `bRandomDungeonWorld` (86);
- `tEnvironment` and cloud textures;
- `arRegionBoundaries` (305 in 4 worlds).

Scene chunks (09 W5) are only in layout 1 worlds and a few others: 77 worlds, 1,555 chunks.

In the open world, each chunk's `tSceneSpec` sets only `arSubzones` (1,153 of 1,220 chunks). The subzones a chunk belongs to are listed there with `eRelationType`. Level areas come from the scene's own grid (09 W5a).

## WD3. Dungeon tiles

**Tile exits.** `SceneDefinition.eDRLGTileType` is a 4-bit mask of a tile's exits: N = 1, S = 2, E = 4, W = 8. This was checked against scene names that end in exit letters (`ProtoDun_Crypt_NSE_01` has 7): 1,739 match. The 27 that differ are special pieces, for example an end cap or a flexible POI with value 15.

- 2,383 scenes set the field.
- 1,661 have 0: open-world chunks, interiors, menus.
- All 15 masks occur; the most common is 15 (four exits, 451 scenes).
- Most tiles are 32 × 32 m (3,671 scenes); bigger pieces are 64 or 96 m.

**`arLevelAreaEdges`** (793 scenes) lists pairs of level areas that meet in the scene, with point groups along the edge.

**Tile sets are on the server.** A layout 2 world holds:

- `arDRLGFloors`: its floors, which are worlds. 718 list themselves first, and other floors follow, e.g. `CSD_Hawe_SailtoSkovos_Boat` with `_02` and `_03`;
- `arDRLGLevelAreas`;
- no tile list.

The tile list is in group 83, which has no records in the client (`11_helper_tables.md` DT5). The DependencyTable still gives its edges:

- every layout 2 world depends on 1 to 59 group 83 ids. No other world does;
- the 993 group 83 ids depend on scenes (4,030 edges) and on other group 83 ids (1,955).

On `DGN_Scos_Oldstones` (159379) the group 83 ids are pools of tiles by role:

| Group 83 id | Scenes | Exit masks |
|---|---|---|
| 489507 | `ProtoDun_Root_{N,S,E,W}_Entrance_01` | 1, 2, 4, 8 |
| 489651 | `ProtoDun_Root_<exits>_01`, one of each | all 15 |
| 489701 | `ProtoDun_Root_{N,S,E,W}_Arena_01` | 1, 2, 4, 8 |
| 489714 | `ProtoDun_Root_FLEX_POI_BossRoom` | 6 |
| 490237 | `ProtoDun_Root_{NS,EW}_TR8_01/02` | 3, 12 |
| 765482 | `ProtoDun_Root_{NS,EW}_POI_HoldoutTunnel_01` | 3, 12 |

869 of the 993 ids name only tiles with an exit mask.

HYPOTHESIS: the server picks an entrance, then fills a grid with tiles whose exits match their neighbours. It adds arenas, transitions and a boss room from their pools, and sends the client the resulting chunks.

So the client files hold every tile and its exits, but not the rules that join them. A re-implementation must write its own generator over these pools. The pools are known from the DependencyTable, but the role of each pool is known only by its scene names.

## WD4. Links

- zone → loading images, raid (group 156), nightmare sigil (item, group 73);
- subzone → zone, territory, main and secondary worlds, level areas, marker sets per world, destination level area and entrance name (`dwEntranceNameToFind`, a `DT_STARTLOC_NAME`);
- world → default subzone, level areas, floors, dungeon archetype (GBID), spawning preset (group 153, server), required materials, and group 83 (server) through the DependencyTable;
- scene chunk → scene, subzones, and in dungeons the previous world, level area and entrance;
- scene → appearance, layers, level area grid, audio grid, fog mask, navigation (09 W6);
- level area → weather, audio context, fog of war, observer, services.

## WD5. Reader

- `swsurvey dumpgroup <group> <defs> [locale]` writes every record of a group as one JSON line, `{"id","name","r"}`, for scripts like the ones that produced WD1–WD3.
- `swsurvey depedges [locale]` writes every DependencyTable edge as `group sno group sno`.
- `swprobe worlds` and `swprobe areas` (09 W5) list scene chunks and level areas.

## WD6. What the places' records say in play

`viewer/place_facts.gd` and `viewer/game_kind.gd` read these:

| Field | Records | Use |
|---|---:|---|
| World `nMonsterLevelOverride` | 31 worlds: 30, 40, 60 or 70 | the level of every monster there (life, blows, experience). HYPOTHESIS by its name: whatever the hero's level is. None is a world of the campaign. Rule `world.monster_level` |
| World `arDRLGFloors` | 46 worlds with more than one | a lower floor counts as its dungeon's: entering it and the fall of its boss, for the achievements |
| World `arRegionBoundaries` `{snoTerritory, arPoints}` | 4 worlds, 90 outlines in Sanctuary | which territory the hero stands in; of two one within the other the smaller |
| Territory (group 92) | 102 | its text "Name". HYPOTHESIS: it stands over the minimap where no level area round the hero has a name. Its `color` (34 are not black) is not drawn: the minimap shows 110 m, no map of the land is built |
| Subzone `snoTerritory` | 111 | the same for a dungeon's rooms |
| LevelArea text "Name", `rgbaMapTextColor` | 4 that are not white | the name over the minimap follows the hero from area to area, in that colour. Rule `hud.area_names` |
| Subzone `bOverrideZoneLoadingImages`, `tSubzoneStaticLoadingImages` | 35 | the loading picture of that subzone's `snoPrimaryWorld`, in place of the lands' |
| LevelArea `dwFlags` bit 12 | 83 | HYPOTHESIS: a town (Kyovashad, Cerrigar, Ked Bardu, their inns, gates and ways in). There the hero does not use a skill whose `bUsableInTown` is 0 (what strikes; passive powers and mounts have 1). OURS: but while a foe stands within `hero.town_foe` (25 m). Rule `hero.no_skills_in_town`. Bit 4 (125) is on strongholds and the rooms of their bosses too |
| LevelArea `snoCampaignTownCondition` | 5 | HYPOTHESIS: a town only while it holds (Eldhaime Keep) |
| World `tMatTexCloud`, `tMatTexCloud2`, `flCloudScale` | 33, 29, 31 | shadows of clouds, 14_effects.md E12 |

Not used:

- of the server, the editor or parties: `gbidDungeonArchetype` (803), `arDesignerFeatureFlags` (280), `bRandomDungeonWorld` (86), `gbidPartyFinderTag` (73), `sSpawningDataPreset`, `rgbaDebugColor` (832), `fOverridesDebugColor` (688), `bIgnoreFavoriteWaypointLevelArea`, `arForcedPrefetchData`, `dwOverrideDifficultyTier` (12: the season's capstones; no tiers are played);
- `snoRequiredMaterials` (13): what opens the boss's hoard in a lair; the hoards are not built;
- `snoDestLevelArea` (5), `snoSubzoneDefaultDungeonEntrance` (67), `snoWaypointLevelArea` (3): where one is put out of a world he did not walk into. They belong to the Pit, the Tower and the Undercity (Cerrigar, Kurast, by the second way Temis). Here the hero has always come from somewhere, also out of a saved game, and the way out leads back there;
- `bRemoveWhenInTown` of a buff, `PowerConditionIsInTown`: no buff or condition the player keeps has them; LevelArea `dwFlags` bit 13 (47, HYPOTHESIS: a boss's room);
- World `unk_706c37d` (878), LevelArea `unk_2bdc707` (87), Subzone `unk_da28c47` (33) and the other fields without a name: no meaning found.

Check: `checks/check_place_fields.gd`, `checks/check_place_more.tscn`.

## WD7. The map of the world

`viewer/world_map.gd` reads it, `viewer/ui_world_map.gd` shows it (key M, rule `panel.key_world_map`). Four worlds have one: the land (69068), the Frac_Underworld, the Kehj_Hell and its Sightless_Eye.

| Record, field | Use |
|---|---|
| World `fHasZoneMap`, `tZoneMapParams` | that there is a map, and how it is laid. The sheet is 4096 wide and high, the size of the dialog's templates for it |
| `vecZoneArtCenter`, `flZoneArtScale` | where the world's (0, 0) stands on the sheet, and the sheet's pixels in a metre: 4096 / (64 squares of 96 m) |
| `nGridSystemZoneMapFieldWidth`, `…Height` | the squares: 64, 13 or 3. A square is the texture `zmap_<world>_<x>_<y>` |
| `arGridSecretTextures` | 91 squares of the land with other pictures while a condition holds, or does not. HYPOTHESIS: of several that fit the last is seen |
| `arFogOfWar` `{snoFoW, snoTexture, vecWorldOffset, vecWorldSize}` | 430 areas' veils: a mask and the part of the sheet it lies on. LevelArea `snoFogOfWar` names the veil |
| `snoFoWMaskOverlay` | what lies over the land that was not discovered. HYPOTHESIS: a world without one has the background's colour there |
| `flZoneBaseScale`, `flZoneZoomScaleMax`, `arZoomBreakpoints`, `nDefaultZoomBreakpoint` | five steps of the zoom, 0.7 to 8 in the land, and the first one shown. HYPOTHESIS: the screen's pixels for one of the sheet's |
| GlobalData `Roads` `arGlobalRoadSplines` | 19,142 pieces of road with their conditions; their colour and width from GlobalUIData `tRoadProps` |
| Dialog 4015, `text_<world>` | the lands' and towns' names with their places, letters and signs |

**From the world to the sheet** the land is turned by 45 degrees: `x = center.x + (y - x) * s / sqrt(2)`, `y = center.y + (x + y) * s / sqrt(2)`. No record says it. It was measured: every one of the 50 waypoints lies in the veil of its own area, and the scenes' own masks round Kyovashad match the picture best with no shift.

On the map stand the waypoints the hero has found, the quest's places and the hero; a mark under the mouse tells its name. An area he comes into is uncovered, before his eyes when the map is opened next (`flMapFogOfWarFadeDelay`, `…FadeTime`), and is kept in the save (`world_map`). In a dungeon the land is shown with the place where he left it.

Ours: the lands' names stand at the two farthest steps and the towns' at the nearer ones; the marks' sizes; the arrow's shape; a waypoint not found yet is not shown (rules `world_map.*`). A hero saved before this has only the areas he comes into from now on.

What was read is kept beside the models (`Game.cache_dir()`), because the first time takes long: 11 s for the map and 5 to 10 s for the roads; then 60 ms.

Not done: dungeons, events, vendors and the other marks with their filter; a pin and the way to it; travel by a click on a waypoint; the journal and the regions beside the map; the maps of dungeons; `arRegionBoundaries` as the regions' colours. Without a meaning: `flZoneTownScale`, `snoMagMaxBoxMap` and the `unk_…` fields of `tZoneMapParams`.

Check: `checks/check_world_map.gd`. Not yet seen in a window.
