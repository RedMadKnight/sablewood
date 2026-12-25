# 11. File survey, part 2: helper tables in detail

The tables here describe the other files: what depends on what, which SNOs the client names in its code, which packages hold which parts, and what each GBID link points at. They are read first, because every later group description builds on them. Measured on build 3.3.1.74542 on 2026-12-17 with `swsurvey` (`core/tools/swsurvey.cpp`, readers in `core/src/game/helper_tables.h`). Statements are measured unless marked HYPOTHESIS. The overview is the index the game writes at its first start (`user://index/<version>/files_r1.md`, `core/src/game/survey.cpp`).

## O. Order of work

Ranked by how much each file explains the others:

| # | File or group | Why first | State |
|---:|---|---|---|
| 1 | `base/DependencyTable.dat` (DT) | the game's own list of every SNO's direct dependencies: 5.6 million edges, also to groups the client has no files for | **read** (DT1–DT6) |
| 2 | balance type numbers (BT) | names the target of every `DT_GBID` field in every group | **read** (BT1) |
| 3 | `base/GlobalSNO.dat` (GS) | the SNOs the client names in its code (fonts, default textures, worlds, string lists, generic powers) | **read** (GS1–GS3) |
| 4 | package manifests (PM) | which package holds which parts of which SNO, without the storage manifest | **read** (PM1) |
| 5 | `EncryptedSNOs.dat`, `CoreTOCReplacedSnosMapping.dat` (EN, RS) | which SNOs cannot be read, and ids that are gone | **read** (EN1, RS1) |
| 6 | group 21 `GlobalDefinition` | 40 global blobs in the first GlobalSNO slots (`globals`, `quests`, `bounties`, `Roads`, …): the index of many systems | **read** (`11_globals.md`) |
| 7 | group 51 `ConditionDefinition` | the condition trees that gate quests, conversations, markers and UI | **read** (`11_conditions.md`) |
| 8 | groups 31 `QuestDefinition` and 96 `QuestChainDefinition` | phases, objectives and the phase graph | **read** (`11_quests.md`) |
| 8a | UI: groups 46, 103, 90, 19, 166 and atlas frames of 44 | screens, styles, atlases, texts, storyboards; asked for before conversations | **read** (`11_ui.md`) |
| 9 | group 12 `ConversationDefinition` | dialogue trees, speakers, voice banks | **read** (`11_conversations.md`) |
| 10 | groups 29 `PowerDefinition` and 14 `EffectGroupDefinition` | what actors do (S8+) | **read** (`11_powers.md`) |
| 10a | groups 158, 80, 92, 22, 48, 33 (tiles), 86 | how scenes make worlds, zones, dungeons | **read** (`11_worlds.md`) |
| 10b | dungeon tiles and pools (33, 83) | a generator of our own over them | **done** (`11_dungeons.md`) |
| 10c | groups 73, 98, 104, 128, 109 and the attribute tables | items, affixes, attributes, tooltip markup | **read** (`11_items.md`) |
| 11 | `base/misc/loadlists.dat`, `preloadhelpers.dat`, `2d_table.dat` | streaming of an area | later |

## DT. `base/DependencyTable.dat`

**DT1. Layout**, little-endian, no signature:

- u32 `N`, then `N` entries of 16 bytes: i32 group, i32 SNO id, u32 `count`, u32 `first`;
- u32 `M`, then `M` references of 8 bytes: i32 group, i32 SNO id;
- nothing after them: 4 + 16 × 582,876 + 4 + 8 × 5,625,452 = 54,329,640, the file size.

Entry k depends on references `first` to `first + count − 1`. The reader checks that every range lies inside the references.

**DT2. Measured on `base`:** 582,876 entries, 5,625,452 references. No entry or reference names a group other than its CoreTOC group. 163,967 entries share a range with an earlier entry (identical dependency lists are stored once). Entries are not sorted by id. 15,061 entry ids and 64,476 reference ids are not in CoreTOC: all of them belong to the groups of DT5.

**DT3. Locale variants** `DependencyTable_enus.dat`, `_jajp.dat`, `_zhhm.dat` have the same layout and differ from `base` by about 0.1 % (enus: 582,288 entries, 5,585,100 references). HYPOTHESIS: regional content variants.

