# 17. The globals (group 21) in the play

What each `Global…Data` is, is in `11_globals.md`. Here: which of its fields the play goes by, and which not and why. The single numbers of `GlobalData` come through `viewer/globals.gd` (`num`, `list`); the record is read once, by `stats.gd`. Check: `viewer/checks/check_globals.tscn`.

## G1. Filled fields by type

"Filled": not 0, empty or -1. "Unnamed": its name stands nowhere in our code. Counted on 2027-01-01, before the fields of G2 were put to use.

| Type | Filled | Unnamed | What it is to one who plays alone |
|---|---:|---:|---|
| `GlobalData` | 502 | 419 | the rules of the play: G2, G3 |
| `GlobalUIData` | 305 | 298 | the windows and the map: G4 |
| `GlobalAVData` | 191 | 185 | light, weather, steps, sound: looked through, nothing new taken (G6) |
| `GlobalStore` | 43 | 41 | the shop for money: out of scope |
| `GlobalPortalData` | 22 | 22 | loading screens and ways through portals: G5 |
| `GlobalCustomizationData` | 17 | 17 | choices of the hero's making; the screen lists the groups' records themselves |
| `GlobalQuestData` | 17 | 17 | the campaign: G5 |
| `GlobalClanData` | 14 | 13 | clans: out of scope |
| `GlobalPreview` | 12 | 11 | the shop's and the wardrobe's previews |
| `GlobalNightmareDungeonData` | 11 | 8 | what is set out in them is the server's: G6 |
| `GlobalTalismanData` | 11 | 11 | moving between the charms' places by pad, pictures, unnamed numbers |
| `GlobalActivityPointerSystemData` | 11 | 11 | war plans: what their tree costs and opens |
| `GlobalZoneProgressData` | 10 | 5 | pictures of a hidden cache, two labels |
| `GlobalServiceNPCData` | 8 | 2 | the war plans' conversations |
| `GlobalChallengerRift` | 6 | 6 | leaderboards: out of scope |
| `GlobalMercenaryData`, `GlobalGameGuideData`, `GlobalRoadData`, `GlobalGenericSkillTreeData`, `GlobalDeathPowerRemapData`, `GlobalAttributeData` | 5, 3, 2, 2, 2, 2 | 1, 1, 2, 2, 2, 2 | G6 |
| `GlobalItemMigrationData`, `GlobalLootFocusData` | 5, 4 | 5, 4 | old saves' things made into new ones; all zeros |
| `GlobalBountyData` | 3 | 3 | whispers: G6 |
| `GlobalPartyFinderData` | 3 | 3 | looking for others: out of scope |
| `GlobalNPCCustomizationData` | 3 | 3 | the colours an editor offers for people; each person's record has its own |
| `GlobalDataStoreData`, `GlobalIntensityLevels`, `GlobalWorldMarkerPingData`, `GlobalTownPortalCosmetics`, `GlobalBehaviorsEventsData` | 1 each | 1 each | the server's stores, an editor's presets, signs to others, looks of a portal we do not open, one event |
| `GlobalWaypointData`, `GlobalHealthPotionData`, `GlobalAffixData`, `GlobalEmotes`, `GlobalEmblems`, `GlobalFlippyData` | all | 0 | read |

## G2. Numbers that took the place of ours

