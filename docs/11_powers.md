# 11. File survey, part 8: powers (group 29) and effect groups (group 14)

Group 29 (`PowerDefinition`) has 10,321 SNOs: player skills, passives, legendary and paragon powers, monster attacks, item and shrine effects. Group 14 (`EffectGroupDefinition`) has 35,471 SNOs: the visual and audio side of casts, hits, deaths and scripted moments.

Measured on build 3.3.1.74542 with these `swsurvey` commands, reading from disk only:

- `shape 29` and `shape 14`, over all records;
- `formulas 29`, which reads every text formula of the group;
- `rec <id>`, one record as JSON.

10,308 powers and 35,340 effect groups read; the 13 and 131 that do not are exactly the encrypted SNOs of these groups (`11_helper_tables.md` EN1). Meanings of enum numbers are HYPOTHESIS unless stated.

## PW1. A power record

A `PowerDefinition` has 217 fields. Grouped by role, with examples from `Sorcerer_FireBolt` (153249):

- **Identity and tags.** `szInternalName`, `tPrimaryTag` and `arSkillTags`, whose skill tags are GBIDs; `eSkillCat`, `eCategory`, `bIsBasicAttack`, `bIsPassive`, `snoClassRequirement`, `bMustBeLearned`.
- **Use.** `ePowerTargetingType`, `bCastTargetEnemies`, `bCastTargetAllies`, `bRequiresActorTarget`, `bWalksCloserIfOutOfRange`, `bRequiresPathToTarget`, `eLOSCheck`, `bUsableInTown`, `bUsableInCombat`, `ePowerCancelCapability`.
- **Costs and timing**, all text formulas (PW2): `tAttackSpeed`, `tCooldownTime`, `tMaxCharges`, `tRechargeTime`, `tChargeCost`, `tHealthCost`, `arResourceCosts` (`tMinRequired`, `tInitialCost`, `tChannellingCost`), `tAttackRadius`, `tCombatEffectChance`.
- **State during the cast.** `bInvulnerableDuring`, `bUntargetableDuring`, `bCannotBeInterruptedDuring`, `bIgnoreGravityDuring`, and `arCCInfo`: 14 crowd-control entries, each with `tUsableDuringCC`, `tImmuneToCCDuring` and `tBreaksCC`. The entry's place is the number of the control, as in `arCrowdControlEffects` (HYPOTHESIS, borne out by the values: by default a power is usable under 0, 1, 3, 4, 5, 9 and 12, slows and the like, and not under 2, 7, 10, 11 and 13, stun, daze, freeze, knock down and fear). `Barbarian_WrathoftheBerserker` breaks all; `Barbarian_Leap` withstands them and is not usable while immobilized. Read for the hero's skills (`viewer/states.gd` `words_of`): what holds him keeps him only from the skills whose record says so, a skill that breaks a control frees him when it is used, and what it withstands does not take hold while he does it. Monsters the same (`States.may_use`, `combat.gd`, rule `fight.cc_by_power`): of 299 foes' powers nearly all are usable under 0, 3, 4, 5, 9 and 12, 272 under 1 (leaps are not), four while stunned (the knights' shields among them); `cannibal_brute_frenzy` breaks 0 and 9. The entries hold no time: how long a control lasts is told by the buffs alone.
- **Animation.** `ePowerAnimPriority`, `eAnimationLayer`, `eAnimationBoneMasking`, `bPreplayAnimation`, `snoPowerAnimationOverride`. `arPhases` is set in 4,566 powers, mostly monster powers: `PowerPhaseOneShot` (3,442) and `PowerPhaseLoop` (885), with phase jumps such as `PhaseJumpAnimEnd` (1,899) and `PhaseJumpDurationReached` (151). Player skills take their clips from the actor's anim sets (10 S8).
- **Effects.** `snoCastingEffectGroup` (e.g. `Sorc_fireBolt_cast`), `snoEffectGroupCastConfirmation`, the hit sounds `onHitSounds`, and per-payload hit effects (PW3).
- **UI.** The icons `hIconNormal`, `hIconMouseover`, `hIconPushed` and `hIconInactive`, image handles in the atlas frame index (`11_ui.md` UI4); `bVisibleInUI`.
- **Rules.** `ptScriptFormulas`, the numbered formulas `SF_0`, `SF_1`, …; `arPayloads`, what a hit does; `arBuffs`, effects over time; `arMods`, the upgrade choices of a skill; `arPetSpawns`.

