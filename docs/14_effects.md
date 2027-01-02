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
- **Physics.** With `snoPhysics` (90) it hangs, `flLength` long, by `flGravityMultiplier`, its damping, the air and `nMaxIterations` (docs/10, "How a body falls"). How it is reckoned is OURS; it hits nothing.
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

OURS: `effects.forces`, `effects.force_speed_most`, `effects.force_waits`, `effects.force_cloth_kg`. Not read: `tHorizontalAngleRange`, `tVerticalAngleRange`, `flCutoffRadius`, the other flags (not known); `flForceSimScaleFactor` (nothing here to work on). `flFoliageScaleFactor`: plants (docs/09 W7k). Check: `check_forces.gd`.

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
| ChangeClothParameters, RelaxCloth | 367, 237 | `body_events.gd`, `igc_player.gd` (docs/07 A10e) |
| DetachObject | 251 / 117 | not: it frees a model with physics; ours follow their hardpoint |
| ChangeShaderMapOverride, ..Duration | 168, 154 | not: what the numbers mean is known (docs/07 A9ai), how those shaders look is not |
| HitFlashDuration | 149 | `state_looks.gd`, as a HitFlash (E11) |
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

- **Plain blows** (`monster_casts.gd` `shows_of`, `impact`; `combat.gd` `swings`; rule `fight.cast_looks`): of monsters, followers, the hero and those he calls, the clip's group (`ptPermutations[].snoEffectGroup`, per phase) and `snoCastingEffectGroup`. On the one struck `arPayloads[].snoTargetImpactEffectGroup`, else `snoNormalHitEffectGroup` (HYPOTHESIS: both belong there), for `fight.impact_seen` (OURS); a second hit begins it anew. In a sample of 79 foes 455 of 459 blows show something, 73 name an impact. Check: `check_blow_looks.tscn`.
- **The hero's weapons** (`inventory_look.gd`) carry their hardpoints, one with a skeleton of its own (a bow) on the bones. With a weapon in each hand `weapon_place` finds the first.

Not joined: the hero's effects changed by things worn (`arCastingEffectOverrides`, `arCastingEffectOverridesByVisualRemap`, `snoItemTypeMainHandEffectsOverride`), `snoAutoCastingEffectGroup`, `snoEffectGroupCastConfirmationOnTargetActor` and the hit effects of `arProjectileOverrides`. Check of the hooks: `check_effect_hooks.gd` (with a cutscene's id it plays it through).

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

**Materials.** The world's own (VAT, glowing blend surfaces). The `vfx_actor_weaponTrail...` shaders of swipes: see "Swipes" below. Shaders that only bend or blur what is behind (`vfx_actor_blur`, `...distortion...`, `vfx_actor_post_...`) are not drawn.

**lambert1 on missiles.** The model of the drowned one's missile, 210299, holds `lambert1` and a spear's material, but both are switched off in its looks: `ptAppearanceMaterials[].ptSOAs[look].dwFlags` is 0, while the particle's model 1666041 has 1. The game draws nothing of it, and our exporter gives an empty model. Of 672 missiles 108 have no material or only `lambert`; the visible body is then in their effects.

**Where.** Fights, states, steps and bodies: `state_looks.gd` (`_begin_model`). The world's standing effects, films' objects, things that break: `scenes.gd` (`_model_particle`), which puts down a place; it is read when it is near.

**OURS** (rules): `effects.actor_particles` (on), `..._most` 48 bodies of one system, `..._all` 200 of all systems together (each has its first), `..._own` 8 bodies with effects of their own, `..._far` 60 m for standing ones. Debris lies down on a flat floor as one stiff body, its bounce and friction from its physics record.

**Not read:** `dwShaderMapOverride` (none in 99 of 100), the attractor, the vector field, the noise, the wind, `pathCameraOffset`, `pathSystemSpeed...`, `snoSpawnOnCollision`, `unk_68b6b45`, `unk_a8c5217`, the sounds of a particle's actor.

### Swipes

The mesh a blow leaves behind it has one of 11 shaders `vfx_actor_weaponTrail...`; 949 materials use them, all were compared. `viewer/swipes.gd`, `viewer/vfx_swipe.gdshader`.