**DT4. What the edges are.** Direct references written by the game's tools, not computed from fields by us. Examples (`swsurvey dep <id>`):

- the class `Paladin` (group 74) depends on 86 SNOs: UI health bars, body markings, jewelry, eye, hair, makeup and face choices;
- a scene depends on its marker sets, level areas, map texture, appearance and audio context (`ProtoDun_Root_FLEX_POI_BossRoom_Theme_Blood`: 9 marker sets, 1 audio context, 1 texture, 1 appearance);
- a quest (`QST_Hawe_Coast_DeadintheWater`, 34) depends on conversations, balance tables, conditions, other quests, actors and treasure classes.

Per group, the edge counts and target groups come from `swsurvey <game> deps`. Totals: materials have the most edges out (2.5 million, mostly to material values and textures), textures the most in (707,577) and none out.

**DT5. Groups with no files.** 16 groups have entries or references here and no CoreTOC entries: the client knows their ids and dependencies but has no records for them. HYPOTHESIS: they live on the game's servers. The names come from the type table's fields that point at them:

| Group | Name from fields | Entries | Out | In | Depends on | Needed by |
|---:|---|---:|---:|---:|---|---|
| 3 | AI behaviours (server) | 1,254 | 4,388 | 7,216 | 4 (4,235), 29 (153) | 1 (7,050), 24 (128), 31 (20), 35 (11), 29 (7) |
| 4 | AI states (server) | 2,239 | 11,315 | 4,616 | 29 (8,974), 20 (2,341) | 3 (4,235), 29 (173), 31 (141), 35 (34), 24 (33) |
| 13 | conversation lists (server) | 821 | 2,221 | 1,108 | 12 (1,540), 51 (681) | 1 (746), 24 (260), 31 (55), 84 (46), 35 (1) |
| 35 | scripts (server) | 647 | 1,766 | 5,895 | 29 (514), 1 (362), 14 (244), 12 (161), 52 (138), 40 (47) | 24 (4,411), 1 (1,471), 137 (12), 48 (1) |
| 52 | treasure classes (server) | 5,854 | 28,815 | 22,028 | 73 (8,569), 52 (6,876), 51 (6,467), 20 (6,315), 104 (365), 135 (217) | 1 (7,213), 52 (6,876), 31 (2,935), 73 (2,211), 49 (1,202) |
| 83 | dungeon tile pools (server, `11_worlds.md` WD3) | 993 | 6,075 | 5,509 | 33 (4,030), 83 (1,955), 24 (90) | 48 (3,554), 83 (1,955) |
| 84 | populations (server) | 2,916 | 33,171 | 21,003 | 84 (13,807), 24 (6,631), 1 (5,605), 20 (3,267), 15 (2,028), 51 (1,786) | 84 (13,807), 48 (3,524), 22 (2,825), 1 (567), 155 (145) |
| 87 | HYPOTHESIS: world-state sets (server) | 211 | 862 | 0 | 86 (780), 20 (82) |  |
| 94 | HYPOTHESIS: conversation sound data (server) | 33 | 33 | 568 | 40 (33) | 12 (568) |
| 97 | HYPOTHESIS: speaker voice data (server); needed by speakers | 0 | 0 | 4,199 |  | 72 (4,170), 12 (26), 21 (3) |
| 125 | HYPOTHESIS: monster family data (server) | 0 | 0 | 356 |  | 82 (356) |
| 144 | group 144 (server) | 1 | 5 | 7 | 12 (3), 29 (2) | 82 (7) |
| 153 | HYPOTHESIS: world data (server) | 0 | 0 | 9 |  | 48 (9) |
| 155 | HYPOTHESIS: world data (server) | 91 | 368 | 328 | 20 (223), 84 (145) | 48 (328) |
| 178 | group 178 (server) | 0 | 0 | 1 |  | 179 (1) |
| 179 | group 179 (server) | 1 | 1 | 0 | 178 (1) |  |

Groups 52, 84 and 35 matter most for later stages: monsters (`ActorMonsterData.snoTreasureClass…`) and quests point at treasure classes, dungeons and spawn markers at populations, actors at scripts. The client cannot read what these hold; an engine of our own has to make up its own loot, spawning and scripts where they are used.

