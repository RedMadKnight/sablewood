# 14. Effects besides particles and sounds

What an effect group (`EffectGroupDefinition`, group 14) sets off besides particles, sounds and flashes. One entry for all of them: `viewer/more_effects.gd` (`of_event`, `read`, `begin`). `viewer/effect_curves.gd` reads the curves and ranges, `viewer/strips.gd` draws ribbons and tubes. Marks: HYPOTHESIS is not proved by the files, OURS is not in them at all.

## E1. Curves and ranges

- **A path** (`InterpolationPath`): `ptArrayNodes[]` with `tTime`, `tValueMin`, `tValueMax`; `tHeader.tLoopPointStart` and `tLoopPointEnd` bound the section a system that goes on stays in. Nodes later than 1 (1.099, 3.4e38) are left out. HYPOTHESIS: a node with a least and a most takes one place between them for the whole life of the effect.
- **A range** is [least, how much more], not [least, most]: `tSineOffsetAmplitudeRange` is [-0.1, 0.2], [-0.05, 0.1], [-0.2, 0.4]; `tSineWidthAmplitudeRange` [0.8, 0.2], [0.5, 0.5].

## E2. The strip's picture

1,332 materials of 1,590 trails were read; nearly all are of the shaders `vfx_ropeOrTrail_...`. The picture's u runs across the strip and v along it: `CleanBeam` and the `..._beamGradient` masks are bright in the middle of u and even along v, and 3,132 of the slots scroll along v, 750 along u. Slots: 11 colour, 12 mask, 94 dissolve mask, 97 and 98 noises, 105 distortion. `Per Meter UV - ...` 1 lays a picture by the metre, 0 once over the length. Values a material leaves out are its shader's (`shader_defaults`). HYPOTHESIS (`viewer/vfx_strip.gdshader`): how they combine, as for the flame planes (07 A9n); the second noise with `Noise Method` 2 (698 materials have it, 697 have slot 98); the second alpha dissolves the strip by slot 94; an empty slot 11 is white (`TWB_1080_smokeRope`, noises alone). OURS: a solid strip is cut at `effects.strip_cut`.

Not read: slots 14 and 16 (motion blur; the 11 materials of `vfx_ropeOrTrail_motionblur` have nothing else and are not drawn), 47 (normals), 81, 86, 112, 88, 99, 108, the dyes' recolouring, `Alpha 2 Soft Distance`, `Fresnel ... Color`, the slots' rotation, frames and pins.

## E3. Trails (group 45)

`viewer/trails.gd`; 1,606 records, 1,590 of them readable, set off by `TriggerEventAddTrail` (2,846 in 1,550 groups).

| Field | Read as |
|---|---|
| event `snoTrail`, `vecScalar`, `tDuration` | the trail, factors of its width and length ([1, 1] in most; [0, 0] draws nothing), how long |
| event `trailBase.dwHash`, `unk_526c582[]` | the hardpoint it begins at, further ones: `hp_bladebase`, `hp_bladecenter`, `hp_bladetip` |
| `eTrailSpawnType` | 1: a piece each so many metres (`..._Decal_Distance`), 2: each so many seconds (`..._Time`) |
| `tTrailLengthRange`, `tTrailDurationRange`, `nSegmentCount` | its length in metres, in seconds, its pieces |
| `nTrailType` | 2 turned to the camera (1,116), 0 across `eNormalAxis` or spanned between its hardpoints (291), 3 a tube of `nCircleSegmentCount` sides (124), 1 two ribbons across each other (59, HYPOTHESIS) |
| `flBaseWidth`, `pathScaleOverTime`, `pathScaleOverLength` | the width; 0 with three hardpoints, where the span is the width |
| `pathColor...`, `pathAlpha...`, `pathAlpha2...`, `pathColorIntensity...`, `pathDistortionFactorOverLength` | over time and over the length; 0 is at the source (alpha falls along it in 466, rises in 187) |
| `path{World,Local}VelocityOver{Time,Length}` | the drift of what is laid, m/s |
| `tSine...Range`, `pathSineMultiplier...` | HYPOTHESIS: the width swings between the amplitude's least and most; [1, 0], the commonest, does nothing |
| `dwTrailDefFlags` | 1: goes on until let go; 16: lies on the ground (78, nearly all named "decalTrail" or "ground") |
| `flOutroDuration`, `tSystemDurationRange`, `fTextureRepeatCount` | how it goes out, the time of its curves, the picture's repeats |
| `dwMaxSystems` | HYPOTHESIS: no more of the same at once |