## PW2. Formulas

Every `DT_STRING_FORMULA` field holds the formula as text and the size of a compiled form (`compiled_size`); the compiled bytes are not used here. Over all powers there are 987,701 formula fields:

- 1,952 are empty;
- 944,675 are a plain number;
- 41,074 are expressions.

Most expressions are in `ptScriptFormulas` (14,614), `tAttackSpeed` (9,683), buff durations (6,764), payload damage (`tDamage.tHitpointScalar`, 4,675), DoT damage (1,022), stack counts, CC timings, cooldowns, radii and resource costs.

**What an expression can name** (counts of references):

| Kind | Count | Examples and meaning |
|---|---:|---|
| `SF_n` | 25,761 | another script formula of the same power; 130 point past the power's own list |
| attribute names | 12,263 | `Attacks_Per_Second_Total` (9,696), `sLevel` (skill rank, 1,096), `Level`, `Paragon_Level`, `Weapon_Damage_Min_Total`, `Hitpoints_Max_Total`, `Resistance_Total` |
| `name#parameter` | 2,269 | a parametrized attribute: `AoE_Size_Bonus_Per_Power#Sorcerer_FireBolt`, `Resource_Cur#Fury`, `Resistance_Total#Cold`, `Affix_Value_1#Gloves_Unique_Sorc_101` |
| function calls | 2,834 | 57 functions (below) |
| `PowerTag.<power>."<name>"` | 2,726 | a value of another power, e.g. `PowerTag.SystemsTuningGlobals."Script Formula 0"` |
| `Affix.<affix>."<name>"` | 1,599 | an affix's value, e.g. `Affix.S05_BSK_Generic_004."Static Value 1"` |
| `Mod.<name>` | 805 | whether a skill upgrade is taken, e.g. `Mod.Upgrade3`, `Mod.UpgradeC` |
| `SNO.<group>.<name>` | 717 | a SNO by name, e.g. `SNO.Affix.S05_BSK_Generic_004` |
| `Owner.<…>` | 144 | the owner's attributes, for pets |
| `DesignerVar.<…>` | 3 | a designer variable |

376 distinct attribute names are used.

**Functions.** The most used are:

- `Table` (802 calls);
- `RandomFloat` (377), `RandomInt`;
- `AffixIsEquipped` (263), `ItemIsEquipped`;
- `GetCollectiblePowerLevel` (166);
- `Min`, `Max`, `Floor`, `Ceil`, `Round`, `POW` (in several spellings);
- `TableHealthToFlat`;
- paragon and glyph tests such as `ParagonGlyphAffixIsActive` and `ParagonNodeIsPurchased`;
- class mechanics such as `RogueComboPointsEnabled` and `NecroPetPassiveIsActive`;
- `SkillRank`;
- `ComputeCritChance`, `ComputeArmorDamageReduction`, `ComputeResistanceDamageReduction`.

Operators include `+ - * /`, comparisons and `? :`.

**Names a reader does not know.** Many cooldowns, charges, costs and damages of the classes' skills ask for an item, an affix or a seasonal power (`ItemIsEquipped`, `GetBonusMaxChargesForPower`, `GetCollectiblePowerEquippedSlotIndex`). `stats.gd` `_bare_value` works such a formula out with those at 0. HYPOTHESIS: they are bonuses the hero has not. So every cooldown, charge count and cost of the 198 skills in the kits comes out.

Two records have a slip in a choice: `SF_25 : 0 ? SF_1` (`Warlock_Command_Legion_Demon`), read as `SF_25 ? 0 : SF_1`, as its description says; and `Mod.UpgradeB ? 0 : SF_2 : SF_46 ? 0 : SF_2` (`Barbarian_IronMaelstrom`), where what stands behind the whole choice is left out (HYPOTHESIS).

**`Table(n, x)`** reads row n of the balance table `PowerFormulaTables` (SNO 1342, balance type 17), at column x. The table has 40 rows of 151 values, and the rows have no names. Only rows 23 and 32–39 are used: row 34 in 619 calls, 36 in 68, 37 in 59, 35 in 42. HYPOTHESIS: x is the skill rank or level (`sLevel` in most calls), so row 34 is a scaling curve that runs from 1 at rank 0 to 17.4 at the last column.

**Example**, from `Sorcerer_FireBolt`:

