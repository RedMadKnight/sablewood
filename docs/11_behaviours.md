# 11. How monsters behave

Read from every record of groups 166, 29 (10,321) and 82 (1368 archetypes), from `ptMonsterData` of the 3653 actors of the foes' team, and from `base/DependencyTable.dat`. HYPOTHESIS: a meaning not checked. OURS: a rule of this program where the files say nothing, a line `fight.way_*` (and the few named below) of `viewer/rules_default.json`. Code: `viewer/monster_ways.gd`, asked by `viewer/combat.gd`. Checks: `viewer/checks/check_behaviours.gd`, `check_fight_tick.gd`.

## BV1. Group 166 is not how monsters decide

`BehaviorContainerDefinition` has three records: `Axe Bad Data` (empty), `BehaviorTest` and `SeasonalInventory_UI`. All their nodes are logic of the interface: `IfBehaviorNode`, `SetControlActiveBehaviorNode`, `SetTextBehaviorNode`, `SetColorPropertiesBehaviorNode`, `WaitBehaviorNode`, `CloseScreenBehaviorNode`, `BehaviorMessageHandlerBehaviorNode` and the like, with their plugs (`id`, `idConnection`, `editorUniqueId`, `plugFlags`). Four dialogs use them (11_ui.md UI7); no monster does. All its unnamed fields are these plugs and nodes: **not needed for a fight**, and 11_ui.md says what the dialogs lose.

What decides in the game are AI behaviours (group 3) and AI states (group 4). The client has **no record of either**: `arAIBehaviors` holds only ids. So no file here says when one strikes, waits, runs off or calls the others, nor how likely.

## BV2. What is left of the decisions

`DependencyTable.dat` still lists what each behaviour refers to: 1254 behaviours, their 2239 states, and the powers both name. Those of moving are records of their own and were read whole. How many foes' AI names them, and what is made of it:

