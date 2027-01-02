# 11. File survey, part 5: quests (group 31) and quest chains (group 96)

Group 31 (`QuestDefinition`) has 3,750 SNOs: campaign quests (`QST_*`), side quests, dungeon quests (`DSQ_*`), vignettes (`*_VGN_*`), bounties, events and seasonal content. Group 96 (`QuestChainDefinition`) has 94 SNOs that order quests into chains. Measured on build 3.3.1.74542 with `swsurvey <game> shape 31|96 <defs>` (all records read, 0 failures), `swsurvey <game> quests <defs>` (counts and phase-graph checks over every quest) and `swsurvey <game> quest <id> <defs>` (one quest, readable).

Meanings of enum values are not in the type table, which gives only their numbers. Every meaning given for a number below is a HYPOTHESIS unless the text says how it was checked.

## QD1. A quest record

Top-level fields with how many of the 3,750 records set them (non-zero):

- **Kind:** `eQuestType` (0: 1,904, 1: 1,050, 2: 795), `ePlayerQuestType`, `eEventQuestType` (188 set), `eVignetteType` (317), `eBountyType` and `eBountyTier` (set in 1,194 quests: bounties), `eRepeatType` (15), `eInstanceQuestType` (584), `ePersistentEventType`, `fPrioritySideQuest` (193), `dwFlags`.
- **Where and when:** `snoLevelArea` (681), `snoWorldStartLocation` (1,475) with `tMarkerHandleStartLocation` and `vecStartLocation`, `snoBountySubzone` (1,263), `snoBountyDungeonSubzone` (326), `snoStartCondition` (278, a group 51 condition: `11_conditions.md`), `arRequiredCompletedQuests` (173 quests), `tRequirementsToBeActive`, `flParticipationRadius`.
- **Items and followers:** `arQuestItems` (210), `arAllReferencedItems` (413), `arFollowers` (289).
- **Balance links:** `gbidBountyDefinition` (1,263), `gbidSurveyType` (291), `gbidZoneEventConfig`, `gbidPartyFinderTag`.
- **Flow:** `arQuestPhases`, set in all but one record: 19,829 phases, at most 51 in one quest. `nPhasePreloadDepth` and `dwRegionSourceCallbackUID` are set in every record.

## QD2. Phases

A `QuestPhase` has `dwUID` (unique inside its quest), `eType`, `dwFlags`, `dwAlternateTextPhaseUID`, progress bar sources, and `arCallbackSets`.

**Order.** The array order is not the order of play. The first phase in the array has `dwUID` 0 in 2,515 quests and another value in 1,235. In `QST_Hawe_Coast_PoisonedHearts` (1004266) the array runs 0, 3, 10, 13, 16, …, but the quest starts in phase 3, the one waiting for the previous quest.

**`eType`**, counts over all phases and how many a quest can have:

| eType | Phases | Per quest | Callback sets | Measured | HYPOTHESIS |
|---:|---:|---|---|---|---|
| 0 | 14,224 | any | 0–26 | the ordinary phases; 12,233 reachable by links | a step of the quest |
| 1 | 392 | at most 1 | 1–3 | never the target of a link | the start: waits for what activates the quest (a quest done, a conversation) |
| 2 | 895 | at most 1 | 0–3 | 851 never the target of a link | failure or abandon |
| 3 | 4,222 | 0–many | none, in all 4,222 | 4,213 never the target of a link | a final state (quest complete) |
| 4 | 96 | at most 1 | 1–3 | 91 never the target of a link | unknown |

**`dwFlags`: where a quest starts and ends.** Bit 2 marks the start phase and bit 4 an end phase. Checked on the 211 quests of all chains (QD5): each has exactly one phase with bit 2 and one to four with bit 4, and in every one of them links lead from the first to at least one of the second. In 82 of them the start phase is not the first in the array. The viewer starts there (`viewer/quest_chains.gd`).

An end phase can hold several sets. The one that gives the quest's reward (`bGiveFirstTimeReward`) usually stands beside hidden ones (`eIndicatorType` 3). HYPOTHESIS: the set with the reward ends the quest.