- `tAttackSpeed = Attacks_Per_Second_Total*1.25`;
- `SF_4 = SF_13 * Table(34,sLevel)` with `SF_13 = 0.18`;
- payload 0 deals `tDamage.tHitpointScalar = SF_4` and applies a buff whose duration is `SF_0`;
- `SF_12 = Min(1.5, 1 + (AoE_Size_Bonus_Per_Power#Sorcerer_FireBolt / 2) + SF_11)`.

So a re-implementation needs a small expression evaluator, the attribute names, and the tables. It does not need compiled code.

## PW3. Payloads, buffs, mods

**Payloads.** There are 6,229 payloads in 3,431 powers, up to 25 in one. Each has:

- `dwID` and `dwPayloadId`;
- `tDamage` (`eType`, `tHitpointScalar`, `tFlatLevel`), `tDamageVariance`, `eForcedDamageType` (values 0–6: physical and the elements, HYPOTHESIS);
- `eClassBaseDamageScalar`, per class 0–7;
- `tHeal`, `tFortifiedHealth`, `tApplyFreeze`, `tApplyChillAmount`, `bApplyVulnerableDebuff`;
- `arBuffsToApply`, whose `dwBuffToUseDataID` is the `dwID` of a buff of the same power (checked on `Sorcerer_FireBolt`: both payloads point at their buffs);
- hit effects `snoNormalHitEffectGroup` (e.g. `actor_getHit_firebolt`) and `snoTargetImpactEffectGroup`; `ePayloadDefaultHitEffectType` (2 on 5,785 payloads, 1 on 232, 0 on 212), `flHitFlashDurationScalar`, `snoItemTypeMainHandEffectsOverride`: 14_effects.md "What a blow shows".

**Buffs.** There are 20,055 buffs in 7,256 powers, up to 65 in one. Each has:

- `dwID` and `dwBuffId`;
- `tDuration`, `bInfinite` (9,634), `tMaxStackCount`, `tMaxExtendDuration`;
- `tDOT`, `tDamageShield`, `tCrowdControl` (`tSlowAmount`, `tChillAmount`, `tStaggerMultiplier`);
- `bHarmful`, `bDealsDOT`;
- `bVisibleInUI`, `hIcon`, `bShowDuration`, and shader map overrides.

**Mods.** `arMods` holds a skill's upgrades: `szName` (a label hash), `dwModId`, `dwModMask`, `nMaxPoints`, `eModType`, skill tags to add or remove, and icon overrides. Formulas test them as `Mod.<name>`.

## PW4. Effect groups

An `EffectGroupDefinition` has:

- `flDuration` and `dwEffectFlags`;
- `ptEffects`, its items (361,093 in all);
- `arSortedEffectIndices`, `nEffectWeightMethod`;
- `tFallbackEffect`, always empty (`TriggerEventNull`);
- `snoPower`, `snoPowerEffectParam`, `snoConversation`;
- `ptHardpoints`, `szOriginLocatorName`, `tLoopDelay`.

An item can be limited to surfaces (`snoSurfaces`), weapon item types, actor variants or monster archetypes, so a hit plays the right sound on stone or flesh. HYPOTHESIS: `dwWeight` picks one of several at random.

Each item holds one `MsgTriggeredEvent`: a message key (`dwMsgKey`, 5000 in 329,014 items) and one trigger event. The event types are:

| Event | Count | What it does |
|---|---:|---|
| `AddObject` | 107,384 | attaches an object at a hardpoint: particles (group 27, 66,965), actors (11,283), sounds (10,248), lights (23, 5,635), weather (47, 5,166), marker sets, explosions, shakes, ambient sounds, fog volumes, crowds, vibration |
| `SpawnObject` | 48,781 | places an object in the world: sounds (29,338), particles (14,536), explosions, actors, lights, shakes |
| `Foley` | 43,393 | a foley sound from a sound table (group 79) |
| `ActorPlayAnimation` | 19,784 | plays an animation on the actor |
| `ObjectLookAt`, `ObjectTurnToFace`, `ObjectTurnToOriginalFacing` | 43,135 | turns actors |
| `AddEffectGroup` | 14,942 | starts another effect group |
| `CameraTransitionToObserver`, `AttachCamera`, `CameraChangeNearFarPlanes` | 15,125 | camera work in scripted scenes |
| `PlayConversationLine` | 12,864 | plays a conversation node (`dwConversationNodeID`, `11_conversations.md`) |
| `Footstep`, `Voice`, `SetAudioState` | 23,826 | sound |
| `FadeOtherPlayers`, `Fade`, `HitFlash`, `ChangeLook`, `AddTrail`, `AddRope`, `EnableRagdoll`, `DisableConstraint`, `ActorMovement` | | presentation |

