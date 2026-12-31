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

**When.** The files name a tutorial for a moment in three places only: `Currencies.snoTutorialOnPickup` (4 rows, with `snoConditionToBeActive`), `VendorDefinition.snoTutorial` (the gambler), `QuestDefinition.snoOnCompleteTutorial` (with `snoDisplayOnCompleteTutorialCondition`). Every other moment is in the game's program. OURS: the rules `tutorials.on_<event>`, each a list of record names, by the events of `viewer/player_events.gd`. A slide or tip that names a key this game lacks (the map, the mount) is left out. Tutorials of seasons and limited events have no moment here and are not shown.

**The game guide** is the dialog `GameGuide` (1800352). Its chapters come from `GlobalGameGuideData.arGameGuideCategories` (globals `gameguide`): a chapter, its parts, their tutorials (86 in all). The names are `<szName>_Name` of the string list `GameGuide_Category`, by the rows of the table `GameGuideCategory_Tutorials`. OURS: it opens with the key of the rule `panel.key_game_guide` (H).

**Saved:** `tutorials` (the hero's: record → times seen) and `tutorials_seen` (the account's).

**Check:** `viewer/checks/check_tutorials.gd`, `viewer/checks/check_progress.tscn`.
