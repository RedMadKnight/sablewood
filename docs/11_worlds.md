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
- `arDesignerFeatureFlags`: now read, for the conditions that ask for one (`11_conditions.md`): 263 worlds have `BloodSeekerAmbush`, 142 0xe353123f;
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

- of the server, the editor or parties: `gbidDungeonArchetype` (803), `bRandomDungeonWorld` (86), `gbidPartyFinderTag` (73), `sSpawningDataPreset`, `rgbaDebugColor` (832), `fOverridesDebugColor` (688), `bIgnoreFavoriteWaypointLevelArea`, `arForcedPrefetchData`, `dwOverrideDifficultyTier` (12: the season's capstones; no tiers are played);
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
| `arFogOfWar` `{snoFoW, snoTexture, vecWorldOffset, vecWorldSize}` | 430 areas' veils: a mask and the part of the sheet it lies on |
| FogOfWar (group 123, 469 records) | the veil's name alone, by which others meet: the world's mask, LevelArea `snoFogOfWar` (1,009 areas), `global_markers` `snoFogOfWar` (397 veils), `campaignSkipFoWs`. The record holds `nDummy` (0), `szUITextName` and `snoLevelArea`, and the last two are filled on 7 towns only: the control of the dialog with the town's name. HYPOTHESIS: that name is not told before the veil is lifted. 20 records are named by no world and no marker |
| `snoFoWMaskOverlay` | what lies over the land that was not discovered. HYPOTHESIS: a world without one has the background's colour there |
| `flZoneBaseScale`, `flZoneZoomScaleMax`, `arZoomBreakpoints`, `nDefaultZoomBreakpoint` | five steps of the zoom, 0.7 to 8 in the land, and the first one shown. HYPOTHESIS: the screen's pixels for one of the sheet's |
| `unk_f373e7a` 0.3, `unk_7ed5974` 0.6 | HYPOTHESIS: the part of the zoom from which doors of `eIconZoomClass` 2 and 1 are marked; the two are steps of the land's own `arZoomBreakpoints` |
| `flZoneTownScale` 0.33 | HYPOTHESIS: the part of the zoom from which the towns' names stand in place of the lands' (1 in worlds without towns) |
| `snoMagMaxBoxMap` | the whole sheet as one picture, seen until the squares are read |
| GlobalData `Roads` `arGlobalRoadSplines` | 19,142 pieces of road with their conditions; their colour and width from GlobalUIData `tRoadProps` |
| Dialog 4015, `text_<world>` | the lands' and towns' names with their places, letters and signs |

**From the world to the sheet** the land is turned by 45 degrees: `x = center.x + (y - x) * s / sqrt(2)`, `y = center.y + (x + y) * s / sqrt(2)`. No record says it. It was measured: every one of the 50 waypoints lies in the veil of its own area, and the scenes' own masks round Kyovashad match the picture best with no shift.

**The marks** (`read_marks`), each in its game's picture, those of one kind at one place once. What lies under a veil is not marked; conditions of the records are asked each second.

| Mark | From |
|---|---|
| waypoint | `global_markers` `arGlobalMarkerActors`, `eGizmoType` 4: the actor's `hMinimapIcon`, and `hMinimapIconGizmoUsed` when it is his (HYPOTHESIS); name of its `snoLevelArea` |
| doors of dungeons, cellars, lairs | `eGizmoType` 2, unless `fHiddenMapIcon`: `gbidDungeonArchetype` names the row of DungeonArchetypes (1996557): `tMinimapIcon`, `tMinimapIconLocked` while `snoGizmoCondition` does not hold (HYPOTHESIS), `snoShowMapIconCondition`, `eIconZoomClass`, `hIconTooltip`; the name is that of `snoPortalDestLevelArea` |
| altars | `eGizmoType` 24: once used, as the record has a picture for that alone |
| strongholds | QuestChain of `eQuestChainType` 2: `vecMarkerLocation`, in the `snoPrimaryWorld` of its `snoSubzone`; won when its quests are done |
| events | the small quests that run beside the one in play; elsewhere no record says where one comes, the server chose |
| side quests on offer | `side_play.gd` `places()` |
| vendors and other services | no record lists their places. Ours: where he has seen them, kept in the save; the picture is the vendor's own |
| the pin | ours: set and taken by the right button, one, gone when he is there |

**The way** to the pin, or else to the quest's nearest place, goes along `arGlobalRoadSplines` whose condition holds, points within 2 pixels of the sheet joined (ours; the land's roads make a net of one large piece and one of the islands), in `tPathProps` `rgbaPathingMapColor` and `flPathingMapWidth`, within `flPathFadeInTime`. Ours: at least `world_map.way_px` wide. The quest's regions are drawn as `tRegions` has them, here and on the minimap. HYPOTHESIS, by their colours: row 1 the campaign, 2 a side quest, 0 an event. The territory under the mouse has `tTerritoryRegion`'s line (HYPOTHESIS).

**Travel.** A click on a waypoint that is his asks with the game's own words (`Waypoint_TravelConfirmation`); yes lays the same world again round that waypoint (`prologue.gd` `travel_to`), his quest as it stands, out of a dungeon too. Ours: not in a fight, a film or a talk. A used waypoint that is already his opens the map. Another world's waypoints are not offered.