| Field | Value | What it does | Before |
|---|---|---|---|
| `arCurrencyCaps` | by the currency's number: gold 999,999,999,999, [2] 750,000, [3] 25,000, [25] 5,000, others 999,999 | the most he can hold (`inventory.gd currency_cap`). HYPOTHESIS: 0 is no limit. What an older save has above it stays | no limit |
| `flLegendaryAffixTwoHandBonus`, `flLegendaryAffixAmuletBonus` | 1, 0.5 | an aspect's rolled numbers count twice on a two-handed weapon, half more on an amulet (`items.gd _aspect_times`). A legendary power's alone (`eMagicType` 1). HYPOTHESIS: `arStaticValues` do not grow. A thing saved before keeps its numbers | as on any thing |
| `flFortifiedHealthDrainPerSecondMin`, `…Max` | 0.01, 0.1 | the share of his whole life Fortify gives back a second. HYPOTHESIS: from the least with little held to the most with his whole life held | `fight.fortify_heals` 0.05 |
| `flGizmoMinOperationRadius` | 1 m | from how near at least a device is used, past its body's edge (`flOperationRadius` counts where it is larger); also an actor with no distance of its own | `devices.reach` 1.2, `GIZMO_REACH` 1.2 |
| `flNPCInteractHeight`, `flGizmoMaxHeightOperationDistance` | 5, 4 m | how much higher or lower a person, a thing may stand | 2.5 |
| `flPlayerPowerCacheTimeoutNormal`, `…Interrupt`, `…SamePower`, `…CrowdControlled` | 1, 1, 1, 0.2 s | a skill asked for in a blow, or while he is held, is kept so long and done once he is free (`hero.gd _keep_press`). The last one asked for counts | refused |
| `flPlayerErrorCooldownTime` | 10 s | between two refusals he says aloud (HYPOTHESIS: that it is of these) | `sound.refusal_pause` 3 |
| `GlobalPortalData.tInitialLoadingInfo.flLoopMinDuration` | 3 s | how long at least the loading screen stands | `loading.min_ms`, the same number |
| `GlobalUIData.flChatMessageTimeUntilFade`, `flChatMessageFadeDuration` | 20, 2 s | the talk's log goes (HYPOTHESIS: the log is the chat's) | `talks.log_stays`, `talks.log_fades`, the same numbers |
| `GlobalUIData.arLevelUpNotificationData` | 13 rows | what a level opens is told as a notice: `{nLevel, snoCondition, hDisplayedString}`, the words in the string list `LevelUpNotification` (1245495). The frame is our notices'; no dialog of that name exists | nothing was told |

## G3. GlobalData: what is not used

| Fields | Why |
|---|---|
| fight: mounts, camps, events, missiles' help, foes' critical blows, procs | `10_actors.md`, "Numbers of the fight in GlobalData" |
| `flMaxPlayerInteractDistance` 8, `flPlayerInteractAngle` 2.09 | picking what to use by pad; ours asks `controls.gd close_range` |
| `flNPCInteractDistance` 2 | every person's own record has its distance |
| `nFloatingDamageTextFontSize` 25, `nFloatingBuffTextFontSize` 20, `flFloatingBuffTextScale` 1, `flFloatingDamageTextWorldBossBonusScale` 0 | sizes of words over a fighter: which words are "damage text" and which "buff text" is not told (the others: "The numbers over those struck") |
| `snoStartingSubzones`, `snoStartingSubzoneCampaignSkip`, `snoFallbackTownSubzone`, `arFallbackTownPortalLevelAreas` | where the two expansions begin, where one who skips the campaign stands (Temis), where a portal to no town leads (Kyovashad): the play begins with the base campaign alone and has no town portal |
| `arStartLocationNames` (2883) | names for the numbers other records give; those are looked up in the worlds' markers |
| `snoMinionEffectGroup` | which rank is a minion is not told |
| `flSacredAffixScalar…` 1.25, `flAncestralAffixScalar…` 1.5 | no record asks for them by name; the lines' formulas give a thing's numbers by its power |
| `arGlyphChanceUpgradeEntries` | chances by how far the dungeon is above the glyph; glyphs grow by a rule of ours with no such dungeon |
| `nTransmogSnapshotCosts` | places for kept looks: not in our wardrobe |
| `arShaderMapOverrides` (79), `tScalarFormulas` (59) | keyed by hashes of names whose list was not found |
| `flRestXPBonusPercent`, `flItemEffectivenessPercent`, `flGoldLossPercent` | rested experience, worn-out things, gold lost: no text or record tells when they count |
| `…PerPlayerScaling`, `flLocalCoop…`, `flParty…`, `flVoteKick…`, `nCorpseResurrection…`, `flPvP…`, `nWorldEvent…`, `nZoneEvent…` | several players, or hours kept by the server |
| `arKillStreaksData` | a season's |
| `unk_…` (about 230) | no name; one value alone tells nothing |

**The numbers over those struck** (`viewer/fight_numbers.gd`, a part of the hud). `combat.gd` tells what each blow of the hero, of his summoned ones and of what he laid took (`dealt`).

