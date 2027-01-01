# 11. Mercenaries

Read from every record of the groups named and from what they point at. HYPOTHESIS: a meaning not checked. OURS: a rule of this program where the files say nothing; each is a line `mercenaries.*` of `viewer/rules_default.json`. Code: `viewer/mercenary_records.gd` (the records), `mercenary_words.gd` (the descriptions), `mercenaries.gd` (the fight, the choice, the save), `mercenary_play.gd` (the tie to a play).

## ME1. Where it stands

| Record | What it gives |
|---|---|
| `GlobalMercenaryData` (group 21) | `arMercenaryClassData`: the four classes in the order that `eMercenaryClass` counts everywhere (0 Raheir, 1 Varyana, 2 Aldkin, 3 Subo); `dwMercenaryMaxLevel` 10; nine opportunities (`arMercOpportunityStringsForTooltips`) |
| `MercenaryClass` (141, 5 records, 4 in use) | the actor who is hired and the one who comes as a reinforcement (`snoActor`, `snoReinforcementActor`), the quest that brings him (`snoUnlockQuest`), his kit, his rapport (`snoReputation`), two sets of weapons, and for each set three powers with the seconds a reinforcement stays, the power he comes by and the one he goes by; `unk_7135d14` his iconic skill |
| `SkillKit` (by `snoSkillKit`) | the tree, in the form of a hero's |
| `GenericSkillTree` (170, 14 records) | four are the mercenaries' (a point taken back costs nothing), ten the war plans' |
| `Reputation` (105) | the points of each rank and its reward: `eRewardType` 5 a point for his tree (ranks 1 to 4), 3 and currency 60 the caches and the money of ranks 6, 7, 9 and 10, 6 the barter (5 and 8) |
| `MercenaryLevelScaling` (1522012) | by his level: life 0.3, damage 0.15 and 0.02 more a level, 0.4 less suffered |
| `LevelScaling` (206158) | by the hero's level: `flMercXPScalar` (0.01 at 1, 0.001 from 60), `flMercXPKillScalar_*` (elite 0.0015, boss 0.015), `flMercDamageCoefficient` |
| `Power_<name>` `desc` (group 42) | what his skills and talents do. Read in English, as `power_lines.gd` does; the numbers are the power's own script formulas |
| `tNPCServiceData` of an actor | `eServiceType` 5 with `eMercenaryClass`: the people of the Den |

Each class has six skills, three for each of his two sets of weapons. One of the three is his core skill, which brings a basic attack: the power its script formulas name (`PowerTag.<name>."Script Formula n"`) that is not in his kit. Aldkin has two sets of skills and no weapon.

The loadouts of the reinforcements' actors are copies of one another and wrong for some: the weapons are taken from `MercenaryClass`. All clips were found in the actors' own animation sets under the powers' names.

Groups 151 (`CollectiblePower`, 190) and 176 (`PowerModifier`, 44) have nothing of the mercenaries: the first are seasons' powers, the second variants of how the heroes' skills are aimed and held. Neither is used here.

## ME2. What runs

- **The hired one** goes with the hero, uses his bought skills when their cooldowns are over and his basic attack between them. He has a life, foes turn on him, he falls and rises.
- **The reinforcement** is another man, with one skill and one opportunity: a skill of the bar's place 1 to 6, any skill, the hero injured, a control on the hero. He comes only in a fight, by his own power, uses the skill, stays as long as his record says, goes by his own power, and comes again after the skill's cooldown.
- **Talents** act as their texts say, on the hero, on the foe or on his own skills. The iconic skills are Valiance (keeps off a blow of 15 % of the hero's life or more, every 30 s), Massacre (pace by kills), Blasphemous Fate (22 s without hold of the curse) and Seeker (marks a foe).
- **Taunt**: a taunted foe goes for the one who taunts it (`combat.gd` `_foe_of`).
- **Rapport** grows with the hero's experience; the reinforcement gets half while another is hired (text of `MercenaryUI`). Ranks give points and money. Another core skill takes all points back first, as the game's text says.
- **The save** keeps, in the part `mercenaries`, the nodes, the rapport, who is hired, and who helps with what.
- **Conditions** `PlayerMercenaryClassUnlocked` and `PlayerMercenaryClassIsEquipped` are answered.

## ME3. Hypotheses

- His level is his rank.
- His blow is his skill's share of the hero's own blow, times `flMercDamageCoefficient`, times his own damage scalar. His life is 0.3 of the hero's whole life.
- Rapport is experience times `flMercXPScalar` and the kill's scalar added up.
- A reinforcement uses the skill without talents, may be given any of the six skills, and waits that skill's cooldown.
- Parts that shorten one cooldown add up. The number 90 without a name in Blasphemous Fate is how often it comes; which curse it brings goes by the basic attack's fate.

## ME4. OURS

| Rule | Value | Why |
|---|---|---|
| `area`, `allies_within` | 3.5 m, 12 m | no radius is read for his skills |
| `beat`, `burst`, `burst_beat`, `holds` | 0.5 s, 3, 0.1 s, 4 s | the text tells no rhythm, count or time |
| `run`, `run_most` | 6.5 m/s, 12 m/s | Raheir's record has 50 m/s, Varyana's 0 |
| `down`, `heals` | 10 s, 5 % a second | no record says how he rises or heals |
| `helper_comes`, `helper_waits` | 3 m, 6 s | where he comes out; when he gives up |
| `fortify_seconds` | 5 s | fortify from him is counted as a barrier |
| `need_quests` | on | he comes after his quest; off: all four at once |
| `by_person` | on | using his person in the Den hires him, then makes him the reinforcement, then sends him away |
| `hire`, `reinforce`, `reinforce_skill`, `reinforce_when` | no choice | the choice made in DevTools |
| `auto_points` | on | points are spent in the kit's order until the player chooses |

The last three stand in place of the game's panel, which is not built (`panel.tabs_not_offered`).

## ME5. Not done

- The panel, the barter and the caches of the later ranks.
- Parts of nine talents: knocking back, skills that cost nothing, lucky hits, resistance to control, the size and the pull of an area, a potion dropped.
- The jump of Haunt to another foe, the demon's body and its own powers, Seeker's revealing.
- Not seen in a window: how they look, walk and hold their weapons, and the people of the Den.

Check: `viewer/checks/check_mercenaries.tscn` (with `list`: the damage of each skill and what is not counted).