**What the shader looks at** stands in its own record (`ShaderMapDefinition.hOptionalShaderMapFields`, then `ShaderDefinition.ptPasses`, the pass of `eRenderLayer` 1): `ptResourceSlot` lists the slots, `tDefaultTextures` what fills one that the material leaves empty. A material keeps slots of shaders it had before, so its own list does not tell. 12 the shape, 14 the one that runs along it, 16 a mask or noise, 97 a noise (in `vfx_actor_weaponTrail` and `..._unlit` 42 instead), 94 the noise that dissolves it, 105 and 106 two distortions, 89 the gradient of the colours (11 a picture in `..._colorSingle`). The blend is the plain one by alpha.

**Time.** 729 of the 936 materials with slot 14 move it by a curve (`TexAnimTranslationCurve.pathU`, `pathV`), and some of their values go by one (`nPathValGraphIndex`; the curve stands in the value's place). `barb`'s Bash (594308): v from -1.2 over -0.34 at 0.30 to 1.13 at 0.38, so the blow is seen for a tenth of its life, its edge first and its tail after it. That only comes out when the picture ends at its edges; the shaders named `...scrollingShapeWrap` go round. HYPOTHESIS: `MaterialDefinition.dwFlags` 0x10, the time is the life of the particle (but for 14 all materials without a `flDuration` have it); else it is `flDuration`; 0x800, it begins again.

**Together** (HYPOTHESIS, as for the strips): the shapes times the noises times "Alpha Noise Multiplier" and "Alpha Shape-Noise Multiplier" is the place along the gradient, and times "Alpha Brightness Global" the alpha. Without the noises and the run the product was over 1 nearly everywhere: one flat colour, almost solid. The second alpha (`pathParticleAlphaAux`) times "Alpha Dissolve" dissolves it. The mesh's own colour and alpha count only where "Use Vertex Color" and "Use Vertex Alpha" say so.

**Curves with a function.** A curve's `arInterpScalar.nScalarFunction` other than 0 (Bash's alpha: 12, to [0.25, 0.75]) is no other time: the second number is how much more there is, as in all ranges ([0.92, 0.08], [0.7, 0.3], [0.8, 0.2]). HYPOTHESIS: the curve times 0.25 to 1, by something of the game's that 12 names and that is not known; taken as 1.

**Not read:** "emissive multiplier" and "Emissive", slots 47 and 201 and the scene's light on those that are not `_unlit` (all are drawn as they are, OURS), the pass of the motion blur, the moved vertices of `..._vertexAnim`, pictures of frames (10 slots).

## E10. The play camera's observers (group 26)

`viewer/observers.gd`; all 166 records read whole, 162 can be a camera (4 have no place to stand).

| field | values | what it does |
|---|---|---|
| `wvCameraOffsetVector`, `flCameraOffsetScalar` | (9.56, 9.56, 14.5) in 96, 51 in all; 29 scalars, 0.9 in play | where the camera stands from what it looks at |
| `wvLookAtOffsetVector` | 46 | what it looks at, from the hero |
| `aFOV`, `flZFar` | 35 degrees in 144; 200 m in 123 | the angle, the farthest seen |
| `flFogStartScalar`, `flFogExponentScalar` | 1 in 127, else 0.78 to 2; 1 in 163 | HYPOTHESIS: times the weather's `pathFogStart` and `pathFogExponent`. Those that stand far off have more |
| `unk_c9a32ec`, `unk_3ac51ed`, else `unk_f4da6b2`, `unk_483b79` | -1 in 130; 1.2 and 1.5 in 155 | HYPOTHESIS: seconds in and out |
| `flFollowMaxLag`, `flFollowSpeed` | 0.66 m and 1 in 164; 0 and 5 in two bosses' | HYPOTHESIS: the camera stays at most so far behind a running hero, and catches up at that rate a second (rule `play.camera_lag`) |

**Who names one:**

