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

- `eConvType`, with values 0: 2,742, 1: 1,330, 2: 859, 3: 2,510, 4: 63, 5: 922, 6: 16. Examples: `HRO_SorcF_NotEnoughResource` is 1 and `QST_Hawe_PoisonedHearts_02` is 3. HYPOTHESIS: 1 are hero lines and 3 quest dialogue.
- `unk_e1d8535` = 1: the conversation is a cutscene. It is set in 89 of 89 conversations with "Cine" in their name and in 4 of 300 others. Its film is the effect group (group 14) named `Conv_<the conversation's name>`: conversation 813403, group 939058, 240 s.
- `dwFlags`, `dwNextNodeID` (the next free node id), `tRequirementsToBeActive`, `bFadeAtStart`, `bFadeAtEnd`, `bJournalVO`, `bBookendConversation`.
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

## CV4. Speakers

Group 72, `SpeakerDefinition`, has 1,692 SNOs: `NPCF_Aneta`, `NPCF_Gulyas`, `Player`, `DGN_NPC_Adventurer_F_01`, and so on. A speaker record holds only Wwise voice parameters (`ptVOParameters`). HYPOTHESIS: the actor who speaks is chosen at run time by matching the speaker, and `snonameSpeakerToTurnTo` and `snonameSpeakerToLookAt` name the actors to face.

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
