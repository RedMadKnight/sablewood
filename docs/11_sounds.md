# Sounds: what an event plays

`SoundDefinition` (group 40) does not hold a sound. It names an event of a Wwise bank and two bank records:

| Field | Meaning |
|---|---|
| `unk_fec55de` | the event's id inside the bank |
| `snoSoundBankMetaData` | `wWiseSoundBankDefinition` with the bank's objects (chunk HIRC, bank version 154) and the list of its streamed files (`ptStreamedSounds[].dwMediaID`; the place in the list is the file `base/child/<bank>-<place>`) |
| `snoSoundBankMedia` | the short sounds, inside a `.bnk` of their own (chunks DIDX and DATA: media id, offset, size) |

**From the event to the files.** Event (4) -> its play actions (3, type 0x04xx) -> a sound (2), or a container over sounds: random (5), switch (6), blend (9), under mixers (7). Of 273 events met in play that name no streamed file, 254 name several takes that lie in the media bank. The layouts are at the head of `viewer/event_sound.gd`; 38,682 of 38,682 objects of 90 banks read with a parent that exists.

**Loudness and pitch** are properties of every object and add up from the sound to its last parent: 0 volume (dB), 1 pitch (cents), 5 make-up gain (dB), each with a range for chance beside it. HYPOTHESIS by their values. Of 855 events the middle by kind: skills 6 dB, voices -6, clothes and arms -9, ambience -12, steps -15.

**Engine.** `event_sound.gd` `read()` makes one Godot stream of it: `AudioStreamRandomizer` for the takes (with their weights and the ranges), `AudioStreamSynchronized` for layers and loudness, the pitch in the sampling rate. The files inside a media bank come from native `media_oggs(bank, ids)`. Music goes another way (`wwise_music.gd`: segments and playlists).

**Limits.** `unk_dc0bc5b` = how many of the sound at once within `flSoundLimitRadius` metres (0: no limit; HYPOTHESIS by who has it: 70 of 855, the steps and rustle of nearly every foe, 1 within 1 m), `flCooldownDuration` = how soon again. Kept for the sounds of clips and blows (`clip_sound.gd` `room_for`).

**OURS.** A switch container plays its default; of a blend that crosses over by a parameter (day and night) the first child; at most `sound.takes` takes of each container; the whole raised by `sound.bank_loudness_raise` and kept under `sound.bank_loudness_most`.

**Not done.** The buses' volumes (Init bank), filters (properties 2, 3), delays (34), curves by game parameters. Some streamed files are not installed (the rain of `Amb_Weather_LingeringHatred`, 1905309: none of its 16).

Check: `viewer/checks/check_event_sound.gd`.
