# 11. File survey: the player's progress (tutorials, achievements, lore, titles, reputation)

Measured by reading every record of the groups named. A meaning given for a number is a HYPOTHESIS unless the text says how it was checked; OURS marks a rule of this program where the files say nothing.

## PR1. Tutorials (group 63, `TutorialDefinition`, 209 records)

Texts: the string list `Tutorial_<name>`: `title`; `simple_instruction` for a tip, `<dwID>_instruction` for a slide; each may have a form ending in `_controller`, and the tip one in `_gameguide` or `_controller_gameguide`.

| Field | Set in | What |
|---|---:|---|
| `eType` | 88 | 0 a tip that goes by itself (121), 1 a window with slides (88). Checked: all with slides are 1 |
| `arSlides[]` | | `dwID` (its text), `hImage` (atlas frame), `snoMovie` (null in every slide) |
| `flTimeBeforeFading` | 209 | seconds a tip stays: 10, a few 8 to 15 |
| `dwNextID` | | the editor's next free slide number: never at or below the greatest `dwID` of its record. It is not a next tutorial |
| `hGameGuideCategory` | 89 | the page of the game guide |
| `dwFlags` | | bit 2: every record with a page has it, and 13 without one (HYPOTHESIS: may be in the guide). Bit 1 (143): HYPOTHESIS, seen once for the account; without it once by each hero |
| `eVisibilityCondition` | 1 | 0 on `SkillAssignment`: HYPOTHESIS, only with mouse and keyboard |
| `eAlignHorizontal`, `eAlignVertical`, `vecOffset` | 12 | HYPOTHESIS: −1 the dialog's own place, 0 the middle, 1 left or top, 2 right or bottom, the offset inwards. 3 and 4 (three records) are not known: the dialog's own place |
| `szAnchorControl` | 3 | the control of another window it stands by |
| `hIconOverride`, `hIconFrameOverride`, `snoBannerTiledStyleOverride` | 0 | never set: read, not used |

**The windows.** A tip is `tutorial_template` of the dialog `Tutorial` (4049), at its `floating_tutorial_anchor`; a window is `ComplexTutorial` (754229).

**A tip's looks.** The red band is the game's own picture (`Header_BG`, `Banner_ListTitleRed_Full_Gradient`). The title's `nBottom` 47 does not move it: its window takes its height from it (HYPOTHESIS, `ui_dialog.gd _encloses`). Keys are shown by the list `KeyNames` (`{icon:lmb, 2.0}`), in words where the files read have no such picture. The dialogs `Tutorial` and `Nameplate` both stand at the top's middle and say nothing of each other; a tip goes under the target's bar (OURS, `tutorials.below_target`). A save without the list of tutorials seen: those its hero's level is past count as seen (OURS, `tutorials.passed`).

**When.** The files name a tutorial for a moment in three places only: `Currencies.snoTutorialOnPickup` (4 rows, with `snoConditionToBeActive`), `VendorDefinition.snoTutorial` (the gambler), `QuestDefinition.snoOnCompleteTutorial` (with `snoDisplayOnCompleteTutorialCondition`). Every other moment is in the game's program. OURS: the rules `tutorials.on_<event>`, each a list of record names, by the events of `viewer/player_events.gd`. A slide or tip that names a key this game lacks (the map, the mount) is left out. Tutorials of seasons and limited events have no moment here and are not shown.

**The game guide** is the dialog `GameGuide` (1800352). Its chapters come from `GlobalGameGuideData.arGameGuideCategories` (globals `gameguide`): a chapter, its parts, their tutorials (86 in all). The names are `<szName>_Name` of the string list `GameGuide_Category`, by the rows of the table `GameGuideCategory_Tutorials`. OURS: it opens with the key of the rule `panel.key_game_guide` (H).

**Saved:** `tutorials` (the hero's: record → times seen) and `tutorials_seen` (the account's).

**Check:** `viewer/checks/check_tutorials.gd`, `viewer/checks/check_progress.tscn`.

## PR2. Achievements (group 99) and challenges (group 114)

`viewer/achievements.gd` counts, `viewer/ui_achievements.gd` is the window (key `panel.key_achievements`, Y), `viewer/ui_notice.gd` the
notice, `viewer/player_rewards.gd` what was given. Fed by `player_events.gd` through `player_progress.gd`. Check:
`viewer/checks/check_achievements.gd`.