| who | how many | played |
|---|---|---|
| the global table of SNOs | the play camera 1526 and the makers' tools | 1526 |
| `MarkerObserverVolumeData` of marker sets: `eObserverVolumeShape` (0 a box in 56, 1 a ball in 14), `snoActivationCondition` (19), the layer's `snoCampaignEnableCondition` | 70 volumes in 60 sets | while the hero stands in one (`prologue.gd` `_camera_watch`). The smallest counts; a condition nobody can tell is not met (OURS). Not found: those of 11 baked sets, which are not read (10 to 300 ms each) |
| `LevelAreaDefinition.snoObserverOverride` | 10 (the Sightless Eye, arenas) | as he goes from area to area; before only as the world was read |
| `snoBossObserver` | 7,680 monsters, 7,653 of them one and the same | `boss_camera.gd`; while a volume or a talk has the camera the boss's distance does not count (OURS) |
| `TriggerEventCameraTransitionToObserver` in talks | 3,896 groups | docs/11 CV13 |
| the same in films | 21 shots, mostly the last | the film's camera goes over into the play camera where the hero will stand |
| the same in other groups | skills of the barbarian and the rogue, whose observers 488297, 495683 and 495684 are not in the files; `DCE_Observer_...` | played where such a group is |
| 77 powers of bosses | as dependencies only, no field says when | no |
| `ptPOICameraInstanceData.snoCameraEffect` (views) | 3 groups | no |