**Where a phase is.** `unk_47f8481` (three numbers) with `unk_ed8215b` (a world) is the phase's place; 1,068 of the 1,995 phases in the records read have one, 563 of them with no marker in a leading set. Where a marker is named too the place lies by it (652901 phase 74: 1.5 m from the blood petals). `Find the hermit's hut` (449862 phase 0) waits for a level area only, and this place is what says which way it is. The viewer walks there when nothing in the loaded world gives a target.

**A talk without a marker.** 249 callback sets wait for a conversation's end (event 11) without naming a marker: nobody is there to be clicked, the game starts the talk itself. OURS: once the rest of the set is had and the phase shows the player nothing else to do.

**An actor group nobody of stands.** A phase may wait for a group to fall (event 45) whose foes no layer places: they come out of spawners. A spawner's marker (`eGizmoType` 28) names in `ptActorGizmoData[0].ptSpawnerGizmoData[0].arActorGroups` the groups of those it puts out, beside its own groups in `ptServerData[0].arActorGroups`. Quest 669615, phase 167: five spawners of group `0xc2ad63cb`. Three of them have `eSpawnType` 2 and name an encounter (`snoSpawnEncounter`, group 15), whose record holds only one actor, `snoSymbol`. HYPOTHESIS: that kind of actor comes out. OURS: they put out their first lot when the phase begins; in the game its server decides. HYPOTHESIS: where nobody put out is of the group and the spawners themselves are (`0x7ab378d1` of 2401841, phase 412, in set 2379148), it has fallen when those they put out have.

**QD4f. Who comes to a place (event 52).** Its first filter says who (the player, an actor, or the marker of a person), its second the trigger they come to. In 11 callback sets that lead on, of 9 quests, both are markers: 574671 waits in phases 452, 571 and 698 for Meshif (580270:30) at the shelters of the sandstorm. OURS (the game's server walks them): that person sets out for the place as the phase begins, and the event is posted when they are there. Where no way leads there it is posted when the hero is. The storm's layer has the same person stand at each shelter in a stance of their own (577564:62, 64, 68): OURS, once either has come there, that one is the person and who walked goes.

**QD4j. Those who go with the hero.** `QuestDefinition.arFollowers` names an actor and the phases he is out in, each with a `tSpawnBehavior`: `eFollowerSpawnMethod` 3 (624 uses) comes at the marker it names, 0 (674) says no place, 1 and 2 have 2 uses each. 289 quests have some. `viewer/followers.gd` puts them down and keeps them behind the hero. HYPOTHESIS: they take the place of the same person of the layers (names that begin alike before `_Follower`), who is not shown meanwhile unless the phase names him. When a phase waits for the follower at a place (574680, phase 313: Lorath at 947750:1058), he goes first. His paces are his family's archetype (`flSpeedWalking` 1.2, `flSpeedRunning` 4.5, `flSpeedSprinting` 7) with the clips `AnimKey_Walk`, `AnimKey_Run` and `AnimKey_Sprint`; he sprints ahead. In a fight he uses the powers of his own sets and `flDamageScalarOverride` (Lorath 1.33). OURS: the distances, whom he strikes, and that his blow is reckoned as a foe's of the hero's level (`followers.*`). The foes do not turn on him, and he says nothing on the way.

**QD4u. Ahead by the way he has gone.** Whether one who goes first is before the hero (the bot waits for one who is not, he for a hero who stays behind) is measured along the way he went, not as the crow flies: in 806405 Donan ran 20 m on, away from the place first, met knights there, and each waited for the other. He strikes back at a foe that has turned on him also beyond `followers.fight_reach` of the hero. One who finds no way goes with the hero. OURS, rule `followers.on_trail`. Who goes and who waits hangs on that one number (rule `followers.leads_by`): with a second measure for his own waiting, Eru stood 1.4 m ahead and 40 m off in phase 7 of 1901539, and each waited for the other.

**QD4v. A talk with the one who goes along.** Phase 145 of 809146 goes on by the end of a talk with Donan (event 11, his actor, no marker). The place he is to stand at (706996:91) is named by an event 52 of a set that leads nowhere. HYPOTHESIS: such a place is where he goes when the phase goes on by a talk with him; without such a talk only a set that leads on sends a follower. Once there he offers the talk where he stands, and the quest's mark is over him.

**QD4w. A boss a small quest looks at.** 1042439 (Astaroth and the beast he rides, beside 549187) asks for the life of "the linked marker of the group BOSS": 75 per cent, 45, then a fall. OURS: the linked actors of a boss's rank are meant. They keep the peace till the phase that looks at their life, none falls below what it asks for, and it is told when all of them are there; the fall of the last is the group's. HYPOTHESIS: a message of the main quest that leads on, shown by "that small quest done" (event 41, `unk_9c1ea4f`), is told as the small quest comes a part further or ends: `..._AstarothEncounter_Phase1Complete` and `Phase2Complete`. 4 quests and the bounties have such messages. A trigger is reached within its own box (`BoxProximityData.wvOBB`, half-sizes, 20 by 17.5 m here), OURS: its narrower side all round.

**QD4w2. One told by his group.** 1228703 (the succubus of the ambush, beside 1120730) asks for the life of the group 0xb74b0aca: below 50 per cent, below 25, then her fall, each leading on. OURS: from the small quest's beginning on he falls no lower than the first part still to come; fallen before it was looked at, he left the quest standing.

**QD4w3. The message after a small quest.** Phase 468 of 1120730 has the end of 1222436 (event 41) in a set that leads nowhere, and one message, "Horadrim_After_Ashava", in the set that leads on. OURS: that message comes with the end of the small quest. Not where the phase has more messages that lead on, where the end leads on itself, or where another event leads on (`quest_runner.gd` `after_small`).

**QD4w4. A holdout that counts.** Phase 164 of 2532343 (the sanctuary of the Oracle, beside 2152632) counts the fallen of one group to 20, 35 and 80 in sets that lead nowhere, and goes on by the message "SANCTHOLDOUT_DONE". Three of the set's four spawners put out 10, 20 and 15 foes in all (`nSpawnMaxGenerated`), the fourth (2517797:12) names no such number and never ends. OURS: the message comes when every such counter is full, though foes still live; the next phase asks for the fall of the rest (event 45). 52 phases of the 3,750 quests have such counters beside a message; those of 99 or 99,999 are never full, so nothing changes there (`side_quests.gd` `_counted_out`).

**QD4x. A message where a place is shown.** OURS: when all a phase shows is a place to come to (52 or 60, `eIndicatorType` 2) and its way on is a message no callback is a sign of, the message is told once the hero is there. 37 phases of 30 quests are so, as "talk to Donan in the Cathedral of Light" (577813, phase 8). A place that is not in the loaded world is not waited for.

**QD4y. The mark over one who walks.** OURS: when a phase sends a person somewhere (QD4f), the mark over him goes with him till he is there (577819, phase 118, Donan).

**QD4za. The room that goes by a set's name.** Phase 57 of 598875 waits for the hero to come within 10 m of a box (event 51, by its actor), phase 26 for the snake queen's fall. Both stand in the marker set 731333, `CSD_Hawe_Marsh_SnakeDen_BossRoom`, which no layer places. A layer of a room of the world's tile set has the same name in its brackets, `Cave_Flooded_FLEX_POI_BossRoom (CSD_Hawe_Marsh_SnakeDen_BossRoom)`, and the same label. HYPOTHESIS: the set is put down in that room. So the layout gets the room, the set stands in its middle (OURS, no point of it is known), at the height of the room's own point nearest to it, and the phase leads there. Before this the den had no such room, the quest said no place, and the queen came at the entrance. The foes that a phase or the one after it waits for are read ahead (`quests.foes_ahead`).

**QD4zb. Messages told of one person.** Of the 942 `QST_` quests' callbacks of event 36 (a named message), 27 name a marker or an actor beside the word: `Moved`, `ARRIVED`, `InPosition`, a boss's turns. Such a message is told with the marker its own filter names; told by the word alone it never counted (767300 phase 5, `Moved` of Lorath). Beside it stands, in its place on the screen (`unk_9c1ea4f`), a group that has to fall (event 45): so 45 and 46 are signs like the others, and the message comes after the fight. HYPOTHESIS, as for the other signs.

**QD4zc. A leading person whose ground is not read yet.** 767300 phase 11: Lorath leads from (-1053.6, 783.8) to the altar at (-1096.1, 759.2), the place the next phase keeps (`unk_47f8481`). Its walk grid came 24 s after the phase began, no way was found, and the snakes were let out with him at his first place. OURS: his way is asked for each second for `quests.lead_wait` seconds, and the phase's messages wait with him. A leading person beside whose way another stands is pushed aside by them, never back against the step (769422 phase 107). Where the phase's own event 52 sends the same person to a marker, that marker is the place: Eru in phase 74 of 1478574 was led by turns to the next phase's place, up a rock, and to his mark, and stood.

**QD4zd. A talk with a thing, and a quest that ends as a talk begins.** The Tree of Whispers' trunk (actor 1102393) is a person by its record (`ptMonsterData.fIsNPC`, a speaker of its own, `flNPCInteractDistance` 8), with no `arAnimSets` and no `snoAnimTree`. One like it stands in the world as a prop does, so the place of the talk is the marker itself (602299 phase 86). 18 quests close by event 10, a talk begun (602299 phase 111, 449858, 577797, 588362, 933906): the reward is given then, and the next quest takes its place once the talk is over (OURS).

**QD4ze. The mark of one who is no player.** A callback with `ScriptEventParamPlayer.bIsPlayer` 0 and the mark at a person (567855 phase 121: event 11 at Donan) is not something the hero does: it shows whom to follow. The phase waits for the message "DONAN_MAGIC_DOOR_DOWN" and leads to one stored 75 m off, so he is led there as a person of event 84 is.

**QD4zf. A foe who is spoken to first.** The witch Valtha (1043093) is a monster of the foes' team by her record, but her marker (592558:471) gives her `ptMonsterActorData.eTeamIndex` 1, the quest 589390 has the hero talk to her there in phase 97, and she is fought in phase 41. So a foe the quest still has a talk with, on the ways on from the phase it stands in and before a small quest (event 41) or that foe's own fall, neither fights nor is hurt till the talk is had (OURS: the game's server changes the team).

**QD4zf2. A foe with the hero's side.** The three wolves of 593914 phase 353 (808886:325-327), the pillars of corpses of 593912 phase 214 (1220262:2, 8, 20) and the groups of 973734 phase 14 and 1901539 phase 10 have `eTeamIndex` 2 by their markers, as those the hero leads have, and are to be beaten. OURS: such a group turns foe where its fall (event 45), or kills in it, is the only way the phase leads on. Read from the 915 story quests' own marker sets: no group of allies is in such a phase.

**QD4zg. Two of the same person.** The fight itself is a small quest (1032731) whose marker set 1032772 has a Valtha of its own (marker 1, team 19). When it is put down, the one the quest spoke with is taken out (OURS). The small quest's message that begins the fight asks for the reading thread's turn; before, it only looked whether that thread was free, and with the world being read all the time it never was.

**QD4zh. What the fallen one of a small quest had, wheels, and side marks.** When a fight of its own quest (41) leads the main one to a phase that waits for an item (18), that item comes to the bag as after a death of the main quest's own (OURS; 589390 phase 41 -> 87). The same within a small quest: where a fall leads it to a phase that waits for an item, that is in the bag (810088 phase 9 -> 20, the ichor of the maggots' queen). Once a phase's own marker is done with, the goal is where a small quest stands that the phase still waits for (589546 phase 158: the lotus, then the maggots' nest). Where one set of a phase leads on and waits for an item, only that set's item is handed over. A person by his record (`fIsNPC`) who belongs to the group whose fall the phase waits for is a foe for that phase, with the blows his anim sets give him (OURS, `combat.gd` turn_foe: Iosef, 973772, of the penitents of 973734 phase 14). A placeholder may name its record, `{ITEM:QST_Hawe_Verge3_Spell_Material}`: the name is looked up in the quest's arAllReferencedItems. A use (32) counts till nNeeded is reached, not once (589392 phase 108, a wheel turned three times). A mark of a callback set without a link is no goal when the phase waits for another world (49): the way into that world is, once it is known (589546 phase 118).

**QD4zi. A foe who is beaten, not killed.** Phase 28 of 567862 goes on when Elias (946270) has at most 5 % of his life (event 8), and no marker, prefab or layer of the client's files places him. OURS, as for a foe whose death is asked for: he is put down by the hero, his life stops at that share, and he goes when the phase is over (`quest_runner.gd` `_want_monsters`, `_spared`).

**Where a thing is used.** An actor's body may stand beside its marker: `ActorDefinition.wcylBounds.wpBase` of the planks out of the ship's hold (2447361) is (6, 0, 2) with a radius of 2.8 m, and the marker lies under a heap nobody climbs. It is used within reach of the body (`ambient.gd` `place_of`; OURS: where the base is farther off than the radius and 0.5 m, and such a body holds nobody up at its marker). A use counts where the thing stood when it was used: a gate may have sunk before the quest is asked. Only a door (`DoorGizmoData`) whose clip moves nothing sinks.

**QD4zp. A foe no layer places, and the word that wakes him.** A phase may wait for the death of a foe of a prefab's set (Duriel, 195760, in set 1033458) that no loaded layer names. Where he stands is in the records all the same: the layer that holds the prefab's marker (792353:477, type 50) puts it down, with its own changes to the markers within (`arPrefabCustomizations`, 35 of them there). So that place is read (`prologue.gd` `_foe_place`, `_stand_of`), and the set is put there, not by the hero. Phase 24 of 999342 leads to his by a message of the small quest 1033435 ("DurielUnburrow"), which nothing here sends; it is stood in for. OURS (`quests.foe_places`, `quest_runner.gd` `_foe_waits`): not before the hero is within a trigger of that set, or 12 m of the foe where it has none.

**QD4zq. A goal nobody can stand at.** A trigger's middle may lie where the minimap has no ground (762025:15, 18 m wide, in the palace). The way is looked for to the standing place nearest to it, up to 20 m off (OURS, `quest_barriers.gd` `floor_by`); the event itself is still the trigger's shape.

**QD4zr. A trigger gone through between two frames.** The hero's place was asked of the triggers only where he stood at each frame (small quests: each 0.2 s), so one of a few metres could be run over in a long frame. Now the whole step since the last look in the same phase counts (`trigger_shape.gd` `passed`). A step longer than 25 m/s would give, and 1 m, is a leap (a portal, a load) and does not count: OURS.

**QD4zo. How far a trigger reaches.** Events 52 and 60 count once the one meant is within the trigger's own shape: `ptBase[0].ptActorGizmoData[0].ptTriggerProximityGizmoData[0].ptProxData[0]`, a `SphereProximityData.flRadius` or a `BoxProximityData.wvOBB` (half-sizes, along the marker's axes), times the marker's `vecScale` (`viewer/trigger_shape.gd`). The actor's name does not say it: over 900 marker sets 79 of 577 spheres with a number in the name have it as their radius; "Trigger_Sphere_8m" has mostly 4, "Trigger_Sphere_32m" 16. It used to be taken from the name, so that the hero was held to have come too early in most places. OURS: only the ground plan counts; a marker that is no trigger is reached at `REACH`.

**QD4zk. A party that goes with the one who leads.** Phase 43 of 578010 has Prava go through Caldeum: event 52 names her by her actor and the place by its marker, so she is sent as one named by a marker is. The markers of the knights, Lorath, Neyrelle and Donan (764964) are linked to hers (`ptMarkerLinks`); they keep with her while she goes, however far they are from the hero, each as far off as his marker is from hers, and strike the foes near them. Where she has come to they take the places the set has for them: a row of `MarkerLocation` markers numbered one after another (339-348 round 1099; 78-88 and 313-324, eleven each, for later; the party is 11; `Hell_Horadrim_Escort_Sequence` 1089517 has such rows too). HYPOTHESIS: that the rows are for this. The markers also name a behaviour (`snoStartingAIBehaviorOverride` 1088022, 1087783, 1087776, 1087784, group 3), of which the client holds no record. She goes at her archetype's `flSpeedRunning` (5 m/s; `flSpeedWalking` is 0.9), with the run of her own sets. OURS: that she runs and does not walk, who takes which place, the others' pace, whom they choose, and that they cannot fall. One at the hero's side whom nobody leads goes back, the fight over, to where he stood before it (OURS, `followers.back_after`: Lorath in 973734, spoken to at his marker in phase 20).

**QD4zl. A speaker's two names.** The texts of 49 people hold `Name` and `Alt` (Eru: `Alt` says who he is to one who does not know him). No record found says when one gives way to the other. HYPOTHESIS: he is called by `Alt` until a text of the quest that has been shown names him; the save keeps who has been named.

**QD4zm. How near a thing is used.** A thing whose record gives no distance is used from its body's radius, the hero's radius and 1.2 m (OURS) away: without the hero's own, clues of 1478572 phase 79 stayed out of reach behind their own collision.

**QD4zl. A small quest's set that a layer holds.** The set of a small quest is put down at the goal only when no layer of the world holds it as a prefab. 1024174 (the demons on the roofs) is in layer 1193924 at (241.7, -450.6, 31.2); put down at the goal's marker as well it stood 55 m off, on a roof nobody gets to.

**QD4zm. Those a film takes from the world** (`eAddType` 3) go back to where they stood when it is over, and stand as before. Left at the film's place, 1.1 m from her marker, Prava was not found by the next talk.

**QD4zn. One of a party** who went with the one the quest sent (QD4zk) is where he stands, not where his marker is (`eIndicatorType` 2: over a quarter of all quests it stands with talks 378, uses 360, kills 311, that is with the one or the thing a callback names; 1 with places walked to, 3 with what is not shown): his marker's place goes with him, so that the talk of 578010 phase 147 (event 11 at 764964:47, Lorath) is beside Prava and not 80 m back, where the two set out. OURS: who was led and stands more than 12 m from where he came into the world, within 60 m of the hero, stays when that place's chunk is left behind, and is not put down a second time when it comes again (`ambient.gd` `_strayed`, `_is_away`); before, he was freed with it.

**QD4k. A quest's door with a condition of its own.** A door's marker with `fQuestRestricted` 1 may name an `snoGizmoCondition`: 947750:961 in the palace of Elias asks for 1246579, which does not hold in phases 41, 54 and 258 and does from 313 on. `viewer/quest_doors.gd` keeps it shut till then. No record says who opens it. OURS: it opens by itself when the hero is near, and those who go through wait until it is gone. The gate's clips move no bone: its looks `Closed`, `Opening` and `Open` use a material whose stones fall by two textures of places and turns (slots 149 and 150), which are not read. OURS: it sinks into the ground. A door that starts disabled (`fGizmoStartsDisabled`) and has no condition is named by no record as opened: 752705:51 in Clocheen, with Arlo behind it. HYPOTHESIS, ours: it opens in the phase that waits for a talk with a person of the same set within `world.quest_door_person` metres of it (535877, phase 150).

**QD4l. A fight in stages.** Prefab 577901 holds Elias three times: `elias_boss_eyeRoom_01`, whom phase 52 wants dead, and `_02` twice, whom phase 50 wants, after the petals. OURS: another of the same name and a different number waits for the phase that names him, and a gate that came with him in an actor group is not put out. An actor of the prefab with no model of its own (the switch under the petals, 761338) is used at its marker.

**QD4m. What the chains' quests wait for, asked beforehand.** `viewer/checks/audit_quests.gd` puts every callback of every phase that can be reached in the chains' 211 quests to the same questions, without a window: is its event told, are its filters judged, is its marker there, who places its actor or group, does a condition hide it in that very phase, does a way lead to its world, do those who speak in its talk stand there (11_conversations.md CV10). A fourth argument names the quests to ask about. It prints the quests and callbacks for each question, those that lead on apart. It takes about a minute; the first run some four, because it looks through all marker sets of no scene and keeps the answer in `user://audit_quests_needs.json`. It asks about markers of the quests' own layers and of the scenes' layers whose tag has a "_"; for a world of tiles it does not lay the tiles, so a group "in scenes' layers" may well stand in the game.

