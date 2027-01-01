# 15. What is supported

A list of what the engine plays today, kept up to date with the work. "Works" means that it runs in the game by the records; where the files are silent the rule is ours and stands in `viewer/rules_default.json`. "Partly" names what is missing. How each thing is read stands in the other documents.

## The game

| What | State | Missing or known faults |
|---|---|---|
| Storage: index files, archives, texts in 14 languages | works | encrypted records stay closed |
| Mods: files and patches laid over the game's | works | a patch cannot yet add elements to a list |
| Menu, class choice, the look of a new hero, options, key and pad bindings | works | |
| Saving and loading, on this machine | works | no save on closing during a cutscene |
| World streamed round the hero: terrain, water, props, lights, weather, day and night | partly | some skies, reflection probes, volumes of fog and weather |
| Dungeons put together from their tiles | works | some places have no way through |
| Quests: phases, events, markers, led persons, doors, rewards | partly | see "Quests played through" below |
| Side quests: when one may be taken, by what, the giver's sign, tracking, giving up, the journal | partly | one goes on at a time; offers by events 23, 28, 36 and 49; 101 that only the server's script begins; the journal not yet seen in a window |
| Strongholds: taken by playing their quest, their people and roads afterwards | partly | 4 of 22 played to their end by the bot; the others not tried |
| Cutscenes in the engine, and films | partly | some actors, cloths and effects of them |
| Talks: voices, gestures, choices, lines said on the way | partly | lips do not move; the ear's place is a guess |
| Hero: walking, evading, mounts, attacks and skills of the classes | partly | some skills and upgrades |
| Summoned companions, curses, places of harm, Resolve, Ferocity, Fortify, Overpower | works | |
| Monsters: blows, thrown powers, missiles, stagger, flight, deaths and falling bodies | partly | the critical blows of foes; camps and events have no edge of their own |
| Champions and elites: size, light, special traits | partly | 38 of 49 traits act in the fight, the others have only their name and picture |
| Followers who fight at the hero's side | works | |
| Mercenaries: one hired, one as a reinforcement, skills, rapport | partly | their panel, the barter, the caches; not yet seen in a window |
| Loot: things and gold on the ground, beams, names, pick-up | works | |
| Items: affixes, aspects, gems, runes, sets, paragon board, glyphs | partly | |
| Vendors, crafters, the chest | works | |
| Tempering, masterworking, the Horadric Cube | partly | 49 of the cube's 1,136 results are unknown |
| Dungeon keys and dungeon affixes | partly | most affixes only have their name; 22 of 77 kinds of events happen |
| Tutorials, achievements, lore, titles, emblems, renown, collections, action wheel | works | challenges of seasons |
| Particles | partly | simulations kept in files of their own; attractors, noise and wind of particles that are models |
| Trails, ropes, shakes of the camera, fades, forces | works | |
| Cameras of places, talks and film ends | partly | not yet looked at in a window; 11 baked layers, bosses' powers and the views |
| Footsteps: sound, prints, dust | works | grass is not trodden down |
| Sound and music of places, fights, things and talks | partly | sounds behind walls |
| Crowds | partly | in cutscenes; not yet looked at in a window |
| Rain as weather, with its splashes and wet ground | partly | not yet looked at in a window |
| Seasons, the shop, other players, trade | left out | they belong to the game's servers |

### Quests played through

A bot walks the campaign on foot from quest to quest, with the walking, the fights and the talks of a player. <!--quests-->81 quests have been gone through to their end without help, 2 more with help at a place.<!--/quests--> Places it cannot pass are listed in `11_quests.md`.

## The files

Two measures, both rough:

- **records read in play**: records that the game has read at least once in the bot's latest runs. Each run sees a small part of the world, so the share is lower than what the engine can read.
- **fields named in the code**: of the fields that are filled in a sample of up to 60 records of each kind, those whose name the code holds. It is an upper bound: a named field may be used in one place only.

A dash in the table: none was read in those runs. The code may still read the kind in places the bot did not come to.

<!--counts-->
As of 2027-01-01:

| | Used | Of | Share |
|---|---|---|---|
| Kinds of records | 76 | 133 | 57.1 % |
| Records read in play | 76,227 | 886,443 | 8.6 % |
| Fields named in the code | 1,975 | 4,417 | 44.7 % |

By kind:

