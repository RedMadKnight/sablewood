# 11. File survey, part 4: group 51, conditions

Group 51 (`ConditionDefinition`) has 7,476 SNOs. Quests, conversations, markers, level areas, items, recipes and UI point at them to decide whether something is active. Measured on build 3.3.1.74542 with `swsurvey <game> shape 51 <defs>` over all 7,476 records (all read) and `swsurvey <game> cond <id> <defs>`.

**CD1. Tree.** `ptRootCondition` is a polymorphic array with exactly one element in every record: the root node. A node is either

- a **logic node**: `AllLogicSubcondition` (all children true), `AnyLogicSubcondition` (any), `AtLeastLogicSubcondition` (at least `nMinimum` children), `NotLogicSubcondition`; the children are in `arConditions`, another polymorphic array; or
- a **test**: any other type, whose other fields are its parameters (`snoQuest`, `eState`, `snoWorldState`, `nValue`, `eComparisonOp`, `gbidDesignerVariable`, …).

Every node has `dwType`, `bNegate` and `nMaxDepth`; many tests also have `eActorToEvaluate`. Children nest at most 4 levels below the root in this build.

**CD2. Fields common to all nodes.**

- `dwType` is the type hash of the node's own type, the same value as the type's `hash` in the type table (104 of 104 types). For the 101 types with a name it is also DJB2 of the name (03 H1); 3 types are known only by hash (`Type_42976773`, `Type_2e2f8b65`, `Type_7c03beb5`). So `dwType` alone identifies the node type.
- `bNegate` 1 inverts the node's result. It is set on logic and test nodes alike.
- `nMaxDepth` is 12 in all nodes but some with 11. HYPOTHESIS: an evaluation depth limit written by the editor.

**CD3. Node types.** 24,739 nodes of 104 types over all records. The most used:

| Count | Type |
|---:|---|
| 8,290 | `QuestSubcondition` |
| 5,253 | `AnyLogicSubcondition` |
| 2,998 | `AllLogicSubcondition` |
| 485 | `PlayerCollectiblePowerLevelSubcondition` |
| 481 | `PlayerVariableIsSetSubcondition` |
| 406 | `WorldStateSubcondition` |
| 374 | `QuestChainSubcondition` |
| 355 | `PrivateGameSubcondition` |
| 330 | `AttributeSubcondition` |
| 306 | `DungeonStateSubcondition` |
| 293 | `QuestCallbackSubcondition` |
| 284 | `SeasonSubcondition` |
| 243 | `PlayerHasEarnedAchievementSubcondition` |
| 235 | `PlayerTalentRankSubcondition` |
| 234 | `PlayerHasFoundHiddenCacheSubcondition` |
| 222 | `GameVariableIsSetSubcondition` |
| 211 | `CurrentWorldSubcondition` |
| 192 | `GameVariableValueSubcondition` |
| 190 | `CurrentLevelAreaSubcondition` |
| 188 | `PublicGameSubcondition` |
| 184 | `WorldTierSubcondition` |
| 181 | `PlayerLevelSubcondition` |
| 161 | `DungeonAffixSubcondition` |
| 154 | `KeyedDungeonTypeSubcondition` |
| 138 | `BuffSubcondition` |
| 131 | `LevelAreaTagSubcondition` |
| 125 | `ItemCountSubcondition` |
| 113 | `PlayerClassSubcondition` |
| 107 | `MonsterFamilySubcondition` |
| 104 | `PostCampaignCompleteSubcondition` |