**The veils** of areas he comes into are lifted, before his eyes when the map is opened next (`flMapFogOfWarFadeDelay`, `…FadeTime`), and are kept in the save (`world_map`). In a dungeon the land is shown with the place where he left it. The minimap has its own cover, by `flMinimapRevealRadius`: no FogOfWar record says anything of it; the marks of things whose record has `fMinimapRespectsFoW` or `fMinimapRespectsRevealRadius` are not shown under it. A hero who begins with an expansion has the veils and waypoints of `campaignSkipFoWs` and `campaignSkipWaypoints` (HYPOTHESIS: those of the campaigns before his).

**Reading.** The first time took 11 s and 5 to 10 s more for the roads. Now a thread with a reader of its own does it, at a quiet moment after the play began or when the map is opened: the record and the whole picture (then the map is seen, 1 to 2.5 s), marks, squares, roads. Each part is kept (`Game.kept_as`).

Ours: marks' sizes, the arrow's shape, the window of the question (rules `world_map.*`). A hero saved before this has only the areas he comes into from now on.

**What stands over it** (`ui_map_plates.gd`), from the dialog's root `map_dialog_mainPage`: the darkened edges (`vignette`); the title (`CursorLocation_Details`): the land and the territory under the mouse, where he stands while the mouse is elsewhere, "Nieodkryte" (Map `Unknown`) under a veil; the land's renown beside it (`RegionProgress_Container`, off in the record; HYPOTHESIS: shown for every land that has one); which map it is (`switchinglevels_key`); the legend at the foot; the marks' filter. The territory is the smallest outline of `arRegionBoundaries` round the place, and its land that of the subzones with the same `snoTerritory` (`snoZoneParent`, a `Zone` with its "Name"): all 90 of Sanctuary have one. The filter opens by F: `Hotkey_Filter_KBM` has `eFixedKey` 32, and the keys go in the order of the list KeyNames (0 Escape, 1 to 10 the digits, 15 Q, 29 A, 32 F). Its eight rows hide doors, strongholds, events, whispers, altars, crafters, vendors, the stash and the wardrobe; what is off is kept in the hero's save. Ours: what the legend says, and that the stable goes with the vendors. The event timers, the whispers' and the seasons' counters are not drawn.

**A dungeon's floor** (`ui_floor_map.gd`), or any other place whose world has no map of its own: the window opens with the map of the place itself, made of its scenes' masks (`mmap_<scene name>`, two pixels to a metre) under the minimap's cover, turned as the land's map, with the quest's place, the things that have a mark and the hero. The keys 1 and 2 go from it to the land's map and back: the dialog writes them beside "Mapa podziemi" and "Mapa świata". HYPOTHESIS: `flMapBaseScale` 0.4 and `flMapZoomScaleMax` 2 are its zoom, the screen's pixels for one of the masks'. Ours: six steps between them (`world_map.floor_steps`). Marks have no names there.

**The ground of the minimap and of that map** (`map_ground.gd`, `map_ground.gdshader`, 2027-01-02), all from GlobalUIData 53816: the line where the way ends (`rgbaMinimapBorderColor`, `flBorderWidth` 0.4, `flBorderStrength`); the paper's grain on the rock (`snoMinimapParchmentTexture`); and, in a place without a map of its own (`fHasZoneMap` 0: 872 of 882 worlds), hatches in the rock beside the way: `snoMinimapHatchesTexture` (15 lines one under another), a line every `flMinimapHatchesSpacing` 2.5, `flMinimapHatchesThickness` 0.4 wide, in `rgbaMinimapHatchesTint`, shaken by `snoMinimapNoiseTexture` (`…NoiseSize` 0.3, `…NoiseStrength` 0.05), gone at `flMinimapHatchesSpread` 25 from the way.

- HYPOTHESES: widths, spacing and spread are metres (a likeness made with them has the look of a dungeon's map); the lines fade evenly up to the spread; the noise's numbers are parts of the hatches' picture; hatches are only for places without a map of their own (the pictures' names say "DGN", "DNG").
- Ours: how light the way and the rock are; 33 metres for one picture of the paper (`hud.map_paper_m`); `hud.map_hatches` and `hud.map_paper` turn them off.
- Not used, without a sure meaning: `flMinimapTextureAlpha`, `flMinimapDistortion…`, `flMinimapMapNoise…`, `vMinimapMapNoiseShift`, and everything "Highlighted" (no record says which part of the map that is). The shadow's and the exterior's plain colours have alpha or strength 0: nothing to draw.

Not done: events that do not run near him; pings (`flMapMarkerPingSize`, `flMapPingDuration`, `flMapMarkerMinimapPingDuration`: a party's); the journal and the regions beside the map. Without a meaning: `unk_48aa0cd`, `unk_77999b9`, `unk_341cf9b`, `unk_4e79635`.

Checks: `checks/check_world_map.gd`, `checks/check_travel.gd` (the travel in the play scene, minutes). Not yet seen in a window.