`eBlendEasing`. HYPOTHESIS: by threes, 1 slow at first, 2 slow at the end, 0 both (a ship's swaying begins with 20, goes to and fro by 21 and ends with 19); 0 itself is even. The films' moves between markers, along paths and of the angle have it too now. OURS: the curves themselves (squares and a smooth step).

What is asked for first: a talk, an effect, a volume, an area, the play camera (OURS). Only differences go on the camera, so the wheel and the player's turning stay. Rule `play.place_cameras`. Not read: `snoObserverMount` (the hero does not ride in play), the blur (`flFStop` 0 in 157), the velocity camera (`bVelocityCamera` in one record, `observer_Vamp_Bossfight`; its four numbers are at their defaults in the others), the zoom's limits. Check: `check_observers.gd`.

`fOverrideListenerOffsetVector` (20) with `wvListenerOffsetVector`: where the sounds of actors and effects are heard from, (1, 1, 0) from the hero in the play camera. HYPOTHESIS: metres along the world's axes. Rule `sound.camera_ear`.

The unnamed fields, by records that differ from nothing: `unk_4f566f0` and `unk_4771732` (164: -60 and 75 degrees, HYPOTHESIS the limits of a free camera's tilt, which the player's has not), `unk_15b7944` (163: 3), `unk_101b2fc`, `unk_6749d34`, `unk_839bfef` (35: 30, 100 and 100, when mounted 10, 15 and 10; HYPOTHESIS distances of the blur), `unk_d6fad4` (10), `unk_57e840d` (9), `unk_ee8e3a`, `unk_e45f065` (4), `unk_1928fc8` (3). `fCameraPercentFogDensity` is 1 in all. None is used.

## E11. How a group's things end, go round and darken

Counted over the 35,340 groups that can be read: how often a field nobody named has another value than its commonest, and what became of the most frequent.

| field | other values | now |
|---|---|---|
| `AddObject.tCleanup` | 71,524 of 107,384 | `effect_ends.gd`, below |
| `Foley.tCleanup`, `Voice.tCleanup` | 26,738 of 43,393; 2,608 of 7,654 | the same, `clip_sound.gd` |
| `dwTriggerFlagsEx`, `fGenerated` | 4 or 0 in half of every kind | not: it goes by the kind of event and its maker, nothing to see |
| `Foley.unk_e6137fe` | 18,789 | not known (bits 1 to 8; 15 is the commonest, 7 next) |
| `dwEffectFlags` | 14,377 of 35,340 | bit 3 (71 groups) goes round; 2 is the talks' and films'; 1, 16, 32, 2048, 65536 not known |
| `AddObject.fEnableMovement` | 9,237 | not known |
| `AddObject.flBlendInTime` | 5,087 | a film's weather comes in by it (4,946 of them are weathers) |
| `ActorPlayAnimation.fRandomPermutation`, `nPermutationIndex` | 3,770 | which version of the clip a film plays; before always the first |
| `ActorPlayAnimation.eAnimBlendTimeMode` | 3,121 | HYPOTHESIS: 0 the animation's own time, 1 the event's, 2 none. The way out (`eAnimBlendOutTimeMode`) not |
| `HitFlash.rgbaColorMul`, `nHitFlashMulDuration` | 1,105 and 960 of 1,478 | the body darkens or takes the colour |
| `HitFlash.eHitFlashAddFresnel`, `..Mul..` | 397 and 813 | 0 the whole body; 1 and 2, not told apart, its edge |
| `AddEffectGroup.fOverrideScalarValues` | 898 | not: `vecScalar`, what it scales is not known |
| `tLoopDelay` | 52 | the pause of a group that goes round |
| `nPriority` | 226 | not: which of two weathers, 0 in most films |
| `tEffectGroupHardpointLink` | 22 | not |
| `tFallbackEffect` | none: TriggerEventNull in all 35,340 | nothing to do |

- `tCleanup`: `eOnOwnerDeath`, `eOnAnimationEnd`, `eOnOwnerDeletion`. HYPOTHESIS: 0 it plays on, 1 gone at once, 2 let out with its outro (the events DeleteObject and OutroObject are the same pair). So a blow's sparks are no longer cut with the clip, and a rustle stops with it. OURS: what would play on for ever goes out all the same; trails and ropes end as before; a state's end alone lets out; sounds go out within `sound.clip_out`. Rules `effects.ends_by_files`, `sound.ends_with_clip`.
- Going round: each `flDuration` and a pause from `tLoopDelay`, all the group's things together, as long as the state lasts. Only where `state_looks.gd` plays the group; those of standing effects in the world are not groups there.
- The multiplying colour: as far as its alpha says, by the curve of the flash. Rules `fight.flash_shade`, `fight.flash_even`.
- OURS: a clip or a weather at the very beginning of a shot is there at once, as the picture is cut.

Check: `check_effect_fields.gd`. Not seen in a window.

## E12. What a weather does beside its fog and its sun (group 47)

`viewer/weather_sky.gd`, asked by `weather.gd`; check `check_weather_sky.gd`. Of 1,335 records 1,047 were read with values (the census). Nothing of this was seen in a window yet.

| what | fields | how |
|---|---|---|
| shadows of clouds | `pathCloudShadowIntensity` (529), `pathCloudShadowOffset`, `pathCloudSpeedScalar`, `pathCloudScale`, `tMatTexCloud`, `tMatTexCloud2` with `fCloudShadowTexOverride`; else the world's `tMatTexCloud`, `tMatTexCloud2`, `flCloudScale` | the fog's shader darkens what lies under a cloud, along the sun's rays. HYPOTHESIS: the scale is metres for one picture, the speed pictures a second: speed times scale comes out alike in all worlds (35 to 61), by the scalar 0.1 a wind of 3.5 to 6 m/s. OURS: by the sun's share of the light beside the ambient light |
| the sun's shadow | `pathDirectionalShadowIntensity` (532), `flSunRadius` (99) | how dark it is; how soft its edge (HYPOTHESIS: the radius in degrees, 0.275 is the real sun's) |
| lights of their own | `pathHeroDirectIntensity`, `...Color`, `flHeroDirectAzimuth`, `...Altitude`, the second of each, the same with Monster (430 to 467) | a light on the hero alone, one on his foes alone. HYPOTHESIS: in the sun's unit. At most `weather.own_lights_most` (OURS) |
| fog towards the sun | `pathDirectionalFogColor`, `...Exponent` (420), `...IntensitySunFactor`, `...IntensityBias`, `flDirectionalFogAltitude`, `...AzimuthOffset` | HYPOTHESIS: the fog's colour by the cosine to the sun's way, to that power. Where no exponent is given it is not drawn |
| colours of the picture | `tColorCorrection` `snoTexCorrectionDay`, `...Night` | a cube of 64 steps a side, four halves each. By the one that changes nothing its steps are log2(light x 1024 + 1) x 63 / 20 of the light before the tone curve; `colour_cube` makes one for the finished picture. 31 cubes, mostly of Skovos and of films; the rest of the 713 name the one that changes nothing. OURS: night from 18:00 to 6:00 |
| lightning | `snoLightning` (39), `tLightningDelayRange`, `flLightningAzimuth`, `flLightningAltitude` ([least, spread]), `pathLightningThreshold`, `snoThunder`, `flThunderDelayMax` | the light's own curve, then the thunder. HYPOTHESIS: while `pathWeatherIntensity` is at the threshold or over. At most `weather.lightning_most` (OURS) |

