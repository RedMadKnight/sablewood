# 14. Effects besides particles and sounds

What an effect group (`EffectGroupDefinition`, group 14) sets off besides particles, sounds and flashes. One entry for all of them: `viewer/more_effects.gd` (`of_event`, `read`, `begin`). `viewer/effect_curves.gd` reads the curves and ranges, `viewer/strips.gd` draws ribbons and tubes. Marks: HYPOTHESIS is not proved by the files, OURS is not in them at all.

## E1. Curves and ranges

- **A path** (`InterpolationPath`): `ptArrayNodes[]` with `tTime`, `tValueMin`, `tValueMax`; `tHeader.tLoopPointStart` and `tLoopPointEnd` bound the section a system that goes on stays in. Nodes later than 1 (1.099, 3.4e38) are left out. HYPOTHESIS: a node with a least and a most takes one place between them for the whole life of the effect.
- **A range** is [least, how much more], not [least, most]: `tSineOffsetAmplitudeRange` is [-0.1, 0.2], [-0.05, 0.1], [-0.2, 0.4]; `tSineWidthAmplitudeRange` [0.8, 0.2], [0.5, 0.5].

## E2. The strip's picture

1,332 materials of 1,590 trails were read; nearly all are of the shaders `vfx_ropeOrTrail_...`. The picture's u runs across the strip and v along it: `CleanBeam` and the `..._beamGradient` masks are bright in the middle of u and even along v, and 3,132 of the slots scroll along v, 750 along u. Slots: 11 colour, 12 mask, 94 dissolve mask, 97 and 98 noises, 105 distortion. `Per Meter UV - ...` 1 lays a picture by the metre, 0 once over the length. Values a material leaves out are its shader's (`shader_defaults`). HYPOTHESIS (`viewer/vfx_strip.gdshader`): how they combine, as for the flame planes (07 A9n); the second noise with `Noise Method` 2 (698 materials have it, 697 have slot 98); the second alpha dissolves the strip by slot 94. OURS: a solid strip is cut at `effects.strip_cut`.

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