HYPOTHESIS: one laid by the metre also ends by its duration, so that a weapon at rest has none. OURS: `effects.trails`, `effects.trails_most`; one on the ground lies 5 cm over it, a strip and not a true decal.

Not read, because nothing in the records says what they are: `dwTrailDefFlags` bits 2 (597), 4 (156) and 32 (9); `unk_3a6dc3c` and `unk_5ddd86f` (curves between 0 and 1); `unk_e8edd27` (0 in 1,487); `unk_5a7f188` (2.5 in 1,576: a decal's depth?); the three `...Scalar` fields, functions (21, 12, 11, 1, 2, 24) of an unnamed quantity. Not seen in the game: the look. Check: `viewer/checks/check_trails.gd`.

## E4. Ropes (group 32)

`viewer/ropes.gd`; 976 records: chains, beams, lightning between two bodies, arcs, scrolls, ropes to swing on. Set off by `TriggerEventAddRope` (2,091 in 756 groups).

- **Ends.** `tDefaultRopeAttachPoints[2]`, and `arAdditionalAttachPoints[]` between them: base, tip and then centre of a blade; hand, `hp_lookat`, elbow and shoulder. HYPOTHESIS: `eTargetType` 2 (1,804 of 2,091) is a body of the effect, the second end on its target where there is one (`..._actorToActor`); 1 an object of a cutscene (`dwAttachedActorID`), 0 a locator (`tTargetLocatorName`, set in all of them).
- **Width.** `pathWidthOverTime` times `pathWidthOverLength`, in metres: a fishing line 0.01, ropes to swing on 0.03, chains 0.05 to 0.1, the portal's scroll 0.22 beside its length of 0.69. `nWidth` is not a width but the number of knots, as `nTraversalWidth` grows with the rope (26, 34, 64 for 10, 13, 30 m).
- **`dwRopeFlags`.** 8: it goes on until let go (88% of those named "persistent", 1% of "burst"). 32: knots by `flKnotsPerMeter` (98% of these have a value of their own there, 35% of the rest), else `nWidth` of them. The others (4, 64, 128, 256, 512, 1024, 2048, 4096) are not known; 256 goes with physics (88% against 7%).
- **The line.** `pathTangentSourceOverTime` and `pathTangentDestinationOverTime` are [along, aside, up] from each end: 88 of the 101 ropes named "arcing" have (0.1, 0, 1) and (-0.1, 0, 1). HYPOTHESIS: metres; (1, 1, 1) at both ends, the value of the record "Axe Bad Data", is none. Then the ends' own motions, the winding (`pathXAmpOverLength`, `pathYAmpOverLength`), the swaying and the noise.
- **Physics.** With `snoPhysics` (90) it hangs, `flLength` long, by `flGravityMultiplier`. How it is reckoned is OURS; it hits nothing.
- **What comes with it.** `ptMsgTriggeredEvents` message 4000: particles, sounds, lights at `hp_ropehead`, `hp_ropetail`, `hp_ropeknots`, `hp_ropeallknots`. The rope gives these places (`parts_of`) and the events (`along`); whoever plays the group has to begin them.
- HYPOTHESIS, each told in the file's head: `nRopeType` 0 and 1, the two unnamed factors of the winding, `unk_fd2b7ac` as the way it has been shot out.

OURS: `effects.ropes`, `effects.ropes_most`, `effects.rope_knots_most`, `effects.rope_rounds`, `effects.rope_drag`. Not read: listed in the file's head. Not seen in the game: the look. Check: `viewer/checks/check_ropes.gd`.

## E5. Shakes of the camera (group 38) and rumbles of the pad (group 68)

`viewer/shakes.gd`; 210 and 9 records, named by `TriggerEventSpawnObject` and `..AddObject` (1,246 and 66 events).

- `pathMinRange`, `pathMaxRange`: whole within the first, nothing past the second. HYPOTHESIS: from the hero, as many are 3 m.
- `pathCameraPositionAmplitude` (m) and `pathCameraPositionFrequency` (a second), three axes, over `tSystemDuration`; 130 have the third alone. HYPOTHESIS: each a sine along the world's axes. `tOutroDuration` fades it.
- `dwShakeFlags` 1: goes on until let go ("persistent", "loop"). 2: along the effect's own axes ("directional", contacts and impacts).
- `VibrationDefinition`: the same with one number for each range; `flPriority`; `dwFlags` 1 goes on ("continuous"). HYPOTHESIS: `unk_d131223` the strong motor, `unk_7bb3b91` the weak one.

Every shake there is adds to the camera's own offsets, so nothing that places the camera has to know. `scenes.gd` tells `Shakes.hero_at` where the hero is; without it he is taken to be in the middle of the picture. OURS: `effects.shake`, `effects.rumble`, `effects.pad_seconds`. Not read: `unk_b7a52c1` (1 in all 9), `dwFlags` 2 of a rumble. Not tried: a real pad. Check: `check_shakes.gd`.

## E6. Forces (group 17), and the death kit (group 160)

`viewer/forces.gd`; 341 records, 3,027 events. They throw the bodies that physics holds (`ragdoll.gd`) and blow at cloth (`cloth_modifier.gd`, `forces`).

- `eType` 0 away from the middle, 1 along `wvDirection`; within `pathRadius`; below 0 `pathMagnitudePerSec` draws inward ("aoe_inward", "attractionForce").
- HYPOTHESIS: the magnitude is in kg m/s for a whole body. Of 31 records named by their "kg" (`radial_4m_250kg`) 26 have that very number, and the middle one of 102 bodies weighs 119 kg as `ragdoll.gd` reckons it.
- `flDuration` 0 is one blow; otherwise so much a second, in `flFrequency` blows. `dwFlags` 32 goes on ("continuous", "persistent"). HYPOTHESIS: `dwFlags` 2, nearly only in deaths (261 of 286 events), is for the body itself.
- `aHorizontalAngle`, `aVerticalAngle` (50 and 30 degrees in all named "forward") bound one along a direction.

OURS: `effects.forces`, `effects.force_speed_most`, `effects.force_waits`, `effects.force_cloth_kg`. Not read: `tHorizontalAngleRange`, `tVerticalAngleRange`, `flCutoffRadius`, the other flags (not known); `flForceSimScaleFactor`, `flFoliageScaleFactor` (nothing here to work on). Check: `check_forces.gd`.

`DeathKitDefinition` has a single record, "Axe Bad Data", without a field: nothing to read. What cuts and burns the dead are effect groups.

## E7. The other kinds of events

Counted over all 35,471 effect groups (group 14); events / groups. Played before: AddObject and SpawnObject (particles, sounds, lights, models), AddEffectGroup, Foley, Voice, Footstep, SetAudioState, ActorPlayAnimation, PlayConversationLine, CameraTransitionToObserver, HitFlash, EnableRagdoll, DisableConstraint, and what `igc_player.gd` does in cutscenes.

| event | events / groups | now |
|---|---|---|
| ObjectLookAt | 18,633 / 3,798 | read by `talk_turns.gd`; no head turns by it: which bones and how far is not in the group |
| ObjectTurnToFace | 16,849 / 3,630 | played in talks (`quest_runner.gd` `_turns_of_group`) |
| ObjectTurnToOriginalFacing | 7,653 / 3,576 | the same |
| FadeOtherPlayers | 3,951 / 3,917 | nothing to do: there are no other players |
| ChangeLook, ChangeLookDuration, CancelLook | 3,880 / 3,150, 312 / 223, 55 | `body_events.gd` `wear`; deaths played before |
| AddTrail, AddRope | 2,846 / 1,550, 2,091 / 756 | E3, E4 |
| Fade | 1,326 / 1,079 | `body_events.gd`, the body itself (981); the group's own objects (345) in cutscenes alone |
| ScreenFade | 507 / 276 | `body_events.gd`; in cutscenes before |
| DeleteObject, OutroObject | 612 / 510, 325 / 235 | `state_looks.gd` and `igc_player.gd`, by their `dwID` |
| SetRTCDebugText | 908 | the makers' notes, not for the player |
| SetWeaponVisibility | 469 / 376 | not: 324 are in cutscenes, whose actors' weapons are not kept apart |
| ChangeClothParameters, RelaxCloth | 367, 237 | not: overrides of the game's own cloth solver, whose terms are not ours |
| DetachObject | 251 / 117 | not: it frees a model with physics; ours follow their hardpoint |
| ChangeShaderMapOverride, ..Duration | 168, 154 | not: numbers 0 to 40 with no list of what they mean |
| HitFlashDuration | 149 | not |
| FootstepTrail, FootstepDrag | 144, 74 | not |
| Msg | 166 | not: messages 2510, 2021, 2513 ... not known |
| DisableConstraint outside deaths, ObjectMoveToObject, SetTimeOfDay and 20 kinds below 60 | | not |

- **Talks** (`talk_turns.gd`). Each turn, look and turning back goes to the line set it starts with: 16,648 of 16,838 turns lie within half a second of a line's start. HYPOTHESIS: `aThreshold` (25 degrees) is what one lets be; `unk_f1b6afc` the speed (pi a second in nine of ten).
- **Fades.** Flag 32 turns the sense about: a body comes in, the picture goes to the colour.
- **Looks.** By `dwLookHash`, a look's `szLookName`, in `snoAppearance` or else the body's own.

Check: `check_body_events.gd`.

## E8. Where the game plays them

- **States, powers of monsters, missiles, what lies on the ground** (`state_looks.gd` `_begin_more`): every kind above. A picture's colour (ScreenFade) only for the hero's own. A monster faded by its own power is seen again when that power ends (OURS, `effects.fades_end`): the event that brings it back may be in a clip nobody plays.
- **Doors, chests and other things opened** (`ambient.gd` `_shows_opening`): the effect group of the `AnimKey_Opening` clip, for the clip's time and no less than `effects.opening_least` (OURS). One that stands open from a save takes only its look and its fade.
- **Cutscenes** (`igc_player.gd` `_more`): on the object the event names (`dwActorID`, `dwObjectID`), else the one its nested group is played on, else at its locator. HYPOTHESIS: a shake that names no place is felt whole; the others from the film's camera. All ends with the film, and what faded is seen again.
- **Talks** (`quest_runner.gd` `_turns_of_group`): the turns of the talk's group at their times in the line, instead of what the line set would do. OURS: one just before a line comes with it. Rule `talks.turns_by_group`.
- **Weapons**: `scenes.gd` marks what a hand holds with the hardpoints of its model, `more_effects.gd` `weapon_place` finds them (`hp_bladebase`, `hp_bladetip`). A trail between hardpoints that are not all there is not drawn.

Not joined: the effect groups of plain blows' clips (`combat.gd` reads the hero's as `swing_effect` and plays none), and the hero's own weapons, which carry no hardpoints yet (`inventory_look.gd`). Check: `check_effect_hooks.gd` (with a cutscene's id it plays it through).