The other 74 types, with fewer than 104 nodes each: `PlayerVariableValueSubcondition` (99), `ActiveSubzoneModifierSubcondition` (92), `LocalCoopPlayerSubcondition` (87), `PlayerCollectiblePowerIsEquippedSubcondition` (77), `DifficultyTierSubcondition` (76), `PlayerVariableStringSubcondition` (72), `ReputationLevelSubcondition` (71), `CurrentZoneSubcondition` (70), `ItemSourceWorldTierSubcondition` (70), `CommunityModifierSubcondition` (69), `MonsterExtRaritySubcondition` (67), `GameVariableStringSubcondition` (66), `QuestItemCountSubcondition` (51), `KeyedDungeonTierSubcondition` (44), `MonsterSubcondition` (40), `PlayerWorldTierSubcondition` (40), `UpgradedItemLabelSubcondition` (39), `LooteeLevelRangeSubcondition` (36), `KeyedDungeonIsActiveSubcondition` (34), `ItemQualityModifierSubcondition` (33), `PlayerMercenaryClassUnlocked` (30), `PlayerLevelRangeSubcondition` (27), `PlayerSeasonalRankingSubcondition` (27), `AlwaysFalseSubcondition` (25), `DungeonSigilTierSubcondition` (25), `QuestPartyWideSubcondition` (25), `BuffStackCountSubcondition` (24), `PTRSubcondition` (24), `PlayerAPSActivityTypeCompletion` (21), `CampaignCallbackSubcondition` (20), `ItemPowerSubcondition` (20), `PlayerMercenaryClassIsEquipped` (20), `QuestPartyWideCallbackSubcondition` (20), `AtLeastLogicSubcondition` (19), `PlayerHasContentLicenseSubcondition` (18), `PlayerOwnsExpansionSubcondition` (17), `PlayerTrackedRewardSubcondition` (16), `PartyHasTrackedSubzoneSubcondition` (16), `DesignerWorldFeatureFlagSubcondition` (14), `Type_42976773` (12), `PlayerIsInLocalCoopSubcondition` (12), `MonsterRaritySubcondition` (11), `EventCallbackSubcondition` (9), `PlayerHasFollowerSubcondition` (8), `ItemQualitySubcondition` (7), `PlayerIsMaxLevelSubcondition` (7), `PlayerPotionDosesSubcondition` (7), `SeasonalSubcondition` (6), `PlayerHealthSubcondition` (4), `BlizzconSubcondition` (4), `PlayerAPSNodeRarityCompletion` (4), `PlayerCurrentLevelAreaSubcondition` (4), `NotLogicSubcondition` (3), `SalvagedItemLabelSubcondition` (3), `MaxKeyedDungeonCompletedSubcondition` (3), `MonsterTagSubcondition` (2), `PlayerCurrentWorldSubcondition` (2), `SubzoneTypeSubcondition` (2), `Type_2e2f8b65` (2), `PlayerCodexUnlockCountSubcondition` (2), `PlayerFlagSubcondition` (2), `PlayerHasUnlockedMountsSubcondition` (2), `HardcoreSubcondition` (1), `ItemLabelSubcondition` (1), `PVPGameSubcondition` (1), `PartySizeSubcondition` (1), `PlayerClassIsInGameSubcondition` (1), `PlayerHasUnlockedSpiritBondSubcondition` (1), `PlayerPlayingChallengerRift` (1), `SoloSelfFoundSubcondition` (1), `Type_7c03beb5` (1), `ActorGroupSubcondition` (1), `NonPremiumGameSubcondition` (1), `PlayerOwnsAMountSubcondition` (1).

Root nodes: `AnyLogic` 4,813, `AllLogic` 2,602, `AtLeastLogic` 10, `NotLogic` 1, and 50 tests used alone (`PlayerClass` 29, `Quest` 6, and 10 other types).

**CD4. Examples** (`swsurvey cond`):

```
1308890 51:Bounty_Assassinate_Tier1_Scos_MaggotMelee
  AllLogic
    WorldState eComparisonOp=0 snoWorldState=1308887:Bounty_Assassinate_Tier1_Scos_MaggotMelee nValue=1
    NOT Season eComparisonOp=0 snoSeason=2059810:Season 7
1051569 51:Gulyas_Base_Phasing
  AllLogic
    NOT Quest snoQuest=1004266:QST_Hawe_Coast_PoisonedHearts eState=2 eStepComparison=0 nStepUID=34
    (three more NOT Quest nodes on the same quest, steps 13, 47, 80)
```

