# 16. Small groups the game reads in play, and those it does not need here

Ten small groups, all their records read whole, with what links to them. Check: `viewer/checks/check_small_groups.tscn`, for collisions `viewer/checks/check_collision_flags.tscn`.

| Group | Type | Records | Linked from | Here |
|---|---|---|---|---|
| 7 | Animation2D | 10 | dialogs' `snoTextCursorAnim`, `snoBGAnim` | the caret of edit boxes |
| 102 | Movie | 36 | `TriggerEventPlayMovie`, the class records, the portals' global 359510, shop products | picture, sound, subtitles |
| 109 | SetItemBonus | 46 | `ItemDefinition.snoSetItemBonus` of 213 charms | the lines of a charm's tooltip |
| 127 | CollisionSettings | 63 | `ActorDefinition.ptCollData[].tCollisionSettings`, `PowerDefinition.arCollisionSettings` | who stands in whose way |
| 146 | TownPortalCosmetic | 63 | the global 1623740, `KeyedDungeonTypes.snoNMDPortalCosmetic`, 57 shop products | not used |
| 150 | UIModal | 8 | no record | not used |
| 175 | VisualRemap | 88 | powers, clips, 11 actors | a skill's effects in another element |
| 177 | UIDesignerNotification | 12 | the table 2566745 | not used |
| 180 | Indicator | 6 | shop buttons | not used |
| 181 | Pip | 14 | dialogs' `UIPipStyle.snoPip` | marks of titles and emblems not looked at |

## SG1. Collision settings (127)

`viewer/collision_flags.gd`. `tCollFlags` has `uDynamicMyFlags` (what one is) and `uDynamicFlagsNoOverlap` (what one may not come to stand in). A is held up by B when A's second and B's first have a bit in common. The bits, by the records' names and values (HYPOTHESIS):

| Bit | Who |
|---|---|
| 0x0001 | monsters |
| 0x0002 | pets |
| 0x0004 | missiles |
| 0x0008 | players |
| 0x0010, 0x0020 | things, barricades |
| 0x0080 | what lies on the ground |
| 0x0100 | those of another team alone |
| 0x0800 | what no leap gets over (fog walls) |
| 0x1000 | what an evade does not get through |
| 0x4000 | chests, which loot keeps off |

- People of the towns mostly have 0 as their own flags: the hero walks through them.
- While a power with `bPassabilityDuringEnabled` carries him, `arCollisionSettings[0]` stands in place of his own flags: an evade or a teleport passes monsters, a charge does not pass things.
- Doors and barriers always hold (OURS). Rule `play.collision_flags` turns all this off: then every actor is in the way, as before.
- Not read: `unk_a882afd`, `unk_54403ff`, `unk_eab2483`; `arCollisionSettings[1]` with `bPassabilityDestEnabled`.

## SG2. Films (102)

`viewer/movie.gd` (picture), `viewer/movie_sound.gd` (the rest).

- `snoAudioTrack`: a bank whose one file, `plpl_speech/child/<bank>-0`, holds the whole sound: 48 kHz Vorbis, six channels in the order front left, front right, middle, low, side left, side right. HYPOTHESIS for the order, from how loud each is in deep and high tones in two films. The engine's player takes the first two alone and would lose the voices in the middle, so `SwStorage.mix_ogg(ogg)` (`core/src/game/vorbis_pcm.cpp`, written from the public Vorbis I specification) decodes the file and mixes it to two: middle and sides at -3 dB, the low one left out. It agrees with ffmpeg's decoding of two films to 50 dB. A thread of its own mixes it; the film does not wait for it.
- `snoSubtitles`, `snoClosedCaptions`: string lists, each text `{from-to}words` with milliseconds. Rule `movie.captions` takes the second.
- While a film sounds, the buses Music and SFX are silent (OURS). Rules `movie.sound`, `movie.sound_db`, `movie.sound_apart`.
- Four banks (2006386, 1975331, 2010606, 2575264) are not in the installation read here: those films stay silent.
- Not shown: the logos (`fIsLogoMovie`); the films before a portal (`GlobalPortalData.arPortalTypes[].tInfo.arPreLoopMovies`: the recaps and openings of the expansions): which portals have those types (43, 44) was not looked up, and the hero passes no such loading here; the classes' films of the class choice (`unk_856fd5e`, `unk_9bd2b19`); shop trailers.
- Not read: `unk_1426000`, `unk_19d005e`, `unk_f7dec1e`.