| Field | Use |
|---|---|
| `nFloatingDamageNumberFontSize` 40, `flFloatingDamageTextScaleMin`, `…Average`, `…Max` (all 0.5) | a number's size: 20 of the screen's 1200. HYPOTHESIS: the scale goes by the blow's part of the foe's whole life, set against `flFloatingDamageAmountMin`, `…Average`, `…Max` (0.01, 0.4, 1.5). As the three scales are equal, it changes nothing now |
| `flFloatingDamageTextBossBonusScale` 0 | added to the scale of a boss |
| `flFloatingDamageTextEliteOffset` 0.25 | HYPOTHESIS: metres a champion's or an elite's number stands higher |
| `nFloatingTextFontSize` 20, `flFloatingTextScale` 1, `flFloatingNonDamageTextScale` 1 | a word's size. HYPOTHESIS: multiplied |

The words are those of the string list `Callouts` (4107): a state laid, a dodge, a block, a blow a shield takes whole or that does nothing. The kinds follow the game's options (`CombatText_*`). The dialog `Game_FloatingText` (314790) is an empty root with a hook for the program, so no record tells the colour of a kind, its time or its way: those are OURS (`fight_numbers.*`), the colours picked from the record's named ones. A blow of a mercenary or a follower shows none. Not shown: a boss's stagger (`StaggerUp`), `Fortified`, bonus experience, the pictures of the damage kinds (`DamageTypeIcon_*`: nothing tells when). Check: `checks/check_fight_numbers.gd`.

## G4. GlobalUIData

What the windows take and do not is in `11_ui.md`, "GlobalUIData and the windows". The map of the world is in `11_worlds.md`, WD7. The largest part left: `…Minimap…` (its shading).

## G5. Quests and portals

`GlobalQuestData`: `snoStartingQuests` names the first quest of the base campaign, of the first and of the second expansion (449536, 1478527, 1931517); `campaignSkipQuests`, `campaignSkipWaypoints` (29, 6, 6), `campaignSkipFoWs` what one who skips each of the three is given. Used for a hero whose first quest is an expansion's: the veils and the waypoints (`11_worlds.md` WD7). `campaignSkipQuests` is not. `arWorldConnections` (12 pairs of worlds) repeats what their portals say. `tCampaignData` and the codex's connectors belong to the campaign's book, which is not drawn.

`GlobalPortalData`: `arPortalTypes` (24 by a hash) and the default ones name the effect before, during and after the way through, the world it is watched in (`Hellgate` 374403) and the camera there; the still pictures are those the zones name. Not used: our ways through a portal do not leave for a loading world. `arPerClassPlayerLoadingScreens`, `arPerTypeMountLoadingScreens`: the hero and his mount on the loading screen: not drawn. `arLoadingScreenPartySizes`: several players.

## G6. The small ones

- `GlobalNightmareDungeonData.arNightmareDungeonGlobalSpawns`, `arSpawnCountOffsets`: groups of spawns by a place's type; how many and when is not told.
- `GlobalAVData`: read are the steps' materials, the talks' sounds, the rain's box and how things dry. About 130 of the rest are unnamed. Of the named: the microphone (`wdMicrophoneHeight` 2, `wdMicrophoneXYOffset` 100, from what is not told), a camera's spring (`flSpring…`, `flOrbit…`, for shots we play from their own keys), `flSnowDecayRate` (things do not get snowed on here), the scales 1 that change nothing, colours of several players, an editor's measures of light and of vertices.
- `GlobalBountyData` (11 zones, 93 groups, each with a condition and its bounties): the Tree of Whispers' tasks. Which are on is dealt by a rule of ours (`11_conditions.md`, world states); how they are played: `11_quests.md` QD10.
- `GlobalRoadData`: the roads as the map draws them.
- `GlobalDeathPowerRemapData` (40 pairs): a death's power in place of another by what killed; the play shows deaths by the blow itself.
- `GlobalMercenaryData.arBarteringUpgradeConditions` (the upgrades themselves are read from the ranks' rewards, 11_mercenaries.md ME6), `GlobalGenericSkillTreeData`, `GlobalAttributeData.arCopyAttributeParameters`: lists for the client's own book-keeping; what they name is read from the records they point at.

## G7. Out of scope: seasons and the network

`GlobalStore`, `GlobalClanData`, `GlobalPartyFinderData`, `GlobalChallengerRift`, `GlobalDataStoreData`, `GlobalWorldMarkerPingData`; of the others the fields of seasons (`arKillStreaksData`, `arSeasonalRankIcons`, `tInitialLoadingInfoForCurrentSeason`), of several players and of the chat with them.