**The tree.** ChallengeDefinition "Global" (910070): `arCategories` in two levels, names in the list `Challenge_Global`
(`Challenge_Category_<dwID>`), 981 achievements; 579 more stand in no list and are asked for by event 200. The other 27 records of the group
are the seasons' journeys and passes: not used.

**A criterion.** `tAdvanceEvent` adds to its count until `uNecessaryQuantity`; `tStartEvent` opens an attempt of `uTimerDuration` seconds (0:
until `tFailEvent` or the next start). `uOperand` is compared when `bUsesOperand` is 1. `arModifier`: all of `eOperandType` 0 and one of
`eOperandType` 1 must hold. `uMinRequiredCriteria` criteria are enough, 0 means all.

**HYPOTHESIS, from comparing records with their texts** (the files give no names to these numbers): the events and conditions listed in
`achievements.gd`; achievement flags 2 (one count for all criteria), 4 (hidden), 16 (of hidden ones: no word to the player); criterion flags
8 (not shown), 1 and 2 (filled in one attempt); platform bit 1 = here; category flag 4 = only what was earned is listed; `uPointsValue` 1 to 3
are the pips on the picture; a scripted event `Hidden_Achiev_<quest>` is that quest's end.

**OURS:** the count and the rewards are kept in the account's save (the game's server does it); rewards are given at once, not claimed; a
dungeon is done when its boss falls (`achievements.boss_ends_dungeon`); a full set is eight places and a weapon; when an achievement is near.

**What cannot be earned here.** A condition the game cannot answer does not hold, so nothing is counted by guess. Of 573 listed about half
can be earned. The largest groups that cannot: fishing (event 21, 117 achievements), scripted events of the server (3002), effects on the hero
(condition 107), keyed dungeons and their tiers (338, 314), legion and world events (708, 703), PvP (105), a whole region explored (418).

**Fields not used.** `snoSupersedes`, `tAchievementTier`, `tBattlePassTrack`, `uLevel`, `uMinLevel`, `uMaxLevel`, `hSplashImage`: empty in all 981.
`uFlags` 8, 32, 64 and category flag 2: meaning unknown (64 stands on the hardcore ones, which condition 315 already asks). The awards of PlayStation, Xbox, Steam and Ubisoft: ids of
those shops. `gbidSeasonalRank`, `gbidSeasonalLaurel`, `tDisplayOnly` of a reward: empty in all; its `uFlags` (1, 2, 6 on 24 of 1094): meaning unknown. `eRuneRarity`, `eHealType`, `gbidChallengerRiftDivision`,
`gbidDesignerVariable` of an event: their events are not told here. `dwNextID`: the editor's counter.

## PR3. Lore (59), emotes (118), titles (120), emblems (121)

`viewer/collections.gd` keeps them (the hero's save, `collections`), `viewer/ui_profile.gd` is the window (key `panel.key_profile`, O),
`viewer/ui_social_wheel.gd` the action wheel (key `panel.key_social_wheel`, E). Check: `viewer/checks/check_collections.tscn`.

**Lore.** A record's `snoConversation` is its text and voice; its name is in the string list `Lore` under the record's name. With
`tRequirementsToBeActive.arSeasons` it belongs to those seasons only: 351 of 423 have a name, a conversation and no season. It is found when
the hero uses a thing whose `SignGizmoData.snoLore` names it (107 of the 5,838 actors looked through), or when its conversation has been
heard. OURS: the book is then read aloud (`collections.read_aloud`). `hLoreIcon` is shown beside the unfolded text.

**Emotes.** `snoPower` is the gesture: its clip is found as a skill's is (`combat.gd hero_skill`) and played once, standing; a step or a blow
ends it. `hImageNormal`, `hImageHover` are the wheel's pictures. `GlobalEmotes.arInitialEmotes` (13) are everyone's; the others are the shop's
(`StoreProductDefinition.snoEmote`), and come here only by an achievement's product. The wheel's first places are
`GlobalUIData.tSocialWheelSlotDefault_<wheel>_<place>` with `actionType` 2; the other places are quick actions with other players, pings and
the like: shown empty. The right button on a place opens the profile's list to choose another one (OURS; the game's window is
`SocialWheel_Customization`, 487986).

**Titles.** Two halves, worn together. HYPOTHESIS: a record named `suffix_` is the second half, every other the first. They come from
achievements. **Emblems.** `GlobalEmblems.arInitialEmblems` (3) are everyone's; `hLargeIcon` is on the profile's card, which is
`Template_Overview_Header` of `PlayerProfile_Overview` (1701991). OURS: the window round it is the game guide's.