| What the AI names | Foes | What its records give | Here |
|---|---|---|---|
| `AI_MoveTo`, `AI_TraversePath`, `AI_Idle`, `AI_LookAt` | 1944 to 2722 | nothing but facing | the chase and the waiting, as before |
| `AI_Wander` | 1977 | 6 m, rests of 1.5 to 4.5 s | not done: `ambient.gd` strolls by its own rules |
| `AI_ActivateAIProp` | 2403 | nothing | not done: which prop is the behaviour's |
| a taunt | 2097 | its clip | `taunt`: now and then between blows, or when it sees the hero |
| going round (`AI_CircleStrafe`, `AI_Circle`, `AI_Strafe`) | 1703 | `eMovementStyleOverride` 3, `eFacingStyleOverride` 1 (faces its foe), 6 and 10 (HYPOTHESIS: the ring, metres) | `round`: in the rest between blows, at `flSpeedStrafing`; one who shoots draws to the ring |
| `AI_Backpedal` | 1612 | 2 and 1 (HYPOTHESIS: 2 m) | `back`: a shooter when its foe is too near, others now and then |
| charge, leap, dash, pounce | 402 | `unk_b1f0f4e` or `tAttackRadius`: from how far | `rush`: the blow carries its body to the foe; 244 have one that strikes |
| teleport, blink | 360 | `SF_0` (the ghost's 20), `unk_b1f0f4e` | `evades` with a `jump`: gone and back elsewhere when struck |
| evade, roll | 306 | its clip; the side is in the name | `evades`: aside when struck |
| "enraged" powers | 144 | a blow of their own | drawn only below `fight.enraged_below` of its life |
| disperse, `Reposition`, flee, tether, burrow | 156, 32, 33, 13 | names only; the few with formulas (`Urivar_RunAway` 6 and 0.15, `CMP_Skov_Cosmic_Curator_Miniboss_RunAway` 2.5, 5, 15, 8) do not say what the numbers are | not done: no clip, or no number of known meaning |
| aggro (a start) | 65 | its clip | `notice`: as it sees the hero |

Of the 2816 foes that strike, `check_behaviours.gd` with "all" counts those who do it here: turning at their own speed 2808, taunt 2024, going round 1671 (1440 facing), stepping back 1610, a running table of their own 521, charge 244, evade 215, teleport 204, enraged blow 111, notice 17; a turning window in a blow 2366; clips drawn by chance 232.

**Turning.** `MonsterFamilyDefinition.arArchetypes[].tFacingData`: `flTurnSpeed`, `flRunTurnSpeed`, `flDefaultAttackTurnSpeed` in rad/s (12.57 mostly, 1.57 to 4.5 on big ones). A blow begins once the error of facing is within its power's `aFacingAngleThreshold` (1.75 or 3.14 mostly); in the blow it turns only within `arFacingWindows` (frames, degrees/s; HYPOTHESIS: 0 there means `flDefaultAttackTurnSpeed`). One can now be walked round.

**Running.** `gbidInCombatDynamicMovementData`, else `gbidDefaultDynamicMovementData`, name a row of the balance table `DynamicMovementData` (422757, 163 rows). Its pairs are the least and a spread (12 and 987, 20 and 979: to 999). HYPOTHESIS: full speed while it faces its way within the first tolerance, the least speed past the whole of it, and sprinting (`flDynamicSprintSpeed`) while its foe is as far as `tDynamicSprintDistances` say. A run without a row goes at the archetype's speed.

**Chance.** `ptPhaseInitialization` may leave the clip to `PowerConditionOnChance` (116 powers): each round of the same attack now draws it (`clip_phases.gd drawn`, `fight.clip_chance`).

**What a power keeps off.** `bCannotBeInterruptedDuring` (328 of the foes' powers): no reeling. `bUntargetableDuring`, `bInvulnerableDuring` (39, 32): nothing hurts it. `bCannotDieDuring` (53): a point of life stays. `bInterruptOnDamage` (8): a hit breaks it off. `bCastTargetPlayersOnly` (9): never at a companion.

**Phases by life.** No record of the client has them: `PowerConditionHasHealth` stands on 8 powers of 10,321. What a boss does below half its life is its AI's.

**Leashes** (`bDoesRetreat`, the globals' retreat) were read before: 10_actors.md. **OURS** besides the weights: one that sees the hero rouses the idle within `fight.way_rouse` 6 m of it after 0.3 s (nobody roused rouses others).

No rule of ours in `rules_default.json` had a record's value that was not already taken first, but for the turning at once and the single running speed, which now stand only for those without an archetype or a row.

**Cost.** `check_fight_tick.gd`, 80 fighting foes of four kinds, old and new code in turn on the same laptop: a frame's middle 15.0 and 16.3 ms before, 14.4 and 15.6 ms after. An actor loads up to ten more clips (going aside, back, turning, taunt, slips); how much longer a scene takes to load with them was not measured.

**Not seen in a window.** All of this is checked headless only.

## BV3. Fields of a foe's `ptMonsterData`

| Fields | Here |
|---|---|
| `snoMonsterFamily`, `szArchetype`, `arAIBehaviors`, `bDoesRetreat`, `dwCCImmunityFlags`, `flHPScalarOverride`, `flDamageScalarOverride`, `eOverriddenMonsterRarity`, `snoStaggerSettings`, `snoStaggerPower`, `arSummonActors`, `nSummon*`, `flSummonLifetime`, `bKillSummonsOnDeath`, `snoTreasureClass*`, `bForceLootDropOnDeath`, `tFixedAffixData`, `snoDisallowedAffixes`, `snoMainHand`, `snoOffHand`, `fIsNPC`, `tNPCServiceData` | used (10_actors.md and the files of each) |
| `eAITargetStyleNormal`, `eAITargetStyleElite` (1994, 1971; values 8, 9, 11, 10, 1) | unknown: numbers without a name; whom it goes for is OURS (`fight.target_*`) |
| `gbidAITargetingStyleNormal`, `...Elite` (14, 1) | not needed: their table `AITargetingStyles` is empty in the client |
| `dwLookAtTargetingFlags` (7 on 3576) | not needed: one value |
| `flBossCamera*`, `snoBossObserver` | not needed here: the camera's; almost all have the same defaults |
| `snoPowerPossessed` (19), `snoMount`, `vMountAttachOffset` (1) | not done: possession is its AI's; one actor is mounted so |
| `unk_1627b04`, `unk_dec81bb`, `unk_1e3ad71` (10, 3, 4, 5), `unk_2fc83ba` (3, 2, 1), `unk_64df7b`, `unk_6bce993`, `unk_12ecd6a`, `unk_e4c90d3`, `unk_50569ba`, `unk_4b1672a`, `unk_6b4a81d`, `unk_c0565bf`, `unk_7859c5b`, `unk_68f046c`, `unk_7c902e4`, `unk_c3861c3`, `unk_43a5b25`, `unk_f8ee66e` | unknown |

## BV4. Fields of an archetype

| Fields | Here |
|---|---|
| `szArchetypeName`, `flSpeedWalking`, `flSpeedRunning`, `flSpeedSprinting`, `flSpeedStrafing`, `tFacingData` (all three), `gbidDefaultDynamicMovementData`, `gbidInCombatDynamicMovementData` | used |
| of the row: `tDynamicFacingTolerances`, `tDynamicTurnSpeeds`, `tDynamicRunSpeeds`, `tDynamicSprintDistances`, `flDynamicSprintSpeed`, `flDynamicSprintTurnSpeed` | used |
| of the row: `flDynamicAccelerationSpeed`, `flDynamicDecelerationSpeed`, `flDynamicDecelerationDistance` | not done: a foe is at full speed at once. The 163 rows do not tell the unit: 0 to 15, 0 to 7, -1 to 8; as m/s² the commonest 0.5 would take 10 s and more to a run, as seconds 15 on a running goblin makes no sense |
| `flSlowTiltSpeed`, `flFastTiltSpeed`, `flFastTiltAngleThreshold`, `flMaxTiltAngle`, `eTiltType`, `eTiltTypeOnDeath` | not done: the body's lean on a slope, no matter of the fight |
| `eComplexity` (103), `unk_b291cd3`, `unk_62bcffa`, `unk_301c43c`, `dwFlags`, `unk_904bb00`, `unk_28c7e7c`, `unk_63732a6`, `unk_38d1c6b`, `unk_c86d0b9` | unknown |

## BV5. Fields of a power

340 fields are filled somewhere in the 10,321 powers and their phases, jumps and conditions; 156 are named in the code. "Foes": of the 3157 powers foes have clips for. "And fewer": the first field's number is the greatest.

**Used:** `arBuffs`, `arCCInfo`, `arConditions`, `arEndingPreplayed`, `arFacingWindows`, `arLinkedPassivePowers`, `arMods`, `arPayloads`, `arPhaseJumps`, `arPhases`, `arProjectileOverrides`, `arRecastPowerSequence`, `arResourceCosts`, `arSkillTags`, `bAllowsDeadTargets`, `bAutoTargetingEnabled`, `bCannotBeInterruptedDuring`, `bCannotDieDuring`, `bCastTargetAllies`, `bCastTargetEnemies`, `bCastTargetPlayersOnly`, `bEnd`, `bInterruptOnDamage`, `bInverse`, `bInvulnerableDuring`, `bIsPassive`, `bMustBeLearned`, `bPassabilityDuringEnabled`, `bRequiresPathToTarget`, `bSetLookAtTarget`, `bUnlockedFromNavmeshDuring`, `bUntargetableDuring`, `bVisibleInUI`, `dwType`, `eCategory`, `eDamageType`, `eFacingStyleOverride`, `eMovementStyleOverride`, `ePowerTargetingType`, `eType`, `flCastingEffectGroupDuration`, `flSeconds`, `flValue`, `hIconNormal`, `ptPhaseInitialization`, `ptScriptFormulas`, `snoActor`, `snoAffix`, `snoAutoCastingEffectGroup`, `snoCastingEffectGroup`, `snoConversation`, `snoPower`, `snoSkillRequirement`, `szPowerMod`, `tAttackRadius`, `tAttackSpeed`, `tAutoChannelledDuration`, `tCastingEffectGroupHardpointOverride`, `tChance`, `tCombatEffectChance`, `tCooldownReductionCoefficient`, `tCooldownTime`, `tMaxCharges`, `tMovementPowerData`, `tPhaseName`, `tPhaseToJumpTo`, `tPrimaryTag`, `tRecastTimeoutSeconds`, `tRechargeTime`, `tResourceCostReductionCoefficient`.

| Fields | Powers that have them | Here |
|---|---|---|
| `bDefensive`, `szInternalName` | 1337 (foes 417) and fewer | not needed: a note for its makers |
| `ePowerAnimPriority`, `ePowerAnimMovement` | 4822 (foes 85) and fewer | not done: how clips are laid over one another; here one clip plays at a time and GetHit or a wince over it |
| `unk_3837f2a`, `unk_1f1fcc`, `bPreplayAnimation`, `eAnimationBoneMasking`, `unk_92fea1c`, `unk_4bf03ff`, `bOverkillStacked`, `unk_7a86b64`, `bPlayNormalHitSound`, `eTargetLockBehavior`, `bWalksCloserIfOutOfRange`, `unk_950971c`, `unk_79e716a`, `unk_b9b985`, `unk_bcdb405`, `unk_807540f`, `unk_699d1c4`, `unk_e7fc6fa`, `unk_8d0166c`, `unk_17dddfd`, `bUsableInTown`, `bUsableInCombat`, `bUsableInPrologue`, `arCollisionSettings`, `unk_143fe9f`, `unk_b0a1a71` | 10288 (foes 3154) and fewer | not needed: one value in (almost) all records, so it tells nothing apart |
| `tHealthCost`, `tChargeCost`, `tRechargeAmount`, `tCastTargetNecroCorpsesOnly`, `bIsBasicAttack`, `bCanSteer`, `eSkillCat`, `snoEnchantmentPower`, `snoClassRequirement`, `arCastingEffectOverridesByVisualRemap`, `arDamageRemapConditions`, `ePowerFallback`, `arModifierProfiles`, `arPetSpawns`, `bIgnoreSkillRanks`, `arConditionalDependencies`, `snoHeroConditionRequirement`, `bUsesWeaponExpertise`, `eShapeshiftForm`, `snoItemRequirement`, `fCancelOnMount`, `fCancelOnUsePower`, `bForceLearned`, `fCancelOnEvade` | 10308 (foes 3157) and fewer | not needed: the heroes' skills: class, cost, learning, enchantments, profiles; not a matter of how monsters fight |
| `snoEffectGroupCastConfirmation`, `fMouseAssignable`, `fHotbarAssignable`, `hIconMouseover`, `hIconPushed`, `hIconInactive`, `hIconRound`, `bTargetGroundOnly`, `bIsCraftItemName`, `bAimedPower`, `bShowCastConfirmation`, `bDisableCastConfirmationOnController`, `hIconInactiveMouseover`, `bSnapToTarget`, `gbidHotbarCountPetType`, `snoEffectGroupCastConfirmationOnTargetActor`, `fCannotLMBAssign`, `bCaptionsInside`, `hChannelingString` | 10302 (foes 3156) and fewer | not needed: the heroes' controls, buttons and icons: no monster has them; a matter of the interface |
| `ePowerCancelCapability` | 10210 (foes 3123) | unknown: read and named in a comment: the evade alone has 5, its meaning for the others is not known |
| `bIsApproachPower`, `bPassabilityDestEnabled`, `bRequiresActorTarget`, `snoPowerApproach` | 113 (foes 19) and fewer | not needed: how one comes near before it: AI_MoveTo nearly always, which is what every foe does |
| `bInvisibleDuring` | 7 (foes 1) | not done: one foe's power only |
| `PhaseJumpNotMoving.flDistanceThreshold`, `PhaseJumpDestinationReached.flDistanceFromTarget`, `PhaseJumpDistanceReached.flDistance` | 57 and fewer | not needed: the end of a way: a rush ends with its blow (monster_ways.gd) |
| `bScalableDuration` | 9 | not done: 9 powers, a phase stretched with the attack speed; a foe's speed is not changed here |
| `nAudioImportance` | 123 (foes 69) | not done: which of two noises is heard first; area_sound.gd has no such queue |
| `eAnimationLayer` | 417 (foes 235) | not done: the layer a clip is laid on; flinch_modifier.gd has it for the wince, everything else plays over the whole body here |
| `bForceSheath` | 243 (foes 23) | not done: the weapon is put away meanwhile; 23 foes' powers, not shown |
| `bAutoChannelled`, `bChannelled`, `bChannelledMovement` | 59 (foes 9) and fewer | not needed: length and steering of a held skill; a foe's loop goes by its phases (clip_phases.gd) |
| `eLOSCheck` | 7 (foes 4) | not needed: 1 on seven powers, and it does not tell which blows a wall stops (combat.gd barred asks the walk grid) |
| `PowerConditionHasBuff.tBuffs`, `PowerConditionHasBuff.eSubject`, `PowerConditionHasBuff.eCheckMethod` | 403 and fewer | cannot be judged: a buff laid by scripts we do not have |
| `PowerConditionIsCrowdControlled.dwCrowdControlTypes`, `PowerConditionIsCrowdControlled.unk_9abc702`, `PowerConditionIsCrowdControlled.unk_559a52b` | 21 and fewer | not done: a phase broken off by a control; here a control breaks off the whole blow (states.gd) |
| `eHitSound`, `onHitSounds` | 378 (foes 148) and fewer | not done: the noise of a blow; clip_sound.gd takes it from the weapon and the body instead |
| `snoPowerAnimationOverride` | 344 (foes 26) | not needed: the key its clip goes by instead of its own name; of the foes' powers 26 have one, most of them affixes, whose key monster_traits.gd asks for itself |
| `PowerConditionDistanceToTarget.flDistance` | 36 | not done: the next phase by how near the foe is (9 at the beginning, about 30 between phases) |
| `arHitReactionOverrides` | 6 (foes 3) | not done: three foes' powers |
| `bIgnoreGravityDuring` | 69 (foes 34) | not done: falls are not reckoned in a foe's blows here |
| `PowerConditionHasAffixEquipped.eSubject` | 20 | not needed: the heroes' things |
| `PowerConditionHasModPoints.eSubject` | 7 | not needed: the heroes' upgrades |
| `PowerConditionAILocalVariableLessThan.szVariableName`, `Type_352f49ec.szVariableName`, `PowerConditionAILocalVariableEqualTo.szVariableName` | 27 and fewer | cannot be judged: a variable of the server's AI |
| `PowerConditionStoredValueEquals.szVariableName` | 40 | cannot be judged: a value the power's script stored |
| `snoMountedRiderPower` | 77 (foes 54) | not done: a rider's own clip with the mount's; 54 powers of a few bosses; a foe's rider is not put down here |
| `arCastingEffectOverrides` | 2 | not done: effects changed by things worn |
| `PowerConditionHasHealth.flHealthPercent`, `PowerConditionHasHealth.unk_568f94`, `PowerConditionHasHealth.eSubject` | 8 and fewer | not needed: 8 powers in all: no boss's phase by life is in the client's records |
| `PowerConditionIsSpecificActor.eSubject` | 4 | not needed: 4 powers |
| `PowerConditionIsStealthed.eSubject` | 1 | not needed: 1 power |
| `Type_1eae776.aTolerance`, `Type_1eae776.unk_1058a07` | 86 and fewer | not done: the clip by the side its foe stands on (52 powers): could be shown; as foes turn to face before a blow (aFacingAngleThreshold) the side clips would hardly be seen |
| `PowerConditionIsMonsterRarity.arMonsterRarities` | 2 | not needed: 2 powers |
| `PowerConditionHasMonsterTag.arMonsterTags` | 9 | not needed: 9 powers |

**Unknown** (no name, or one that says nothing; not used):

| Field without a name or meaning | Powers | Foes' | Values |
|---|---|---|---|
| `unk_2df4181` | 26 | 14 | 1 (26) |
| `PhaseJumpDurationReached.unk_21b19af` | 8 | - | 1 (8) |
| `unk_41a3d22` | 63 | 44 | 1 (63) |
| `unk_744a4fd` | 12 | 1 | 1 (12) |
| `unk_b4ad6e7` | 10 | 4 | 1 (10) |
| `unk_9a3836e` | 684 | 534 | 2 (628), 1 (56) |
| `unk_ed2bdad` | 199 | 183 | 1 (199) |
| `unk_752edeb` | 363 | 311 | 1 (363) |
| `PowerPhaseOneShot.unk_d0d932b` | 31 | - | 1 (31) |
| `unk_49572b0` | 112 | 31 | 1 (112) |
| `unk_160bc26` | 83 | 64 | 1 (83) |
| `unk_6afae78` | 60 | 9 | 1 (60) |
| `unk_c41a01d` | 9 | - | 1 (9) |
| `unk_ea58c49` | 118 | 93 | 20 (23), 14 (19), 40 (13) |
| `unk_692752d` | 107 | 86 | 1 (47), 0.5 (21), 3 (13) |
| `unk_9aad0d1` | 162 | 43 | 1 (162) |
| `unk_48531b6` | 176 | - | 1 (176) |
| `unk_9aaab79` | 34 | 2 | 1 (34) |
| `unk_97eadb8` | 19 | - | 1853879819 (19) |
| `unk_a8611dd` | 22 | - | 1 (22) |
| `unk_42057f3` | 34 | 11 | 1 (34) |
| `unk_5efc45c` | 55 | 39 | 1 (55) |
| `unk_d8f7885` | 32 | 7 | 1 (32) |
| `unk_e9ac57a` | 35 | 10 | 1 (35) |
| `unk_61e06df` | 26 | 9 | 1 (26) |
| `unk_787b722` | 30 | 9 | 8 (25), 3 (3), 5 (1) |
| `unk_b2d506d` | 30 | 8 | 0.52359879 (24), 0.261799395 (5), 3.14159274 (1) |
| `unk_3dff6b0` | 51 | 49 | 1 (51) |
| `unk_44bbb8e` | 20 | 5 | 1 (20) |
| `unk_67b65e9` | 15 | 4 | 1 (15) |
| `unk_66bbae7` | 35 | 6 | 1 (35) |
| `unk_a75e08a` | 23 | 5 | 1 (23) |
| `unk_83d96df` | 6 | - | 1 (6) |
| `unk_f27ef43` | 40 | 7 | 1 (40) |
| `unk_bd561bf` | 107 | 16 | 1 (107) |
| `unk_c99c7cb` | 5 | - | 1 (5) |
| `unk_376802e` | 4 | - | 1 (4) |
| `unk_8cdde38` | 48 | 16 | 1 (48) |
| `unk_ead9008` | 5 | 1 | 3 (3), 2 (2) |
| `unk_923b5fb` | 51 | 16 | 1 (51) |
| `PowerPhaseLoop.unk_d0d932b` | 22 | - | 1 (22) |
| `unk_f70b0d` | 57 | 45 | 1 (36), 2 (21) |
| `unk_e65d245` | 22 | 20 | 0xe73d2a61 (22) |
| `unk_6deb090` | 2 | 1 | 1 (2) |
| `unk_99e0ced` | 9 | 2 | 1 (9) |
| `unk_767809` | 11 | 3 | 8 (6), 4 (3), 5 (1) |
| `unk_b9ffd91` | 18 | 9 | 1 (18) |
| `unk_1450715` | 14 | - | 1 (14) |
| `unk_159fc50` | 11 | 1 | 71970183 (2), 71356338 (2), 2374025215 (1) |
| `unk_fca3b69` | 19 | 8 | 1 (19) |
| `PowerPhaseInitialization.unk_9a8200e` | 2 | - | 1 (2) |
| `PowerPhaseOneShot.unk_9a8200e` | 8 | - | 1 (8) |
| `unk_b15bf7f` | 5 | 5 | 1 (5) |
| `unk_30531f7` | 6 | - | 1 (6) |
| `unk_6e40571` | 2 | 1 | 1 (2) |
| `unk_2c3956` | 2 | - | 1 (2) |
| `unk_1539714` | 1 | - | 5 (1) |
| `unk_f679899` | 2 | 1 | 1 (2) |
| `unk_6714077` | 13 | 4 | 1 (13) |
| `unk_f234087` | 6 | 1 | 0.200000003 (4), 0.109999999 (2) |
| `unk_db863a5` | 9 | - | 1 (9) |
| `unk_4e0f1a` | 2 | 1 | 1 (2) |
| `unk_e96cf25` | 2 | - | 1 (2) |
| `unk_bf25f64` | 4 | - | 3499101417 (3), 4043210554 (1) |
| `unk_e2d9430` | 3 | - | 1 (3) |
