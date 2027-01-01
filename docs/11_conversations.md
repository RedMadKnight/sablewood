# 11. File survey, part 7: conversations (group 12), their texts and their voices

Group 12 (`ConversationDefinition`) has 8,443 SNOs: quest dialogue (`QST_*`), hero lines (`HRO_*`, e.g. "I'm out of mana"), dungeon and event lines (`DE_*`), camp and ambient chatter (`CAMP_*`). Measured on build 3.3.1.74542 with these `swsurvey` commands, reading from disk only:

- `shape 12` reads all records, with 0 failures;
- `conv <id> [locale]` prints one conversation's tree with its texts;
- `convs` counts nodes, links and text labels over all conversations;
- `convvoice [locale] [index]` checks every conversation against its voice bank;
- `rec <id> [locale]` dumps any record as JSON.

Meanings of enum numbers are HYPOTHESIS unless the text says how they were checked.

## CV1. A conversation record

The top-level fields are:

- `eConvType`, the kind, in the order of `GlobalAVData.tConversationDefaultSounds` (CV11): 0 global chatter (2,742), 1 personal chatter (1,330), 2 local chatter (859), 3 quest talk (2,510), 4 interactive talk (63: cheat vendors, the Eternal realm's boosts), 5 a voice out of nowhere (922), 6 emote (16). Checked by the sounds the lines name: a line of each kind that names one names that kind's words.
- `unk_e1d8535` = 1: the conversation is a cutscene. It is set in 89 of 89 conversations with "Cine" in their name and in 4 of 300 others. Its film is the effect group (group 14) named `Conv_<the conversation's name>`: conversation 813403, group 939058, 240 s.
- `bBookendConversation` = 1: one that opens or closes an act, a film too. Of 14 looked at, 6 have `unk_e1d8535` 0, and 5 of those 6 have a camera path of their own (`QST_Scos_Bookend`, 1030759).
- `dwFlags`, `dwNextNodeID` (the next free node id), `bFadeAtStart`, `bFadeAtEnd`, `bJournalVO` (23, mostly kind 5: a journal read aloud, with a default sound of its own).
- `tRequirementsToBeActive.arSeasons`: filled in 31 (18 boosts of the Eternal realm, 13 talks of Season 12). None of them is in any person's list of talks, so nothing is made of it.
- `arRootNodes`: the node tree. It is set in 8,288 conversations, with up to 43 root nodes.

## CV2. Nodes

Every node has `dwNodeID` (unique in the conversation), `dwNextNodeID`, `dwParentNodeID`, `dwFlags` and `szComment` (an editor note). Node types over all conversations:

| Type | Nodes | Fields beyond the common ones | Reading |
|---|---:|---|---|
| `LineSet` | 23,161 | `snoSpeaker`, `snoCondition`, `fIsSkipPoint`, `snonameAnim`, `flDurationAdjustment`, `arListenerReactions`, `snonameSpeakerToTurnTo`, `snonameSpeakerToLookAt`, children | one spoken line, with the speaker's animation and where they look |
| `Line` | 24,363 | `snoSpeaker`, `eSpeakerTarget`, `eGender`, `ePlayerClass`, `tDisplayTimes`, `snoSoundOverride`, `fIsSFX` | a version of the line; a LineSet has one, or one per class or gender for player lines (227 sets have 5 or more) |
| `RandomSelection` | 6,254 | children | one branch picked at random |
| `RandomChoice` | 2,179 | `snoCondition`, `snoSpeaker`, children | a group of random branches |
| `SpeakerCase` | 1,557 | `snoSpeaker`, children | the branch for one speaker |
| `SpeakerSwitch` | 123 | children of type SpeakerCase | picks the case of whichever speaker is present (e.g. the male or female survivor in `DE_SoleSurvivor_NPC_Intro`) |
| `Canned` | 377 | `snoCannedConversation`, `dwCannedNodeID` | plays a node of another, shared conversation (e.g. `NPC_Canned_NPCSavedThanks`) |

**Order.** Each node with `dwNextNodeID` > 0 links to the next one. Every such link points at a node of the same conversation, and 0 means the end. Root nodes run in array order, linked by `dwNextNodeID`.

**Line versions.** `ePlayerClass` is set on 2,809 lines, about 345 per class value 0–7. `eGender` is set on 943 lines (0: 471, 1: 472). `eSpeakerTarget` is set on most lines, values 0–9.

`snoSoundOverride` is set on 6,173 lines and points at a group 40 sound. `fIsSFX` is set on 75 lines.

`tDisplayTimes` holds 20 entries, one per locale, and each entry has up to 16 times. The plPL entry is index 14, checked in CV5. HYPOTHESIS: the 16 times are per class and gender.

## CV3. Texts

A conversation's texts are in the string list named `Conv_<conversation name>` (06 T2); 182 conversations have none, e.g. those made only of Canned nodes. The labels are:

- **`Line<id>.<speaker>`**, the words of a line. `<id>` is the LineSet's `dwNodeID`, and `<speaker>` is the speaker's SNO id in upper-case hex, e.g. `Line1.F52ED` for `NPCF_Aneta` (1004269 = 0xF52ED). Player lines add class and gender, e.g. `Line17.BAE4.Sor.F` (`Player` is 47844 = 0xBAE4). Of 24,363 `Line` labels, 23,601 match a LineSet and its speaker exactly, and 761 name a LineSet whose speaker differs. 22,021 of 22,960 LineSets have a text.
- **`VoiceDir<id>.<speaker>`**, the direction to the voice actor, e.g. "Out of breath". There are 13,333 that match and 334 with another speaker. A re-implementation does not show these.
- **`MenuLabel`** (3,799), the text of the option that starts the conversation in the interaction menu, e.g. "I found your necklace. Are you alright?".
- **`DisembodiedVoice`** (913).

**Which lines are said** (`viewer/talk_lines.gd`):

- `Canned` (377; 374 are the only child of a line set). The words and the voice are the other conversation's. `dwCannedNodeID` is a line set there in 323, a line in 29, a `SpeakerSwitch` in 24, whose case of the same speaker is taken; one names nothing. Speaker, animation and pause stay the set's own. Such lines were silent before.
- `snoCondition` (94 line sets, 69 of them under a random selection, and one selection): the line is said only while it holds. `unk_d8bf9e4` 1 turns it round. HYPOTHESIS, by the pairs: in Tirmair "pre-flip, Nafain alive" has it, "post-flip, Nafain dead" has not, and both ask for the same quest. 13 sets have the flag and no condition: they are said. OURS: what a condition asks for and is not known here does not hold (no variable is set, no mercenary hired), so Lorath answers the choice of the prologue with the one line for none, where he said all five.
- `RandomSelection.dwWeight` is 100 in 6,240 and 0 in 14. HYPOTHESIS: those are never drawn.
- `fIsSFX` (75 lines): no words; `snoSoundOverride` is the sound itself and `flSoundEffectDuration` how long the talk waits.
- A `SpeakerSwitch` with several cases, where nobody told who speaks, says the case of the nearest speaker who stands there (HYPOTHESIS).

**Filled, and not used.** Nobody could tell from the records what they are for:

| Field | Where | What is seen |
|---|---|---|
| `dwFlags` of a conversation | 8 in 2,555 (kind 3 mostly), 128 in 240 (all kind 3); 1, 2, 4, 16, 32, 64, 256 rarely | quest talks with and without them are staged alike |
| `unk_b7531ee` | 1 in 51 | taunts of bosses. HYPOTHESIS: goes before others |
| `unk_ac91f5d` | 1 in 97 | mostly films, and Season 8 |
| `unk_951e771` | 1 | names quest 998868 |
| `fIsSkipPoint` | 1 in 13 line sets | HYPOTHESIS: a skipped talk goes on there; talks are not skipped line by line here |
| `unk_2e54e3c` | 1 in 114 line sets | not known |
| `unk_76d4bd` | 0 in 1,161 line sets, nearly all of kind 3 | not known |
| `szComment`, `dwParentNodeID` | many | the editor's |

`szSetPlayerFlag` and `ptNextNode` are empty everywhere.

## CV4. Speakers

Group 72, `SpeakerDefinition`, has 1,692 SNOs: `NPCF_Aneta`, `NPCF_Gulyas`, `Player`, `DGN_NPC_Adventurer_F_01`, and so on. All were read: a speaker record holds nothing to play. Its voice parameters (`ptVOParameters`) are empty in every one, and its only filled field, `unk_ca1a658`, is the record's own number in 1,674; the other 18 have another speaker's (a copied record) or 0. What matters of a speaker is the number and the name in group 42 under it. HYPOTHESIS: the actor who speaks is chosen at run time by matching the speaker, and `snonameSpeakerToTurnTo` and `snonameSpeakerToLookAt` name the actors to face.

## CV5. Voices

**The bank.** For 8,222 of the 8,443 conversations there is a sound bank (group 71) with the same name. The dependency table names it, together with the speakers and the string list. Example, conversation 149233:

| Points to | SNO | Group |
|---|---|---:|
| speaker | `Player` (47844) | 72 |
| string list | `Conv_HRO_SorcF_NotEnoughResource` (149234) | 42 |
| sound bank | `HRO_SorcF_NotEnoughResource` (149237) | 71 |

The hero actor `sorcererF` (72908) in turn depends on the conversation.

The bank record is not in `base`: it is a locale record, in the speech package of each language. With the locale set to plpl, 8,059 such banks read. All of them are `WwiseConversationSoundBank`, with `ptConversationSamples`, one entry per recorded line, holding:

- `szLabel`, a 32-bit hash;
- `snoSpeaker`;
- `flDuration`, in seconds;
- `eSampleSource`;
- a curve with a key every 0.25 s (HYPOTHESIS: the loudness envelope, for lip movement).

**The media.** The recordings are child files of the bank in the locale's speech package: `plpl_speech/child/<bank id>-<n>`. Each file is a RIFF WAVE with format tag 0xFFFF (Wwise Vorbis), 48 kHz, mono.

Checked in full on `QST_Hawe_PoisonedHearts_02`: bank 1050093 has 6 samples and 6 child files, -0 to -5. Their lengths match the sample durations (10.87, 3.80, 3.81, 7.45, 3.25 and 5.91 s), and those are the plPL display times of the 6 lines in tree order.

**Over all conversations** (`convvoice`, plpl, display-time index 14):

- 24,285 pairs (sample i, Line node i in tree order) were compared; 20,738 have the same speaker and 17,726 have a duration equal to one of the line's plPL display times;
- 6,019 conversations match fully: the same count, every speaker and every duration;
- the rest are mostly player conversations (`HRO_Emote_*` and others), whose banks hold more samples than there are Line nodes: 48 against 10 in `HRO_Emote_Bye`. HYPOTHESIS: a sample for every class and gender of the player, with the order still to find;
- 221 conversations have no bank of the same name, and 163 banks have no plpl record.

**The rule for a re-implementation.** For an NPC conversation, the n-th Line node in tree order plays sample n of the bank, which is child file `<bank id>-<n>` of the locale's speech package. Its text is `Line<LineSet id>.<speaker hex>` in `Conv_<name>`, and its length is `flDuration` (equal to `tDisplayTimes[locale]`).

**Open: the label hash.** `szLabel` is not DJB2, FNV-1, FNV-1a or CRC-32 of `Line1.F52ED`, of its lower-case form, or of the conversation name joined to it. The match by order works without it.

## CV6. Who starts a conversation

- Quest objectives with event type 11 and a `Conversation` filter wait for a conversation to end (`11_quests.md` QD4).
- Interaction menus show `MenuLabel`.
- Actors depend on their conversations; hero actors on their `HRO_*` lines.
- `Canned` nodes reuse shared conversations.
- `snoCondition` on a LineSet or RandomChoice node, a group 51 tree (`11_conditions.md`), decides whether that line or branch can play.

## CV7. Reader

The `swsurvey` commands for conversations:

- `conv <id> <defs> [locale]` prints the tree with speakers, conditions, canned links and the texts under each LineSet, and lists any label it could not place;
- `convs <defs>` gives the counts in CV2 and CV3;
- `convvoice <defs> [locale] [index]` gives the checks in CV5;
- `rec <id> <defs> [locale]` prints a record, including locale records such as the conversation banks.

## CV8. How people behave while they talk

Counted over the 23,161 line sets of all 8,443 conversations. Few of them say it outright: 497 name an animation (`snonameAnim`: 393 a key, 104 a clip), 113 whom the speaker turns to, 319 whom they look at, 17 a listener's reaction. The rest is left to the game, by fields the definitions have no names for:

| Field | Seen | Reading (HYPOTHESIS) |
|---|---|---|
| `unk_ecabee0` | 0 in 861 sets, some 380 of them with an animation named; else 1 | the speaker plays their `AnimKey_Talk` by itself |
| `unk_b882e13` | 0 in 579 sets; else 1 | those who take part turn to each other by themselves |
| `unk_f95422b` | a list of speakers in 272 sets, never where `unk_b882e13` is 0 | those who do not (a cat, a wounded man, the hero listening unseen) |
| `unk_748463e`, `unk_aae0113` | the same pair again | the same for the look (CV12) |
| `unk_76d4bd` | 0 in 1,161 sets | not known |

`ConversationLineNode.eSpeakerTarget` 8 is on 6,290 lines, one of them the hero's own: the hero is spoken to. 1 and 3 go with a man and a woman (173 lines to 3 where the other is Lorath, 0 to 104 where it is Lilith). 0, on most lines, tells nothing.

What the viewer does (`viewer/talk_acting.gd` decides, `quest_runner.gd` plays):

- the speaker plays the named animation, or their Talk clip, and turns to the one the set names, else to whom the line is said. OURS where the target tells nothing: the other who spoke last before, else the first other after; one who has all the lines of a panel talk speaks to the hero (rule `talks.speaker_turns`);
- in a panel talk the others and the hero turn to the speaker (OURS: `talks.listeners_turn`);
- one who sits, kneels or lies keeps his place, and so does one whose marker's stance has a Talk clip and is none of his own actor's sets (leaning, in the stocks). OURS: what counts as standing (`talks.stands_from`);
- one whose stance is none to talk in stands as himself while a panel talk lasts, then takes it again, unless the quest now has him fight;
- lines in passing are acted too, but only the speaker turns.

A conversation's record has no places and no movement after the talk: where people stand comes from markers, where they go from the quest's phases.

**Stances of prefabs.** `snoStartingAnimSetOverride` is also on markers of prefabs put down in play: Elias (577901:2) has `NPC_Elias_Idle_Stand_Chant_Ritual_Sky_Campaign`, and chants till he is spoken to.

**Clips in phases.** An animation whose `ePlaybackMode` is not 2 may have a permutation per phase: `npcM_base_HTH_evnt_kneeling_chant` (831506) is kneeling down, the prayer (`ePhasePlaybackMode` 2) and getting up. A stance is the looping one. The first, looped, had such people stand up and kneel down without end.

**Who speaks.** The one who goes with the hero says his lines himself, before another of his person in a layer, unless the phase names that one. The followers of quest 574680 (`arFollowers`) list Lorath in phases 313 and 52 but not in 165 between them, where he and Elias talk (580557). HYPOTHESIS: he is there for it; he waits where the quest had sent him.

**Read ahead.** A person's own Talk clip takes long to read: half a second to two (Elias 1.5 s for his animations and 0.26 s for the clip, Lorath 0.45 and 0.98), and the first texts asked for 1.25 s. Read on the main thread as a line began, they held the picture. The worker reads them now, for the talks a phase waits for as the phase begins and as one of its people comes (rule `talks.read_ahead`); a talk not read by then waits for its words, and who has no clip yet begins to move when it is there. A person's own Talk clip is read with the person (`scenes.gd _read_ambient_one`, rule `talks.clip_with_person`); a marker's goes before it (`townsfolk.gd take`). What was read stays on disk: the actor's clip keys, the lasting part of a clip and a clip a line names (rule `load.actor_clips_kept`).

Not done: lips do not move (`AnimKey_Talk_LipSync`, `AnimKey_Talk_ADD_BasePose` and the bank's curve look made for it).

Check: `viewer/checks/check_talk_acting.gd`.

## CV9. Lines said on the way

The records name them but not when they are said. The dependency table gives a quest all its conversations (6,021 edges of 1,118 quests); 913 quests have some that no callback of the record names. For 574680 these include talks in passing with lines of Lorath (580878, 580879, 580886, 580906, 580958) and nine lines of Elias. No phase, marker or follower entry points to them.

HYPOTHESIS for eight of the nine (1264458 to 1264492): phases 45, 48, 50 and 52 each have two callbacks of event 8 on Elias (his life enters a range) that lead nowhere, eight in all. Which line goes with which is not in the records.

So the viewer says none of them; one is started by hand (`SERVER_ASIDES`). Guessing the moment could have a person tell of what has not happened yet.

## CV10. The effect group of a talk

Not only films have one: 4,251 effect groups (group 14) are named `Conv_<conversation>`. In an ordinary talk's group stands how it is played, on one time line:

| Trigger event | Groups | What it holds |
|---|---:|---|
| `AddObject` | 4,131 | who takes part, by a number (`dwID`): the hero (`eAddType` 1), an actor of the scene (`eAddType` 3, `snoname`) |
| `PlayConversationLine` | 4,077 | the line's node, who says it (`dwActorID`), when (`tDelay`) and how long |
| `ActorPlayAnimation` | 3,930 | the clip or key for it |
| `ObjectTurnToFace`, `ObjectLookAt` | 3,624, 3,787 | who turns to whom and whom he looks at, listeners too |
| `CameraTransitionToObserver` | 4,055 | whom the camera shows |

HYPOTHESIS: the game made these from the records of CV8 (`fGenerated` 1) and plays the talk by them.

Its times, over the 4,077 groups with lines:

- A line lasts as long as its English display time (116 of 148 lines sampled; the others name no set of the record or one of another length). The first starts at 0.33 s.
- The pause to the next is 1.0 s in most, where `flDurationAdjustment` is 0.5; also 1.1 and 1.2.
- The gesture starts 0.2 s before the voice and ends 0.2 s after it. The hero has one too, `AnimKey_Talk_Player`.
- The others look at the speaker as the voice starts and turn 0.2 s later. `aThreshold` is 25 degrees in nearly all: HYPOTHESIS, within it the body does not turn.
- The camera sets out for the next speaker 1.0 s before the line and takes 1.5 s (2 s for the first). Its observer is `observer_conversation_simple` (450966): the play camera's direction and angle, `flCameraOffsetScalar` 0.75 for 0.9 (CV13). It aims at the hardpoint 80066341, at the origin of each of the four persons looked at. An event with no observer, 2 s, gives the play camera back.
- `dwConversationNodeID` is a line set. One line in five names a set the record has no more: the group is older.

The viewer (`viewer/talk_staging.gd`) takes from the group the pauses, the camera, the hero's gestures and who says a speaker's lines when nobody of that speaker stands in the scene. Times are kept from each line's start, as other voices are longer or shorter. A line the group does not have is said as before. OURS: the camera moves only in panel talks (`eConvType` 3). Not used yet: the vignette (`weather_convo_vignette`).

**Films.** `eAddType` 3 takes an actor already in the world. The Lilith and the Yorin of `QST_Scos_Ruins_Cine_SLY` (1391660, 662392) stand in no scene: the film adds such a one itself (OURS). Of several of one actor it takes the nearest that was seen, and another for each further object. A film tells its beginning (event 10) and its end (11), as any talk does. Its places and camera paths are in the "(Cameras)" layer of the scene it is set in.

**Talks nobody can click.** A callback may name another in `unk_9c1ea4f`. Where that is a talk with no marker (32 in the chains), the first is mostly a thing used, and the talk follows it: the petal and the film (809146, phase 124), the voice in the fog (526162, phase 85). HYPOTHESIS. Eight of them stand in sets that lead nowhere and were never heard.

**Who is missing.** `audit_quests.gd` asks of each talk a phase names whether its speakers stand in the quest's layers, shown in that phase, or go with the hero. Act 2 from 521681 on: all do. Elsewhere the group of the talk may name an actor with another speaker (`AhBulan_Boss` for `NPC_QST_AhBulan`, 1478593 phase 35), and that one says the lines. In the 21 quests of the chains that lacked somebody, 38 speakers were missing from talks that lead on; with the groups 30 are. Ten of these are Lilith, in no layer.

Checks: `viewer/checks/check_films.gd`, `viewer/checks/check_talk_staging.gd`.

## CV11. How a line sounds

`GlobalAVData` (record 56204) has a sound for every kind in `tConversationDefaultSounds`; a line may name its own (`snoSoundOverride`, 6,173 lines). The sound is a place in the mix, not the voice: its event leads to an object in the bank `Conversations` (57513), and the voice comes from the conversation's bank (CV5).

| Kind | Sound | Heard | Music under it |
|---|---|---|---|
| 0, 1, 2 chatter, 4 | `..._3d` | full to 8 m, 0.67 at 17.5 m, nothing from 30 m | stays |
| 3 quest talk | `Quest_IGC_2d` | everywhere alike | stays |
| 5, journals | `..._2d` | everywhere alike | 6 dB down in 1 s, back in 2 s |

- The distance is the object's attenuation (property 75, an object of type 14; curve points with a shape each). `SoundDefinition.flMaxRange` says 30 too.
- The own loudness is its volume and make-up gain ("LevelUp_6db" has 6). The 3 dB its parents take off are the same for all kinds and left out.
- What the music does is in the buses' own lists (`Init` bank). Before, it went down under every voice.
- A talk's group sets the audio state 3733891734 to 907456797 (`TriggerEventSetAudioState`, 466 of 500 groups, at its start). In it the bus of the placed sounds of a place is 6 dB lower; the viewer ends it with the talk (OURS: no event ends it). The steady ambience and the music have no value for it.

Read by `viewer/talk_sound.gd`, played by `voice_lines.gd` and `area_sound.gd`. OURS: a voice whose speaker does not stand in the scene is heard at full. Not used: where the ear is. `wdMicrophoneHeight` 2, `wdMicrophoneXYOffset` 100 and `flMicrophoneTiltCorrection` 1 of `GlobalAVData` do not say from where they count (100 m off, nothing would be heard); the play observer puts the ear at 1, 1 from the hero (`fOverrideListenerOffsetVector`), so the viewer has it at the hero. Left and right are not told apart.

`GlobalData.flConversationCancelDistance` is 8 m: a person's list of talks closes beyond it (HYPOTHESIS; rule `talks.choice_leaves` 0 takes the file's). `flConversationNearDistance` is 8 as well and is not used: nothing here asks for it. No person has a `flNPCInteractCancelDistance` of their own (110 read, all 0).

## CV12. Heads

`AppearanceDefinition.tStructure.ptBoneData[].tLookAtData` says how a model looks at others. Of 36 models read, 13 have it filled, two heroes' among them; models of cutscenes and most of the crowd do not, and turn no head. Two parts are aimed by their hardpoints: the head (`hp_lookat`; 45 to 60 degrees to a side, 90 to 120 degrees a second) and the chest (`hp_chestfront`; 0 in most persons, 10 to 25 degrees in the heroes and some). Nearly all turn only aside (`bYawOnly`). Nobody beyond `flRange` (5 to 12 m) is looked at.

Whom one looks at comes from the talk's group (`ObjectLookAt`, `talk_turns.gd`), else from the line set (`snonameSpeakerToLookAt`), else the speaker looks at whom they speak to and the others at the speaker, but for those the set keeps from it (`unk_748463e`, `unk_aae0113`). `viewer/talk_look.gd` turns the bones over the animation. HYPOTHESIS: the angles count from where the body faces, the chest goes first, and one beyond the limit is looked at as far as it goes. One whose model turns no head turns the whole body (rule `talks.look_turns_body`). Rule: `talks.heads_turn`.

## CV13. The camera of a talk

Over 1,526 `CameraTransitionToObserver` events of 500 groups:

- The talk's observer 450966 and the play's 1526 have the same direction (9.56, 9.56, 14.5), angle (35 degrees) and point looked at; the talk's stands at 0.75 of it, the play's at 0.9. They differ also in `flZFar` (300 and 200), the plane in focus (17.8 m and 26 m) and the ear (CV11). No blur is drawn in a talk.
- `eTargetType` 1 names an actor of the group, 2 none. HYPOTHESIS: 2 is the hero; 83 of 500 talks begin so, and every way back to the play camera has it.
- `flRadiusConstraint` is 3 in the 603 shots that go from one speaker to the next, 0 in first ones and ways back. HYPOTHESIS: metres; the camera comes only so near that it looks at no more than 3 m from its target, and between two who stand close it stays (rule `talks.camera_within`).
- `eBlendEasing` is 30 in 1,517. HYPOTHESIS: slow at both ends; the others by docs/14 E10.
- The whole observer counts, not its distance alone: some talks name one with another direction, angle or point looked at (435316, 1694242, 1291771, 1294360, 1283846). The player's own zoom and turn stay on top (docs/14 E10).

Checks of CV11 to CV13 and of the lines in CV3: `viewer/checks/check_talk_fields.gd`.

## What the hero says when he cannot

Each of the 16 heroes has a conversation for each of 23 or 24 reasons, `HRO_<class><sex>_<reason>` (`HRO_BarbM_NotEnoughResource` 265074, `InCooldown`, `ItemRequirements`, `OutOfPotions`, `ObjectLocked`, `InsufficientFunds` and so on). Its root holds versions with a `dwWeight` each and one line set of the hero's own under every version. `viewer/refusals.gd` says one when a skill, a potion or a locked thing is refused. HYPOTHESIS: a version is drawn by its weight; which of our reasons is which of the game's is told by the names. Ten seconds stand between two of them (`GlobalData.flPlayerErrorCooldownTime`, HYPOTHESIS). OURS: silence while somebody talks.