*A callback's own condition.* `tScriptMessageMap.snoCondition` lets the event count only while it holds; in the chains 34 quests lead on by such callbacks. Phase 9 of 484299 has one talk for who has done 447920 (488968) and one for who has not (451406). `viewer/quest_conditions.gd` judges it as yes, no or not known. OURS: what is not known (a buff, a follower) counts as yes, and no designers' variable is set, so of a pair "continued" and "not continued" the second holds. 26 of the 34 have one that holds, 9 one that is not known, 6 one that does not hold (a quest may be in several).

*The one a phase waits for, hidden.* In 17 quests the marker of a talk, a use or a kill has a condition (its layer's `snoCampaignEnableCondition` or its own `snoPhasingVisibilityCondition`) that fails in that phase: a variable (772302), or a state the quest is not in (2485933). OURS (rule `quests.targets_shown`): such conditions are held true while the phase waits, unless another way on hides nothing. One that asks for the count of another callback of the phase is left alone: the phase brings it about.

*Events.* HYPOTHESES from their filters and from what stands beside them:

| eEventType | Filters | Reading |
|---:|---|---|
| 83 | Player, MarkerHandle or Actor | a sign is read (70 of the gizmos named are signs, kind 98) |
| 8 | Actor or MarkerHandle, FloatRangeEntered | an actor's life comes within that many per cent (see below) |
| 2 | Player or AllowAny, ActorGroup, Actor or MarkerHandle | he is attacked |
| 53 | Player, MarkerHandle or ActorGroup | the marker is left (52 turned round). OURS: one who was never within has left it too |
| 43 | MarkerHandle | the person of that marker has ended his way (1478574 phase 59). Told only for those the viewer walks |
| 13 | TimeInterval | each so many seconds of the phase |
| 75 | Player, Subzone | a subzone is entered (525526 phase 0: "Go to Firebreak Manor") |
| 71 | World, LevelArea | the area of a boss's fight is entered |
| 21 | Player, Item | a quest's item is had, as 18 |
| 57 | Player or Actor, Power | a power is used. Two of its four uses that lead on ask the hero for a gesture or the town portal, which the viewer has not. OURS: those are taken as done; a foe's power is not told |

*Event 8* stands 73 times in the chains' quests (camps, bosses, once the hero himself: 2418726 phase 468), only 7 of them leading on. One boss often has several ranges in a phase: 0 to 75, 50 and 25 (2401324 phase 6), or 60 to 80 and 25 to 40 (574680 phases 45, 48, 50 and 52). That fits "his life has come into the range" (HYPOTHESIS). It is told once for each actor and range in a phase, as 496526 phase 0 asks for three of a kind with one callback (`nNeeded` 3). OURS: a range that a single blow carried him over is told too, also by the blow that fells him; and while a range leads on he falls no lower than its upper end, until the phase is left.

*Targets with no clips.* The uses of 33 quests that lead on are of actors with a mesh and no clips (the petals 761338, model 761337): these do not stand among the actors and are used at their marker (`ambient.gd` set_spot_things). The audit tells apart those that have no mesh either: there are none.

**QD4r. A person passes a named place of their path (event 9).** The filters name the person's marker and a string. The marker's `ptMarkerLinks` name splines (`eType` 14, `ptBase[0].arBakedSplineNodes[]`, places from the spline's own marker), in the order they are gone along; a node's `szName` is the hash of its name (small letters, h * 33 + c). 553247 phase 84: Nafain's wolf (555284:102) goes by "Wolf_Wait_001", "_002" and "_003" to "End Point", 155 m. OURS, for the game's server does it: the person sets out as the phase begins, stands at each named place until the hero is as near as the phase's event 51 about them asks (4 m there), and waits on the way for one who falls behind (`path_walk.gd`, `quests.path_*`). What the nodes' other fields mean is not known.

**QD4zt. A thing that goes its way, and the hero with it.** 2401328 phases 82, 186 and 222 wait for the small quests 2418308, 2408281 and 2418306 (Rathma's flame). Each has a phase that goes on by event 9 with an ACTOR (2469089, which no marker places) and the node "END"; the spline is linked to the quest's own marker. Beside it stand events 52 about the same actor, each at a box trigger whose `ptMarkerLinks` name spawners. OURS (the game's server does it, `side_escort.gd`): the actor is put down at the way's beginning, goes `quests.escort_pace` m/s while the hero is within the quest's `flParticipationRadius` (12 m; that the field means this is a guess), waits while he is not, and each trigger it passes has its linked spawners put out their first lot. One trigger of each of the three lies 6 to 16 m off the way and is not passed. Not done: the message "Reset", and the powers 2587426 and 2590994, whose names say they belong to the light.

**QD4zu. One who is beaten, not killed.** 2401328 phase 60 goes on by the message "PlayerCompletedSoulSplit", and beside it two sets that lead nowhere watch the life of npcM_Rathma_boss (event 8, 50 and 5 of 100); phase 102 is a talk with him. OURS (the game's server sends the message): it waits till both were told, his life is held at the next of them, and from the talk on he fights no more, after a load too (`life_before_message`, `made_peace`). The same for a fall shown in place of a message (`unk_9c1ea4f`) whose foe no layer places: 2401330 phase 178, the message "Lycander_01_MiniBoss_Complete" waits till the one called for it is dead (`_sign_waits`). And for a message that he left a world: 2401841 phase 412 leads by "..._PlayerLeftDungeon" to 424, out of which only entering that world again leads, back to 412; it comes once he is elsewhere (`tells_he_left`). Without it the message came at once and he struck at the hero all through the talks that followed.

**QD4r2. A person passes the phase's triggers.** Phase 83 of quest 2282531 ("follow Lorath") waits for the message `QST_Skov_Temis_LorathExile` and has three events 52 whose first filter names an actor (`snoActor`, Lorath), not the player. His marker 2268287:2 is linked to six `MarkerLocation`s: 38, 138, 135, 143, 37, 168, which lie along the crowd, and the three triggers lie on that line. He goes by them in the links' order, the events are posted as he passes, and OURS (the game's server sends it) the message where the way ends.

**QD4s. Out of a cellar and on.** 1478607 phase 180 waits for world 1897953 to be entered (event 49, the callback's `snoWorld` 69068) while the hero still stands in the cellar 1962340; beside it, leading nowhere, stands level area 1724479 of the plateau. The rule for areas no tile has (`_unplaced_area_place`, OURS) holds only while something that leads on lies in this world; where no way of the tiles goes to the awaited world at once, he is led to the way into the world the callback itself lies in (`world_by`).

**QD4zv. A foe of a small quest who was not there.** In 526162 phase 82 the small quest 870308 counts two fallen ones linked to its marker (870260:1 and :14). One was struck down, the other had not been read: while the layers of a land were put down in play (67 s in a headless run) others had the worker each time it was free, and the hero had gone by when he came. OURS (rule `load.near_actors_wait`, 3 s): when none of those to come has been read for so long, those within `load.far_from` of the hero are read as soon as the worker's job ends, before the others' turn (`scenes.gd` `_late_turn`). The quest then went through with no one stood in for. Foes of a small quest who fell before its phase began count as in the main one: by the links (as before) and now by the marker a callback names too. Checks: `check_late_actors`, `check_side_quests`.

**QD4s. A foe who sleeps.** 895240 (the Amalgam of Rage) stands at its marker (895207:158) from the first phase on, but only phase 123 looks at its life (event 8, down to 25 per cent); a message "..._Awaken_Amalgam" leads to that phase and "..._Amalgam_Fled" ends it. OURS, for the server's script does it: a foe whose marker a later phase of a small quest names in an event 8 keeps the peace until that phase, does not fall below what it asks for, and is gone once the quest is over (`side_quests.gd` _sleepers).

Not told: 17 (1907899) and 91 (1478540); 7, 12, 22, 33, 54, 80 and 82 lead nowhere in the chains.

*Groups nothing names.* A place, a talk or a use may be told by a group that only a marker set of no scene holds (`0x1028ac18`, 2401788 phase 227). OURS: that set is put down where the phase before led, unturned, as for a foe (QD4h, QD4i), and its spawners are asked.

*A prefab changed where it is put down.* `MarkerPrefabData.arPrefabCustomizations[]` names a prefab (`snoPrefab`) and whole markers (`arCustomizedMarkers[].tMarker`) that stand in place of its own of the same `nID`, in the prefab's frame: 193 of the 211 quests have such a prefab in their layers. Of 13 compared all have another place, 3 another scale and 4 other data. `world_gates.gd` reads them for the quests, the devices, the spawners and the sounds, the core for what is seen and walked on (`09_world.md`, W3n).

**QD4s. Whether the hero can walk from place to place.** `viewer/checks/audit_ways.gd` takes the places `audit_goals.gd` finds for the phases of a quest, in the order they are had, and asks the walk grid of each phase (its conditions, the barriers gone by then, the minimap masks, the tiles' labels) for a way from one to the next. He starts where the way before really ended, also across quests. A trigger is as wide as its name says. Doors the player's hand opens are no hindrance; other shut doors on the way are told. It checks the ground alone: no foes, no talk, no bodies but doors, nothing of what a server's script would move him to. Places more than 260 m apart are looked at from the ground round the second one only. In a world of tiles the way may lead over a portal into the same world (QD4s2), told as "through the portal"; where the map gives way (docs/09 W6s6), the length of the dark stretch is told.

First run over the 41 quests from 875681 to 579837. Three causes were found and mended (docs/09 W6p2 and W6t4 for 600410 phase 121; `viewer/barriers.gd` for 567862 phase 39).

Then run over all 189 quests of the campaign. Lines without a way fell from 51 to 30: by the map that gives way (14 lines), by the portals of tiles (5, which the play knew already and only the audit did not), by the boss's door (579837). One of the 14, 1949827 phase 163, still ends some 5 m over its goal. Open, with what is known:

- The goal has no ground, or lies on another floor than the ground near it: 1940583 phase 74, 1949827 phases 236 and 210, 2282531 phase 80, 2418726 phases 330 and 336, 2540879 phase 1 (the portal stands over water).
- No way even over the dark: 447920 phase 440, 449298 phase 115 (one comes within 4.4 m), 449539 phase 14, 549147 phase 242, 1478621 phase 29, 1940583 phase 0, 1949827 phase 227, 2128116 phase 187 (a ship), 2153304 phases 102 and 59, 2295244 phases 280 and 21, 2401322 phase 10 (the boss's door opens, still none). HYPOTHESIS for the worlds of the mind (2418726): a server's script moves the hero.

Mended since: 1478574 phase 136 (the map gives way farther to a goal that lies in the dark itself, docs/09 W6s6); 999342 phase 22 and 579837 phase 59, the way into Duriel's hall (QD4q2); 589546 (docs/09 W6u2); 593914 phase 247 (QD4s2); 693947 phase 23 (`11_dungeons.md`, the start named 172); 693947 phases 26 and 40, Neyrelle on the upper floor of the last arena and the way out after the fight (docs/09 W3t: the floor is put down by the server, its place told by the pieces round it).

**QD4s2. A portal into the same world.** The game has two (`global_markers`): 365 of 808886 in the Sightless Eye (929413), to the start 234762 some 350 m off, and one of 2146467 in Skovos (69068), to 253582. In a world of a fixed layout such a portal did nothing. Now it takes the hero to the start its `dwEntranceNameToFind` names (`world_gates.gd` inner_ends, `prologue.gd` _through_inner), once the ground there stands. Quest 593914 needs it between phases 382 and 247. Seen in the audit of the ways only, not in play.

**QD4t. A start that is a goal.** A quest whose first phase waits for the hero at the very marker it starts at (event 52 at `tMarkerHandleStartLocation`: 521679, "Return to Donan") begins where he is: he walks there, also when a cutscene ended the quest before (`prologue.gd` _start_is_goal). The jump to the start after a cutscene stays for the others (449298), under the loading picture until the ground there stands (OURS, rule `load.ground_wait`).

**QD4q. Barriers that no condition opens.** Vines shut the ways round Clocheen: in phase 180 of 535877 the steps to Arlo, in phases 85 and 88 of 526162 the pass to Airidah. What the files say:

- 789772 `QST_Scos_Hills_VineBarrier_Fog` ("Tangled Fog") is a door: `fGizmoStartsDisabled` 1 in its actor's record, invulnerable, no condition, no actor group. 789774 `..._Clear` ("Corrupted Roots"), mostly at the same place, is a `BreakableContainerGizmoData`: the hero can break it, with effect 657299 and sound 955716 at message 17. Both wear the prefab 789771.
- What shut the walk grid is the invisible body of the fog, 753235 `QST_Scos_Hills_FogBlocker` (a cylinder of 5 m). The vines are actors, which the grid leaves out.
- Links (`ptMarkerLinks`) name what belongs together. Arlo, 752705:49, is linked to the six barriers of Clocheen, their three fogs and their six roots. The barrier 533376:398 is linked to its second half (458), its fog (435, 471) and roots. Markers put down in one group share `unk_c339f69`, HYPOTHESIS: the nID of the group's marker (`eType` 5).
- The one phase of 535877 that ends by an event naming Arlo is 150, the talk with him. The next one, 153, sends the hero out to the remains, beyond the barriers. He came in from the north, which is open.

HYPOTHESIS: the server takes the fog away then, and leaves the roots to be broken.

Counted with `swsurvey barriers` over all marker sets: 774 markers of doors that shut a way, 357 of them for the player to open, 70 open, 14 named by a quest, 3 with a condition. The other 330 are opened by no condition and no quest directly: 124 are in an actor group (something calls them by it), 206 are not. Of the 206, 43 wear a prefab: 42 are 789772, in 533376, 703744 and 752705, and one is the door blocker of Duriel's hall (792353:1185). The rule is for those 43; the prefab is OUR line between them and the other 163, 133 of which are `DesignKit_InvisibleDoor`.

Each stands under a condition of its own (docs/09 W3p), its body is a wall of the walk grid, and with it go its fog and the fog's body. The roots stay in the way until the hero breaks them; their prefab goes 1.5 s later. All that went is kept in the save's campaign part (`lifted`). `quest_barriers.gd` lifts a barrier in two cases:

- HYPOTHESIS: a phase is over whose leading callbacks name a marker linked to it (Arlo). All that marker is linked to go together. A phase's end is noted in the frame it comes and kept till the next look: the look waits for the worker, and in a whole run of 535877 it met it free not once, so the hero stood shut in behind the fog in phase 153.
- OURS, for those nobody is linked to: the quest's goal lies behind it, that is when no way leads from the hero to within 3 m of the goal, one leads from him to within 8 m of the barrier, and one from the goal to within 8 m of it. The nearest goes, with those linked to it or grouped with it and those within 6 m. The minimap's mask cuts the walk grid, so a way up to the barrier is one the map shows. The look is taken twice, 2 s apart, and never while the grid is being made. It serves a game continued past the talk, too.

A barrier the quest names, by marker or actor, is left to the quest. The numbers are `world.barrier_*`.

Limits: the grid holds only the ground that stands, so a way round through ground not loaded is not seen. Two barriers one behind the other on one way are not opened by the second case.

`checks/check_quest_barriers.gd` walks both quests on the game's records: none goes in 129, 137, 142 and 150 of 535877 or in 82 of 526162; Arlo's six go after 150, 533376:398 in 85 and 88.

**QD4q2. The door of a boss's hall.** Its marker and its way: docs/09 W6v2. The records name no moment at which it opens: no phase, script, condition or actor group speaks of it. OURS (`quest_barriers.gd` door_in, rule `world.boss_doors`): it opens, for good and kept in the save, when no way leads from the hero to the present goal, one leads there from the start within, and he can come as near to that start as the door is from it and `world.barrier_beside` more. So it is the phase that needs the hall that opens it. A barrier of QD4q that would do is taken first. For Duriel: 792353:2, in phase 22 of 999342; seen in play. It opens for one who stands in the hall with his goal outside, too.

**QD4p. Whether each phase has somewhere to go.** `checks/audit_goals.gd` walks every quest of the campaign's chain phase by phase, without a window. For each callback that leads on it asks the play's own code for the place, in the world the phase is played in; worlds of tiles are laid with several seeds, and a place counts only if every seed has it, on a tile. It changes worlds by the ways that stand there. On build 3.3.1.74542 it looks at 1,516 phases of 189 quests, each world of tiles laid with two seeds, and finds a place for every one of them. It does not walk: that the hero can reach the place, and that the event is then told, is not checked.

What was found and is now a rule for every quest:

- *Rooms the layout left out.* See "A dungeon's own rooms" in `11_dungeons.md`.
- *A named set of a tile that no list of layers has.* `CSD_Skov_Athulua_AskariDungeon_BPMS` (2401650) and its like bear no scene's name, but the dependency table lists them under scenes. They are laid with that scene's tile. HYPOTHESIS: of several scenes among the world's tiles it is the one with the highest number, a copy made for the quest (2534890 and not `Forest_Skovos_NEW_01` for set 2531300).
- *A small set of no place.* A set the phase names, of no scene and no point, and no wider than one cell, stands in the last room: the boss's, else the farthest arena. OURS.
- *Who has no marker.* A fall told by an actor group leads to the nearest marker of that group, a spawner before a point; a talk that names only its speaker leads to where a layer has the speaker. A level area that no tile has leads to where the next phase leads, else to the last room. OURS.
- *A talk of nobody.* A phase that waits for a talk's beginning or end and names no speaker begins the talk itself. OURS.
- *A subzone's layer for a group.* A layer that a subzone lists under a condition not met is laid when only it holds an actor group the quest waits for (`quests.group_layers`). OURS.
- *From tiles to other tiles.* The ship of quest 2128116 is three worlds (2128109, 2246822, 2294170) and no portal joins them; HYPOTHESIS: the game's server moves the hero. OURS: when all that is left of a phase lies in another world and no way of these tiles leads there, the hero is taken over after `quests.carried_after` seconds (4). The way out still leads to the world outside. Not seen in play.
- *To a room of the same tiles that no way leads into.* The vault of Akarat (marker set 1698680: Neyrelle, the corpse, the way out) stands by itself among the tiles of world 1579814, and its set has a start of its own (`Start_Location_0`, actor 314), as the other four rooms of that kind there. HYPOTHESIS: the game's server sets the hero down at that start after Eru's rite (quest 1478621, phase 23 to 29). OURS: when the marker a phase goes on with stands in such a set, no way leads to it or to the start, and no shut door stands where the way ends, he is taken to the start after `quests.carried_after` seconds.
- *A room a quest names by its level area alone.* The Harbinger's arena in the tomb of Akarat (quest 1478621, phases 101, 111 and 35: area 1583540). A portal in one of the quest's other rooms leads within the world to that area and to the start 11421; the start stands in a layer made for this world on a tile of the world's pools. That tile gets a place by itself among the tiles (`world_gates.gd` `_area_visits`), and its volume of an alternate area is this area (`_name_areas`).
- *The boss of an area whom no layer places* (event 92). A level area depends on tables of spawns (group 84; their records are not in the client's files, only what they depend on), and those name marker sets. The set with a spawner of a boss stands at the area's place of spawn type `Dungeon_Boss`, turned as it is (HYPOTHESIS: for the Harbinger's set, 1760434, the trigger then comes to within 2 m of the middle of the arena). `SwStorage.area_sets`, `world_gates.gd` `boss_set`, `scenes.gd` `put_spawned`. Tables named by those tables are not followed.

- *The way back between tiles.* A portal "to the world one came from" leads back into the tiles he came from when the phase wants him there (2420637, phase 279), else outside. OURS.
- *A thing told by its actor alone.* A use that names an actor and no marker counts as hidden only when every marker of that actor is; then the first one's conditions are taken as held (2420635: the statues wait for a designers' variable). A used thing with no marker, after a phase that waited for a small quest's end, lies where that phase led (2498640). OURS.
- *Rooms told by a group or an actor in a named set.* The rooms a quest leads through are also found in the named sets of the world's tiles (2241168, 2250741).

*What stays unknown.* Records of group 83 are not in the game's files; only the dependency table tells what they list. Some list tiles and one "..._BPMS" set (HYPOTHESIS: the plan of a part laid by hand). Its markers are in the plan's own coordinates, and the places of the plan's tiles are in no file. So floor is laid under them (`11_dungeons.md`), but the rooms round them are not the game's.

**QD4o. The game's own list of ways.** `global_markers` (group 21, `GlobalWaypointData.arGlobalMarkerActors`) names every portal with its marker set, its world and the one it leads to, and every start (`eGizmoType` 20) with its name, `dwEntranceName`, and place. It has what no other record tells:

- *The set a way stands in.* The doors of the Orbei Monastery (609873, quest 447920), the Weeping Cairns (524795 and 1294529, 523697) and Zakarum's fort (774695, 605054) are in sets that no subzone lists and no quest names. The sets with a way from the quest's world into a world it leads to are now put down with its layers; each stands under its own condition (`world_gates.gd way_sets`).
- *Where one comes out.* A portal's `dwEntranceNameToFind` is the `dwEntranceName` of a start in the other world. So a world of a fixed layout can be entered too: quest 593914 goes from `Kehj_Hell` into the Sightless Eye (929413), entrance 233253 or 234762. The quest's plan is read again for that world, with the layers its subzones list for it (`prologue.gd _enter_fixed_or`). Played without a window: the hero comes out at (-567.4, 274.0), and phase 360's priest has his talk there. Going from a world of tiles into a fixed one other than the quest's own (1478570, phase 140) is not seen in play. Sets a subzone lists for another world only are no longer put down in this one: 808886 lay in `Kehj_Hell` at the Eye's own numbers. HYPOTHESIS: where no start has the name (237354, the hideout of the hired) one comes out at the start named 172, the `Start_Location_0` of the `(Entrance)` sets.

*Ways shut by their condition.* The way to the hideout (1382312, quest 1478570) asks for a later step of that very quest, those to the boat (2612815 `Generic_Never`, 2128115 a step of the next quest; 2324956) for never or for steps the phase in play is not at. (That into the vision of Lycander, 2152930 of quest 2401841, only seemed shut: its condition holds a `CampaignCallbackSubcondition`, read now.) In the game a script of the server's opens them. Here the way the phase leads to is open whatever its conditions; its portal is still not drawn, for opening `Generic_Never` would show everything else under it.

**QD4n. Marker sets nobody places.** A phase may name a marker of a set that is no scene's layer and that no record points to: `EliasPalace_MageHoldout` (577907:11, quest 574680, phase 49) and `EliasPalace_OverlookFight` (578414:23, phase 44). The rooms' own layers hold points (`MarkerLocation`, 41245) with an actor group; 147 such points stand in all layers. OURS (`world_gates.gd place_sets`): the set stands so that its actor of a point's group is on that point (`elias_boss` and marker 948397:209, both of 0xe6ca2955), else at the point of the layer another callback of the phase names, else at that marker; it is turned as the point is (or so that the actor looks as the point does), to the nearest quarter turn of the room. With this the trigger of 578414 lies across the passage to Elias' chamber, 17 m before him. Its foes are put down there when a phase waits for them. In the open world a set that all callbacks name in another world is not put down (it lay at its own numbers, near 0, 0, and led the hero out of the palace). The way out of the palace comes to entrance 11440 on a balcony (59.1); the hero is put on a floor at that height or below, never on the roof above it (`scenes.gd _not_above`, OURS).

**QD4n2. In which world a named set lies.** A set that is no subzone's layer and that the callbacks name in another world (`QuestCallback.snoWorld`) is that world's. A callback without a world says nothing of it: in phase 255 of 2560394 the hero's names the morlu's dungeon (2404968) and the three for Lorath at marks of the same set (2404975) none. Taken for this world's, the set lay near 0, 0 and drew the hero there instead of to the portal. Nine sets of seven quests of the chains are of this kind, all of them dungeons' (`prologue.gd` `_sets_elsewhere`).

**QD4n3. A world whose entering is only heard.** A callback of event 49 with `dwFlags` 1 and `eIndicatorType` 3, in a set that leads nowhere beside one that leads on, is no aim of the phase (`quest_runner.gd` `only_heard`). HYPOTHESIS, by the 26 phases of the chains that have one: nearly all name the world outside while the quest goes on within (2402623, phases 273 to 384). Taken for the way ahead it sent the hero out as he touched the memory.

**QD4n4. A talk in passing the phase waits for is heard out.** Such a talk is cut by the next one. One whose end (event 11) an open callback of the phase names is not: till it is over nobody is talked to and no other begins (2402623, phase 361: the line lasts 1.5 s). OURS.

**QD4i0. A talk whose beginning names with whom.** The end of a talk (event 11) usually names the marker of the one to talk to. Where it names nobody (`AllowAny`) and the phase also waits for the beginning of the same talk (event 10) at a marker, that marker tells who offers it: 1948790, phase 151, Lorath. Seen in 1 quest of the first 440.

**QD4i. A talk with one no layer places.** An event 10 or 11 may name only an actor who stands in a prefab nothing names: Elias, 812864 of 577901, whom phase 165 of 574680 has a talk with before phase 52 waits for his fall. The prefab is put down as the phase begins (OURS: where the phase before led, as for a foe), and nobody of it fights until a phase has no more talk with him.

**QD4g. A phase's countdown (event 66).** `ScriptEventParamGameTime.flTime` is the seconds left, 0 when it is over. Read from all quests: 306 phases lead on by it, and every one has bit 16 in `dwFlags`. The countdown's length is in no field that was found: OURS, `quests.timed_phase_seconds` (30), or the longest time the phase names. The main quests keep it as the small ones do: 574671 sits out three gusts of the sandstorm so (phases 443, 490, 492).

**Event 84 only shows the mark.** In the chains' 211 quests it stands in 113 callback sets, in 107 of them alone, and none of those leads on. In the two sets that lead on it stands beside a level area to be entered (event 50), and that decides.

**Layers of tiles.** Over the chains' 211 quests, 113 of the marker sets they name are layers of a scene ("scene (layer)"), 90 of them with a label (`MarkerSetDefinition.nLabel`); 260 are a subzone's. OURS: a label is on in a dungeon when the quest names its layer. The label is read from the marker set's record, because it need not be the hash of the layer's present name (787809).

**Ways into other worlds.** A portal's marker names the world it leads to: `ptPortalGizmoData[0].snoSpecifiedWorld`, with `eWorldToChoose` 7 at the entrances of dungeons and 0 at the way into `Frac_Underworld`, and with the level area behind it (`snoPortalDestLevelArea`). OURS: it is used by walking into its reach. A quest that starts in a third world (`snoWorldStartLocation`) begins there at once. A way stands only while the condition of its layer holds (`snoCampaignEnableCondition` of the marker set that places it): at Guulrahn's gate two ways stand in one place, the campaign's into 480664 (`Step_Basin (Guulrahn_02)`: quest 449298 under way in a private game) and the dungeon's into 708553 (`Step_Basin (Guulrahn_PostFlip)`: a public game). OURS: the way into the world the phase waits for is open whatever its layer says.

**Waves.** A spawner's record holds a whole wave: `tSpawnInitialDelayRange`, `tSpawnTimeRange`, `tSpawnQuantityRange` (HYPOTHESIS: the least, and what may come on top), `nSpawnMaxCount` alive at once, `nSpawnMaxGenerated` in all, and `fUseLinkedMarkersForLocation` for the places. In quest 480289, phase 149, four spawners inside a prefab of the room put out the 30 monsters asked for. HYPOTHESIS: with `nSpawnMaxCount` and `nSpawnMaxGenerated` both 0 it is one lot and no waves (quest 1191367: three places, one helper each, every other number as the spawner's own record gives it). Ours: where the phase counts more kills than there are spawners, another lot comes once the last has fallen.

**A next quest in the same world.** It goes on in the loaded world: the marker sets it names are put down in play, and a level area (event 50) counts only when the hero stands in it.

**A small quest's own scene.** Of the 73 small quests the chains' quests wait for (event 41), 50 or so have exactly one standalone marker set (no "(" in its name) with a marker whose `snoname` is the small quest itself, beside its triggers, spawners, boss and summon points: 976891 stands in 976954, 789399 in 571490. No world and no scene names such a set, so the server puts it down. OURS: when the quest starts and nothing loaded holds its marker, the set is placed, unturned, with that marker in the middle of the level area its phases name (events 50 and 72), as the scenes' area grids show it, else where the main phase leads. The main phase, if it names no marker, then leads there.

**A group that fell too early.** A phase may wait for the fall of an actor group (event 45) that the hero has killed before the phase began: 1046105 in Guulrahn, phase 40, whose man eaters can be reached before the trigger of phase 0. OURS: when no spawner puts such a group out again, its fall counts then.

**Foes and triggers no layer places.** OURS: a monster a phase wants dead (event 0) and nothing places stands `world.foe_alone_distance` metres (6) from the phase's place, as many of them as are still needed (`nNeeded` less those counted and those standing).

**A boss's turns.** Four quests of the 3,750 (976891, 1032731, 1634117, 1700753) wait for the messages `EVENT_BOSS_PHASE_TRANSITION` and `EVENT_BOSS_DEFEATED` with the boss's actor (event 36). In 976891: two demons, the boss's turn, three demons, his turn, five demons, his defeat. OURS: his life is cut into as many equal parts as there are turns and the defeat; it falls no lower than the part the quest has come to, and reaching it in the phase that waits for the turn is the turn.

**Event 8 in a set that leads nowhere.** 1478609 phase 51 goes on by the end of a cutscene's talk that names nobody to begin it; Urivar's share of life (0 to 5) stands in a set with no way on. He is a foe in that phase, does not fall below 5, and the talk begins then (`life_calls_talk`). OURS: no record joins the two.

**Event 72, an area left.** 61 of its 91 uses in the chains' quests name the fight's own area: the hero ran away and the fight starts anew. 30 name any area (`AllowAny`); such a one is not counted when the foe the phase waits for stands in none of the areas left, nor (OURS, rule `quests.fight_left_from`, 32 m) while he is beside the hero: the arena of 1949827 has places of no area in it, and the fight began anew at each step there.

**Markers of a scene's own layers.** A quest may name a marker of a layer that belongs to a scene, not to the subzone: the first tablet of 536348 is marker 626 of `Sanctuary_Eastern_Continent_N18_E04 (Merged_Props)`. Its position is the scene's; `world_gates.gd` `scene_markers` puts it through the scene's place in the world.

**Event 10, a conversation begins.** Told when a talk opens, with the conversation and the marker of the one who speaks. A phase that waits for it needs the talk to have begun, not to have ended; only a phase that waits for event 73 starts a cutscene.

**Out through a door.** A phase may end a quest inside a dungeon while the next quest of its chain starts in the world outside, with an opened door between (486212, phase 96, to 486214). OURS: the way out lies 4 m behind the door last opened, and leads to the next quest's own start.

## QD3. Callback sets, objectives and links

A phase holds 0–26 **callback sets** (27,324 in all); 5,970 phases have more than one. A set holds:

- `arCallbacks`: the **objectives** (31,595 in all, at most 29 in one set);
- `ptLink`: zero or one link, `eLinkType` always 1, with `dwDestinationPhaseUID`;
- `tFirstTimeReward` (a reward; balance type `TrackedReward`) and `bGiveFirstTimeReward` (599 sets), `snoFirstTimeRewardDisplayItem`, `arQuestItemsToRemove` (324 sets).

HYPOTHESIS, from the examples: a set is one way out of its phase. When all its objectives reach their counts, the quest goes to the linked phase. Sets with several objectives (eight marker events in one set of 1004266, phase 34) fit this reading.

**Links.** 12,502 links, all to a phase of the same quest; 53 point back to their own phase. 270 quests have a cycle (a phase that can be reached again). 14,822 sets have no link. HYPOTHESIS: such a set ends the quest or only moves a progress counter; this is open.

**Reachability.** Starting from the `eType` 1 phase (or, without one, the first phase in the array) and following links, 7,146 of 19,829 phases are not reachable. Most are `eType` 3 (4,213) and `eType` 2 (851), which links never target, and 1,991 are `eType` 0. HYPOTHESIS: the game enters those phases directly (on completion, failure, or a jump that a script or another quest makes), not through a link.

## QD4. Objectives

An objective (an element of `arCallbacks`) has:

- `dwUID` (shares the numbering with phases and sets inside the quest: phase 0, set 1, objective 2 in 1943562);
- `nNeeded`: how many times the event must happen (1 in most; 3 and 4 in two objectives of 1004266);
- `snoWorld` (12,154 objectives), `arLevelAreas` (5,391), `arSubzones` (1,029): where it counts;
- `eIndicatorType` (how the map shows it), `eProgressDisplayStyle`, `tRegionDefault`, `arRegionOverrides`, `vecPositionOffset`;
- `tScriptMessageMap`: the event that counts.

**Event map.** `tScriptMessageMap` has `eEventType`, `snoCondition` (1,513 objectives, a group 51 condition that must also hold), `flCooldownSeconds`, `dwListenerFlags`, and `arEventFilters` (56,842 filters, up to 4 per objective). A filter has `tKey` (a hash naming the event's parameter, e.g. `52bb1af3`) and `pMessageFilter`, a polymorphic one-element array that says which values pass: `ScriptEventParamAllowAny` (12,856), `Player` (8,947), `MarkerHandle` (6,632), `Self` (5,902), `Actor` (3,655), `String` (3,316), `ActorGroup`, `Conversation`, `LevelArea`, `Quest`, `Item`, `World`, `Subzone`, `GameTime`, `TimeInterval`, `FloatRangeEntered`, `MonsterRarity`, `Power`, `Achievement` and more (57 types). The type names are those of the type table; the `ScriptEventParam` prefix is left out below.

**Ways out behind a designers' variable.** OURS: a portal's `snoPhasingVisibilityCondition` may ask for a variable the server sets (`GameVariableIsSetSubcondition`: condition 977163 of portal 341 in marker set 1017192, the way out of the vision of Sescheron). Such a way out stands open, and its conditions hold, while the quest's phase leads to the world it goes to.

**Living barricades.** A monster's record whose collision is a box (`eType` 1, `eCollisionShape` 2, `eNavBehavior` 1: 1005874, 976098) shuts the way until it has no life left: it is neither walked through nor evaded through. The pillar of the Temple of the Deathspeaker (1250766, box 2.6 x 3.6 m) is one: it stands in the only way through its hall (tile 952268), and on some layouts (seed 1) the way to two of the three Echoes leads there; on others it does not. A blow opens the way; its fall lays no floor in our walk grid, where the rubble under it is walked on already. HYPOTHESIS: the small quest beside it (1254475, event 0 of the pillar) opens the four invisible doors of its group (`0x08886ec2`, prefab 1254477); ours do not stand, so nothing waits for them.

**Event types.** 81 values of `eEventType` are used. Their names are not in the client files we read; the meanings below come from the filters each one carries (HYPOTHESIS):

| eEventType | Objectives | Usual filters | Reading |
|---:|---:|---|---|
| 74 | 5,700 | none | a step with nothing to wait for, or one the server completes |
| 36 | 3,325 | String, AllowAny | a named script message |
| 52 | 3,212 | MarkerHandle, Player | a player reaches a marker |
| 32 | 2,857 | Player, MarkerHandle, Actor | a player interacts with an actor or marker |
| 11 | 2,420 | Conversation, MarkerHandle | a conversation ends |
| 0 | 2,100 | AllowAny, Actor, ActorGroup | an actor dies (kill objectives) |
| 41 | 1,071 | Quest | another quest completes (checked on 1004266, phase 3: the required quest) |
| 50 | 754 | Player, LevelArea | a player enters a level area |
| 89 | 742 | Actor, MonsterFamilyArchetypeRarity | HYPOTHESIS: the same death as event 0, told to the hero who had a part in it; counted so |
| 66 | 673 | GameTime | a game time is reached |
| 13 | 514 | TimeInterval | a timer runs out |
| 18 | 430 | Item, Player | an item is had: picked up, or given by the thing that is used |
| 23 | | Item, MarkerHandle | an item is bought from the vendor at the marker (654109 phase 5, whose text says "buy") |
| 10 | | Conversation, MarkerHandle | a conversation begins |
| 42 | | none | so many events of the phase's callbacks of flags 4 (QD4a) |
| 5 | 659 | Actor or ActorGroup, AllowAny or MarkerHandle | a foe has come out of a spawner: who, out of which (449617 phase 39) |
| 45 | | ActorGroup | the last living member of an actor group falls |
| 46 | | ActorGroup alone | a whole actor group is gone; told together with 45 (551991 phase 61: two barricades) |
| 92 | | World, LevelArea | the boss of the level area is beaten (HYPOTHESIS: 5 of its 7 uses in the `QST_` quests read name an area ending in `_Boss`); an area the world of tiles has no volume of is taken to be where the boss fell (ours) |
| 51 | | MarkerHandle, FloatRangeEntered | the player comes within a distance |
| 78 | | MarkerHandle, Player | a gizmo is used, as 32 (HYPOTHESIS) |
| 49 | 479 | World, Player | a player enters a world |
| 87 | 381 | Subzone | a cellar or a dungeon done (QD10) |

**QD4zi. The way into a world and the world entered.** The last phase of 1478570 (140) waits for a rope to be used (event 32, by an actor group that no layer places) and, in a set beside it, for the hero in the mercenaries' hideout (event 49), whose `unk_9c1ea4f` names the rope's callback. HYPOTHESIS: the world entered tells that the rope was used; it is counted then (`led_in`). Of the 479 callbacks of event 49 in all the quests this is the only one that names a use.

**QD4zj. A foe no record places, by a marker over the floor.** The marker the same quest names for the nangari (phase 145) hangs 7 m over the room, by a bough. OURS: such a foe stands where the hero's way towards the marker ends.

**QD3t. The numbers and names in a goal's line.** Written in the quest's texts in any case: `{DONE_OVER_NEEDED}` (807 lines of 3750 quests: "1/3"), `{LEFT}` (335), `{DONE}` (88), `{NEEDED}` (54) from the callback's count and `nNeeded`. A placeholder with a name of its own (`{ITEM:x}` 216, `{WORLD:x}` 109, `{icon:x}` 180) is told by that name and has no entry in `arSnonameTokens` (368502's line has `{ITEM:..Key}` and `{GIZMO}` and one token, the gizmo's); only the plain ones (`{MONSTER}`, `{LEVELAREA}`, `{GIZMO}`...) take the tokens, in their order. The line is told again whenever its number changes. Check: `check_quest_events.gd`.

**QD4a. A counter over several callbacks (event 42).** A callback of event 42 has no filter. It counts the events of the phase's callbacks whose `dwFlags` hold 4. Read from all 3750 quests, 362 such counters: with that rule 135 need exactly as many as their callbacks give together, 209 fewer, 8 more, and 10 have none. `unk_9c1ea4f` only names the callback on whose line the progress is shown (HYPOTHESIS): 485695, phase 139, needs 3, has three papers to read (event 32, flags 4) that name nothing, and a sphere to enter (event 52, flags 35) that names the counter; 1004262, phase 14, has three finds with the flag that name nothing of the phase and three without it that name the counter. HYPOTHESIS: a callback counts up to its own `nNeeded`, or without end when its flags hold 1 too (the 8 that need more than the sum all have such callbacks). OURS: a counter with no callback of the flag 4 in its phase counts those that name it (3 of the 10 have such); with two counters the named one counts. OURS: a counter fed by the falls of groups alone is full when all who bear them have fallen: 652439, phase 338, asks for 75, and 12 things in all its layers bear its two groups; what one of them is worth was found in no field. The viewer writes `{DONE}` and `{NEEDED}` into the header.

**QD4a2. What one event is worth.** 2264776, phase 227, fills a bar of 1000 (`eProgressDisplayStyle` 1) by the fallen of four groups, one each by their records: a gate of the morlu, those round it, their barricades. There are not a thousand of them, and no field of quest, marker or actor tells their shares (nor the table DesignerVariableProgressBars, 1878664). OURS: the bar's set also asks for 5 of the gates, the same filter as one of those that feed the bar; so a gate is worth 1000 / 5, all else one. Of the 17 bars of 50 or more in the 3,750 quests only this one has such a neighbour (`quest_runner.gd` `worth`).

**QD4b. A place told by an actor group.** Events 52, 60, 32, 78 and 84 may name a group (`gbidActorGroup`) in place of a marker: the place is a marker of the layers read whose `ptServerData[].arActorGroups` holds it (phase 149 of quest 577793: a trigger of 8 m in the layer of an arena). The viewer takes the nearest.

**QD4c. Signs.** A gizmo of type 98 (`SignGizmoData`) shows the text `NoticeSignText` of its own string list, in the window 522411 (Signs).

**QD4d. Things a phase waits for that no layer places.** A use (events 32, 78) or a talk may name a group that only a spawner carries (`SpawnerGizmoData.arActorGroups`: the corpse with the key, phase 419 of 447920): the viewer lets that spawner put its actor out when the phase begins. A `Carryable_*` actor used in a phase and placed by no layer (the skull, phase 425) lies where the phase before led (OURS: in the game the corpse drops it).

**QD4f. Doors kept for a quest.** A door's marker may say `ptMarkerBaseGizmoData.fQuestRestricted` 1 and carry a group (the three doors of the monastery's cloister, group 0x8c3dcecd). No record says when they open; the server's script does it. OURS: a thing put into its holder (an actor of `eActorGizmoType` 95, `Receptacle_*`) opens those of its own layer.

**QD4g. An item a fallen one leaves.** Event 18 waits for an item. In 9 of 3750 quests the phase that waits for it follows a kill (event 0) or the fall of a group (45): the key of the jailer in Guulrahn (449298, phase 119 to 138). No record seen says where such an item comes from. OURS: it comes with the kill. The same holds where the item is waited for beside the end of a small quest that was a fight (event 41 and 18 in one set: 1478607 phase 322, the key after the ambush 1903544; the spawner of its last foe, 1903533:6, has a `snoTreasureClassOverride` of its own, 1914805, no record of which was found).

**QD4g2. Waves of a small quest.** Several groups' falls (45) shown in place of one message (`unk_9c1ea4f`) in a phase of a small quest are asked for one after another, in the record's order (HYPOTHESIS: the server switches their disabled spawners on so). The message is told once none is left, and not while foes are being put down (OURS, at most `quests.side_spawn_wait` s).

**QD4j. An area that begins past the phase's place.** A dungeon may have another door in the open world than the one one came in by: 534641, `CSD_Scos_Hills_WeepingCairns_Exit`, holds a portal to 522978 that is never shown (`Generic_Never`) and a start 2.5 m beside it, on the Wailing Hills. HYPOTHESIS: one who leaves in a phase that waits for that area comes out there (`world_gates.gd` `back_door`). Event 50 waits for a level area. In the open world the place the phase keeps may lie outside it: 523697, phase 208, keeps the door of the dungeon, and the area 752911 begins further on, on its scenes' own grids. The area begins 5 m from the door, behind a rock. OURS: the hero is led on to the place of the area that is nearest by the way there, as the minimap masks show it (`far_way.gd` `round_about`). Where the masks show no way to it within `quests.area_way_reach` metres, the area counts as entered.

**QD4h. A kill told by a marker.** Event 0 may carry a `MarkerHandle` (52 of 3750 quests): the foe that this marker placed (449298 phase 149, the weak wall 892551:3).

**QD4e. Where a small quest of a dungeon stands.** Event 41 names a quest. A layer of a tile places it, or places the marker set made for it, and carries the dungeon's name: `Zak_Mona_EW_POI_HoldoutTunnel_01 (CSD_Step_Orbei_OrbeiMonastery_SermonHall)` places `DOV_Orbei_SermonHallWaves`, which holds quest 563651. The viewer lays that tile among the quest's rooms, after those the quest comes to earlier. OURS: when the small quest is done the doors of its set open (the server's script does it in the game). Without such a layer its set is put down where the phase leads, or by the next paragraph.

**QD4e2. The layers named after the world.** A tile's layers may carry the dungeon's own name, `Hawe_Swamp_SE_01 (CSD_Hawe_Verge_CorrosiveSwamp)`. Two rules read them (`world_gates.gd`, `world_layers`):
- An actor a phase uses or talks to, whom neither a set the quest names nor one of its twins holds, is looked for in them, and the tile becomes a room of the quest. Phase 158 of 589546 has the hero use the lotus 808938; it stands in the layer 603058 of `Hawe_Swamp_SE_01`.
- OURS, no record says it: a small quest a phase waits for (event 41) that no layer places is fought where a layer named after the world lies on an arena tile of its pool and holds something; its marker set is put down in the middle of that layer's markers. The maggots' nest (810088, set 810079) comes to `Hawe_Swamp_N_Arena_01` by layer 1007758, the only one that fits there. So do the fights of the Horadric Vault (2410909: 2480286 and 2479930, one after the other), at `Mage_Halls_S_Arena_01` by layer 2478438. The height is the median of the markers', since a layer may hold one far under its floor. Where several fit, the one with the most markers is taken and the log says how many there were. The rule `world.small_quest_arena` turns it off.

**QD4zs. Fields read last.** (Counts are of all 3,750 quests.)
- `tRegionDefault` (2,734 callbacks), or the first `nValidRegionOverrides` of `arRegionOverrides` in its stead (775): where the thing is to be looked for on the map, in the callback's `snoWorld`: `eType` 1 a circle (`vCenterPos`, `flRadius`, 12 m in most), 0 a polygon (`vPolygonPoints`). The small map shows it for a callback of `eIndicatorType` 1, and for one of 2 whose marker is not known (HYPOTHESIS). Colours ours. OURS: a phase that names no place otherwise (509 have a region, no marker and no place kept) leads to the region's middle, until something nearer the truth is known.
- `arQuestItemsToRemove` (324 sets): these things leave the bag once the whole set is had, whether or not the set leads on.
- `flCooldownSeconds` (185 callbacks, 0.05 to 180 s). HYPOTHESIS: after an event the callback counts no other for that long.
- `snoHeaderDisplayCondition` (132): the callback's line stands only while it holds; then the next one's does.
- `snoPlayerAttachCondition` of a follower's phase (80 of 1,302). HYPOTHESIS: while it does not hold he goes with nobody: he waits at his marker, or is not there yet.
- `dwAlternateTextPhaseUID` (209 phases of 79 quests): the phase whose `Phase%dDescription` the quest log shows for this one; the phases keep their own lines. Not used: there is no quest log here.
- Not used: `eProgressDisplayStyle` (332) and the other fields of an event's bar; `snoStartCondition` (278) and `arRequiredCompletedQuests` (173), which say when a side quest is on offer: none can be taken here yet; `dwListenerFlags` 8 (410) is not understood.

## QD5. Quest chains (group 96)

A `QuestChainDefinition` has:

- `arSteps` (211 steps in 93 chains, up to 13 in one): `snoQuest` and `dwID`; every step's quest exists in CoreTOC;
- `eQuestChainType` (1: 72 chains, 2: 22);
- `arRequiredCompletedQuestChains` (76 links in 70 chains): the chain graph;
- `snoSubzone`, `vecMarkerLocation`, `vecFlipLocation`, `dwPortalPortToDestination` (88 chains have −1);
- two unnamed arrays of subzones (`unk_87e63cb`, 110 entries; `unk_ae5705a`, 132) and two flags (`unk_2feafdd`, `unk_38d32f4`): which lands the chain makes public at its end and private at its beginning (`11_conditions.md`, "A private and a public game").

**The campaign's order.** Type 1 chains are the campaign's, type 2 the strongholds'. Following `arRequiredCompletedQuestChains` gives one order: the prologue (7 quests), Kyovashad, then three acts in any order (Fractured Peaks, Dry Steppes, Scosglen), which all have to be done before `Conv_Kehj1`, and from there a single line through the rest of the campaign and both expansions. `viewer/quest_chains.gd` follows it; which of the three acts comes first is the player's choice in the game, and the lowest id in ours.

## QD6. What a re-implementation needs

The client files hold the whole quest graph: phases, the ways out of each phase, what each objective waits for and how many times, where it counts, the conditions and the rewards. The game keeps quest progress on its servers and decides there when an event counted. A re-implementation runs the graph itself: it raises events (kill, reach a marker, end a conversation, complete a quest) and moves the phases. The open points above (sets with no link, phases that links never reach, the event names) are the parts to settle by watching the game played, not by reading its memory or traffic.

A group counts as fallen when all that are left of it are beyond harm (no life by their records). 1624520 phase 146 waits for a group whose spawner puts out the boss and, beside him, a likeness that only comes in (2010131) and cannot be struck. OURS: the likeness goes with the group.

A phase whose every link lies in one other world leads to the way there, though a callback that leads nowhere is still open here: 1478570 phase 131 waits for Eru at a mark beside the stairs (no link) and for Eru at a group in world 1707184 (link).

## QD7. Reader

The generic record reader (04) reads both groups. `swsurvey quest <id>` prints a quest as phases, sets, links and objectives with their event types and filters. `swsurvey quests` gives the counts above and the graph checks (links, reachability, cycles) over all quests and chains.

## QD8. Quests beside the campaign

**Which they are.** `eQuestType` 0 and `ePlayerQuestType` 0, in no chain: 504 quests (the bounties are 0 and 1). Their taking is all in `QuestDefinition`:

| Field | What it says |
|---|---|
| `snoStartCondition` | holds, or the quest cannot be taken (`Level28Plus`, `Campaign_Public`) |
| `arRequiredCompletedQuests` | all of them done, or it cannot be taken |
| `arQuestPhases[].eType` 1 | the offer: 326 of the 504 have one phase of this kind, none has two. Each of its callback sets is a way to take the quest, and its link leads to the phase it starts in (400 of 418 to the one with `dwFlags` 2) |
| `fPrioritySideQuest`, `ePrioritySideQuestType` | which entry of `GlobalUIData.arPrioritySideQuestIcons` marks it: 1 the season's, 3 what unlocks a feature, 4 the campaign's |
| `tRequirementsToBeActive.arSeasons` | the seasons it belongs to (101 quests) |

The offers' callbacks: a talk had to its end (event 11: 251), another quest done (41: 64), an item had (18: 44), a thing read (83: 26), a land entered (75: 6), a thing used (32: 5), and nine with the events 10, 23, 28, 36 and 49.

- 23 (1076991, 1255716): a thing handed to someone. HYPOTHESIS: to use the one the callback names, with the thing in the bag, hands it over; the thing leaves the bag.
- 28 (2363202): an achievement earned (`snoAchievement`), also one earned before.
- 49 (2059544): a world entered (`snoWorld`, else by the callback's condition alone), also when the hero is in it already.
- 36 (five quests): a message of the server's. It stands beside another way in all five, and never comes.

Of the 178 without an offer 61 have a condition, 37 quests before them, 1 both. HYPOTHESIS: these begin by themselves as soon as that allows (the quests of the classes). But the condition of 22 only forbids: every leaf of it is negated (`QST_TormentUnlock_StartCondition`: its own hidden achievement not earned). It holds for every new hero and tells no time. Those, and the 79 with neither, are begun by the server's script, and never begin here.

**Who gives it.** The marker or the actor of the talk's callback, and the conversation. Half the sets the givers stand in are listed by no subzone; `side_play.gd` has those of the quests open now put down in the lands the hero is in. Over the giver stands the game's sign 154581 `NPC_SideQuestAvailable`, by the quest in play 166878 and 156486. No field was found that names a plain side quest's picture on the map: a blue diamond, OURS.

**Played.** `quest_offers.gd` holds the rules, `side_play.gd` plays by them, the progress is kept in the hero's book (`quest_ledger.gd`) and told to the conditions.

- The side quests taken and not tracked go on beside the one in play (`quests_beside.gd`), each with its own phase and counts, written into the book at each step, so the save has them all. They hear the same kills, talks, messages, places and made things; a foe two of them ask for counts for both. What they see for themselves: the markers reached, the things used, what is in the bag.
- No limit on how many: no field of `QuestDefinition` or of the globals names one. `GlobalQuestData` has two numbers that are not understood (`unk_68fb226` 40, `unk_b9a39cb` 10), and we set none of our own.
- OURS: a quest beside stages nothing. A phase that needs foes called, a cutscene, a countdown, an escort or a message of the server's waits until the quest is tracked. The campaign's quest set aside waits as a whole, and a stronghold's goes on in its land alone. Rule `quests.side_together` off: all wait, as before.
- OURS (`quests.side_tracks_new`): a quest taken by an offer is tracked at once; when it is over, the campaign's goes on.
- OURS: another is tracked in the open world alone, with no talk, cutscene or change of world under way; asked for before, it waits.
- A quest that names no start world (1082338) is played in the one it was taken in.

**The journal** (`ui_journal.gd`, key `panel.key_journal`): the template `Journal_Template` of dialog 4015, its rows `Quest_Template`, words of string list 4147; the record's five tabs. OURS: a click tracks, two with the right button give a side quest up, the quests done stand below the others.

**Strongholds** (`eQuestChainType` 2): one quest each, with no offer and no condition. HYPOTHESIS: it is under way while the hero is in the chain's `snoSubzone` and it is not done. It begins on his coming there (unless rule `quests.strongholds_won` counts all as won), and out of that land the campaign's goes on. Four of the 22 have been played by the bot from their first phase to their end with no help: Kichuk (1573729), Túr Dúlra (577936), the Temple of Rot (479411), Kor Dragan (652439). They showed what was missing:

- a stronghold whose quest is in play does not count as won, or its land is public and its people are not there;
- the sets of its small quests stand in its private layer 1587899 as prefabs; a second copy of one was put down 40 m off, for only layers with a quest's label were looked at;
- what a small quest's own set puts in the way stands while that small quest goes (`09_world.md` W3v): the caves were shut before phase 263 sends the hero in;
- a layer no subzone lists, with a condition of its own, holds the boss's small quest (1667659, "Naha_CMP_Kichuk (CMP_BossFight)", 120 m from the phase's people): it is put down when the phase wants that small quest and the condition holds;
- OURS: a message that leads on waits for the hero at the place the phase shows also where the map shows that place's region (`eIndicatorType` 1, 22 phases): "BossFightStarted" of phase 174 came while he was 120 m off;
- a kill may ask for the rank of the fallen (`ScriptEventParamMonsterRarity`, `eSpawnMonsterRarity` of the spawner or else `eOverriddenMonsterRarity`): 4 ends the boss's small quest 1515673;
- the goal of a phase that asks the hero to come near one of a group (51 with a group: 577936, phase 138) is the nearest marker of that group;
- the region of the map of what leads on is the goal before a mark that is done with (479411, phase 91);
- HYPOTHESIS: a thing to be used (32) that breaks is used by being broken (the gate of 479411, phase 91);
- a phase come to again (a fight that begins anew when its area is left, event 72) asks for its foes again; OURS: leaving does not count while the foe is still being put down (632621);
- HYPOTHESIS: where a small quest begins a countdown (`dwFlags` 16) that leads to its end, the message that leads the quest beside it to a countdown of its own is told then ("CaveEscapeStarted", phase 168 to 244).

**Limits.** An offer by a message of the server's (36) never comes. A quest in another world than the hero's moves him there when it is tracked.

Checks: `checks/check_quest_offers.gd`, `checks/check_place_fields.gd`, `checks/check_journal.tscn`; in play `--bot-takes=<quest>` has the bot take one.

## QD9. The rarer fields

All 3,750 records were read for what else they fill. What the player uses:

| Field | Quests | Use |
|---|---:|---|
| `snoWorldDevStartLocation`, `vecDevStartLocation`, `tMarkerHandleDevStartLocation` | 574 to 603 | where a quest that names no start world begins when it is asked for by itself (all 384 side quests that have them). HYPOTHESIS: the makers' own start is a fair one |
| `gbidPrefabScopedActorGroup` of a callback's filter | 298 | a group of the quest's own prefab. The same name stands in many marker sets (0xc61b586a in some 60 small events), so it is the one in the set of the quest's own marker; the spawner names it in `arPrefabScopedActorGroups`. HYPOTHESIS: events 47 and 48 are for these what 45 and 46 are for the other groups |
| `arQuestItems` | 210 | the quest's own things. OURS (`quests.items_go`): they leave the bag when it is done or given up, but for one that a quest still to come lists too |
| `dwAlternateTextPhaseUID` | 79 | the phase whose `Phase<dwUID>Description` tells a phase that has none (the tip of the journal's row) |
| `szArchetype`, `eOptionalRarity` of a kill's filter | 30 | the kind and the rank of the fallen, beside the family |
| `nPhasePreloadDepth` | 4 | how many phases on the foes are read ahead; OURS: one where it is 0 |
| `dwValue` of a filter of event 12 | 10 | the line (`dwNodeID`) of the conversation named beside it: 11 of the 12 callbacks name one that is there, one has 0 (taken as any). The event comes as the line begins |
| `snoCrafter`, `snoItemType`, `snoRecipe`, `snoAchievement` of a filter | 3 or fewer each | what was made and where (events 24 and 97, HYPOTHESIS), what was earned (28) |
| `dwForegroundProgressBarSourceCallbackUID`, `dwBackgroundProgressBarSourceCallbackUID`, `flProgressBarFlashThreshold` | 101 phases name a callback | the two bars under the objective (`quest_bars.gd`, the tracker's `objectiveProgressBar` and `objectiveProgressBar2`): a count by `nNeeded`, a wait by its time. HYPOTHESIS: the foreground's is the first, and it blinks from the threshold (0.9) on. Some name a callback the record has not: no bar. Rule `hud.quest_bars` |

**A counter behind hidden callbacks.** Phase 153 of 535877 goes on by a counter (event 42), and what feeds the counter are kills whose callbacks are hidden (`dwFlags` 4). Where the callbacks that are open are fewer than the counter needs, the hidden ones that feed it count as open too, and so the foes of the layers that wait for them stand (`quest_conditions.gd` `to_open`).

What it does not, and why:

- the bounties' and the server's bookkeeping (five of the bounties' fields are used now, QD10): `dwRegionSourceCallbackUID` (590, mostly bounties; 346 name a callback that is not there), `eSimQuestPhase` (603), `eInstanceQuestType` (584), `gbidSurveyType` (291), `eEventQuestType` (188), `eVignetteType` (317), `gbidZoneEventConfig`, `ePersistentEventType`, `gbidPartyFinderTag`, `dwRestrictions`, `hLimitedTimeEventIcon`: bounties, surveys and parties are not played;
- `flParticipationRadius` (3,749): who of several players has a part in it; here there is one;
- `eProgressBarSource` (1 on 79 of 31,595 callbacks, else 0): no meaning found;
- a filter's plain number (`dwValue`, 53) at the other events: what each counts by it is not worked out. Still to do;
- eight fields without a name (the most in 226 quests): no meaning found.

## QD10. The whispers

The tasks of the Tree of Whispers are quests like any other: 1,246 of them (1,259 entries in `GlobalBountyData`). Each has phase 0, one phase with the task, and an end phase. Which are on: `11_conditions.md`. `whispers.gd` plays them, in a book of their own, kept in the save's part `whispers`.

| Field | What it gives |
|---|---|
| `snoBountySubzone` | its land. HYPOTHESIS: a foe counts only when slain there |
| `snoBountyDungeonSubzone` | the cellar or dungeon of the task; its `snoPrimaryWorld` is the world |
| `vecStartLocation`, `snoWorldStartLocation` | its place on the map |
| `gbidBountyDefinition` | the kind: hash (h * 33 + c) of a name in the table `BountyDefinitions`, with `dwBountyPoints` (the Grim Favors: 1, 3 or 5) and `hIconNormal` |
| `eBountyType` | 7: the task's place is a cellar |
| `eBountyTier` | where the table has no such kind: `GlobalData.arBountyMetaProgressValues`, the same 1, 3, 5 |
| `GlobalData.dwMaxBountyMetaProgressPoints` | 14: no more favors are kept |

**Which can be done.** Those where every step from the first phase to the end is of a kind that happens here (`can_be_done`): 1,097, two of which are never offered (below). The other 149, by their names: 54 of the Helltide's seasons, 80 of other seasons, 11 patrols, 2 of the fields of hatred, 1 of the Pit and 1 hunted one.

| Waits for | Why not |
|---|---|
| a message of the server's (36) for a patrol or another thing of the script's | nothing here sends it |
| 86, six of them | the Realmwalkers of a season |
| what belongs to a season or to the fields of hatred | neither is played |

**The hunted (108).** The message they wait for (36) names a marker of 1207017, a template: a switch, two waves and the hunted one, with a quest of its own (1206957). Who comes stands in the sets made of that template. HYPOTHESIS: which of them is a whisper's is told by the names alone (the quest `Bounty_Assassinate_Tier1_Scos_DrownedRanged_Refactor`, the set `..._Scos_DrownedRanged`): 90 have a set of the same name; for the other 18 the same foe of another region or one of the same region is taken (OURS). 1000625, of one whisper, is another template and is not done. OURS: the whisper is silenced when that quest is done.

**World bosses and legions (86, 19 of no season).** Each starts at the marker of such an event (QD12). Two of them are never offered: who would come there is in no record.

**The Helltide's (20 and 36).** Cinders got, by the purse; and falls of its foes. HYPOTHESIS: a message counted many times over beside falls that lead nowhere (`HelltideDemonKilled` beside demons and Fallen) is sent by each of those falls.

**The tree.** The quests `Bounty_Meta_Quest*` name who takes the favors: the tree and its crows, each with talk 597613 (event 10). Ten are needed; only the texts say so (594256 `Callback50Header`, string list 375854), so the number is a rule (`whispers.needed`). After the talk the tree's quests count as done (event 41) and the message `BountyMetaQuestCompleted` is sent, which the opening quest waits for.

**Local events (85, 177 whispers).** Each names a level area; an event done there silences it (QD11). 152 begin (`tMarkerHandleStartLocation`) at the very marker of an event's place, the other 25 at a marker of their own. OURS: as long as the whisper is on, an event comes there.

**The harvest (60).** Phase 5 asks for 100 of the item 1270019 (event 19), which the texts say any slain foe gives. Phase 31 waits for a quest of its own (41): `Bounty_Harvest_Controller_*`, whose marker stands in the marker set the whisper's callback 46 names (1005007), or, for the eleven "_Plusup" that name none, in the prefab that holds it. The set has the altar, a switch linked to that marker, and a spawner; it stands at the whisper's place. The controller's first step waits for a message (36) told by the linked thing, HYPOTHESIS: sent as the altar is used; then its foes are to fall. OURS: how many motes a foe gives (`whispers.motes_each`).

OURS, in the server's place:

- a whisper that is on is taken by itself when the hero comes into its land, and is over when others are dealt;
- a cellar is done when its foes have fallen and `whispers.cellar_quiet` seconds have passed (HYPOTHESIS, from 1063184 `OWC_Cellar_Generic`, which ends so); a dungeon when a foe of a boss's rank falls in it;
- gold and experience for each favor (`whispers.reward_*`): the texts name both, no record has an amount;
- all the favors are given at once; the hero chooses among three caches (`whispers.caches_offered`) of the ten plain `BountyMeta_Cache_*`. Their treasure classes are not in the files, so what is in one is drawn as from a slain elite, for the part of the body its text names, and it is opened at once.

Checks: `check_quests_beside.gd` (made-up records), `check_whispers.gd` (the game's).

## QD11. The local events

Quests of `eEventQuestType` 1 that the open world puts down by itself. `local_events.gd` plays them, one at a time, in a book of their own.

| Record | What it gives |
|---|---|
| marker sets `<subzone> (Events...)` | the places: markers `MarkerSpawnLocData` whose `gbidSpawnLocType` is the hash of a name in the table `SpawnLocTypes`, `Event_Local_*` (140) or `Event_Hub_*` (28) |
| a level area's spawn tables (`area_sets`) | which marker sets may come there: 487 areas, 293 sets that hold the marker of such a quest, of 52 quests |
| that set, in coordinates round the quest's marker | the people, things and spawners, each tied to the quest by `ptMarkerLinks`, and where the chest stands (`MarkerLocation_RewardChest`) |
| `MarkerEncounterData` | `EncounterDefinition.snoSymbol` names one actor, which is put down (HYPOTHESIS, as for spawners) |
| `flParticipationRadius` | how near the hero comes for it to begin: 16 m, hubs 34 |
| the phase of `eType` 4 | the mastery, counted beside the steps. HYPOTHESIS: a callback with `dwFlags` 64 spoils it, the others are to be had |
| actors `LE_Chest_Reward_Normal` (306820), `LE_Chest_Reward_Heroic` (306823) | the chest, the second with the mastery |

**Which go by the files alone.** 20 of the 52 go from the first step to the end with nothing stood in for; six of these had their spawners set to work once more (the next wave, OURS). In the other 32 a step waits for what nobody here sees: a message of the server's script (36), an item dropped and taken (19), somebody else who comes somewhere, or a group no spawner puts out (the lord of a hub, 0xb9216862).

HYPOTHESES: sets named `EH_*` are for the hubs, the others for the local places; a spawner of `eSpawnTriggerType` 3 waits for the script, so it is asked only where a group has no other; a chargeable (gizmo 96) that is to be full is one of that kind of which the event has as many as the callback asks for; of the things that may be used the linked shrine goes before the switches.

OURS, all in the rules `events.*`, for the server decides it or no field has it:

- whether a place has an event (by its name and the stretch of play time), how near one is put down and how far it is left, when the next may come, after how long an unfinished one is gone;
- how long a countdown lasts: no record has it. It is never shorter than the last spawner of the step takes to begin (`tSpawnInitialDelayRange`, up to 60 s);
- what nobody here sees is taken as done when all who came have fallen, one a wave, or by each fall where at least `events.by_fall_from` are asked for; of several ways on, the first listed that leads nearer to the end. A group without a spawner has one foe of the event's own, with the rank the step names;
- a chargeable fills while the hero stands by it and by each foe who falls near it;
- experience and gold; what is in the chest is drawn as in any (`devices.gd`).

An event is not in the save, only which places had theirs (part `local_events`): one left or saved in its midst begins anew. A save without that part loads as before.

**The lost soul (974913, 1729876) walks.** Its step asks for `STARTED_INSPECTING` three times, `FINISHED_INSPECTING` twice and then `AdvanceQuestPhase`; the power it looks with (564031) goes dazed up to 0.2 m from its aim and lasts 6 s. Where it looks is in no record: the set has neither ways nor places for it. OURS: three places `events.soul_walks` m round the middle; it waits while the hero is farther from it than the quest's `flParticipationRadius`; when the time runs out first, `BONUS_FAILED` is sent, which leads past the last fight.

**Who is to be guarded is attacked.** One the set itself places, a person (`fIsNPC`), whose fall or wounds (events 0, 2, 8) a step or the mastery watches and whose group no spawner puts out: the foes go for him as for one who goes with the hero. He bears it, for no record says what life he has: so none of them falls, and no mastery is lost by it.

Not done: what the event's own scripts show on the plates and altars as they fill.

Check: `check_local_events.gd`: each of the 52 is gone through with its own spawners; the soul's way is in `check_world_events.gd`.

## QD12. World bosses, legions and the Helltide

`world_events.gd` says where and when; what is done there is gone through by `local_events.gd` (QD11), which it asks for an event at a place of its own, as the whispers do.

| Record | What it gives |
|---|---|
| a whisper of event 86, its `tMarkerHandleStartLocation` | the place: the marker is the event's own prefab. Its layer names the condition (`snoCampaignEnableCondition`) |
| quests of `eEventQuestType` 2 | 7 arenas, each with the prefabs of the same six: 366701, 604708, 698607, 2436215, 2553351, 2661720 (Skovos has five) |
| quests of `eEventQuestType` 4 | 12 places of legions; 406607 stands at nine of them, each with a prefab that changes whom its spawners put out (`arPrefabCustomizations`) |
| `QuestPhase.dwFlags` 128 | a failed end (18 phases have it, all with 4): 112 of a world boss, by `Boss_Escaped` |
| `dwForegroundProgressBarSourceCallbackUID` | the message a stage's bar counts: `FakeProgress`, 910 and 1,015 |
| `GameTime.flTime` (66) | how much of a countdown is left when the next step begins: the last 60 s of a world boss |
| marker sets `<subzone> (UberSubzone)` | the Helltide's lands: 15 with 100 places for foes or more. `MarkerSpawnLocData`: 5,835 for foes, chests of three tiers and any, 96 for the Harbinger, 712 `Helltide_SMP+_Any` for the small events |
| condition 1420825 on those sets | a public game, the campaign done |
| `usz_rewardGizmo_*`, `tLockData` | what a chest costs: 75, 125, 150 or 250 of currency 25, the cinders |
| `SubzoneModifierTags`, `arWeatherOverrides` | the weather that lies over the land's own (`14_effects.md` E13) |
| `gbidSubzoneModifierTag` 0x565ad194 | the conditions that ask whether it is on (`11_conditions.md`) |

**No record has a time**: not when one comes, nor how long it waits, nor how long a stage lasts. Nor what a slain foe leaves of cinders. All of that is OURS, in the rules `world_events.*` and `helltide.*`.

OURS besides:

- a place whose whisper is on has its event as long as that lasts; otherwise one arena, one legion and `helltide.lands` lands at a time, by the stretch of play time;
- each foe felled fills a stage's bar by the same part (`events.stage_foes`), and when it is full the stage's message comes;
- a world boss who is to get away does so `events.escape_seconds` after his last countdown;
- who stands on the Helltide's places for foes: the families its own quest counts (1056337: demons, Fallen, cultists), by `population.json`. The records name none;
- which chest stands at a place, by its tier: t1 the cheapest, t3 the dearest. HYPOTHESIS, from the order of the prices.

**The Helltide's small events.** At the 712 places a prefab `SMP_Helltide_*` may stand, each with a quest of its own: a cultists' ritual (four kinds), a doomsayer (six), the Iron Wolves (five), a pillar of flame, a soul syphon, idle cultists and demons. 22 are played (`whispers.gd` `small_events`). The quest's first step ends when the hero comes in or strikes a cultist, or talks to the doomsayer; its last step names who comes then and whose fall is waited for (events 5 and 47), and no callback leads on from it.

- HYPOTHESIS: an event done sends the message the whispers of rituals, doomsayers, wolves and structures count ("Helltide_DisruptCultistRitual"); who sends it is in no record. Which events count for which whisper is told by a thing that the whisper names and the event holds (the bounty markers, the pillar), or by the message's end being the first word of the event's name.
- OURS: at how many places one stands (`helltide.small_share`), which one (any, or one a whisper waits for), that the spawners that have not worked yet work in the last step, and that it is over when none of its foes lives; how far he goes till the next may come (`helltide.small_over`). It gives nothing but what its foes leave. A doomsayer who should fall himself stays.
- `Spawner_Family_Parent_Helltide_All` names a population no record has: demons, Fallen and cultists come, as on the land's other places (`combat.gd` kin_of).
- Left out: herbs and ores with an ambush (their quest waits for `DUMMY_CALLBACK_NEVER_SEND`), the demonic spire and the Fallen's altar (one step: a structure to be struck down), the seasons' copies.

HYPOTHESES:

- a way that loses, where the records say no more than that it leads to an end: straight to an end, in a step another way leads on from, unless by the fall of foes the spawners put out (the four wards of Chakhir); or by time alone to another end than that fall leads to (406607 phase 416);
- in a step that names nobody, those of a group only the set's other quests name come: the captain of a legion;
- a place belongs to the group of its own `gbidSpawnLocType`: the Harbinger's whispers count 0xe38b0545, the hash of `UberSubzone_Harbinger`.

**Left out.** Two of the twelve legions: the pirates of 2135585, whose set puts out villagers and ballistas alone, and the demons of 2138628, sent by its script. `foes_told` finds that by the records. Not done: the seasons' Realmwalkers, tides and rifts; of the Helltide the places `ChestGuardian`, `HighValueTarget`, `WurmAmbush` (629) and `SuccubossSummon` (15); the wards of Chakhir stand and are not struck, for they are no persons; the layers of the world whose condition asks for the Helltide (`condition.cpp` still says no).

Kept in the save's part `world_events`: what was done, and which chests were opened, in this stretch of time. A save without it loads as before.

Check: `check_world_events.gd`.
