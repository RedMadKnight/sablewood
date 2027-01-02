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
| `AI_ActivateAIProp` | 2403 | nothing | a foe nobody fights goes to a corpse, a shrine or a chest near it and does what the prop's record names (prop_uses.gd, BV6) |
| a taunt | 2097 | its clip | `taunt`: now and then between blows, or when it sees the hero |
| going round (`AI_CircleStrafe`, `AI_Circle`, `AI_Strafe`) | 1703 | `eMovementStyleOverride` 3, `eFacingStyleOverride` 1 (faces its foe), 6 and 10 (HYPOTHESIS: the ring, metres) | `round`: in the rest between blows, at `flSpeedStrafing`; one who shoots draws to the ring |
| `AI_Backpedal` | 1612 | 2 and 1 (HYPOTHESIS: 2 m) | `back`: a shooter when its foe is too near, others now and then |
| charge, leap, dash, pounce | 402 | `unk_b1f0f4e` or `tAttackRadius`: from how far | `rush`: the blow carries its body to the foe; 244 have one that strikes |
| teleport, blink | 360 | `SF_0` (the ghost's 20), `unk_b1f0f4e` | `evades` with a `jump`: gone and back elsewhere when struck |
| evade, roll | 306 | its clip; the side is in the name | `evades`: aside when struck |
| "enraged" powers, and those that end in "enrage" | 144 | a blow or a buff of their own | used only below `fight.enraged_below` of its life, or the last share its records tell |
| disperse, `Reposition`, flee, tether, burrow | 156, 32, 33, 13 | names only; the few with formulas (`Urivar_RunAway` 6 and 0.15, `CMP_Skov_Cosmic_Curator_Miniboss_RunAway` 2.5, 5, 15, 8) do not say what the numbers are | not done: no clip, or no number of known meaning. The Curator's alone has a clip: below, "Running away" |
| aggro (a start) | 65 | its clip | `notice`: as it sees the hero |

Of the 2816 foes that strike, `check_behaviours.gd` with "all" counts those who do it here: turning at their own speed 2808, taunt 2024, going round 1671 (1440 facing), stepping back 1610, a running table of their own 521, charge 244, evade 215, teleport 204, enraged blow 111, notice 17; a turning window in a blow 2366; clips drawn by chance 232.

**Turning.** `MonsterFamilyDefinition.arArchetypes[].tFacingData`: `flTurnSpeed`, `flRunTurnSpeed`, `flDefaultAttackTurnSpeed` in rad/s (12.57 mostly, 1.57 to 4.5 on big ones). A blow begins once the error of facing is within its power's `aFacingAngleThreshold` (1.75 or 3.14 mostly); in the blow it turns only within `arFacingWindows` (frames, degrees/s; HYPOTHESIS: 0 there means `flDefaultAttackTurnSpeed`). One can now be walked round.

**Running.** `gbidInCombatDynamicMovementData`, else `gbidDefaultDynamicMovementData`, name a row of the balance table `DynamicMovementData` (422757, 163 rows). Its pairs are the least and a spread (12 and 987, 20 and 979: to 999). HYPOTHESIS: full speed while it faces its way within the first tolerance, the least speed past the whole of it, and sprinting (`flDynamicSprintSpeed`) while its foe is as far as `tDynamicSprintDistances` say. A run without a row goes at the archetype's speed.

**Chance.** `ptPhaseInitialization` may leave the clip to `PowerConditionOnChance` (116 powers): each round of the same attack now draws it (`clip_phases.gd drawn`, `fight.clip_chance`).

**What a power keeps off.** `bCannotBeInterruptedDuring` (328 of the foes' powers): no reeling. `bUntargetableDuring`, `bInvulnerableDuring` (39, 32): nothing hurts it. `bCannotDieDuring` (53): a point of life stays. `bInterruptOnDamage` (8): a hit breaks it off. `bCastTargetPlayersOnly` (9): never at a companion.

**Phases by life** (`boss_phases.gd`, rule `fight.phases`). The AI that leads a fight is the server's. What the client's records tell of it, over all 3653 foes:

| Told by | Who | What is used |
|---|---|---|
| `EGB_Universal_HealthThresholdShield` (2399813), a power the AI names | 12: `EGB_Duriel_boss`, `EGB_Rank_3_Duriel_boss`, `Mephisto_Boss_P1`, `_P2`, `UberMephisto_Boss_P1`, `_P2`, `FYM_Akarat_Boss` and its clone, `Triad_A_Boss_Ambush` and its `_Uber`, `S15_Triad_B_Boss_Ambush`, `Triad_C_Boss_Ambush` | at 66 % and 33 % a shield of 0.66 of the life (`tDamageShield.tHitpointScalar`) for 5 s (`tDuration`) |
| `QST_Hawe_Verge_npcF_Valtha_Boss_updateBossPhase` (1091375) | 2: Valtha, and `QST_Skov_NeophytesOdyssey_Skeptic_Boss` with her AI | 75 % and 40 %; what then happens is not told |
| `PowerConditionHasHealth` on a jump of a power's phases | `Lilith_p1_Boss`, `Uber_Lilith_p1_Boss` (40 %), `Harbinger_Boss`, `EGB_Harbinger_Boss` (50 %) | the heart crucible's two ends; the two staggers. 4 powers have the condition, 8 times in all |
| powers named for a phase, without a share | 21, among them `EGB_Urivar_Boss` (`P2_Start`, `FinalPhase`), the Belials (`RagePhase`), `X1_Undercity_Lacuni_Boss`, `chimera_weird`, `Demon_TerrorDemon_Miniboss`, `S15_Opal_Boss`, `WorldBoss_WanderingDeath`, `npcF_vhenard_boss` | not before their turn, then at once; OURS: at equal parts of the life |

- HYPOTHESIS: the shares are the longest falling run of those `ptScriptFormulas` no field of the power asks for (0.66 and 0.33 of 10, 5, 0.1, 0.66, 0.66, 0.33, 7); above 1 they are hundredths.
- HYPOTHESIS: a power with "phase" or "transition" in its name, or P2, P3 that the actor's own name has not, is of a turn. A transition comes before the phase's other powers. One of a transition, a start or a setup is used that once, the others are drawn from then on.
- HYPOTHESIS: `PowerConditionHasHealth` holds from its share up, of the foe's own life whatever `eSubject` says; a jump within a power is judged as the power begins.
- OURS: at a turn the casts that wait are ready at once (`fight.phase_casts`); a turn's power that cannot begin is given up after `fight.phase_wait` s. A blow past two shares brings both turns, one after the other. One healed wholly (it went home) begins anew with its first phase.
- Only the server knows: what the 141 quests with event 8 (a life within a range, 329 callbacks) do in the fight where they only send a message (Andariel 50 %, Belial 66.6 %, Astaroth 75 and 45 %, the Reaper 75, 50 and 25 %); what starts an "enrage"; when the world bosses go away.
- Not read: `SF_2` and `SF_4` of the shield's power. Without a clip, so nothing is seen: `EGB_Belial_Giga_Setup_P2`, `_P3`.

**Running away.** `CMP_Skov_Cosmic_Curator_Miniboss_RunAway` (2547629) is used when the life her quest asks for (2188186: 2 %) is reached; what becomes of her is the quest's. `Urivar_RunAway` and `Urivar_RunAwayAgain` stand in his set (1924245) without a clip, and their way is a script's: not done.

The check is `viewer/checks/check_boss_phases.tscn` (with `list`: every foe that has phases).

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
| of the row: `flDynamicAccelerationSpeed` | HYPOTHESIS: m/s it gains a second, from the least of `tDynamicRunSpeeds` on; 0 (39 rows): at once. The fighters' rows have 1 to 4 and reach their run in 1 to 3 s (warg 4 to 6 at 1, skeleton caster 3 to 4 at 2, spider 4 to 5 at 4), the goblin has 15; 0.5 stands on walks (0.5 to 1.2) and the rows of scenes. Rule `fight.way_gathers` |
| of the row: `flDynamicDecelerationSpeed`, `flDynamicDecelerationDistance` | not done: the end of a way; a fighting foe is at its foe before its way ends |
| `flSlowTiltSpeed`, `flFastTiltSpeed`, `flFastTiltAngleThreshold`, `flMaxTiltAngle`, `eTiltType`, `eTiltTypeOnDeath` | not done: the body's lean on a slope, no matter of the fight |
| `eComplexity` (103), `unk_b291cd3`, `unk_62bcffa`, `unk_301c43c`, `dwFlags`, `unk_904bb00`, `unk_28c7e7c`, `unk_63732a6`, `unk_38d1c6b`, `unk_c86d0b9` | unknown |

## BV5. Fields of a power

340 fields are filled somewhere in the 10,321 powers and their phases, jumps and conditions; 156 are named in the code. "Foes": of the 3157 powers foes have clips for. "And fewer": the first field's number is the greatest.

**Used:** `arBuffs`, `arCCInfo`, `arConditions`, `arEndingPreplayed`, `arFacingWindows`, `arLinkedPassivePowers`, `arMods`, `arPayloads`, `arPhaseJumps`, `arPhases`, `arProjectileOverrides`, `arRecastPowerSequence`, `arResourceCosts`, `arSkillTags`, `bAllowsDeadTargets`, `bAutoTargetingEnabled`, `bCannotBeInterruptedDuring`, `bCannotDieDuring`, `bCastTargetAllies`, `bCastTargetEnemies`, `bCastTargetPlayersOnly`, `bEnd`, `bInterruptOnDamage`, `bInverse`, `bInvulnerableDuring`, `bIsPassive`, `bMustBeLearned`, `bPassabilityDuringEnabled`, `bRequiresPathToTarget`, `bSetLookAtTarget`, `bUnlockedFromNavmeshDuring`, `bUntargetableDuring`, `bVisibleInUI`, `dwType`, `eCategory`, `eDamageType`, `eFacingStyleOverride`, `eMovementStyleOverride`, `ePowerTargetingType`, `eType`, `flCastingEffectGroupDuration`, `flSeconds`, `flValue`, `hIconNormal`, `ptPhaseInitialization`, `ptScriptFormulas`, `snoActor`, `snoAffix`, `snoAutoCastingEffectGroup`, `snoCastingEffectGroup`, `snoConversation`, `snoPower`, `snoSkillRequirement`, `szPowerMod`, `tAttackRadius`, `tAttackSpeed`, `tAutoChannelledDuration`, `tCastingEffectGroupHardpointOverride`, `tChance`, `tCombatEffectChance`, `tCooldownReductionCoefficient`, `tCooldownTime`, `tMaxCharges`, `tMovementPowerData`, `tPhaseName`, `tPhaseToJumpTo`, `tPrimaryTag`, `tRecastTimeoutSeconds`, `tRechargeTime`, `tResourceCostReductionCoefficient`.

| Fields | Powers that have them | Here |
|---|---|---|
| `bDefensive`, `szInternalName` | 1337 (foes 417) and fewer | not needed: a note for its makers |
| `ePowerAnimPriority`, `ePowerAnimMovement` | 4822 (foes 85) and fewer | not done: how clips are laid over one another; here one clip plays at a time and GetHit or a wince over it |
| `unk_3837f2a`, `unk_1f1fcc`, `bPreplayAnimation`, `eAnimationBoneMasking`, `unk_92fea1c`, `unk_4bf03ff`, `bOverkillStacked`, `unk_7a86b64`, `eTargetLockBehavior`, `bWalksCloserIfOutOfRange`, `unk_950971c`, `unk_79e716a`, `unk_b9b985`, `unk_bcdb405`, `unk_807540f`, `unk_699d1c4`, `unk_e7fc6fa`, `unk_8d0166c`, `unk_17dddfd`, `bUsableInTown`, `bUsableInCombat`, `bUsableInPrologue`, `arCollisionSettings`, `unk_143fe9f`, `unk_b0a1a71` | 10288 (foes 3154) and fewer | not needed: one value in (almost) all records, so it tells nothing apart |
| `tHealthCost`, `tChargeCost`, `tRechargeAmount`, `tCastTargetNecroCorpsesOnly`, `bIsBasicAttack`, `bCanSteer`, `eSkillCat`, `snoEnchantmentPower`, `arCastingEffectOverridesByVisualRemap`, `arDamageRemapConditions`, `ePowerFallback`, `arModifierProfiles`, `arPetSpawns`, `bIgnoreSkillRanks`, `arConditionalDependencies`, `snoHeroConditionRequirement`, `bUsesWeaponExpertise`, `eShapeshiftForm`, `snoItemRequirement`, `fCancelOnMount`, `fCancelOnUsePower`, `bForceLearned`, `fCancelOnEvade` | 10308 (foes 3157) and fewer | not needed: the heroes' skills: class, cost, learning, enchantments, profiles; not a matter of how monsters fight |
| `snoEffectGroupCastConfirmation`, `fMouseAssignable`, `fHotbarAssignable`, `hIconMouseover`, `hIconPushed`, `hIconRound`, `bTargetGroundOnly`, `bIsCraftItemName`, `bAimedPower`, `bShowCastConfirmation`, `bDisableCastConfirmationOnController`, `hIconInactiveMouseover`, `bSnapToTarget`, `gbidHotbarCountPetType`, `snoEffectGroupCastConfirmationOnTargetActor`, `fCannotLMBAssign`, `bCaptionsInside`, `hChannelingString` | 10302 (foes 3156) and fewer | not needed: the heroes' controls, buttons and icons: no monster has them; a matter of the interface |
| `ePowerCancelCapability` | 10210 (foes 3123) | unknown: read and named in a comment: the evade alone has 5, its meaning for the others is not known |
| `bIsApproachPower`, `bPassabilityDestEnabled`, `snoPowerApproach` | 113 (foes 19) and fewer | not needed: how one comes near before it: AI_MoveTo nearly always, which is what every foe does |
| `bInvisibleDuring` | 7 (foes 1) | not done: one foe's power only |
| `PhaseJumpNotMoving.flDistanceThreshold`, `PhaseJumpDestinationReached.flDistanceFromTarget`, `PhaseJumpDistanceReached.flDistance` | 57 and fewer | not needed: the end of a way: a rush ends with its blow (monster_ways.gd) |
| `bScalableDuration` | 9 | not done: 9 powers, a phase stretched with the attack speed; a foe's speed is not changed here |
| `nAudioImportance` | 123 (foes 69) | not done: which of two noises is heard first; area_sound.gd has no such queue |
| `eAnimationLayer` | 417 (foes 235) | not done: the layer a clip is laid on; flinch_modifier.gd has it for the wince, everything else plays over the whole body here |
| `bForceSheath` | 243 (foes 23) | the hero's emotes (144): his weapons are put away meanwhile (player_progress.gd); not done for the 23 foes' |
| `bAutoChannelled`, `bChannelled`, `bChannelledMovement` | 59 (foes 9) and fewer | not needed: length and steering of a held skill; a foe's loop goes by its phases (clip_phases.gd) |
| `eLOSCheck` | 7 (foes 4) | not needed: 1 on seven powers, and it does not tell which blows a wall stops (combat.gd barred asks the walk grid) |
| `PowerConditionHasBuff.tBuffs`, `PowerConditionHasBuff.eSubject`, `PowerConditionHasBuff.eCheckMethod` | 403 and fewer | cannot be judged: a buff laid by scripts we do not have |
| `PowerConditionIsCrowdControlled.dwCrowdControlTypes`, `PowerConditionIsCrowdControlled.unk_9abc702`, `PowerConditionIsCrowdControlled.unk_559a52b` | 21 and fewer | not done: a phase broken off by a control; here a control breaks off the whole blow (states.gd) |
| `snoPowerAnimationOverride` | 344 (foes 26) | not needed: the key its clip goes by instead of its own name; of the foes' powers 26 have one, most of them affixes, whose key monster_traits.gd asks for itself |
| `arHitReactionOverrides` | 6 (foes 3) | not done: three foes' powers |
| `bIgnoreGravityDuring` | 69 (foes 34) | not done: falls are not reckoned in a foe's blows here |
| `PowerConditionHasAffixEquipped.eSubject` | 20 | not needed: the heroes' things |
| `PowerConditionHasModPoints.eSubject` | 7 | not needed: the heroes' upgrades |
| `PowerConditionAILocalVariableLessThan.szVariableName`, `Type_352f49ec.szVariableName`, `PowerConditionAILocalVariableEqualTo.szVariableName` | 27 and fewer | cannot be judged: a variable of the server's AI |
| `PowerConditionStoredValueEquals.szVariableName` | 40 | cannot be judged: a value the power's script stored |
| `snoMountedRiderPower` | 77 (foes 54) | not done: a rider's own clip with the mount's; 54 powers of a few bosses; a foe's rider is not put down here |
| `arCastingEffectOverrides` | 2 | not done: effects changed by things worn |
| `PowerConditionHasHealth.flHealthPercent`, `PowerConditionHasHealth.unk_568f94`, `PowerConditionHasHealth.eSubject` | 8 and fewer | the first **used** (clip_phases.gd, 4 powers); the second is "0" on Lilith's; the third: HYPOTHESIS, of himself in both its values |
| `PowerConditionIsSpecificActor.eSubject` | 4 | not needed: 4 powers |
| `PowerConditionIsStealthed.eSubject` | 1 | not needed: 1 power |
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

## BV6. The fields of a power nobody read, in the order of how many have them

Of the 690 places in which the 10,308 readable powers differ, 294 had no name in the code. Each one's number is the powers that have another value than the commonest; then what became of it: **used** (28), *unknown* (no name in the definitions, and what the powers that have it share does not tell: 125), BV5 (the reason stands in its table, or it is part of one that does, or too few have it) or a letter:

- a: a note for its makers, or of texts and windows;
- b: which place a button may have and how the pad and the mouse aim: the bar here takes what the skill window puts there;
- c: pictures of a button under the mouse or pressed: the bar shows neither state;
- d: buffs on the bar: what the bar shows is made of the gains read out of the texts, not of the buffs' places (arBuffs);
- e: how clips are laid over one another: one plays at a time here, with a wince over it;
- f: the lucky hit's chance: used since: hero_effects.gd;
- g: nobody walks to his foe by the hero's skill here, and every foe does by AI_MoveTo;
- h: no record says which place is a town;
- i: a number the payload or an upgrade goes by; here they go by their place and name.

`ePowerAnimPriority` 4211 e; `unk_92fea1c` 2111 unknown; `arPayloads.dwPayloadId` 1598 i; `snoClassRequirement` 1591 **used**; `bDefensive` 1337 a; `tMovementPowerData.flFacingDistanceThreshold` 1317 **used**; `bWalksCloserIfOutOfRange` 1171 g; `bPlayNormalHitSound` 889 **used**; `ePowerAnimMovement` 877 e; `hIconInactive` 814 **used**; `hIconMouseover` 813 c; `hIconPushed` 812 c; `unk_9a3836e` 684 unknown; `arBuffs.bShowDuration` 664 d; `unk_4bf03ff` 663 unknown; `bOverkillStacked` 604 BV5; `unk_7a86b64` 601 unknown; `bUsableInTown` 597 h; `hIconRound` 563 c; `arPayloads.bHasCustomDamageVariance` 517 **used**; `bPassabilityDestEnabled` 510 g; `szInternalName` 441 a; `eAnimationLayer` 417 e; `arBuffs.dwShaderMapOverride` 388 BV5; `eHitSound` 378 **used**; `fHotbarAssignable` 375 b; `eSkillCat` 373 i; `tMovementPowerData.unk_81f023c` 367 unknown; `unk_752edeb` 363 unknown; `snoPowerAnimationOverride` 344 BV5; `fMouseAssignable` 342 b; `arPayloads.tVulnerableDurationSecondsOverride` 308 **used**; `arPayloads.bApplyVulnerableDebuff` 306 **used**; `bTargetGroundOnly` 294 b; `ePowerCancelCapability` 283 BV5; `snoPowerApproach` 272 g; `eTargetLockBehavior` 255 b; `arMods.dwModMask` 254 i; `arMods.unk_94cc84e` 254 unknown; `arBuffs.tDOT.unk_89dc285` 247 unknown; `bForceSheath` 243 **used**; `hIconInactiveMouseover` 233 c; `arBuffs.bVisibleInHotbarUI` 224 d; `bPreplayAnimation` 211 e; `arBuffs.gbidBuffPreset` 211 d; `tMovementPowerData.eMoveRateOverride` 203 **used**; `arPayloads.tCombatEffectOverride` 202 f; `unk_ed2bdad` 199 unknown; `arMods.hIconNormalOverride` 195 **used**; `arMods.hIconMouseoverOverride` 195 c; `arMods.hIconPushedOverride` 195 c; `arMods.hIconInactiveOverride` 195 **used**; `arPayloads.bHasCombatEffectOverride` 181 f; `onHitSounds` 180 **used**; `arMods.unk_b1d89c5` 178 unknown; `unk_48531b6` 176 unknown; `bChannelled` 175 BV5; `onHitSounds.sno3PEnemy` 175 **used**; `onHitSounds.sno1P` 174 **used**; `bRequiresActorTarget` 174 **used**; `arBuffs.tCrowdControl.unk_c63f49e` 173 unknown; `onHitSounds.sno3PFriendly` 171 **used**; `tChargeCost` 165 BV5; `unk_9aad0d1` 162 unknown; `arBuffs.tDOT.unk_f551941` 157 unknown; `arBuffs.bShowsDurationOnHotbar` 152 d; `arBuffs.bShowsActiveStateOnHotbar` 145 d; `arMods.eModType` 143 i; `arMods.unk_b25b989` 128 unknown; `arConditionalDependencies` 124 BV5; `nAudioImportance` 123 BV5; `unk_ea58c49` 118 unknown; `bIsApproachPower` 113 g; `unk_49572b0` 112 unknown; `unk_bd561bf` 107 unknown; `unk_692752d` 107 unknown; `arBuffs.tDOT.tCombatEffectOverride` 105 f; `arBuffs.bShowsStackCountOnHotbar` 99 d; `arBuffs.unk_dcb22bd` 98 unknown; `arPayloads.unk_e842c84` 97 unknown; `arBuffs.tDOT.bHasCombatEffectOverride` 96 f; `unk_160bc26` 83 unknown; `arPetSpawns` 79 BV5; `snoMountedRiderPower` 77 BV5; `arMods.bAppendDescription` 76 a; `bIgnoreSkillRanks` 74 BV5; `arPetSpawns.gbidType` 74 BV5; `bShowCastConfirmation` 69 b; `bIgnoreGravityDuring` 69 BV5; `bAimedPower` 65 b; `arPetSpawns.tMax` 64 BV5; `unk_41a3d22` 63 unknown; `arBuffs.unk_93cd85f` 63 unknown; `bCanSteer` 62 b; `tMovementPowerData.gbidDynamicMovementDataOverride` 62 **used**; `arConditionalDependencies.snoDependencies` 61 BV5; `unk_6afae78` 60 unknown; `arBuffs.tMaxExtendDuration` 60 d; `bAutoChannelled` 59 BV5; `arBuffs.bMoveOnSkillCategoryCooldown` 58 d; `arPayloads.tDamage.tFlatLevel` 58 BV5; `unk_f70b0d` 57 unknown; `arPayloads.bPlayHealEffect` 56 BV5; `unk_5efc45c` 55 unknown; `arFacingWindows.unk_6ebf840` 52 unknown; `PowerConditionAILocalVariableEqualTo.szVariableName` 52 BV5; `unk_3dff6b0` 51 unknown; `unk_923b5fb` 51 unknown; `arPayloads.unk_8bc45f2` 51 unknown; `arPayloads.unk_b4395d8` 50 unknown; `unk_807540f` 49 unknown; `arModifierProfiles` 49 BV5; `unk_8cdde38` 48 unknown; `arModifierProfiles.snoPowerModifier` 46 BV5; `arBuffs.unk_99b5752` 45 unknown; `arBuffs.tDOT.bDamageIgnoresBonuses` 45 BV5; `arBuffs.tDOT.bHideDamageEffects` 44 BV5; `arProjectileOverrides.bOverrideSceneCollision` 42 BV5; `bIsBasicAttack` 40 BV5; `unk_f27ef43` 40 unknown; `PhaseJumpDestinationReached.flDistanceFromTarget` 40 BV5; `arPayloads.unk_15c6c03` 38 unknown; `unk_17dddfd` 37 unknown; `arPayloads.unk_7c2668d` 37 unknown; `arPayloads.arBuffsToApply.bApplyBeforeDamage` 37 BV5; `snoEnchantmentPower` 35 BV5; `unk_66bbae7` 35 unknown; `unk_e9ac57a` 35 unknown; `unk_42057f3` 34 unknown; `unk_9aaab79` 34 unknown; `arPayloads.arBuffsToApply.unk_984edf3` 34 unknown; `arProjectileOverrides.tProjectileSceneCollisionShape.aYaw` 33 BV5; `arProjectileOverrides.unk_6c22530` 33 unknown; `unk_d8f7885` 32 unknown; `arBuffs.tDOT.bHideGlobalApplicationEffect` 32 BV5; `tMovementPowerData.flSpeedMultiplier` 31 **used**; `arPayloads.iPowerNeedTarget` 31 BV5; `Type_1eae776.unk_1058a07` 31 **used**; `unk_787b722` 30 unknown; `unk_b2d506d` 30 unknown; `bDisableCastConfirmationOnController` 29 b; `arPayloads.unk_969096b` 29 unknown; `arMods.bAffectsEnchantmentDescription` 29 a; `unk_8d0166c` 28 unknown; `arPayloads.unk_5885b8` 28 unknown; `arProjectileOverrides.tProjectileActorCollisionShape.aYaw` 27 BV5; `bUsesWeaponExpertise` 26 BV5; `unk_2df4181` 26 unknown; `unk_61e06df` 26 unknown; `arProjectileOverrides.bOverrideActorCollision` 26 BV5; `Type_352f49ec.szVariableName` 26 BV5; `bChannelledMovement` 25 BV5; `arPayloads.unk_f38eac9` 24 unknown; `snoHeroConditionRequirement` 23 BV5; `unk_a75e08a` 23 unknown; `Type_1eae776.aTolerance` 23 **used**; `unk_e65d245` 22 unknown; `unk_a8611dd` 22 unknown; `arProjectileOverrides.bOverrideHitTargetEffect` 22 BV5; `arBuffs.tDOT.tDamage.tFlatLevel` 21 BV5; `PowerPhaseOneShot.unk_d0d932b` 21 unknown; `arPayloads.arBuffsToApply.unk_45cb7c4` 21 unknown; `unk_3837f2a` 20 unknown; `unk_44bbb8e` 20 unknown; `fCancelOnMount` 20 BV5; `PhaseJumpDistanceReached.flDistance` 20 BV5; `PowerPhaseLoop.unk_d0d932b` 20 unknown; `arProjectileOverrides.bOverrideHitSceneEffect` 20 BV5; `arProjectileOverrides.bOverrideExpiredEffect` 20 BV5; `unk_fca3b69` 19 unknown; `unk_97eadb8` 19 unknown; `bForceLearned` 19 BV5; `arPayloads.tOnHitSoundsPayload` 19 **used**; `arPayloads.tOnHitSoundsPayload.sno1P` 19 **used**; `arPayloads.arBuffsToApply.tBuffToApply.unk_3fe2c27` 19 unknown; `arPayloads.arBuffsToApply.tBuffToApply.snoBuffFromPower` 19 BV5; `eAnimationBoneMasking` 18 e; `unk_b9ffd91` 18 unknown; `arBuffs.bCancellable` 18 d; `tRechargeAmount` 17 BV5; `unk_bcdb405` 17 unknown; `arPayloads.unk_e659b0f` 17 unknown; `hChannelingString` 16 a; `snoEffectGroupCastConfirmation` 16 b; `arBuffs.unk_22c356e` 16 unknown; `PowerConditionHasBuff.eSubject` 16 BV5; `PowerConditionDistanceToTarget.flDistance` 16 **used**; `PowerConditionStoredValueEquals.szVariableName` 16 BV5; `unk_67b65e9` 15 unknown; `arBuffs.unk_1375622` 15 unknown; `unk_1450715` 14 unknown; `arPayloads.tOnHitSoundsPayload.sno3PEnemy` 14 **used**; `arPayloads.tOnHitSoundsPayload.sno3PFriendly` 14 **used**; `arMods.eShapeshiftForm` 14 BV5; `unk_6714077` 13 unknown; `arBuffs.nVisualPriority` 13 d; `arBuffs.unk_395ccd6` 13 unknown; `unk_744a4fd` 12 unknown; `arBuffs.unk_4bdaef2` 12 unknown; `arFacingWindows.unk_65d9350` 12 unknown; `eShapeshiftForm` 11 BV5; `unk_767809` 11 unknown; `unk_159fc50` 11 unknown; `tCastTargetNecroCorpsesOnly` 10 BV5; `unk_b4ad6e7` 10 unknown; `arBuffs.tDOT.bDamageIgnoresInvulnerable` 10 BV5; `arRecastPowerSequence.tManualRecastStartInfo.hIconMouseover` 10 c; `arRecastPowerSequence.tManualRecastStartInfo.hIconPushed` 10 c; `arRecastPowerSequence.tManualRecastStartInfo.hIconInactive` 10 c; `unk_db863a5` 9 unknown; `unk_99e0ced` 9 unknown; `unk_c41a01d` 9 unknown; `snoEffectGroupCastConfirmationOnTargetActor` 9 b; `unk_e7fc6fa` 9 unknown; `bSnapToTarget` 9 b; `PowerConditionAILocalVariableLessThan.szVariableName` 9 BV5; `gbidHotbarCountPetType` 8 d; `unk_b0a1a71` 8 unknown; `arBuffs.unk_8a5f69e` 8 unknown; `arBuffs.hFloatingIcon` 8 d; `arBuffs.hFloatingTextLabel` 8 d; `PowerPhaseOneShot.bScalableDuration` 8 BV5; `PowerConditionHasAffixEquipped.eSubject` 8 BV5; `unk_1f1fcc` 7 unknown; `eLOSCheck` 7 BV5; `bInvisibleDuring` 7 BV5; `bUsableInPrologue` 7 h; `arCollisionSettings.unk_54403ff` 7 unknown; `arBuffs.unk_71ba554` 7 unknown; `arRecastPowerSequence.unk_842ab41` 7 unknown; `unk_30531f7` 6 unknown; `unk_f234087` 6 unknown; `unk_83d96df` 6 unknown; `arHitReactionOverrides` 6 BV5; `unk_143fe9f` 6 unknown; `arBuffs.unk_bb42146` 6 unknown; `PhaseJumpDurationReached.unk_21b19af` 6 unknown; `arPayloads.unk_f381067` 6 unknown; `PowerConditionHasModPoints.eSubject` 6 BV5; `arRecastPowerSequence.tRecastBuffName` 6 d; `arRecastPowerSequence.unk_493957d` 6 unknown; `unk_ead9008` 5 unknown; `unk_b15bf7f` 5 unknown; `unk_c99c7cb` 5 unknown; `PowerPhaseOneShot.unk_9a8200e` 5 unknown; `arPayloads.eHealType` 5 BV5; `arDamageRemapConditions.unk_a0d2a94` 5 unknown; `arRecastPowerSequence.bManuallyStartPower` 5 BV5; `arRecastPowerSequence.tManualRecastStartInfo` 5 c; `tMovementPowerData.snoAnimKeyOverride` 4 **used**; `unk_376802e` 4 unknown; `unk_bf25f64` 4 unknown; `arBuffs.unk_d2dd47` 4 unknown; `arBuffs.tDOT.unk_b7113b1` 4 unknown; `arBuffs.tCrowdControl.unk_20877c3` 4 unknown; `arBuffs.dwFrozenShaderMapOverride` 4 BV5; `PhaseJumpNotMoving.flDistanceThreshold` 4 BV5; `arPayloads.bPlayNormalHitSoundPayload` 4 **used**; `ePowerFallback` 3 BV5; `tMovementPowerData.bIgnorePathfinding` 3 g; `unk_e2d9430` 3 unknown; `arPayloads.tApplyFreeze` 3 BV5; `arMods.bBulletPointDescription` 3 a; `unk_6deb090` 2 unknown; `bCaptionsInside` 2 a; `tHealthCost` 2 BV5; `unk_6e40571` 2 unknown; `unk_699d1c4` 2 unknown; `unk_e96cf25` 2 unknown; `tMovementPowerData.unk_9d8eaf7` 2 unknown; `snoItemRequirement` 2 BV5; `bIsCraftItemName` 2 a; `unk_f679899` 2 unknown; `unk_4e0f1a` 2 unknown; `unk_2c3956` 2 unknown; `fCancelOnUsePower` 2 BV5; `arCastingEffectOverrides` 2 BV5; `arBuffs.unk_8b74b0f` 2 unknown; `arBuffs.tDOT.unk_c3d4c36` 2 unknown; `arBuffs.tDOT.flFlatDamageBonusScalar` 2 BV5; `arPayloads.tHeal.tFlatLevel` 2 BV5; `PowerPhaseInitialization.unk_9a8200e` 2 unknown; `PowerConditionHasHealth.eSubject` 2 BV5; `PowerConditionHasHealth.flHealthPercent` 2 BV5; `unk_b9b985` 1 unknown; `unk_1539714` 1 unknown; `bUsableInCombat` 1 h; `arCollisionSettings.unk_a882afd` 1 unknown; `fCannotLMBAssign` 1 b; `fCancelOnEvade` 1 BV5; `PowerConditionHasBuff.eCheckMethod` 1 BV5; `PowerConditionIsCrowdControlled.dwCrowdControlTypes` 1 BV5; `arRecastPowerSequence.unk_78129e0` 1 unknown; `arCastingEffectOverrides.unk_aa3fdee` 1 unknown.

What the used ones do (`power_fields.gd`, read by a whole sweep in `viewer/checks/check_power_fields.gd`):

| Fields | Meaning | Here |
|---|---|---|
| `bPlayNormalHitSound`, `eHitSound`, `onHitSounds`, payload's `tOnHitSoundsPayload`, `bPlayNormalHitSoundPayload` | the weapon's own noise is heard or not; a row of the hit-by table (149368: 2 mace, 5 fire, 10 bite) instead or beside it; the power's own three noises. 893 powers silence the weapon, 378 name a row, 185 have noises of their own | the hero's blows and the foes' (clip_sound.gd `_blow`); rule `sound.blow_by_power`. HYPOTHESIS: `sno3PEnemy` is a monster's on the hero |
| `Type_1eae776`, `PowerConditionDistanceToTarget`, `PowerConditionHasActorTarget` at the beginning of a power | the clip by the side its foe stands on: `unk_1058a07` is the middle of the side, above 0 to the left (the phases are named left, center, right), `aTolerance` either way of it; by how near he is | clip_phases.gd `choices`, judged when the blow begins. 26 powers by the side (the harbinger's bites, the realmwalker, the stone golems, Azmodan), 9 choices by distance. A choice with a condition that cannot be judged is passed over. Between two later phases they are not asked |
| `tMovementPowerData.eMoveRateOverride`, `flSpeedMultiplier`, `gbidDynamicMovementDataOverride`, `snoAnimKeyOverride`, `flFacingDistanceThreshold` | how one comes near for this blow. HYPOTHESIS: 0 walks, 1 runs, 2 sprints (the running and enraged blows have 1, the leaping ones 2); another row of DynamicMovementData; facing is asked only within so many m | monster_ways.gd; rule `fight.way_by_blow` |
| payload's `bApplyVulnerableDebuff`, `tVulnerableDurationSecondsOverride` | the one hit is vulnerable; 0 s: as long as the globals say | foes' blows on the hero, who then takes `flVulnerableDamageBonus` more. Not the hero's: 41 class skills have it, nearly all on a payload that belongs to an upgrade, and the texts say when |
| payload's `bHasCustomDamageVariance` | its own `tDamageVariance` holds; it is 0 on all 812, so these blows have no spread | stats.gd, and foes' blows (rule `fight.monster_spread`), which had no spread at all |
| `hIconInactive`, `arMods[].hIconNormalOverride`, `hIconInactiveOverride` | the picture of a skill that cannot be used now; those of a bought upgrade | the bar (hud.gd; rule `hud.skill_inactive_icon`). HYPOTHESIS: of several upgrades' pictures the last one's |
| `bForceSheath`, `bRequiresActorTarget`, `snoClassRequirement` | weapons put away; asks for somebody to be used on; the one class that has it | emotes; the nine class skills that ask refuse without a foe in reach ("InvalidTarget" in the hero's voice); another class's skill stays unusable |

Looked at and left:

- `unk_ea58c49` (118, 14 to 30): not the missile's speed: of the powers that also give a speed by formula 30 goes with 30, but 14 with 10 to 18 and 8 with 24.
- Fleeing and regrouping: no record of the client says when, but for the Curator (above). Names only (`Urivar_RunAway`, `demon_mega_sboss_retreat`, `treasuregoblin_escape`, the movement row `Snake_Caster_RunAway`, `AnimKey_Flee` of game); the life or the loss at which one would run is in the server's AI.

**Props** (`AI_ActivateAIProp`). `ActorDefinition.ptAIData[0].arAIPropPowerPairings[]` of the prop names the power its user plays and from how near: 153 corpses `AISMP_Eat` (0.25 m), 108 shrines and wells `AISMP_Generic_Use_Standing` (1 m), 59 chests `AISMP_Generic_Use_Crouching`; 503 kinds of foe have a clip for the first. `prop_uses.gd`: when and how far it goes are OURS (`fight.prop_every`, `fight.prop_near`). Not done: the 234 kinds of townsfolk with such pairings for a talk, as no record says who walks up to whom.

## BV7. SkillKit and PlayerClass

**SkillKit** (22 records, all read by skills.gd). Left: `vRootNodeCenterPosition` (10 have it, 0.01 to 0.95) and `vNodeMinPositions`, `vNodeMaxPositions` are where the game's own tree window scrolls; ours is laid out by the nodes' own places. Nine of the kits are the War Plans' (`Warplans_...`), whose nodes are of a season.

**PlayerClass** (9 records, one of them empty).

| Fields | Here |
|---|---|
| `flAttributesRunSpeed` | 4.5 m/s on all eight; was read off the run clip, and the druid's and the spiritborn's carry none (stats.gd `basic_attack` "runs"; rule `hero.speed_from_class`) |
| `snoResourceBarForegroundTiledStyle`, `hResourceBarFillLineImage`, `snoSecondaryResourceBarForegroundTiledStyle`, `hSecondaryResourceBarFillLineImage` | the bar of the resource over the hero, in the frame of the dialog Nameplate (57449) (`own_bars.gd`). OURS: shown from the start (`hud.own_resource`), the life's not (`hud.own_life`), and how high (`hud.own_bars_up`) |
| `tDruidData.dwUnlockLevel`, `tPassiveData.arPowers` | the boons of the four spirits, from level 15 on, chosen in the game's own page (dialog DruidSkill_AssignmentPanel 978824, `ui_boons.gd`, the key of the class's page): one of each, and a second of the spirit he is bonded with (texts 670186); kept with the skills. OURS: they are open without offerings (`class.boons_open`). The texts of all 16 are read as numbers (`11_powers.md` "What a sentence gives") |
| `tBarbData.dwUnlockLevel`, `arWeaponExpertiseData[].arRankRewards` | the expertise and the reward of the tenth rank with the held kind of weapon, and of the one chosen as the technique (`dwTechniqueUnlockLevel`). OURS: the rank is one for each level after the fifth. All 14 are read (`11_powers.md` "What a class has of its own") |
| `szWardrobeTorsoCameraName`, `...Hands...`, `...Legs...`, `...Feet...`, `...MainHand...`, `...OffHand...`, `...CosmeticBack...` | the wheel in the wardrobe goes to the camera of the slot that is open |
| `tRogueData` | combo points, as before; the other two specialisations have no text that is read, and nothing chooses one |
| `tSorcererData`, `tNecroData`, `tSpiritbornData`, `tPaladinData`, `tWarlockData` | enchantments, the book of the dead, spirit halls, oaths and soul shards: chosen in `ui_ways.gd`, read from the texts and done by `way_lines.gd` and `way_fight.gd` (`11_powers.md` "What a class has of its own"). Not used: `snoUnlockQuest`, `arGainedSkillTags`, `arAdditionalPassives`, `snoClassQuestTrackedReward` |
| `flAttributesWalkSpeed` (1.2), `tFacingData` | not needed: the hero does not walk in the play; he turns at once (17453 rad/s on all) |
| `snoCombatDismountPower` | not done: nobody rides in the play (mounts.gd is a viewer of them) |
| `hSkillTreeCenterImage`, `snoResourceBarForegroundTiledStyle`, `hResourceBarFillLineImage`, the secondary ones | not done: the tree's middle and the flat resource bar of the other layout of the screen; here the globes are drawn |
| `snoCharacterSelect_...`, `snoCharacterCustomization_...`, `snoCharacterCreate_Animation`, `szFrontEndHeadFaceCharacterCam` | not done: the camera's rides between head and body in the front windows; our windows cut between the cameras |
| `unk_97b2546`, `unk_71458eb`, `unk_a996ec1`, `unk_699692c`, `unk_f5348c2`, `unk_4996ef8`, `unk_a43c1cd`, `unk_448f16c`, `unk_856fd5e`, `unk_9bd2b19`, `unk_63df9da` | unknown; the eight numbers among them are cameras' names too, the last but one a film |