So effect groups are also the track format of in-game cutscenes: camera, animation, conversation lines and fades in one group.

## PW5. Links

- A power points to effect groups (cast, cast confirmation, hits), sounds, conversations, linked passive powers, enchantment and mount powers, requirements (class, skill, item, condition in group 51), and GBIDs (skill tags, seasonal tags).
- An effect group points back to its power, and to particles, actors, sounds, lights, weather, explosions, shakes, sound tables and animations by name.
- Formulas reach affixes (group 104), other powers, attributes and balance tables by name (PW2).
- Actors carry their power lists. Classes carry skill kits (group 39) and skill trees.

## PW6. What a re-implementation needs

- An expression evaluator for PW2 formulas.
- An attribute store with the 376 names.
- `PowerFormulaTables`.
- The rules that turn a payload into damage. They are in the game's code, not in the files: the formulas give the inputs; crits, resistances and armor come from functions such as `ComputeCritChance`.
- Playback of effect groups: one handler per trigger event type, starting with `AddObject`, `SpawnObject`, `ActorPlayAnimation` and the sounds.

**What a skill must be held with.** `snoSkillRequirement` names an ItemRequirement (group 116): `AnyWeapon` in 73 of the classes' powers, one class's weapons in 167, `DualWield` 13, `Ranged` 7, `TwoHandedSlashing` 7, `TwoHandedBludgeoning` 4 and so on. Its `arItemLabels` are the item types' labels, all of them asked for with `bRequireAllLabels`, `bDualWielding` two weapons. HYPOTHESIS: any weapon worn serves (a barbarian's arsenal), not only the one in hand. A skill whose need nothing worn meets is dimmed on the bar and not used.

**What a skill gives the hero.** `viewer/skill_gains.gd` reads it, `stats.gd` `_own_of` puts the numbers in, `hero_guard.gd` keeps what runs, `power_events.gd` the lines for the sums.

- The record holds the numbers (`ptScriptFormulas`), the times (`arBuffs[].tDuration`), the barrier (`bHasDamageShield`, `tDamageShield` with `eType` and `tHitpointScalar`) and the picture (`hIcon` of a buff with `bVisibleInUI`). No field names the attribute a buff changes.
- The skill's English description (`Power_<name>`, "desc") does: "increasing your damage dealt by [{SF_1}\*100|1%x|] for [{SF_2}|1|] seconds". A buff or payload it names (`{buffduration:SHOUT}`, `{shield:ICE_BARRIER}`) is the one whose `dwID` is the hash of that name. A state's word means what `PowerKeywords` (227393) says of it: Berserking 25 % damage and 15 % speed, Immune also Unstoppable.
- Parts between `{if:...}` are kept for each answer of their conditions; which holds is asked of the record's formulas when the skill is used.
- Read so in 34 of the 198 skills: speed of movement and of attack, damage, armour, resistance, reduction, block, dodge, critical chance, life, regeneration, resource, healing, barriers, Immune, Unstoppable, Unhindered, Stealth, "Life from being reduced below 1". What stands after "Passive:" holds while the skill is on the bar.
- HYPOTHESIS: `eType` 5 of `tDamageShield` is a share of the whole life. A skill whose description names no `{payload:`, no `{dot:` and no "of your damage" does none (30 skills): the payloads of its record are its upgrades'. A barrier is used up before life, the one that ends first before the others. A pace "which decays over" its time does so evenly. Stealth ends, with all else that skill gave, when a skill that strikes is used.
- OURS: the place, size and shade of the pictures over the bar and the barrier's number (`hud.gains_px`, `hud.gains_up`); healing over a time given evenly. `fight.skill_gains` puts it all off.
- NOT COUNTED: the allies' part; the place an effect is bound to (it goes with him); Volatility; a sentence with a condition other than a hit or a spent resource.