**DT6. Reader.** `sw::tables::DependencyTable::parse` (`core/src/game/helper_tables.h`). Commands: `swsurvey <game> deps [locale]` (per group: entries, edges out and in, target groups) and `swsurvey <game> dep <id> [locale]` (one SNO's dependencies and the SNOs that depend on it).

**DT7. No local copy of the server groups.** Checked on 2026-12-17 after the one session the game was run on this install (2026-12-16, about 3 minutes from start to exit, `FenrisDebug.txt`). The files the game writes outside its archives are:

- `Documents/Diablo IV/LocalPrefs.txt`: settings, plain text;
- `FenrisDebug.txt` and `last_error.txt` in the game folder: a text log;
- `Data/ecache/`: 16 `.idx` files and a 21,828-byte `data.000` that holds 114 BLTE headers (chunk tables) and no file contents. HYPOTHESIS: a cache of encoding headers for reading archives;
- `Data/fenris/`: `.idx` files and `shmem` of the local storage (01);
- `%LOCALAPPDATA%/Blizzard Entertainment/Telemetry/*.fcr` (under 300 bytes each) and Windows' shader cache (`D3DSCache`);
- `%LOCALAPPDATA%/Battle.net/` belongs to the launcher, not the game: `Cache/` (711 files, 62 MB) holds images (PNG, JPEG, WebP), HTML and 290 JSON files whose top-level keys are those of the launcher's product catalogue (`fragment_id`, `products`, `installs`, `program_configuration`, `strings`); `BrowserCaches/` is its embedded browser's web cache; plus logs, an account file and a SQLite database. Checked by file signatures and JSON keys only (no account data read). No file starts with the SNO signature or `BLTE`.

None holds records of the DT5 groups. The log names in-memory caches only (`CPU LRU Cache Size: 1641 MB`, `GPU LRU Cache Size: 9304 MB`) and loads SNOs from `Data` alone (`SNOFilesInitialize`). So the client does not keep treasure classes, AI, scripts or populations on disk. HYPOTHESIS: it never receives them at all, only their results (items that drop, actors and their actions), since loot, AI and scripts run on the servers. Reading them during play would mean reading the game's memory or network traffic, which this project does not do (`00_PLAN.md`, rule 2).

## GS. `base/GlobalSNO.dat`

**GS1. Layout:** u32 signature `0xAAAC011B`, then records of 12 bytes to the end: i32 slot, i32 group, i32 SNO id. 36,394 records; 34,511 (group, id) pairs match CoreTOC.

**GS2. Three runs.** Records 0–2,078 and 2,531–36,393 have slot −1. Records 2,079–2,530 (452, contiguous) have slots 0 to 459, each once; slots 25, 147, 198, 243, 303, 307, 430 and 451 are not used.

- The slotted run names SNOs the client refers to by slot: the global blobs of group 21 (slot 0 `globals`, 1 `customization`, 5 `quests`, 6 `global_markers`, 7 `Roads`, 8 `portals`, 11 `bounties`, 17 `zone_progress`, 19 `store`, 26 `affixes`, …, 41 in all), 101 shaders, 70 powers (`Knockback`, `PotionDrink`, `AnimKey_Walk`, `GenericChillBuff`, …), 51 string lists (`General`, `ContextMenu`, `ChatCommands`, `WorldTiers`, …), 40 material values, 19 worlds (`Limbo`, `Sanctuary_Eastern_Continent`), 16 default textures (`ao_default`, `porosity_default`), 13 observers, 12 actors (`Generic_Proxy`), 11 zones, 9 player classes, 3 fonts (`SansSerif`), and fewer of 17 other groups.
- The first run (2,079) is mostly shaders (541), powers (210), string lists (177), sounds (161), UI dialogs (117), effect groups (112) and actors (103).
- The last run (33,863) is the catalogue: items (13,196), store products (9,478), affixes (6,389), boosts, titles, tracked rewards, dungeon affixes.

HYPOTHESIS: the slotted run is the client's table of well-known SNOs; the first run is loaded at start; the last run is the item and shop catalogue the client needs to know whole. For our engine the slotted run tells which SNO stands for a default (the default font, the default world, the generic powers) without guessing from names.

## PM. Package manifests

**PM1.** `base` and `<locale>.base`, `.speech`, `.text` (root of the manifest, no folder). Layout, little-endian:

- u32 signature `0xEAF1FE90`;
- u32 n, n × u32: SNO ids of the package's `meta` files;
- u32 n, n × (u32 id, u32 child index): its `child` files;
- u32 n, n × (u32 id, u32 flags): its `payload` files; flags 2 means the SNO also has a `paylow` file (121,665 in `base`, equal to the `paylow` folder);
- u32 n, n × u32: present with n > 0 in `base` only (2,656 values, not identified);
- nothing after.

All 24 manifests that are stored parse to their exact size, and every count equals the folder totals (`swsurvey <game> files`). The 13 `<locale>.speech` manifests other than `plpl` are listed but not stored. `.build.info` names the chosen packages in its `Tags` column: `plPL speech` and `plPL text`, which is why only the Polish speech package is here.

## EN. Encrypted SNOs

**EN1.** `base/EncryptedSNOs.dat`: u32 signature `0x4CBF334D`, u32 count, then 16-byte records: i32 group, i32 SNO id, u64 key name. 8,739 records under 161 key names; 8,738 match CoreTOC.

**EN2. What they are.** The game's storage encrypts single chunks of a file (BLTE mode `E`); the chunk names the 64-bit key it needs, and our reader stops there with the key's name (01). An encrypted SNO is listed in CoreTOC with its name and has files, but its bytes cannot be read without that key. By group: textures 2,540, strings 1,378, store products 1,187, actors 802, items 773, materials 656, appearances 387, cloth 275, and 20 more groups. The names (`*_stor` cosmetics, `S0x_` seasonal content) suggest shop items and content of coming seasons. HYPOTHESIS: content shipped ahead of its release.

**EN3. Where the keys would be.** Not in the game folder: `.build.info` has a `KeyRing` column, empty on this install; no table we read holds key values, only key names (EN1, and the `-0x<key>` in file names). The per-key files (`EncryptedNameDict-0x<key>.dat`, `stringlist-text-<locale>-0x<key>.dat`, `texture-base-global-0x<key>.dat`, `wwisesoundbank-speech-global-0x<key>.dat`) are themselves encrypted with the key in their name. HYPOTHESIS: the client receives a key from the game's service when the content is released, or a later patch ships the content in plain form. This project reads the game from disk only and decrypts nothing, so these SNOs stay unread until a patch makes them plain; the survey only counts them.

## RS. `base/CoreTOCReplacedSnosMapping.dat`

**RS1.** u32 signature `0xABBA0003`, u32 count (1,847), then 24-byte records: i32 group, i32 SNO id, u64 value, i32 −1, i32 0 (all 1,847 records have −1 and 0). None of the ids is in CoreTOC. By group: strings 491, sound banks 254, conversations 242, effect groups 186, actors 143, items 107, quests 91. HYPOTHESIS: ids removed from the build, with the u64 identifying what replaced them; not identified.

## BT. Balance types

**BT1.** A `DT_GBID` field's `group` in the type table is the balance type of the row it points at (06, G3). `swsurvey <game> balancetypes <defs>` reads every GameBalance SNO (group 20) with the engine's balance reader and groups the tables by `eGameBalanceType`. 94 types have tables in the client.

| Type | Row type | Tables | Rows | Tables, e.g. |
|---:|---|---:|---:|---|
| 1 | ExperienceLevel | 1 | 101 | `ExperienceTable` |
| 2 | LevelScalingDefinition | 1 | 200 | `LevelScaling` |
| 4 | LabelGBID | 1 | 944 | `LabelsGlobal` |
| 7 | RareMonsterNamesEntry | 1 | 1,312 | `MonsterNames` |
| 9 | HelpCode | 1 | 690 | `HelpCodes` |
| 13 | ItemSalvageLevel | 1 | 1 | `ItemSalvageLevels` |
| 17 | PowerFormulaTableEntry | 1 | 40 | `PowerFormulaTables` |
| 18 | AffixFamilyTableEntry | 1 | 208 | `AffixFamilyList` |
| 20 | SpawnLocType | 1 | 1,179 | `SpawnLocTypes` |
| 21 | AIPropType | 1 | 571 | `AIPropTypes` |
| 22 | AttributeFormulaEntry | 1 | 1,050 | `AttributeFormulas` |
| 23 | PetType | 1 | 92 | `PetTypes` |
| 24 | ActorGroupData | 26 | 8,411 | `ActorGroupGlobals`, `ActorGroupQuestTest`, `ActorGroupFracSouth` |
| 27 | QuestTagsEntry | 1 | 172 | `QuestTags` |
| 28 | HiddenCacheEntry | 1 | 220 | `HiddenCaches` |
| 30 | DungeonAffixFamilyEntry | 1 | 22 | `DungeonAffixFamilies` |
| 31 | DungeonStatesEntry | 1 | 622 | `DungeonStates` |
| 33 | DemonSummoningQuestBucket | 1 | 0 | `DemonSummoningQuestBuckets` |
| 34 | DynamicMovementData | 1 | 163 | `DynamicMovementData` |
| 35 | EssencePowerTierEntry | 1 | 7 | `EssencePowerTiers` |
| 37 | KeyedDungeonTierEntry | 14 | 400 | `KeyedDungeonTiers`, `KeyedDungeonTiers_VampiricRifts`, `KeyedDungeonTiers_EGD_MSWK_Masterwork` |
| 38 | VoiceActorEntry | 1 | 204 | `VoiceActors` |
| 39 | ExperienceLevelAlt | 1 | 1,001 | `ParagonExperienceTable` |
| 41 | GroupRegionEntry | 1 | 162 | `GroupsRegions` |
| 43 | SkillTreeReward | 2 | 2,522 | `SkillTreeRewards`, `Warplans_SkillTreeRewards` |
| 45 | DesignerVariable | 70 | 1,572 | `basic_test_variables`, `QST_Template_DesignerVariables`, `QA_Test_Variables` |
| 47 | WeaponExpertiseRanks | 1 | 1 | `WeaponExpertiseRanks` |
| 48 | DungeonSpawningPoolEntry | 1 | 248 | `DungeonSpawningPools` |
| 49 | ParagonGlyphExperience | 1 | 201 | `ParagonGlyphExperienceTable` |
| 50 | SchedulerGlobalUniqueCategory | 1 | 328 | `SchedulerGlobalUniqueCategories` |
| 51 | PrefabScopedActorGroupData | 1 | 549 | `PrefabScopedActorGroups_LocalEvents` |
| 52 | NpcLookTagEntry | 1 | 97 | `NPCLookTags` |
| 53 | AnimSetOrderTagEntry | 1 | 19 | `AnimSetOrderTags` |
| 54 | BuffExclusiveType | 1 | 15 | `BuffExclusiveType` |
| 55 | LevelAreaTagsEntry | 1 | 114 | `LevelAreaTags` |
| 56 | SkillTag | 1 | 645 | `SkillTags` |
| 57 | SurveyTypeEntry | 1 | 11 | `SurveyTypes` |
| 58 | CraftingMatCategory | 1 | 14 | `CraftingMatCategories` |
| 59 | Currencies | 1 | 84 | `Currencies` |
| 60 | SubzoneModifierTagsEntry | 1 | 10 | `SubzoneModifierTags` |
| 62 | ScriptedAchievementEvent | 1 | 193 | `ScriptedAchievementEvents` |
| 64 | FavorLevel | 1 | 100 | `FavorTable` |
| 65 | PowerLimitedActorType | 1 | 54 | `PowerLimitedActorTypes` |
| 66 | MonsterTags | 1 | 266 | `MonsterTags` |
| 67 | Blessings | 1 | 49 | `Blessings` |
| 70 | FavorSeason | 1 | 9 | `FavorSeason` |
| 71 | MercenaryLevelScalingDefinition | 1 | 11 | `MercenaryLevelScaling` |
| 73 | MonsterLevelCurve | 1 | 6 | `MonsterLevelCurves` |
| 74 | DesignerWorldFeatureFlags | 1 | 6 | `DesignerWorldFeatureFlags` |
| 75 | BountyDefinitionEntry | 1 | 63 | `BountyDefinitions` |
| 77 | ActorAppearanceAddOnTypes | 1 | 11 | `ActorAppearanceAddOnTypes` |
| 78 | KeyedDungeonTypes | 1 | 28 | `KeyedDungeonTypes` |
| 79 | ChallengerRiftDivision | 1 | 5 | `ChallengerRiftDivision` |
| 80 | ItemLabelGroups | 1 | 6 | `TemperedItemLabelGroups` |
| 82 | DesignerVariableProgressBar | 1 | 62 | `DesignerVariableProgressBars` |
| 83 | UIEventTrackerData | 1 | 11 | `UIEventTrackerData` |
| 84 | DataAttribute | 1 | 336 | `DataAttributes` |
| 85 | GameGuideCategory | 1 | 44 | `GameGuideCategory_Tutorials` |
| 86 | AmbushTypeEntry | 1 | 5 | `AmbushTypes` |
| 87 | PartyFinderTagsEntry | 1 | 94 | `PartyFinderTags` |
| 88 | DifficultyTierEntry | 1 | 150 | `DifficultyTiers` |
| 89 | TemperRecipeFamily | 1 | 193 | `TemperRecipeFamily` |
| 90 | DungeonArchetypeData | 1 | 40 | `DungeonArchetypes` |
| 93 | SubzoneUIOverridesData | 1 | 2 | `SubzoneUIOverrides` |
| 94 | DungeonTuningEffect | 1 | 38 | `DungeonTuningEffect` |
| 95 | CollectiblePowerCategory | 5 | 16 | `S7_CollectiblePowerCategories`, `S3_CollectiblePowerCategories`, `S8_CollectiblePowerCategories` |
| 96 | ActorResurrection | 1 | 1 | `ActorResurrection` |
| 97 | SNOPreloadListData | 1 | 2 | `SNOPreloadList` |
| 98 | ZoneEvent | 1 | 7 | `ZoneEvents` |
| 100 | RecipeModifiedLoot | 1 | 1 | `RecipeModifiedLoot` |
| 101 | PlayerChoice | 1 | 10 | `PlayerChoiceUI` |
| 102 | APSQuests | 1 | 19 | `APS_Quests` |
| 103 | APSRewards | 1 | 12 | `APS_Rewards` |
| 104 | ItemTags | 1 | 15 | `TalismanItemTag` |
| 106 | APSGridLayouts | 1 | 28 | `APS_Grid_Layouts` |
| 107 | UIDesignerNotificationTemplate | 1 | 6 | `UIDesignerNotificationTemplate` |
| 108 | BuffPreset | 1 | 8 | `BuffPresets` |
| 109 | DesignerTelemetryMessageTypes | 1 | 1 | `DesignerTelemetryMessageTypes` |
| 110 | DesignerTelemetryMessageParams | 1 | 1 | `DesignerTelemetryMessageParams` |
| 111 | MonsterAffixCategory | 1 | 4 | `MonsterAffixCategories` |
| 112 | TooltipTags | 1 | 2 | `TooltipTags` |
| 113 | SeasonLeaderboardActivity | 1 | 1 | `SeasonLeaderboardActivity` |
| 114 | UIDesignerNotificationDataInitializerType | 1 | 0 | `UIDesignerNotificationDataInitializerType` |
| 115 | SeasonalRanks | 1 | 9 | `SeasonalRanks` |
| 116 | SeasonalLaurels | 1 | 4 | `SeasonalLaurels` |
| 117 | ConditionEvaluationDisplayData | 1 | 11 | `ConditionEvaluationDisplayData` |
| 118 | MountParams | 1 | 2 | `MountParameterFlags` |
| 119 | HaloDefinition | 1 | 26 | `HaloDefinition` |
| 120 | PrestigeTitleDefinition | 1 | 25 | `PrestigeTitles` |
| 121 | SimpleScalarFormulaEntry | 1 | 10 | `SimpleScalarFormulas` |
| 122 | ItemFamily | 1 | 12 | `ItemFamilies` |
| 123 | UIDesignerNotificationReference | 1 | 8 | `UIDesignerNotificationReference` |
| 124 | StringFormulaEntry | 1 | 1 | `StringFormulas` |
| 125 | AffixTagEntry | 1 | 4 | `AffixTags` |

**BT2.** 3 balance types are named by `DT_GBID` fields but have no table in the client: 42, 81, 92. HYPOTHESIS: server-side tables, like the groups of DT5.