| Group | Kind | Records | Read in play | Fields filled | Fields named |
|---|---|---|---|---|---|
| 1 | Actor | 62,623 | 6,338 | 156 | 91 |
| 2 | NPCComponentSet | 255 | 28 | 11 | 3 |
| 5 | AmbientSound | 918 | 53 | 4 | 4 |
| 6 | Animation | 46,544 | 1,651 | 10 | 5 |
| 7 | Animation2D | 10 | - | 2 | 0 |
| 8 | AnimSet | 12,137 | 694 | 2 | 2 |
| 9 | Appearance | 69,177 | 7,333 | 13 | 5 |
| 11 | Cloth | 17,327 | 23 | 11 | 2 |
| 12 | Conversation | 8,443 | 132 | 56 | 50 |
| 14 | EffectGroup | 35,471 | 1,509 | 307 | 193 |
| 15 | Encounter | 1,161 | 7 | 1 | 1 |
| 17 | Explosion | 341 | 17 | 18 | 18 |
| 18 | FlagSet | 3 | - | 1 | 0 |
| 19 | Font | 8 | 2 | 15 | 4 |
| 20 | GameBalance | 222 | 222 | 67 | 67 |
| 21 | Global | 40 | 12 | 1312 | 193 |
| 22 | LevelArea | 2,732 | 108 | 12 | 6 |
| 23 | Light | 3,896 | 23 | 8 | 5 |
| 24 | MarkerSet | 69,437 | 4,529 | 122 | 79 |
| 26 | Observer | 166 | 4 | 39 | 6 |
| 27 | Particle | 47,289 | 805 | 117 | 75 |
| 28 | Physics | 272 | 7 | 15 | 6 |
| 29 | Power | 10,321 | 691 | 166 | 83 |
| 31 | Quest | 3,750 | 18 | 118 | 84 |
| 32 | Rope | 976 | 3 | 92 | 83 |
| 33 | Scene | 4,044 | 291 | 17 | 14 |
| 36 | ShaderMap | 1,447 | 37 | 5 | 1 |
| 37 | Shader | 3,638 | 33 | 7 | 1 |
| 38 | Shake | 210 | 13 | 7 | 7 |
| 39 | SkillKit | 22 | 1 | 9 | 6 |
| 40 | Sound | 63,358 | 1,337 | 15 | 8 |
| 42 | StringList | 63,966 | 6,067 | 1 | 1 |
| 43 | Surface | 37 | 37 | 12 | 9 |
| 44 | Texture | 149,335 | 10,359 | 16 | 9 |
| 45 | Trail | 1,606 | 43 | 41 | 41 |
| 46 | UIDialog | 287 | 44 | 238 | 136 |
| 47 | Weather | 1,335 | 78 | 37 | 19 |
| 48 | World | 882 | 6 | 39 | 15 |
| 49 | Recipe | 2,414 | 2,414 | 28 | 17 |
| 51 | Condition | 7,476 | 418 | 106 | 69 |
| 57 | Material | 105,286 | 7,466 | 50 | 23 |
| 59 | Lore | 423 | 423 | 3 | 3 |
| 60 | Reverb | 36 | 10 | 3 | 3 |
| 62 | Music | 622 | 27 | 4 | 4 |
| 63 | Tutorial | 209 | 209 | 10 | 10 |
| 67 | AnimTree | 90 | - | 18 | 9 |
| 68 | Vibration | 9 | - | 9 | 9 |
| 71 | wWiseSoundBank | 33,093 | 1,235 | 12 | 10 |
| 72 | Speaker | 1,692 | - | 1 | 0 |
| 73 | Item | 13,274 | 13,274 | 56 | 32 |
| 74 | PlayerClass | 9 | 9 | 75 | 28 |
| 76 | FogVolume | 65 | - | 2 | 2 |
| 77 | Biome | 1,523 | 31 | 5 | 2 |
| 78 | Wall | 235 | - | 1 | 1 |
| 79 | SoundTable | 2,833 | 146 | 4 | 4 |
| 80 | Subzone | 730 | 730 | 21 | 8 |
| 81 | MaterialValue | 2,830 | - | 0 | 0 |
| 82 | MonsterFamily | 149 | 27 | 1 | 1 |
| 85 | MaterialValueSet | 546 | - | 0 | 0 |
| 86 | WorldState | 868 | - | 0 | 0 |
| 88 | VectorField | 42 | - | 7 | 1 |
| 90 | Storyboard | 506 | 3 | 46 | 45 |
| 92 | Territory | 102 | - | 1 | 1 |
| 93 | AudioContext | 604 | 33 | 6 | 5 |
| 95 | DemonScroll | 1 | - | 1 | 0 |
| 96 | QuestChain | 94 | 94 | 13 | 6 |
| 98 | ItemType | 162 | 154 | 17 | 13 |
| 99 | Achievement | 3,063 | 1,560 | 19 | 13 |
| 100 | Crafter | 13 | 13 | 22 | 12 |
| 101 | HoudiniParticlesSim | 106 | - | 10 | 1 |
| 102 | Movie | 36 | - | 6 | 0 |
| 103 | TiledStyle | 411 | 106 | 37 | 27 |
| 104 | Affix | 6,392 | 2,693 | 27 | 19 |
| 105 | Reputation | 44 | 44 | 17 | 7 |
| 106 | ParagonNode | 567 | 109 | 8 | 7 |
| 107 | MonsterAffix | 145 | - | 5 | 5 |
| 108 | ParagonBoard | 81 | 10 | 4 | 3 |
| 109 | SetItemBonus | 46 | - | 1 | 0 |
| 110 | StoreProduct | 9,469 | - | 41 | 5 |
| 111 | ParagonGlyph | 162 | 162 | 6 | 4 |
| 112 | ParagonGlyphAffix | 317 | 54 | 11 | 11 |
| 114 | Challenge | 28 | 1 | 2 | 2 |
| 115 | MarkingShape | 374 | - | 7 | 5 |
| 116 | ItemRequirement | 32 | 32 | 8 | 7 |
| 117 | Boost | 2 | - | 3 | 0 |
| 118 | Emote | 171 | 171 | 4 | 4 |
| 119 | Jewelry | 33 | - | 3 | 2 |
| 120 | PlayerTitle | 1,165 | 1,164 | 2 | 2 |
| 121 | Emblem | 119 | 119 | 2 | 2 |
| 122 | Dye | 93 | - | 4 | 3 |
| 123 | FogOfWar | 469 | - | 0 | 0 |
| 124 | ParagonThreshold | 53 | 19 | 2 | 2 |
| 126 | TrackedReward | 924 | 35 | 5 | 2 |
| 127 | CollisionSettings | 63 | - | 4 | 0 |
| 128 | Aspect | 608 | 608 | 2 | 2 |
| 129 | ABTest | 6 | - | 1 | 0 |
| 130 | Stagger | 80 | - | 0 | 0 |
| 131 | EyeColor | 18 | - | 19 | 5 |
| 132 | Makeup | 23 | - | 6 | 4 |
| 133 | MarkingColor | 98 | - | 5 | 2 |
| 134 | HairColor | 32 | - | 5 | 3 |
| 135 | DungeonAffix | 750 | - | 9 | 8 |
| 136 | Activity | 1 | - | 1 | 0 |
| 137 | Season | 19 | - | 58 | 2 |
| 138 | HairStyle | 28 | - | 3 | 3 |
| 139 | FacialHair | 18 | - | 5 | 3 |
| 140 | Face | 5 | - | 2 | 2 |
| 141 | MercenaryClass | 5 | - | 27 | 3 |
| 143 | MountProfile | 4 | - | 2 | 0 |
| 145 | CrafterTab | 32 | 29 | 17 | 7 |
| 146 | TownPortalCosmetic | 63 | - | 7 | 1 |
| 149 | FootstepTable | 50 | - | 3 | 2 |
| 150 | UIModal | 8 | - | 7 | 0 |
| 151 | CollectiblePower | 190 | - | 29 | 8 |
| 152 | AppearanceSet | 20 | 2 | 1 | 1 |
| 156 | Raid | 2 | - | 5 | 1 |
| 157 | BattlePassTier | 1 | - | 0 | 0 |
| 158 | Zone | 13 | 13 | 3 | 1 |
| 160 | DeathKit | 1 | - | 0 | 0 |
| 162 | CommunityModifier | 20 | - | 0 | 0 |
| 165 | DataStore | 15 | - | 41 | 34 |
| 166 | BehaviorContainer | 3 | - | 223 | 72 |
| 167 | ActorService | 69 | 3 | 14 | 9 |
| 169 | Vendor | 22 | 22 | 13 | 12 |
| 170 | GenericSkillTree | 14 | - | 1 | 1 |
| 172 | Crowd | 26 | - | 3 | 2 |
| 173 | CrowdTemplates | 18 | - | 1 | 1 |
| 174 | CrowdPlacements | 30 | - | 1 | 1 |
| 175 | VisualRemap | 88 | - | 3 | 0 |
| 176 | PowerModifier | 44 | - | 1 | 0 |
| 177 | UIDesignerNotification | 12 | - | 12 | 2 |
| 180 | Indicator | 6 | - | 7 | 0 |
| 181 | Pip | 14 | - | 1 | 0 |
<!--/counts-->