Each has a rule of its own (`weather.cloud_shadows`, `.shadow_strength`, `.soft_sun`, `.own_lights`, `.fog_to_sun`, `.colour_cube`, `.lightning`).

**Filled but not used, by the number of records:**

- of the sky and the glow (E13): `aSkyboxYaw` (18), `snoSkylightTex` (null in 86 of the 95), `unk_467a561`, `unk_f811b71`, the glow's tints, `pathBloomPreserveColor`;
- `pathFrontFogColor` (605), `pathFrontFogThickness` (496): no opacity is known;
- the ground fog (331), `snoGroundFogMaterial` (181; 700 weathers name the default one with their parents' fields): its height, density and colours are known, its pictures too, but not where it lies. That is a mask for each section of the ground (`MarkerHeightFieldSection.arFogMask`, filled in 685 of 10,206; `tBakedGroundFogMaskTextureInfo`, in 924; `SceneDefinition.tFogMask`), which the core does not hand out yet. Laid everywhere it would cover towns and roads that have none;
- `pathPlayerLight...` but for the hero's point light, `pathLightGridIntensity` (340), `pathShapeOcclusion...` (308), `pathMercenaryLightIntensity` (343), the falloffs of the hero's and the foes' lights: lights and baked light of a kind the player has not;
- `tWaveSettings` (257), `tShoreWaveSettings`, `snoOceanMaterial` (145), `pathWaterBloodiness` (33), `rgbaWaterBloodColor`: the water's waves are its material's;
- `fDryCharacters` (105): the hero does not get wet;
- without a name: `unk_5fa314a` (647, it looks like a second strength of the hero's point light), `unk_d9f342f`, `unk_71643d4`, `unk_c03585a`, `unk_d83665`, `unk_643a575`, `unk_3b541a4` to `a6` and some 50 more: no meaning found.

## E13. The sky, the glow, and a weather over another

`viewer/sky_look.gd` with `sky_look.gdshader`, `viewer/bloom.gd`, `weather.gd`; check `check_sky.gd`. Not seen in a window yet.

**Which sky.** `snoSkyboxActor` -> `snoAppearance` -> the material of its first look. With their parents' fields 1,126 of 1,333 weathers name one of 26 actors, 828 of them `Skybox_Generic`. What it is follows from the shader:

| shader | weathers drawn so | the sky |
|---|---|---|
| `sky_bg`, `sky` and their kin | 712 | no picture: the weather's own colours |
| `sky_bg_fogged` | 170 | the fog's colour alone. HYPOTHESIS by the name and its values, all 0 |
| `lighting_lookdev_HDRI_01_ShadMap` | 18 | a picture of the whole sky. Measured on four models: across it the azimuth / 360 degrees + 0.7, down it the altitude |
| `sky_goldenimage_color` | 2 | white |

The other 431 name no sky, or one of colours and give no colours: there the plain colour stays that stood there before. Of the material's values "Env Distance Fog Effect" (HYPOTHESIS: times the haze) and "Sky Color Final Multiplier" are used. Clouds and rings of fog that a few models have as shapes of their own (`Skybox_DrySteppes`) are left out.

**Its colours** (`tSkyColorSettings`). HYPOTHESIS: `unk_1030fe1` is the colour above, `unk_73771e7` the one at the horizon, `unk_cb0e626` and `unk_d4fb023` the degrees over the horizon where the first is whole and the second ends. `pathSunIntensityFactor`: how the sun's strength lights it, as `pathFogIntensitySunFactor` does the fog. `pathHaze`: the fog's share of it. The sun's disk stands where the light comes from, or at `flSunDiskAzimuth`, `flSunDiskAltitude` (`fOverrideSunDiskPosition`, 18). `tStarsSettings`: brightness, density, scale; OURS: how they are strewn and that daylight drowns them.

**Clouds** (`tVolumetricCloudSettings`) only where `bEnabled` is 1: 109 weathers, 80 of films, the rest far views, talks and menus; the open land has them off. OURS: one thin sheet on the ball the record gives, covered by `snoTexWeatherData` and `snoTexCirrus`, and not a volume.

**The cost.** One plane at the far end of the depth: only points with nothing before them are worked out. Under the horizon, where the world ends, the fog's colour stays as it was (over `weather.sky_edge` degrees, OURS). None under the ground.

**Why the sky behind Temis was an empty blue.** `weather_Skov_Temis_Physical` has such a sky of colours and no picture: (163, 221, 255) above 45 degrees, (255, 238, 224) up to 6, a fifth of haze, no clouds. We drew none, and the fog counted the empty place as 5 km away: 96 to 100 % of its own colour (140, 204, 255). The black spikes before it: HYPOTHESIS, the towers of the far clusters of houses (`Skov_Human_Building_Temis_City_Cluster_*`), 100 to 300 m off, where the same fog covers 8 to 16 %, seen from their unlit side; no picture of them was at hand.

**The glow.** `fEnableAdvancedBloomSettings` with `flBloomWeight0` to `5` (1, 2, 3, 10, 5, 3 in most). HYPOTHESIS: six pictures, each half as large as the one before; their shares go to the engine's first six levels. No record says how strong it is: rule `weather.bloom`, 0 (off) until it has been looked at.

**Factors** (`tModifiers`, 23 weathers): `tFogExponent` (10; 0.9 to 1.5), `tSunIntensity` (4), `tHeroPointIntensity`, `tCloudShadowIntensity`, `tVignetteIntensity`. HYPOTHESIS: with `bModulate` 1 the value is multiplied by what lies there; with 0 (eleven storms, all 1) it changes nothing. Rule `weather.modifiers`.

**A weather over another.** The Helltide's weathers have no parent, no sun and no hours of their own: they lie over the weather of the place (HYPOTHESIS). Which one does is said by the game table `SubzoneModifierTags`: `arWeatherOverrides`, a condition (the tag is on, and he is in a zone or in one of the level areas it lists) and a weather. Nine lands of the tag `UberSubzone` have one; `SME_Hatetide` has one too, but nothing puts that tag on here. `world_events.gd` asks them by the level area he stands in.

## What a blow shows

`viewer/hit_looks.gd`, drawn by `state_looks.gd`; rule `fight.hit_looks`. Besides what its power names (E8), a blow shows blood, bones or sparks on the one struck, and its body flashes.

**From the records.**
- `GlobalData.ptDefaultHitEffectData[0]`: a group for each of seven kinds of damage in `arNormalHitEffectGroups`, `arDirectionalHitEffectGroups`, `arDOTEffectGroups`, `arDOTApplicationEffectGroups`. An actor's own `ptEffectData[0]` (1,043) stands in its place whole: where it names nothing, nothing is shown.
- The payload: `ePayloadDefaultHitEffectType` (of 6,229: 2 on 5,785, 1 on 232, 0 on 212), `snoNormalHitEffectGroup` (262), `snoTargetImpactEffectGroup` (467), `flHitFlashDurationScalar` (not 1 on 61), `snoItemTypeMainHandEffectsOverride` (about 50), `eForcedDamageType`.
- The groups choose by the body (`nEffectWeightMethod` 12, `arTopology`), the striker's weapon (18, `arWeaponItemTypes`: an axe slashes, a bow pierces) and the body's variant (21).
- `flHitFlashMultiplier` of the body: how strong a flash marked `fIsCombatHitFlash` is. `dwMaxSystems` of a particle: how many of it at once.

**HYPOTHESIS.** Type 0 is the normal group, 1 none, 2 the directional one. The hardpoint 2051394495, in none of the bodies looked at, is the place struck, and its X axis the way of the blow. A power's own normal group stands in the normal one's place.

**OURS.** The place struck is the breast, else the middle, else `fight.hit_height` (1 m) over the feet: the client is told it by the server. It lasts `fight.impact_seen`. All of it stays within `fight.state_looks_most` bodies at once; those that show only a blow give way first.

**Who.** Foes, the hero, followers, mercenaries and those he calls. Damage over time is no blow: it shows the groups for damage over time as long as it lasts.

**Not done.** `flHitFlashPower`; `snoShieldBlockEffectGroup` (empty in the globals and in all 1,043 own records); `snoMonsterRarityEffectGroup` (what it is for is shown by "Champions, elites" below); `nHardpointIndexForRope` (2 on three actors, else -1), `fNeverPlayGethitJitter` (115), `fDoesntCauseCriticalBloodEffect` (0 everywhere). The killing blow shows nothing of this: a dead body is skipped. Not seen in a window.

Check: `check_hit_looks.tscn`.

## Champions, elites and dropped things

- `TriggerEventConstantFlash`: a light round the body's edges for as long as the effect lasts (`rgbaColorAdd`, `flConstantFlashIntensity`, `flFresnelPower`, `flFresnelSlope`). In the aura groups of champions (2486963, blue) and elites (2484966, yellow) it is the one event of ten that is not muted. How the power and the slope shape it is a HYPOTHESIS.
- `GlobalFlippyData` (1880866): flight time, beam by quality and tier, landing sound and the effect of the taking of a dropped thing (`viewer/ground_loot.gd`). That the seven places of `snoEffects` are tiers follows from their names: HYPOTHESIS.
- Currencies on the ground (`viewer/ground_currency.gd`): `Currencies` (1035269) `arItems[] {snoItem, uMinAmount}` names the heap by the amount and `bIsAutoPickup` says whether it is taken by walking near. The heap's actor scatters its coins by its default look, changes to the still look after 2 s, and names what flies before it, its trail, its glow and its sounds. The files hold only what adds to the reach (`Gold_PickUp_Radius`, 0 by itself), so 2.5 m is OURS (`loot.currency_reach`). Not read: `vecScale` of the taking's effect, `flLootFlippyLandingHeight`, `snoFlippyMouseoverSound`.

## Crowds

Three record groups, read whole (26, 18 and 30 records):

- `CrowdDefinition` (172): `templates` (one of 173), `placements[]`: a `CrowdPlacementsDefinition` with an `offset`, 1 to 3 of them. `lowSpecTemplates` and `lowSpecPlacements` are empty in all; `unk_43ffce5` is 1 in all but two fillers of a hall, not known.
- `CrowdTemplatesDefinition` (173): `templateActors[]`, 6 to 11 people: `actor`, a place of its own (`unk_bc55e69`, always none), the clip (`animationSet`, `power`, `animationPermutation`), `animationStartTime`, `animationSpeedScale` (0.1 to 1), `randomSeed`.
- `CrowdPlacementsDefinition` (174): `actorInstances[]` {`templateActorIndex`, `position`}, 4 to 187 bodies.

A `TriggerEventAddObject` of group 172 names a crowd: in `IGC_AQS_Main` and its shots, `IGC_T3_HAP_1010`, `_1050`, `_1070`, and in eleven world effect groups `QST_Skov_Atanos_Finale_03_CrowdEG_*` of 600 s. What starts those eleven we did not find: no marker set, actor, effect group, quest, world, condition, conversation or power of that region, nor any other with a number over 1,900,000, names them (HYPOTHESIS: the server does). The layout tells any crowd an effect group marker brings (`crowds`), and `crowds.gd` `Place` draws it when it is first to be seen; no marker with one is known.

`viewer/crowds.gd`: all bodies of one template have one clip, one start and one speed, so one skeleton poses them all. The nearest to the camera (`crowds.most_moving`, OURS, 60) are skinned meshes on it; the others are instanced in the pose the clip starts with (`SwPose.skinned_arrays`). `crowds.most` (OURS, 0: no limit) thins a crowd out.

HYPOTHESIS: a permutation past the last goes round; a set without the power (templates 3100: `AnimKey_IGC_AQS_Crowd_Idle_01`) means the actor's own `AnimKey_Neutral`. OURS: which look `randomSeed` gives (the rest of its division by the number of looks). Check: `check_crowds.gd`.

## Rain

**When it rains** the weather's record says. `hOptionalWeatherFields.eEffectType`: 0 rain, 1 snow, 2 and -1 nothing (HYPOTHESIS by the names and particles of those that have each); `pathWeatherIntensity`: how hard, 0 to 1, by the time of day. With the parents' values filled in, 206 weathers of 1,333 rain and 53 snow. None draws lots. Which weather holds: that of the weather volume one stands in (`MarkerWeatherVolumeData`, its marker's `snoname`), else the level area's, else the world's; of 1,555 scene chunks none has one of its own (`tSceneSpec.snoWeather`). The overrides of modifiers under a condition (`SubzoneModifierTagsEntry.arWeatherOverrides`) lie over it: E13. The server may lay another weather or strength over a world (`WorldSyncedData.snoWeatherOverride`, `flWeatherIntensityOverride`): that is in no file.

- **`tParamsWhenRaining`** holds at the strength 1, for snow as well, and in between the dry and the rainy values are mixed: HYPOTHESIS. Of the 118 weathers with rain or snow at 1, 67 fill the rainy fields fuller than the dry and 8 the dry ones; of the 431 that have neither, 58 and 282. Rule `weather.when_raining`.
- **The drops** are the weather's own particles. 90 of the 206 name none of rain: caves, houses, Hell. None are made up.
- **Splashes** (`viewer/rain.gd`): `ptRainSplashSurfaceParticles`, for hard ground, water and soft ground (by their names), in the box `GlobalAVData.wpRainVolumeMin` / `Max` (8 m each way) about the hero. Hard, water or soft of a surface follows from its `fLiquid`, `fGrass`, `snoSplashParticle` and `snoOverrideWhenWet`: HYPOTHESIS, and `AudioContextDefinition.arRainSounds` sorts them alike. How many: OURS (`rain.splashes`): the records' own count and burst are 0 or empty. None under a weather volume, nor where the weather has no particles.
- **Wet ground.** `fForceWetness` 1: always, 0: never; not said: `flWetnessTargetMultiplier` (1.25) times the strength while it rains, then `flWetnessDecayRate` (0.0025) less a second. From `rain.wet_from` (OURS) on a step is one on `snoOverrideWhenWet` (16 of the 37 surfaces have one), in its looks and its sound (rule `sound.step_wet`). The look of the ground itself (gloss, puddles) does not change yet: no field says how much a material changes.

Lightning and thunder: E12. Not used yet: `arRainSounds` (the sound of rain on roofs, leaves, stone and water), `fDryCharacters`, `flWeatherDuration` (two films' blizzards run by it). Check: `check_rain.gd`.

## Steps

`viewer/step_looks.gd`: a clip's `TriggerEventFootstep` on a `SurfaceDefinition` starts `snoFootstepEffectLeft` / `Right` (dust, splashes, the print); `snoResidualFootstepParticleLeft` / `Right` (mud, snow, blood) go on for some steps on other ground (how many is ours); an actor's `ptMonsterData[0].snoFootsteps` names a `FootstepTableDefinition` with rows of his own. `eFootstepSide` 1 left, 2 right: HYPOTHESIS. A wet ground is its `snoOverrideWhenWet` (see Rain), for the sound too. Not used yet: the drag, lift and trail effects, mounts' `arMountTypeFootsteps`.

The surface under a foot is the scene appearance's `ptSurfaceGrid`. A dungeon's tile says `flGridSize` 96 though it is 32 m wide, so several tiles hold a point by it: the one whose grid covers the point is meant (`area_sound.gd locate`).

Prints are marks (`eType` 6) of the shaders `DEPRECATED_decal_AO_NormalOnly` (normals in slot 3, shape 12, shade 81; the snow's have three frames, the first is used) and `decal_particle_footStep_residual` (normals 3, shape 14, painted in the particle's colour). `ground_mark.gd` lays them as decals that bend the light; how much the shade darkens is ours. The toes are at the top of the pictures. `eType` 7 (`vfx_decal_clutterCut_...`, under steps in dry grass and under fallen things) is no picture: HYPOTHESIS, it lays the grass down; not drawn, and the grass does not bend yet.

## E12. The lights an effect brings

`viewer/effect_lights.gd`: an event that adds or spawns a LightDefinition (group 23), or has the light in itself (`ptLightInstanceData`). Its curves of strength, colour, radius, cone and fall go over `nSystemDuration` seconds; `tFlickerAmount` and `flDanceRadius` as a placed light's (docs/09 W7f); `flOutroDuration` is how long it takes to go out. HYPOTHESIS: one whose strength ends at nothing is a flash (2,498 of 3,889 definitions, blows and bursts) and is over by itself, the others shine as long as what brought them; `dwFlags` does not tell the two apart. `dwMaxInstances` (436): no more of it at once; `nPriority` (20): which one goes when there are too many.

OURS: 12 at once (`lights.effects_most`). Cost: 25 microseconds a light a frame. No shadows, and so no projected pictures. Check: `check_effect_lights.gd`.