`collections.all` lists everything in the files, for looking.

**Fields not used.** `hSmallIcon` (for lists of other players), `bIsSeasonal` and
`bIsPrestigeTitle` (read, change nothing: titles come by achievements only), quick actions and world markers of the wheel.

**The wheel's layout.** The dialog has the three wheels itself (`Wheel_1` to `Wheel_3` of `WheelSet_PageRoot`), with their eight places: one is shown,
the names of its neighbours stand beside it. `Wheel_Inputs` is a point, the places tell their distance from it. An emote's picture stands where
the button has its own (`nButtonIconWidth`, `nButtonIconHeight`).

**A window's key.** The worker is at the world's reading nearly all the time, so a key is kept until it is free, and the window is made there
too (`player_progress.gd` `_ask_for`). The same key again, or another window, calls it off. `viewer/checks/check_windows.tscn` presses each key
while the worker reads and measures what was laid out: inside the frame, none over another.

**What the code fills in those windows.** The right side's heading (`Content_Header_BG`, a text that is on and has no words) is the chosen chapter's or page's
name; the profile's title is its own list's `PlayerProfile`. On the profile's card the class has the sign its tab has in the ladders' dialog
(ChallengeRiftLeaderboards). An emote's three pictures (`hImageNormal`, `hImageHover`, `hImageDisabled`) replace the button's own in every state. The name beside
the wheel is that of the next wheel: the record puts it 500 from the middle. HYPOTHESIS: a few offsets there (`nRight` 200, `nBottom`) are the editor's leftovers.

## PR4. Renown, tracked rewards (126), reputations (105)

**Renown.** `viewer/renown.gd` counts, `viewer/ui_renown.gd` is the window (template `RegionProgressRewards_Overlay` of the dialog `Map`, 4015;
key `panel.key_renown`, R). All of it stands in the globals `zone_progress` (1004219): seven regions, each with its strongholds, dungeons,
altars, side quests, waypoints and areas; `arPointsPerRewardThreshold` (200, 500, 850, 1250, 1700) and the five rewards of each. Check:
`viewer/checks/check_renown.tscn`.

| Deed | Known by |
|---|---|
| stronghold, side quest | the end of the quest of the list |
| dungeon | the end of its quest (`arWorldToDPOQuestList`); OURS: or its boss's fall |
| altar | `global_markers`: the marker of its actor, world and place has `gbidHiddenCache` (220 altars, all placed) |
| waypoint | the level area it is named by |
| area | the level area the hero stands in: its `snoFogOfWar` |

**HYPOTHESIS:** `arPointsPerDataType` (40, 30, 10, 5, 100, 20) is read as dungeon, side quest, altar, area, stronghold, waypoint: the files do
not name the order. An altar gives renown alone: the reward it names in `HiddenCaches` has `eType` −1, none, in all 160 records, though their
names speak of strength or obols. A reward's gold is `tFirstReward` and `tSecondReward` together.

**Tracked rewards.** `eType` is named by `arTrackedRewardStringLabels`: 1 skill points, 3 potion charges, 4 paragon points, 6 the most obols one
may hold; `flAmount` how many. The region's skill and paragon points are added in `skills.gd` and `paragon.gd` (`more_points`). A quest's
`tFirstTimeReward.snoTrackedReward` is kept too, and `PlayerTrackedRewardSubcondition` asks for it (`vendors.gd`).

**Reputations.** The quest ledger keeps them already. None can grow here: of 44 records eight have a list of what adds to them; seven of them ask
for a season, the eighth adds 0. The others are the mercenaries', the war plans', the druid's spirits' and past seasons', raised by the server.
So their windows (1582768, 1641917) and rewards are not built.

**Fields not used.** `nGoldTier`, `nXPTier`, `dwStaticFavorAmount`, `nFavorTierOverride` (no table of these tiers was found), the altars' map
icons and tooltips (`hDefaultHiddenCacheIcon` and the like: the map does not show altars yet), `szCurrentTargetBranch`. The limit of obols: this
game has none, so the +80 is kept and changes nothing. Of the 924 tracked rewards: aspects of dungeons and others (`snoAspect`, 610: every
aspect is on offer at the occultist's, OURS), the seasons' (`eSource` 4), the mercenaries' (6, 7).