The check is `viewer/checks/check_skill_gains.gd` (`list` prints each skill's lines). Not seen in a window: the pictures.

**Whom a skill calls.** `viewer/skill_calls.gd` reads it, `stats.gd` `_calls_of` puts the numbers in, `summons.gd` (`combat.summons`) keeps those who are out.

- No power record names the one it calls. The game's list of dependencies (`base/DependencyTable.dat`, `depends.gd`) has the actor under the skill or under its `arLinkedPassivePowers`; the wolves and the skeletal warriors are found from the other end, by the AI (`ptMonsterData.arAIBehaviors`) that names the skill. An actor without monster data is none of them, nor is an `Emitter` without an AI.
- How many, for how long, how many at most and how often is in the description: "Summon [SF_53] Ancients ... for {SF_0} seconds", "up to a maximum of {SF_3} mages", "every 2 seconds". The numbers are the record's formulas, `{buffduration:X}` the buff's `tDuration`. `flSummonLifetime` and `nSummonMaxConcurrent` of these actors say nothing. 21 skills call somebody.
- A paragraph that begins with "Passive" is a companion who is there while the skill is on the bar; the others come when it is used, and the oldest leaves when there are too many. Then the use strikes nobody by itself.
- He strikes with the powers his AI names, by their clips, reach and hit frames; the damage is the payload the description names (`{payload:X}` is `arPayloads[].dwID`), with the hero's weapon and bonuses. "Active: Command ..." hands the hero's blow over to those he has; "mimics your actions" repeats his blow for the part told.
- HYPOTHESIS: several actors under one skill are its shapes (the golem's three), but where the text calls as many as there are (the Ancients); `_UpgradeX` in the name is the shape of that upgrade; where a text names several payloads, a blow takes the one nearest to its own share; one who cannot walk (the hydra) comes out before the foe.
- Who of them can be hurt: those of a kind (GameBalance `PetTypes` 211780) with `bHasMinionHealthBar`: wolves, skeletons, the golem, the grizzly, some demons; not the hydra, the Ancients, the shadow, the ravens. No record gives them a life. HYPOTHESIS: the part `fight.summon_inherits` of the hero's life, armour and resistances, 0.3, the one number of this kind (`Necromancer_Golem_Passive` SF_8 `0.3*SF_7`, of the resistances), times the lines for it. OURS: a fallen companion of a passive part is back after `fight.summon_down` 10 s; `fight.summon_heals` a second without foes; `fight.summon_hurt` puts it off.
- OURS: `fight.summon_ring`, `summon_far`, `summon_reach`, `summon_rest`, `summon_unseen_every`, `summon_mimic_after`; `fight.summons` puts it all off. An actor without a model (the ravens, the creeper, the Mastermind) strikes unseen.
- NOT COUNTED: those a kill or another skill's use calls (`Warlock_SigilOfSummons`, the Vanguard's second), the skill tags a kind of servant gains by its choice (`arGainedSkillTags`).
- Of the golem, the mages and the warriors the kind the player chose comes ("What a class has of its own"), the first when he chose none. Over those with `bHasMinionHealthBar` stands a bar of life (`own_bars.gd` `read_servant`, drawn by `hud.gd`): the sizes and pictures of `HealthBarWrapper_Follower` in the dialog Nameplate 57449. HYPOTHESIS: this template is the servants' (its fill is `HealthBar_Friendly`; none bears their name). OURS: shown also while nothing is lost (`hud.servant_bars_whole`), the height of the hero's own bar; `hud.servant_bars` puts it off.

The check is `viewer/checks/check_summons.gd` (`list`). Not seen in a window.

**The places a skill takes.** `viewer/skill_zones.gd` reads them from the description and keeps them in the fight (`combat.zones`); `stats.gd` `_zones_of` puts the numbers in. 28 skills have one.

- Three kinds. A curse ("Curse the target area") is laid once on all there and then goes with each of them: its slow, its Weakened, its blow "every {SF_17} seconds", its answer "each time they deal direct damage". A lasting place (Blizzard, Blight, Firewall, Hurricane, Consecration, the traps) hurts who is in it, as long as he is. A roar or a nova lays its states on all near the hero once.
- How far: the record's first formula that multiplies a number by its bonus to areas (`AoE_Size_Bonus_Per_Power#...`): Decrepify 4 m, Blizzard 4.5, Blight 2, Hurricane 3.5, Ravens 2.5. A wall of fire has its length there, and half of it is the radius.
- How much: `{dot:X}` is a second's share, `{payload:X}` "over n seconds" the sum of them all, "every second" each. `{dot:TOOLTIP_BLIZZARD_DOT}` is `SF_1 * SF_10`, four seconds of the `SF_1` its other buffs deal: such a product is taken back to the second's share.
- Weakened: the part a foe deals less is only in the text, "15% reduced damage" (string list `SkillTags`, `Keyword_Weaken_Description`); Debilitating Roar names its own.
- When all the damage told is the place's, the use strikes nobody by itself; when a blow is told before it (Blight), the place begins where that blow landed.
- What is seen: the effect groups the dependency list has under the skill. HYPOTHESIS by their names: `..._aoe`, `..._area` or the skill's own lies on the ground, `..._persistent`, `..._application`, `..._debuff` is on each one held.
- OURS: `fight.zone_radius` for records without such a formula, `zone_every` for "continuously" without a number, `zone_seen`, `zone_trap_waits`; `fight.zones` puts it all off.
- NOT COUNTED: the pull towards the middle (Inferno), channelled skills, what a corpse sets off, "stacking up to", how many traps may lie. A wall of fire is a circle. The poison of a trap ends when the foe leaves. A plain blow over an area (Meteor, Ground Stomp) still strikes one foe.

The check is `viewer/checks/check_zones.gd` (`list`). Not seen in a window.

**Skills of several uses.** `arRecastPowerSequence[]` of the record names the power each further press plays (`tAutomaticRecastStartInfo.snoRecastPower`) and what upgrades it asks (`PowerConditionHasModPoints`, `szPowerMod`, `bInverse`); `tRecastTimeoutSeconds` is how long the next one waits. Iron Maelstrom has two more uses, Zenith (`Paladin_Trinity`) one. `combat.gd` `hero_skill` reads them with their clips (`then`), `hero.gd` `bar_use` says what a slot plays now.

- Iron Maelstrom has no clip under its own name: its first one is that of `Barbarian_IronMaelstrom_Attack_1`. HYPOTHESIS: the power under it that is none of the further uses and has the same share of the weapon.
- These powers have no description, so what they lay is read from their buffs (`tCrowdControl.dwCCFlags`, `tDOT`). HYPOTHESIS: each that lasts some time is laid by the blow. The cooldown begins when the last use is done or its time is out (HYPOTHESIS too).
- OURS: a blow whose record gives no reach at all has that of the plain attack.
- NOT READ: sequences without a power (`bManuallyStartPower`, the Warlock's), the weapon each use is struck with, the second contact frame of the third attack.

**A skill that sets off others.** "Whenever you Cast, trigger a random Skill:" and a list of shown names (Unstable Currents): the names are looked up among the class's skills (`power_lines.gd` `_set_off`); while the buff lasts, each use of a learned skill makes one of them strike the nearest foe (`hero_guard.gd` `_sets_off`). Only its blow, not its missile, is there. `snoAutoCastingEffectGroup` is then seen on the hero (HYPOTHESIS: the effect of a cast that comes by itself); four powers have one: Chain Lightning, Death Blow, Steel Grasp and a boss's power of a season.

**A wall round a place.** "a prison ... that surrounds the target area for {buffduration}" (Bone Prison): `skill_zones.gd` puts pieces of the skill's own actor on a ring, as many as its box is wide (`ptCollData.aabbCollision`, 3 m). OURS: `fight.prison_radius` 2.25 m (the record has `SF_5` and `SF_27` of that size, nothing says which is the ring); foes within stay within, the others stay out, the hero passes, the pieces are not broken.

The check is `viewer/checks/check_recasts.gd`. Not seen in a window.

**What a skill heaps up and spends.** `viewer/skill_stacks.gd` (`combat.stacks`) reads and keeps it, `stats.gd` `stack_kinds` and `_stacks_of` put the numbers in.

- The keywords are in the string list `SkillTags` (`Keyword_<x>_TagName`): Resolve, Ferocity, Overpower. What a stack does is in the text of the power that bears the same shown name (`Buff<n>_Description`: "Armor increased by [{SF_0}\*100|%|] while active. Direct damage consumes a charge. Stores up to {SF_1} charges."), or in `Keyword_<x>_DynamicDescription`, which names a power's formulas. The time is the text's, else the `tDuration` of the buff whose `tMaxStackCount` is more than 1. Now: Resolve armour +25 % while there is one, 8 at most, a direct blow takes one; Ferocity attack speed +5 % each, 4, 4 s; Overpower damage +15 % each, 4, 4 s.
- Who gives and who spends is in the descriptions of the skills and of their upgrades: "grants [SF_33] stacks of Overpower", "every n seconds", "overfills your Overpower by n" (past the most), "consumes {SF_50} Overpower stack to ... damage by [x%]", "[x%] increased damage per stack of Ferocity".
- Fortify is a store of life: "Fortifies you for [x%] of your Maximum Life"; it heals him while he is hurt.
- A skill's own: Dark Shroud ("up to {SF_0} protective shadows", resistance by the shadow, the reduction at the full number, one gone with each direct blow) and Grizzly Rage ("[5%] (max. [150%]) each time you take or deal damage"), read by the form of the sentence, not by the skill.
- The upgrades of the tree: `Mod<n>_Description` belongs to `arMods[].dwModId` n and counts when it is bought. What it gives the hero is read as the skill's own text is; "Rend gains [x%] increased Cast Speed" is that skill's alone, always. A number that the payloads or the skill's own lines ask for already counts there (`Mod.<name>` in the formulas) and is left out.
- HYPOTHESIS: a new stack begins the time of all anew; "grants Resolve" without a number is one; Fortify holds no more than the whole life; a barrier that takes all of a blow does not save the stack.
- How fast Fortify heals: `GlobalData.flFortifiedHealthDrainPerSecondMin` and `…Max` (`17_globals.md` G2). `fight.stacks` puts it all off.
- A form he takes by its keyword's text alone: "Demonform increases your Maximum Life by [20%] and Demonology Skill damage by [30%]" (5 s, the one buff of `Warlock_Demonform`), "Shadowform ... can hold up to [6] stacks", "Arbiter form grants [15%x] increased Movement Speed". A skill gives one by "transforms you into ...", "gaining n stacks of ...", "as an Arbiter for n seconds". OURS: moving takes one stack of Shadowform each `class.shadow_seconds` (the text says only that it "consumes stacks").
- NOT COUNTED: Volatility; Shadowform's Stealth, an Arbiter's wing strikes and leap; Dark Shroud's shadows that give Energy instead, or burst; a bonus that wears off with each hit (Lightning Spear); sentences with Lucky Hit, "for each enemy", "3rd attack", a freeze, a block; what an upgrade does to a skill's shape, size or number of missiles, but for what the formulas hold.

The check is `viewer/checks/check_stacks.gd`. Not seen in a window: the pictures over the bar with their numbers.

**What a sentence gives.** `viewer/power_lines.gd` reads the texts of things' powers, paragon nodes, glyphs and the class's own passive powers (the druid's boons): 453 of 3,510 descriptions give lines. The numbers are the record's plain script formulas; nothing in a record names what they are of, the sentence alone does.

- All the time: "Gain [10%] increased Critical Strike Chance and [35%]x increased Lucky Hit Chance", "[25%] Dodge Chance and Movement Speed" (one number of two things), "Extend the duration of Ultimate Skills by [35%]" (`stats.gd` `lasts_longer`, with the attributes `Power_Duration_Bonus_Pct` and `Per_Skill_Tag_Buff_Duration_Bonus_Percent`).
- While something holds of the hero: Fortified, Berserking, a form, shapeshifted, stacks of a keyword (`stats.gd` `own_now`, kept by `hero_states.gd`); and by the stack, "Each Overpower stack increases your Earth Skill damage by [5%]x".
- "Lucky Hit: Storm Skills have up to a [20]% chance to ...": restore a resource, shorten a cooldown, give a stack, Berserking, heal, hold a foe or make it vulnerable, or a bonus for some seconds. The chance is the skill's own lucky chance times the sentence's; each power draws for itself.
- At once after an event: stacks; "each other Companion Skill has a [40]% chance to reset its Cooldown" (HYPOTHESIS: one with charges has them all back).
- "[40%] increased Cooldown Reduction Rate ... split amongst each equipped Defensive Skill": their cooldowns run faster by that, shared out among those on the bar.
- A Deadly Strike (`Keyword_DeadlyStrike`): "[100+100*Global_DeadlyStrikeDamage]x% increased damage. Critical Strikes cannot Deadly Strike": drawn for a blow that is no critical one.
- HYPOTHESIS: "Cast Speed" counts as attack speed for the skills named; Fortified is he whose Fortify is no less than his life; what an ultimate deals over a longer time goes on at the same rate; `sLevel` of a power without ranks is 1.
- NOT READ: new blasts, missiles and corpses, "stacking", "after n hits", slows by a lucky hit (the texts do not say how much).

The check is `viewer/checks/check_boons.tscn`.

**The hero's forms and Berserking.** `viewer/hero_states.gd`. A druid's skill changes his form by its tag (`Druid_Skill_Default_Shapeshift_Human`, `_Bear`, `_Wolf`); what a form gives is in `Druid_Shapeshifting_Passive` 2405131 (human: cooldowns and resource, wolf: speed, bear: reduction and life), Berserking in `Barbarian_Proc_Berserk` 213812 (5 s, speed 15%, damage 25%x). The lines that ask for a form, for a power he is under, or for a foe held by a trap or a curse count (`damage`, `softens`). After a skill that moves him, a defensive one, an evade or a dodge, the lines "for n seconds after" begin. Rules `fight.forms`, `fight.berserking`, `fight.speed_after`. The check is `viewer/checks/check_hero_states.tscn`. The body of the form is `hero_form.gd`'s (`10_actors.md`).

**What a class has of its own.** `viewer/class_ways.gd` reads what there is to choose and from which level, `way_lines.gd` what it does (out of the powers' texts), `way_fight.gd` (`combat.way`) does in the fight what is no sum; `ui_ways.gd` is the chooser, `skills.gd` `ways` keeps the choice in the save.

- The records (PlayerClassDefinition): `tSorcererData.arEnchantSlotUnlocks` two places, at 15 and 30, for the `snoEnchantmentPower` of any of 22 skills; `tBarbData` the expertise of the kind of weapon held, and one more kind always (the technique, level 15); `tPaladinData.arOathData` one of four oaths, 15; `tWarlockData.arSoulShards` one of four shards, 15, and one of its three fragments, 30; `tNecroData.arNecroArmyUnitTypes` for each of the three servants its kind and one of two upgrades or its sacrifice; `tSpiritbornData` a first spirit at 15, a second at 30.
- The formulas ask for these by name, and are answered (`stats.gd` `class_names`): `Weapon_Expertise_Level#<type>`, `GetItemTypeCountForPower`, `TechniqueSlotIsItemType`, `NecroPetPassiveIsActive(SNO.Power.X)`, `NecroArmy_Spec_For_Pet_Type#n`, `Warlock_Shard_Type`, `Warlock_Fragment_Index`. The necromancer's numbers of servants come out of this alone: 4 warriors, 6 with the Skirmishers' first upgrade, 2 when sacrificed.
- 65 of the 95 powers give something that is counted. Sums: as a legendary power's. Done in the fight: a two-handed sword's bleeding (20% of a blow over 5 s); the Zealot's Fervor, the echoes of his critical blows, what the full number gives; the Juggernaut's Resolve, spent by 8 for twice the damage, and never under one; the Judicator's marks, which burst after 3 s or by a Core skill; the Disciple's Arbiter; the enchantments, each a skill that comes by itself by its own event; what the necromancer's servants lay on foes, and his Fortify and barrier by them.
- HYPOTHESIS: two weapons of a kind count twice, the technique twice where the text doubles and once where it does not (the formulas of the same records); Fervor is 3 at most (the record's first formula, which no text names); a skill that comes by itself strikes one foe as one learned would, costs nothing and sets off no other; the mark of Judgement reaches 1.5 m (a number of its record without a name, `class.mark_near`); "the damage they take from you until they die" begins with the mark; a necromancer who chose nothing has the first kind of each.
- OURS: a barbarian's rank is one for each level after the fifth; the quests that open shards, golems and slots are not asked; how far a burst reaches (`class.burst_near`) and "around you" (`class.around_near`), which no text tells; the chooser's look and place, for the game builds these lists in code. `class.ways` puts it all off.
- NOT COUNTED: the enchantments of Spark and Lightning Spear (no Crackling Energy here) and of Teleport (the evade); Hex, Eviscerate, Volatility; the Vanguard's second demons and the demons a command sends; the spiritborn's first spirits but for what is read; servants' further missiles, shock waves, splinters, corpses, blood orbs, thorns; a mark's burst growing with the rank of its skill, and what other skills do with marks.

The check is `viewer/checks/check_class_ways.tscn`. Not seen in a window: the chooser, the servants' bar.

## PW7. Reader

- `swsurvey formulas <group> <defs>` gives the counts in PW2 for any group with formulas, e.g. 29 or 104 (affixes).
- `swsurvey rec <id> <defs>` prints a power or an effect group.
- `swsurvey shape 29|14 <defs>` lists every field path.