## E9. Particles that are models

`viewer/actor_particles.gd`; the check is `viewer/checks/check_actor_particles.tscn`. Of 47,126 particle records (ParticleDefinition, group 27) 8,874 have `snoActor`: each of their particles is that actor's model, 4,911 different ones. `snoAppearance` is empty in all. Before, nothing was drawn for them.

`eType` says what the particle is:

| eType | records with an actor | what | here |
| --- | --- | --- | --- |
| 1 | 8,588 of 8,594 | a plain model: a missile's body, a ring, a whirlwind, a swipe, drops (5 name a picture's material besides) | drawn |
| 3 | 232 of 232 | debris: `flMass` differs, `snoPhysics`, a speed at birth, an outro of 1 to 5 s. `pathMotionWorldAcc` is zero in 168 of them | drawn; where it is zero they fall by gravity (OURS) |
| 8 | 51 of 107 | a simulation from a file of its own (`snoHoudini`, group 101; petals, drops of blood in films) | not drawn, its tracks are not read |
| 0 | 3 | a picture, with a material of its own | as a picture |

**The model.** The appearance of the actor in the look of `tLookLink` (else the actor's own), its `AnimKey_Neutral` clip and vertex animation, what its record does to it as it is made (message 1000: a fade, a change of look, and effects of its own: smoke, sparks, trails, other models, three deep). Those without a clip are drawn as a MultiMesh, one for each part of the model; those with one stand by themselves.

**What was read from the numbers.**

- `dwFlags` bit 8: the particles go with the emitter, else they stay where they were born. HYPOTHESIS: of 379 particles named as missiles' all 123 that last as long as the missile have it; of debris 1 in 100.
- `nFacing` 1 and 7 (6,506 records): the emitter's own axes. The models say so: missiles lie along +X with their tails toward -X, pillars and whirlwinds stand along +Z. 2: along the motion. 8 (11 records): over the whole screen, not drawn. HYPOTHESIS: the rest as 1 and 7.
- The orientation: `pathOrientationPosition` and `...Velocity` turn about `pathOrientationAxis` (radians), then the same with `2`. An axis of no length turns nothing. `pathInitialAngularVelocity` is a vector.
- HYPOTHESIS: no count, burst and rate (2,051 records), or all of them nought (72): one body, but for those whose bodies come by the speed (`pathSystemSpeedSpawnRate`), which stay empty. No `pathParticleDuration`: it lives as long as the system, and in one that goes on till it is let go. `unk_b92bb9a`: how far it is stretched along its three axes (the same field gives a picture its width and height). `pathParticleAlphaAux`, `pathSystemAlphaAux`: a second share of alpha, the lesser counts; 1,430 records fade by it alone.

**Materials.** The world's own (VAT, glowing blend surfaces). New: the `vfx_actor_weaponTrail...` shaders of swipes, which had no picture at all: slot 89 is the gradient of their colours, looked up by "Color Gradient V", 12 the shape, 14 a second shape that scrolls, 94 or 97 a noise, 105 the distortion (HYPOTHESIS, by what these slots hold). They are drawn without the scene's light (OURS). Shaders that only bend or blur what is behind (`vfx_actor_blur`, `...distortion...`, `vfx_actor_post_...`) are not drawn.

**lambert1 on missiles.** The model of the drowned one's missile, 210299, holds `lambert1` and a spear's material, but both are switched off in its looks: `ptAppearanceMaterials[].ptSOAs[look].dwFlags` is 0, while the particle's model 1666041 has 1. The game draws nothing of it, and our exporter gives an empty model. Of 672 missiles 108 have no material or only `lambert`; the visible body is then in their effects.

**Where.** Fights, states, steps and bodies: `state_looks.gd` (`_begin_model`). The world's standing effects, films' objects, things that break: `scenes.gd` (`_model_particle`), which puts down a place; it is read when it is near.

**OURS** (rules): `effects.actor_particles` (on), `..._most` 48 bodies of one system, `..._all` 200 of all systems together (each has its first), `..._own` 8 bodies with effects of their own, `..._far` 60 m for standing ones. Debris lies down on a flat floor as one stiff body, its bounce and friction from its physics record.

**Not read:** `dwShaderMapOverride` (none in 99 of 100), the attractor, the vector field, the noise, the wind, `pathCameraOffset`, `pathSystemSpeed...`, `pathParticleDistortionFactor`, `snoSpawnOnCollision`, `unk_68b6b45`, `unk_a8c5217`, the sounds of a particle's actor.

## Champions, elites and dropped things

- `TriggerEventConstantFlash`: a light round the body's edges for as long as the effect lasts (`rgbaColorAdd`, `flConstantFlashIntensity`, `flFresnelPower`, `flFresnelSlope`). In the aura groups of champions (2486963, blue) and elites (2484966, yellow) it is the one event of ten that is not muted. How the power and the slope shape it is a HYPOTHESIS.
- `GlobalFlippyData` (1880866): flight time, beam by quality and tier, landing sound and the effect of the taking of a dropped thing (`viewer/ground_loot.gd`). That the seven places of `snoEffects` are tiers follows from their names: HYPOTHESIS.
- Currencies on the ground (`viewer/ground_currency.gd`): `Currencies` (1035269) `arItems[] {snoItem, uMinAmount}` names the heap by the amount and `bIsAutoPickup` says whether it is taken by walking near. The heap's actor scatters its coins by its default look, changes to the still look after 2 s, and names what flies before it, its trail, its glow and its sounds. The files hold only what adds to the reach (`Gold_PickUp_Radius`, 0 by itself), so 2.5 m is OURS (`loot.currency_reach`). Not read: `vecScale` of the taking's effect, `flLootFlippyLandingHeight`, `snoFlippyMouseoverSound`.

## Steps

`viewer/step_looks.gd`: a clip's `TriggerEventFootstep` on a `SurfaceDefinition` starts `snoFootstepEffectLeft` / `Right` (dust, splashes, the print); `snoResidualFootstepParticleLeft` / `Right` (mud, snow, blood) go on for some steps on other ground (how many is ours); an actor's `ptMonsterData[0].snoFootsteps` names a `FootstepTableDefinition` with rows of his own. `eFootstepSide` 1 left, 2 right: HYPOTHESIS. Not used yet: `snoOverrideWhenWet` (nothing says yet when it rains), the drag, lift and trail effects, mounts' `arMountTypeFootsteps`.

The surface under a foot is the scene appearance's `ptSurfaceGrid`. A dungeon's tile says `flGridSize` 96 though it is 32 m wide, so several tiles hold a point by it: the one whose grid covers the point is meant (`area_sound.gd locate`).

Prints are marks (`eType` 6) of the shaders `DEPRECATED_decal_AO_NormalOnly` (normals in slot 3, shape 12, shade 81; the snow's have three frames, the first is used) and `decal_particle_footStep_residual` (normals 3, shape 14, painted in the particle's colour). `ground_mark.gd` lays them as decals that bend the light; how much the shade darkens is ours. The toes are at the top of the pictures. `eType` 7 (`vfx_decal_clutterCut_...`, under steps in dry grass and under fallen things) is no picture: HYPOTHESIS, it lays the grass down; not drawn, and the grass does not bend yet.