`QuestSubcondition` (a third of all nodes) tests a quest's state (`eState`, values 1–3 seen) and, with `nStepUID`, one of its phases (the `dwUID` of a `QuestPhase` in group 31; −1 for the quest as a whole). This ties conditions to the quest phase graph. HYPOTHESIS: `eState` 1 may be begun, 2 in progress, 3 completed; the counts behind it are in `10_actors.md` (phasing conditions). About 200 conditions ask for "1, or 2 in step X", which only makes sense when 1 ends as the quest begins.

**State 1 beside "not 3".** Nine conditions ask in one `AllLogic` for state 1 and for "not 3" of the same quest, both for the quest as a whole. Eight of them are the conditions of the layers of `QST_Skov_Athulua_01` to `08`, which hold the very people those quests talk to, so read to the letter the layers would go as the quest begins. HYPOTHESIS: such a pair holds until the quest is done (state 1 or 2); where "not 2" stands beside them, only before it begins.

**CD5. What a re-implementation needs.** The logic nodes are complete as read. Each test reads game state: quest progress, world states (group 86), player and game variables (balance type 45 `DesignerVariable`), seasons, classes, levels, buffs, items, dungeons. Many of these states are kept by the game's servers, so a re-implementation decides itself which tests it can answer; the tree shape and parameters are all in the client files.

**CD6. Reader.** The generic record reader (04) reads the tree; `swsurvey cond <id> <defs>` prints it indented, with SNO names, without `dwType`, `nMaxDepth` and padding.

**Variables (`GameVariableIsSetSubcondition`, `PlayerVariableIsSetSubcondition`).** The game's server sets them; no record read so far says when. OURS: none is set, so a condition that asks for one does not hold and one that asks for it not to be set (`bNegate` 1) does. Asgail stands in Braestaig by 772302: quest 521681 not done, a variable not set, a private game. A condition taken as held whatever it asks (`docs/11_quests.md`) counts so too where it is one part of a marker's and its layer's together.

**The season (`SeasonSubcondition`).** `snoSeason` names a record of group 137 (`SeasonDefinition`: `Eternal` 1342418, then one for each season); `eComparisonOp` is 0 in all 283 uses, 81 of them negated. Which season is on is the server's. OURS: the rule `vendors.season` names it by its record, `Eternal`, for the craftsmen's recipes and for what stands in the world alike.