## SG3. A skill of another element (175)

`viewer/skill_remaps.gd`. An upgrade changes the skill's tags (`PowerDefinition.arMods[]`: `arSkillTagsToAdd`, `arSkillTagsToRemove`). Seven rows of the table SkillTags, `Damage_Override_<element>`, have `eDamageTypeOverride`: a skill with such a tag does damage of that kind. Firebolt's sixth upgrade adds `Damage_Override_Cold`. Before, the hero's damage stayed fire whatever he had bought; now the kind of damage, and all that counts by kind and by tag, follow the upgrade.

`arDamageRemapConditions` then names the VisualRemap for that damage and those tags. It picks another cast effect (`arCastingEffectOverridesByVisualRemap`) and another effect of the clip (`AnimPermutation.arEffectGroupOverridesByVisualRemap`).

- HYPOTHESIS: an override that names no group leaves the plain effect.
- Not read: `unk_a0d2a94` of a condition (1 in five powers of a season's boss, 0 in the other 212).
- Not drawn: the record's own recolouring (`snoGradientTexture`, `rgbaGradientLightHue`, `hitFlashParams`) of effects with no other group, of missiles and of the 11 monsters with `ActorDefinition.snoVisualRemap`. It needs the shader of the particles.

## SG4. Marks of what is new (181)

`viewer/pips.gd`. `arPipEvaluationCriteria[].eOption`: 1 a title, 2 an emblem not seen, 3 a look of the wardrobe, 4 a new product, 5 a letter. `bIsSpecific` 1: the entry it stands on; 0: any. The profile button of the character's panel, the profile's two pages and their entries have them; the button opens the profile. The look and the blinking are those of the records' `UIPipStyle`.

- OURS: a thing is seen once the pointer was on its entry or it was chosen; what a save from before owns is seen; where the mark stands in the profile's rows.
- Not read: `eModifier`, `bCheckUnlocked`, `bCheckStoreBought`; options 3 to 5 (no wardrobe in play, no shop, no mail).

## SG5. Sets of charms (109)

`viewer/charm_sets.gd`. `ptTiers[]` `{nRequired, snoAffix}`: 2, 3 and 5 charms worn give an affix each. A charm's tooltip shows the set's name and the tiers. The page of the talisman, where charms are worn, is not built, so the tiers do nothing yet. The texts of the three set tiers that have a slip in the record ("Static Value 0 " with a space, one without its closing quote) are read all the same.

## SG6. The caret (7)

`viewer/caret.gd`. `EditBoxCursor` (777): two frames, white and clear, 2.4 a second. So blink the boxes for the hero's name, the stash's search and its tab's name. The others: two backgrounds (map, shop coin), the progress of a held button on a pad, a ping, a mark of fights between players.

## SG7. Without use here

- **TownPortalCosmetic (146):** effects, clips and the return portal's actors of the town portal: the plain one (1537547), one for the nightmare dungeons' way out (1940971), 57 sold in the shop and others. This game has no town portal of its own: the map's travel does its work. The plain record holds all that one would need.
- **UIModal (150):** windows of the challenge rift, parties, the test realm and the shop. No record names one; the server calls them.
- **UIDesignerNotification (177):** messages for a season's killing streaks, the helltide's clock and the season's ranks, called by the server.
- **Indicator (180):** banners on the shop's and the season's buttons.
