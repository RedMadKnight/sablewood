# 11. File survey, part 3: group 21, the global blobs

Group 21 (`GlobalDefinition`) has 40 SNOs; each holds one typed blob in `ptContent` (a polymorphic array with one element). Together they are the index of many systems: the first 33 GlobalSNO slots name them (`11_helper_tables.md` GS2), slot 0 being `globals`. Measured on build 3.3.1.74542 with `SW_EXTERNAL=1 swsurvey <game> shape 21 <defs>`: all 40 records read (one, `Axe Bad Data`, is empty), external arrays read from the payload where present. Field paths of a typed element are written `ptContent[]<Type>.field`.

**GL1. Blob types.** One type per SNO; `GlobalTownPortalCosmetics` is used twice. "Fields": top-level fields of the type; "Largest arrays": the biggest arrays, with their element counts.

| Type | Fields | Largest arrays |
|---|---:|---|
| `GlobalAVData` | 198 | arFoleyMaterialTags (877), rgbaGradientLightHues (18), arGradientOverrides (18), arTraversalSurfaceOptions (6), arAudioMonsterCategories (6), unk_ed20455 (4) |
| `GlobalActivityPointerSystemData` | 14 | arValidRandomDungeonAffixes (28), unk_998827e (16), unk_c8f9e61 (11) |
| `GlobalAffixData` | 2 | arSortedAffixGroups (43) |
| `GlobalAttributeData` | 3 | arCopyAttributeParameters (23), unk_1ed1923 (1) |
| `GlobalBehaviorsEventsData` | 2 | arEvents (1) |
| `GlobalBountyData` | 4 | arBountyGroups (93), arBountyZones (11) |
| `GlobalChallengerRift` | 7 | arChallengerRiftData (8), arPlatforms (6), arLeaderboardRules (4) |
| `GlobalClanData` | 15 | arIcons (31), arLabels (20), arIconAnchorPoints (18), arColors (15), arEmbroideries (11), arTextilePatterns (10) |
| `GlobalCustomizationData` | 19 | arMarkingShapeChoices (35), arJewelryChoices (32), arHairColorChoices (31), arItemTypeSoundInfo (28), arHairStyleChoices (27), arMakeupChoices (22) |
| `GlobalData` | 527 | arStartLocationNames (2,883), arCurrencyCaps (99), arShaderMapOverrides (79), tScalarFormulas (59), arLookVariants (44), arGlyphChanceUpgradeEntries (18) |
| `GlobalDataStoreData` | 3 | arDataStores (14) |
| `GlobalDeathKitData` | 2 |  |
| `GlobalDeathPowerRemapData` | 3 | arDeathPowerRemaps (40), unk_d93140b (7) |
| `GlobalEmblems` | 2 | arInitialEmblems (3) |
| `GlobalEmotes` | 2 | arInitialEmotes (13) |
| `GlobalFlippyData` | 5 | arFlippyHangTime (5), arFlippyDefaultParticleSystems (5) |
| `GlobalGameGuideData` | 4 | arCategories (10), arGameGuideCategories (9) |
| `GlobalGenericSkillTreeData` | 4 | arClassSpecificSkillKits (8), arGenericSkillTreeAttributeData (2) |
| `GlobalHealthPotionData` | 2 | arHealthPotions (1) |
| `GlobalIntensityLevels` | 2 | arParams (22) |
| `GlobalItemMigrationData` | 8 | arAffixSubstitution (329), arItemSubstitution (30) |
| `GlobalLootFocusData` | 6 | arLootFocusDungeonWorldTierData (16), arFocusTypeRarities (5), arAncestralChanceIncrease (5), arAffixChanceIncrease (5) |
| `GlobalMercenaryData` | 7 | arMercOpportunityStringsForTooltips (9), arBarteringUpgradeConditions (8), arMercenaryClassData (4) |
| `GlobalNPCCustomizationData` | 4 | arDyeList (48), arSkinColorList (7), arHairColorList (6) |
| `GlobalNightmareDungeonData` | 12 | arDungeons (104), unk_4c9380d (9), arSpawnCountOffsets (9), unk_4e59445 (5), arConditionalWorlds (3), unk_4242026 (2) |
| `GlobalPartyFinderData` | 4 | arSearchGroups (12), arSearchPresets (10), arExcludedDungeons (5) |
| `GlobalPortalData` | 26 | arPortalTypes (24), arZoneSpecificStaticLoadingImages (11), arPerClassPlayerLoadingScreens (8), arPerTypeMountLoadingScreens (4), arLoadingScreenPartySizes (3) |
| `GlobalPreview` | 13 | unk_f36937d (23), unk_7799e41 (23), arCameraTransitions (5) |
| `GlobalQuestData` | 28 | arWorldConnections (12), snoStartingQuests (3), campaignSkipWaypoints (3), campaignSkipTutorials (3), campaignSkipQuests (3), campaignSkipFoWs (3) |
| `GlobalRoadData` | 3 | arGlobalRoadSplines (19,142), arGlobalRoadGraphs (1) |
| `GlobalServiceNPCData` | 10 | arVendors (20), arCrafters (12), arActivityPointerSystemConversationSNOs (4) |
| `GlobalStore` | 49 | arCategories (35), arStorePreviewCameraPositioning (19), arStoreDisclaimerData (14), arPriorityStoreProducts (9), arOriginIcons (6), arSpecialProductInfo (5) |
| `GlobalTalismanData` | 13 | arCharmSlotsNavigation (6) |
| `GlobalTownPortalCosmetics` | 2 | arInitialTownPortalCosmetics (1) |
| `GlobalUIData` | 321 | arFontColorsExt (83), arSignMatBackgrounds (23), unk_dc621b6 (19), unk_dbd3ebc (18), unk_6a92c0c (15), unk_1ff54e (14) |
| `GlobalWaypointData` | 2 | arGlobalMarkerActors (3,266) |
| `GlobalWorldMarkerPingData` | 2 | arWorldMarkerPings (10) |
| `GlobalZoneProgressData` | 11 | arWorldToDPOQuestList (147), arTrackedRewardStringLabels (10), arPerZoneData (7), arPointsPerDataType (6), arPointsPerRewardThreshold (5), arRewardStringLabels (2) |

**GL2. What matters for later stages:**

- `GlobalData` (`globals`, slot 0): 527 fields; `arStartLocationNames` (2,883 start location names; HYPOTHESIS: the names that `DT_STARTLOC_NAME` fields point at), currency caps, shader map overrides, scalar formulas, look variants.
- `GlobalRoadData` (`Roads`): 19,142 road splines and one road graph: the open world's road network, for travel and map drawing (S7).
- `GlobalWaypointData` (`global_markers`): 3,266 global marker actors: waypoints and other markers that exist outside their scene.
- `GlobalQuestData` (`quests`): 12 world connections, the starting quests, and the quests, waypoints, tutorials and fog of war that a campaign skip marks as done.
- `GlobalBountyData`, `GlobalNightmareDungeonData`, `GlobalZoneProgressData`: 93 bounty groups in 11 zones, 104 nightmare dungeons, 147 world-to-quest entries of zone progress.
- `GlobalCustomizationData`, `GlobalNPCCustomizationData`: the character creation choices (groups 115, 119, 131–134, 138–140) and the NPC dye, skin and hair lists.
- `GlobalUIData`, `GlobalStore`, `GlobalPortalData`: UI colours, store layout, portal types and loading screens.

**GL3. Reader.** The generic record reader (04) reads all of them; `swsurvey shape 21` gives every path with counts. No dedicated reader yet: the next stage that needs roads, waypoints or start locations reads the fields above directly.