**A private and a public game (`PrivateGameSubcondition`, `PublicGameSubcondition`).** 511 conditions ask for one of them, most often 520300 `Campaign_Private` and 516117 `Campaign_Public`; 76 subzones list layers under such conditions, 50 of them both kinds, the two states of one place (Kichuk in its enemies' hands and won, Caldeum besieged and lived in). The quest chains (group 96) say which land is which. HYPOTHESIS, from what the fields hold:

| Field of `QuestChainDefinition` | Meaning |
|---|---|
| `snoSubzone` | the chain's own land |
| `unk_ae5705a` | lands that are private from when the chain can begin (its `arRequiredCompletedQuestChains` are done) |
| `unk_38d32f4` | 1: so is its own (18 chains, all of the expansions: they go back to lands the campaign was done with) |
| `unk_87e63cb` | lands that are public from its end on |
| `unk_2feafdd` | 1: so is its own; all strongholds have it but one |

The three acts that may run side by side each hold the lands of the later ones and each let them go: a land is public once no chain that has begun holds it, but for those that a chain done after it let go. What speaks for it: with that rule, and the acts in hundreds of orders, no land a chain lets go is left private at the campaign's end, and no campaign quest names a layer for a private game in a land that is public while it runs.

`SubzoneDefinition.bAlwaysPrivate` goes before it: 6 of 730 subzones have it (`Hell_CityoftheDamned`, `MERC_Hideout` and four that no campaign quest plays in), and they are never public. The subzones' `dwFlags` do not tell (0 on 64 of the 76).

`viewer/game_kind.gd` has the rule; `prologue.gd` `_progress` puts `"public"` into the progress, so that the core (`QuestProgress::open_to_all`), what is asked ahead for the next phases, and `quest_conditions.gd` have one answer. It goes by the land the hero is in. When it turns, the conditions are asked again and the walk grid is laid anew where a way opened or shut.

- *No flicker at a border.* Some 260 level areas are listed by more than one subzone, those at the borders between them. The hero is in the land he came from until he stands in none of its areas. A land that no chain names and none of whose layers asks (`Frac_Taiga_E`) turns nothing: the game stays what it was in the land before.
- OURS: a chain's own land is private while it is under way, whatever the others say (only `Hawe_Zarbinzet` needs it). A land no chain lets go stays private (15 of the 76: `Step_South`, `Step_Central`, `Scos_High_Forest`, `Hawe_Crossway`, `Naha_SevenStones` and others), so `QST_Step_NoDeedUnpunished`'s layer in `Step_Central` never stands.
- A stronghold is private until its one quest is done, which begins as he comes into the land (`11_quests.md` QD8). OURS (rule `quests.strongholds_won`, off): all count as won from the start. Kichuk's private layer 1587899 shuts the road from Nahantu to Hawezar with wagons (`eNavBehavior` 3) and two invisible bodies between them (`UberKit_ServerProp_Collision_Cube_Invisible`, 1), on purpose: with it the walk grid has no way from (39, 511) to (-92, 467), nor among the scenes within 120 m. No quest of the campaign names a layer for a private game in a stronghold. Once 1573729 is done the road is open (`checks/check_game_kind.gd`). No shown goal of a campaign quest lies in a level area that a stronghold's land alone lists.
- The rule `quests.public_game` switched off: every land stays private for ever, as it was before.

**What one who plays the campaign alone never has about him.** OURS: the answer to these is no, and yes where the node is negated: `ActiveSubzoneModifier` (an event over a part of the world: `UberSubzone_Inactive` 1305844, `SME_All_Inactive` 1752319; the quests' own conditions are answered by the play, and hold in the Helltide, `11_quests.md` QD12; the layers of the world still get a no), `CommunityModifier`, `KeyedDungeonIsActive`, `KeyedDungeonType`, `DungeonAffix`, `PlayerPlayingChallengerRift`, `LocalCoopPlayer`, `PlayerIsInLocalCoop`, `PTR`, `Blizzcon`, `AlwaysFalse` (`condition_never` in `condition.cpp`, `NEVER` in `quest_conditions.gd`).

With both, 47 of the 7,476 conditions answer otherwise than before, 18 of them on 36 marker sets, each from no to yes: the people of eleven towns who stand while no event is on (1305844), those of Kyovashad (1501086), of Yelesna (2338918), Cerrigar (2284778, 2321467) and Zarbinzet (2638952).

**What the core leaves open.** In `condition.cpp` any other type counts as no, negated or not, and is told as not known. Negated on marker sets of build 3.3.1.74542: `PlayerHasFoundHiddenCache` 114 (all by the collectibles' shrines of the two expansions), `PlayerMercenaryClassUnlocked` 7, `PlayerVariableString` 6, `PlayerVariableValue` 5, `PlayerHasFollower` 4, `PlayerMercenaryClassIsEquipped` 4, `QuestItemCount` 3, `CurrentLevelArea` 3, and thirteen more types with one or two each. `WorldState` (28 negated) and `DungeonState` (21) are negated on no marker set.

**What asks of the hero and his world.** `quest_conditions.gd` (`OF_PLAY`) answers 41 more kinds by the facts `play_facts.gd` gathers from the save, the world and the hero; a kind whose fact the play does not know yet stays "not known" (null).

| Kind (`...Subcondition`) | Answered by |
|---|---|
| `PlayerLevel`, `PlayerLevelRange`, `PlayerIsMaxLevel` | his level, the experience table's last one |
| `PostCampaignComplete` | the campaign's chains but the expansions' (HYPOTHESIS: told by their names, `X1_`, `X2_`) |
| `PlayerHasFoundHiddenCache`, `PlayerTrackedReward`, `ReputationLevel` | the renown and the reputations of the save |
| `PlayerHasEarnedAchievement` | the achievements counted; one that is not counted here is not known |
| `ItemCount`, `QuestItemCount`, `PlayerPotionDoses` | his bag |
| `PlayerHasFollower` | those who go with him, and those the phase has go with him |
| `CurrentLevelArea`, `PlayerCurrentLevelArea`, `CurrentWorld`, `PlayerCurrentWorld`, `CurrentZone` | where he stands |
| `PlayerClass`, `PlayerClassIsInGame`, `Hardcore` | the hero |
| `CampaignCallback`, `EventCallback` | as `QuestCallback` |
| `WorldTier`, `PlayerWorldTier`, `DifficultyTier` | OURS, the rule `vendors.world_tier`. `DifficultyTier` counts on another scale: 1, 3, 5, 7, 10, 15 ... (`X2_EA_IsWorldTier_1` to `_16`) |
| `PlayerTalentRank`, `PlayerHasContentLicense`, `PlayerOwnsExpansion`, `Seasonal` | OURS, the craftsmen's rules |
| `WorldState` | the states of the world (`world_states.gd`, below); one nobody set is 0 |
| `PlayerCollectiblePowerLevel` | OURS: 0, no server sets it |
| `PlayerVariableValue`, `GameVariableValue`, `PlayerVariableString`, `GameVariableString` | OURS: 0, or not set; for the world and the talks' lines only, a quest's callback that asks one still counts |
| `PlayerMercenaryClassUnlocked`, `PlayerMercenaryClassIsEquipped` | who has come, is hired or helps (`mercenaries.gd`) |
| `PlayerCollectiblePowerIsEquipped`, `PVPGame`, `NonPremiumGame`, `SoloSelfFound`, `PartyHasTrackedSubzone` | OURS: no |
| `PartySize` | 1 |

**What the play answers since** (`checks/check_conditions.gd`). Fifteen kinds more. What the play has is answered; what it does not have stays "not known" for a quest's callback, and is 0 or no for the world and the offers of quests (OURS: nothing here gives the hero such a one). A test that asks of another than the hero (`eActorToEvaluate` 0) is not known.

| Kind (`...Subcondition`) | Answered by |
|---|---|
| `Attribute` | `In_Combat`, `Player_In_Town_Level_Area`, `Bounty_Points` (the Grim Favors), `Mounted` (0: nobody rides here) |
| `Buff`, `BuffStackCount` | the powers the shrines and wells have on him (`devices.gd`). OURS: each is one deep |
| `DungeonState` | none is set by any record: not known, no for the world |
| `PlayerFlag`, `PlayerCodexUnlockCount` | the same: no, and 0 |
| `DesignerWorldFeatureFlag` | `WorldDefinition.arDesignerFeatureFlags` of the world he is in (416 worlds have any) |
| `SubzoneType` | 2 is a dungeon: whether the world is one |
| `PlayerSeasonalRanking` | OURS, the rule `vendors.season_rank` |
| `PlayerHasUnlockedMounts` | HYPOTHESIS: once a quest that only one without mounts may take is done |
| `PlayerOwnsAMount` | the mounts of the wardrobe |
| `KeyedDungeonTier`, `MaxKeyedDungeonCompleted`, `PlayerAPSActivityTypeCompletion`, `PlayerAPSNodeRarityCompletion` | OURS: no, neither keyed dungeons nor war plans are played |

The numbers that follow were counted before these fifteen. Of the 104 kinds in the 7,476 conditions 69 are answered now (26 by the core alone, 28 for a callback before). Conditions whose every node is answered: 4,194 by the core, 4,290 for a callback before; now 6,119 for a callback and 6,448 for the world.

**For the world** the core is told which of them hold (`SwStorage.open_conditions`, as for a phase's target): `play_facts.gd` reads the 2,375 conditions with such a kind once on the worker (4.5 s in all, in parts of 60 ms), judges them there (0.15 s) every 2 s when the facts are others, and the things and people they hide are shown. 341 hold for a hero of the first level by made-up facts, about 505 in play. Between two level areas the last zone stands. This only opens: where the core says yes, it stays. Rule `quests.world_by_facts`.

**What is still not known**, by records: `LevelAreaTag` 118 (no record ties such a tag to an area), `Type_42976773` 12 (weighted favors), `Type_2e2f8b65` 2, `PlayerHasUnlockedSpiritBond` and `Type_7c03beb5` one each, and those that ask of an item or a monster and not of the play (`MonsterFamily` 66, `ItemSourceWorldTier` 64, `LooteeLevelRange` 36, `ItemQualityModifier` 28, `Monster` 25, `DungeonSigilTier` 25, `UpgradedItemLabel` 24, `MonsterExtRarity` 24, `ItemPower` 19, ...).

**World states (group 86).** All 868 records were read: each holds `dwFlags`, and it is 0. A state is a name for a number, and everything about it is in who names it. In the type table these do: `WorldStateSubcondition`, `BountyData`, `VendorDefinition.snoRestockWorldState`, `RaidDefinition.snoWorldState`, `GlobalChallengerRift.snoChallengerRiftWorldState`, `WorldEvent` (which no other type holds), and the server's messages `WorldStateUpdateMessage` and `SubzoneModifierStateMessage`. Nothing in a record sets one: it comes by message.

| Who asks | How many | What for |
|---|---:|---|
| conditions named `Bounty_*` | 246 | a whisper is on |
| `GlobalBountyData.arBountyGroups[].arBounties[]` | 1,259 tasks, 755 states | the whisper `snoQuest` is on while `snoWorldState` is `nValue` (1 in 847; higher where tasks share a state) |
| the other conditions | 126 | `ZE_*` the legions' places, `Legendary_Vendor_*` the seller of curiosities, `SME_LNY`, `SME_Hibernal` two feasts, `S07_*` a season's whispers, `RaidReward`, `LocalEvent_*`, `EventHub_*` |

In the 69,437 marker sets 33 of these 372 conditions are used, 279 times: 21 of whispers (133 markers, 6 or 7 in each of 21 places: the altars of blood rituals), the new year's feast (36 layers and 3 markers), and the winter's feast (107, each with an `AlwaysFalse` beside it, so never). No marker asks for a legion's, a local event's or the curiosities' state. Of the quests six callbacks ask for one.

`world_states.gd` keeps the numbers, `quest_conditions.gd` asks them, and what stands under such a condition comes and goes by the way of `quests.world_by_facts` above. They are in the hero's save (part `world_states`). OURS, in place of the server:

- of each group of whispers whose own `snoCondition` holds (most: `Bounty_Unlock_Quest` done) three are on at a time, others after each hour of play (rules `world.whispers`, `world.whispers_each`, `world.whispers_seconds`);
- a whisper that was done is off until others are dealt (kept in the save);
- the quest that opens them, `Bounty_Unlock_Quest` (594256), asks in its phase 11 for ten favors before it ends, and the whispers' conditions ask for it to be done. So in a phase that waits for the message `BountyMetaQuestCompleted` it counts as done for these conditions, and for nothing else;
- a state named in the rule `world.states_set` (`SME_LNY=1`) has that number;
- every other state is 0: no legion, no world boss, no feast.

The 54 sets with the whispers' places ("<land> (Bounties)") are in no subzone's list. They are put down as the other layers named after a land whose condition holds (`prologue.gd` `_zone_layers`): theirs is `Campaign_Public`, so once the campaign is done. A land is asked again when the game turns public or a state changes while he is in it.

How the whispers are played: `11_quests.md` QD10. Not done: the shops' state is not turned here: `vendors.gd` counts its periods by its own clock. `UberSubzone` and `Helltide_BountySubzone` turn only while the hero stands in the Helltide (`ActiveSubzoneModifier`, `11_quests.md` QD12). Check: `check_world_states.gd`.

**Quest chains (`QuestChainSubcondition`).** `eState` is 1 or 2 in all 374 uses. 2 is a chain that is done: its conditions are named `..._Complete`, `..._Post`, `..._Finished`. 1 is a chain under way (`QST_Skov_Athulua_Campaign_ArcActive`). A chain not begun is neither: the captain of Yelesna (condition 596247) stands while three later chains are not under way.
