# 15. What is supported

A list of what the engine plays today, kept up to date with the work. "Works" means that it runs in the game by the records; where the files are silent the rule is ours and stands in `viewer/rules_default.json`. "Partly" names what is missing. How each thing is read stands in the other documents.

## The game

| What | State | Missing or known faults |
|---|---|---|
| Storage: index files, archives, texts in 14 languages | works | encrypted records stay closed |
| Mods: files and patches laid over the game's | works | a patch cannot yet add elements to a list |
| Menu, class choice, the look of a new hero, options, key and pad bindings | works | |
| Saving and loading, on this machine | works | no save on closing during a cutscene |
| World streamed round the hero: terrain, water, props, lights, weather, day and night; lanterns and signs that sway; trees and bushes that sound, sway in the wind and bend before who walks through them; the colours and brightness a marker lays over a material | partly | a plant that stands by itself does not bend; reflection probes, flat screens of fog, fog on the ground; fog in volumes is drawn by our own measure |
| Dungeons put together from their tiles, and worlds that are one plan laid by hand (the ship to Skovos) | works | some places have no way through; three hand-laid plans (the council's room, the Caverns of the Drowned, the forest of BIA) are still laid as dungeons |
| A land's two states, during the campaign and after it | works | |
| Small groups: physics, surfaces, conditions, looks of special monsters | partly | see 16_small_groups.md |
| Quests: phases, events, markers, led persons, doors, rewards | partly | see "Quests played through" below |
| Cutscenes in the engine, with their cloths and moving lights, and films with their sound | partly | some actors and effects of them; the sound of four films is not stored |
| Side quests: when one may be taken, by what, the giver's sign, tracking, giving up, the journal | partly | those not tracked go on too, but a step with a cutscene, called foes, a countdown or an escort waits until the quest is tracked; an offer by a message of the server's (event 36); 101 that only the server's script begins; the journal not yet seen in a window |
| Strongholds: taken by playing their quest, their people and roads afterwards | partly | 4 of 22 played to their end by the bot; the others not tried |
| Talks: voices, gestures, choices, lines said on the way | partly | lips do not move; the ear's place is a guess |
| Hero: walking, evading, mounts, attacks and skills of the classes | partly | some skills and upgrades; of what a class has of its own (boons, expertise, oaths, soul shards, enchantments, the necromancer's servants) 30 of 95 powers, where they need Hex, Volatility, Crackling Energy, corpses or further demons |
| Summoned companions, curses, places of harm, Resolve, Ferocity, Fortify, Overpower | works | |
| Monsters: blows, thrown powers, missiles, stagger, flight, deaths and falling bodies | partly | how often a foe's blow is critical (no file tells, so none is until a rule is set); camps and events have no edge of their own |
| Champions and elites: size, light, special traits | partly | 38 of 49 traits act in the fight, the others have only their name and picture |
| How monsters behave: circling, backing off, taunts, rushes, by the behaviours their records name | partly | fleeing (but for one boss) and regrouping: only the server knows when. Bosses have phases by their life, told by the files for 18 of them and at shares of ours for 21; what the server alone does at a turn is missing; not yet looked at in a window |
| The size, forced look and flickering lamps of an actor, the materials of its kind | partly | actors of cutscenes, trophies of mounts |
| What a place's records say: its monsters' level, its loading picture, the name of the land or the area over the minimap | partly | the lands' colours on a map; see 11_worlds.md WD6 |
| States of the world: which whispers are on, a feast by a rule, and what stands because of them; the whispers themselves (slaying, rituals, shrines, cellars, dungeons, local events, the harvest, the hunted, world bosses, legions, the Helltide), their favors and the reward at the tree | partly | 1,095 of the 1,246 whispers can be done: not those of a season, the patrols and the fields of hatred; what a cellar needs, the rewards and the caches' contents are ours; the seller of curiosities never comes; not yet looked at in a window; see 11_conditions.md, 11_quests.md QD10 |
| The local events of the open world: where they stand, their steps, spawners, mastery and chest | partly | 52 quests in 293 marker sets; what only the server tells (when one comes, how long a countdown lasts, the messages of its scripts, the lord of a hub) is ours; where the lost soul looks is ours; one who is guarded is attacked but never falls; not yet looked at in a window; see 11_quests.md QD11 |
| World bosses, legions and the Helltide: where they stand, their steps, foes, chests and their price in cinders, the light | partly | 7 arenas, 10 of 12 places of legions, 15 lands; no file tells when they come, how long a stage lasts, which foes the Helltide has or what they leave: ours; of its small events (712 places) 22 kinds come, rituals, doomsayers, the Iron Wolves and pillars of flame among them, and the seasons' never; not yet looked at in a window; see 11_quests.md QD12 |
| Towns: what strikes is not used there | partly | buffs that end in a town |
| The two bars of an event under its objective | partly | not yet looked at in a window |
| Shadows of clouds, lightning, the colours a weather gives the picture, its lights on the hero and on his foes | partly | not yet looked at in a window; see 14_effects.md E12 |
| The sky by the weather: its colours, haze, sun and stars, or its picture; clouds in films, talks and menus; a weather that lies over the place's own in the Helltide; the glow | partly | the clouds are one sheet and not a volume; the glow is off till its strength is chosen by eye; not yet looked at in a window; see 14_effects.md E13 |
| The dyes, the shade of skin, the hair and the steps of townspeople, in crowds and cutscenes too | partly | not yet seen in a window |
| The game's global settings (fight, portals, windows, discovered areas) | partly | what a blow shows on the one struck; see the count of fields below |
| Numbers and words over those struck | works | the times, ways and colours are our own; not yet seen in a window |
| Followers who fight at the hero's side | works | |
| What an actor's record says of him: unhurt, undying, falls apart near, the sounds of his fall, where companions stand | partly | the cutting of hair under helms; not yet seen in a window |
| The druid's boons chosen in the game's page, the bar of the class's resource over the hero | works | offerings to the spirits; not yet seen in a window |
| What the other classes choose: enchantments, technique, oath, soul shard, kinds of servant, spirits | partly | the rows are ours, not the game's own dialogs; the quests that open them; not yet seen in a window |
| Mercenaries: one hired, one as a reinforcement, skills, rapport, their window, the barter, the caches | partly | the demon's body and powers, Haunt's jump; what the barter offers and the caches hold is OURS (the server has it); not yet seen in a window |
| Loot: things and gold on the ground, beams, names, pick-up | works | |
| Items: affixes, aspects, gems, runes, sets, paragon board, glyphs | partly | |
| Vendors, crafters, the chest | works | the occultist's codex in the game's five sections, by `AffixDefinition.eCategory` (`viewer/codex_sections.gd`), with a field for a text and the game's keywords (`viewer/ui_codex_filter.gd`); not the filters of the whole codex's own window (new, favourite, seasonal) |
| The hero's statistics: 243 of the game's 306 rows, with the numbers the fight uses; the tab of the materials he has, by their kinds | partly | the sizes of areas; not yet seen in a window |
| What things do in a fight: lucky hits, thorns, healing received, life on hits and kills, what summoned ones add, the speed of boots | partly | Berserking's cast speed, lines that change what a form gives; the druid's form and the life bar over a summoned one not yet seen in a window |
| The map of the world: the land's pictures, discovered areas, roads, names, marks (waypoints, dungeons, strongholds, altars, running events, services he has seen), the quest's places and regions, a pin with the way to it, travel by waypoints, the title with the land and its renown, the legend, the marks' filter, the map of a dungeon's floor with its hatches, as on the minimap | partly | events that do not run |
| Tempering, masterworking, the Horadric Cube | partly | 49 of the cube's 1,136 results are unknown |
| Dungeon keys and dungeon affixes | partly | of 169 affixes in use 80 do what they say or put their shrines, chests and goblins there; 22 of 77 kinds of events happen; the rest is in scripts or on the server |
| Tutorials, achievements, lore, titles, emblems, renown, collections, action wheel | works | challenges of seasons |
| Particles | partly | simulations kept in files of their own; attractors, noise and wind of particles that are models |
| Trails, ropes, shakes of the camera, fades, forces | works | |
| Lights of effects | works | no shadows; not yet looked at in a window |
| Effects that armour, weapons, mounts and monsters wear by their look | partly | not in the wardrobe and on the inventory's doll; not yet looked at in a window |
| Cameras of places, talks and film ends | partly | not yet looked at in a window; 11 baked layers, bosses' powers and the views |
| Who holds whom up: bodies, things and missiles by their own flags | works | |
| Surfaces: glass, gems, liquids, lights by day and night, the look of a dungeon's own set | partly | fur; lava that is only a shader, 681 materials whose shader is not read |
| Footsteps: sound, prints, dust, on wet ground too | works | grass is not trodden down |
| Sound and music of places, fights, things and talks | partly | sounds behind walls |
| Crowds | partly | in cutscenes; not yet looked at in a window |
| Rain as weather, with its splashes and wet ground | partly | not yet looked at in a window |
| Seasons, the shop, other players, trade | left out | they belong to the game's servers |

### Quests played through

A bot walks the campaign on foot from quest to quest, with the walking, the fights and the talks of a player. <!--quests-->111 quests have been gone through to their end without help, 3 more with help at a place.<!--/quests--> Places it cannot pass are listed in `11_quests.md`.

## The files

Two measures, both rough:

- **records read in play**: records that the game has read at least once in the bot's latest runs. Each run sees a small part of the world, so the share is lower than what the engine can read.
- **fields named in the code**: of the fields that are filled in a sample of up to 60 records of each kind, those whose name the code holds. It is an upper bound: a named field may be used in one place only.

A dash in the table: none was read in those runs. The code may still read the kind in places the bot did not come to.

<!--counts-->
As of 2027-01-02:

| | Used | Of | Share |
|---|---|---|---|
| Kinds of records | 84 | 133 | 63.2 % |
| Records read in play | 163,525 | 886,443 | 18.4 % |
| Fields named in the code | 2,274 | 4,417 | 51.5 % |

By kind:

| Group | Kind | Records | Read in play | Fields filled | Fields named |
|---|---|---|---|---|---|
| 1 | Actor | 62,623 | 15,766 | 156 | 105 |
| 2 | NPCComponentSet | 255 | 86 | 11 | 7 |
| 5 | AmbientSound | 918 | 192 | 4 | 4 |
| 6 | Animation | 46,544 | 4,384 | 10 | 5 |
| 7 | Animation2D | 10 | - | 2 | 2 |
| 8 | AnimSet | 12,137 | 1,864 | 2 | 2 |
| 9 | Appearance | 69,177 | 21,614 | 13 | 10 |
| 11 | Cloth | 17,327 | 285 | 11 | 5 |
| 12 | Conversation | 8,443 | 416 | 56 | 50 |
| 14 | EffectGroup | 35,471 | 3,346 | 307 | 223 |
| 15 | Encounter | 1,161 | 85 | 1 | 1 |
| 17 | Explosion | 341 | 25 | 18 | 18 |
| 18 | FlagSet | 3 | - | 1 | 0 |
| 19 | Font | 8 | 2 | 15 | 4 |
| 20 | GameBalance | 222 | 222 | 67 | 67 |
| 21 | Global | 40 | 23 | 1312 | 260 |
| 22 | LevelArea | 2,732 | 316 | 12 | 7 |
| 23 | Light | 3,896 | 138 | 8 | 8 |
| 24 | MarkerSet | 69,437 | 13,347 | 122 | 83 |
| 26 | Observer | 166 | 13 | 39 | 19 |
| 27 | Particle | 47,289 | 1,938 | 117 | 78 |
| 28 | Physics | 272 | 24 | 15 | 15 |
| 29 | Power | 10,321 | 1,375 | 166 | 98 |
| 31 | Quest | 3,750 | 1,366 | 118 | 106 |
| 32 | Rope | 976 | 13 | 92 | 86 |
| 33 | Scene | 4,044 | 1,773 | 17 | 14 |
| 36 | ShaderMap | 1,447 | 449 | 5 | 2 |
| 37 | Shader | 3,638 | 404 | 7 | 1 |
| 38 | Shake | 210 | 20 | 7 | 7 |
| 39 | SkillKit | 22 | 5 | 9 | 6 |
| 40 | Sound | 63,358 | 3,056 | 15 | 8 |
| 42 | StringList | 63,966 | 7,081 | 1 | 1 |
| 43 | Surface | 37 | 37 | 12 | 9 |
| 44 | Texture | 149,335 | 23,231 | 16 | 9 |
| 45 | Trail | 1,606 | 102 | 41 | 41 |
| 46 | UIDialog | 287 | 58 | 238 | 137 |
| 47 | Weather | 1,335 | 166 | 37 | 25 |
| 48 | World | 882 | 24 | 39 | 28 |
| 49 | Recipe | 2,414 | 2,414 | 28 | 17 |
| 51 | Condition | 7,476 | 7,476 | 106 | 72 |
| 57 | Material | 105,286 | 24,534 | 50 | 35 |
| 59 | Lore | 423 | 423 | 3 | 3 |
| 60 | Reverb | 36 | 14 | 3 | 3 |
| 62 | Music | 622 | 89 | 4 | 4 |
| 63 | Tutorial | 209 | 209 | 10 | 10 |
| 67 | AnimTree | 90 | 26 | 18 | 12 |
| 68 | Vibration | 9 | - | 9 | 9 |
| 71 | wWiseSoundBank | 33,093 | 2,612 | 12 | 10 |
| 72 | Speaker | 1,692 | - | 1 | 0 |
| 73 | Item | 13,274 | 13,274 | 56 | 32 |
| 74 | PlayerClass | 9 | 9 | 75 | 47 |
| 76 | FogVolume | 65 | 7 | 2 | 2 |
| 77 | Biome | 1,523 | 124 | 5 | 2 |
| 78 | Wall | 235 | - | 1 | 1 |
| 79 | SoundTable | 2,833 | 305 | 4 | 4 |
| 80 | Subzone | 730 | 730 | 21 | 11 |
| 81 | MaterialValue | 2,830 | - | 0 | 0 |
| 82 | MonsterFamily | 149 | 48 | 1 | 1 |
| 85 | MaterialValueSet | 546 | - | 0 | 0 |
| 86 | WorldState | 868 | - | 0 | 0 |
| 88 | VectorField | 42 | - | 7 | 1 |
| 90 | Storyboard | 506 | 3 | 46 | 45 |
| 92 | Territory | 102 | 3 | 1 | 1 |
| 93 | AudioContext | 604 | 117 | 6 | 5 |
| 95 | DemonScroll | 1 | - | 1 | 1 |
| 96 | QuestChain | 94 | 94 | 13 | 12 |
| 98 | ItemType | 162 | 154 | 17 | 13 |
| 99 | Achievement | 3,063 | 1,560 | 19 | 13 |
| 100 | Crafter | 13 | 13 | 22 | 12 |
| 101 | HoudiniParticlesSim | 106 | - | 10 | 1 |
| 102 | Movie | 36 | - | 6 | 6 |
| 103 | TiledStyle | 411 | 134 | 37 | 29 |
| 104 | Affix | 6,392 | 3,234 | 27 | 21 |
| 105 | Reputation | 44 | 44 | 17 | 8 |
| 106 | ParagonNode | 567 | 109 | 8 | 7 |
| 107 | MonsterAffix | 145 | - | 5 | 5 |
| 108 | ParagonBoard | 81 | 10 | 4 | 3 |
| 109 | SetItemBonus | 46 | - | 1 | 1 |
| 110 | StoreProduct | 9,469 | - | 41 | 5 |
| 111 | ParagonGlyph | 162 | 162 | 6 | 5 |
| 112 | ParagonGlyphAffix | 317 | 54 | 11 | 11 |
| 114 | Challenge | 28 | 1 | 2 | 2 |
| 115 | MarkingShape | 374 | - | 7 | 5 |
| 116 | ItemRequirement | 32 | 32 | 8 | 7 |
| 117 | Boost | 2 | - | 3 | 0 |
| 118 | Emote | 171 | 171 | 4 | 4 |
| 119 | Jewelry | 33 | - | 3 | 2 |
| 120 | PlayerTitle | 1,165 | 1,164 | 2 | 2 |
| 121 | Emblem | 119 | 119 | 2 | 2 |
| 122 | Dye | 93 | 29 | 4 | 3 |
| 123 | FogOfWar | 469 | - | 0 | 0 |
| 124 | ParagonThreshold | 53 | 19 | 2 | 2 |
| 126 | TrackedReward | 924 | 35 | 5 | 2 |
| 127 | CollisionSettings | 63 | 28 | 4 | 4 |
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
| 141 | MercenaryClass | 5 | 4 | 27 | 13 |
| 143 | MountProfile | 4 | - | 2 | 0 |
| 145 | CrafterTab | 32 | 29 | 17 | 7 |
| 146 | TownPortalCosmetic | 63 | - | 7 | 1 |
| 149 | FootstepTable | 50 | - | 3 | 2 |
| 150 | UIModal | 8 | - | 7 | 0 |
| 151 | CollectiblePower | 190 | - | 29 | 9 |
| 152 | AppearanceSet | 20 | 2 | 1 | 1 |
| 156 | Raid | 2 | - | 5 | 2 |
| 157 | BattlePassTier | 1 | - | 0 | 0 |
| 158 | Zone | 13 | 13 | 3 | 1 |
| 160 | DeathKit | 1 | - | 0 | 0 |
| 162 | CommunityModifier | 20 | - | 0 | 0 |
| 165 | DataStore | 15 | - | 41 | 34 |
| 166 | BehaviorContainer | 3 | - | 223 | 72 |
| 167 | ActorService | 69 | 12 | 14 | 9 |
| 169 | Vendor | 22 | 22 | 13 | 12 |
| 170 | GenericSkillTree | 14 | 4 | 1 | 1 |
| 172 | Crowd | 26 | - | 3 | 2 |
| 173 | CrowdTemplates | 18 | - | 1 | 1 |
| 174 | CrowdPlacements | 30 | - | 1 | 1 |
| 175 | VisualRemap | 88 | - | 3 | 3 |
| 176 | PowerModifier | 44 | - | 1 | 0 |
| 177 | UIDesignerNotification | 12 | - | 12 | 2 |
| 180 | Indicator | 6 | - | 7 | 0 |
| 181 | Pip | 14 | 2 | 1 | 1 |
<!--/counts-->
