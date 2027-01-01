# 08. Animations

Stage S6 (first part: skeletal animation). An animation is a SNO of group 6 (`AnimationDefinition`, 46,544 entries). Checked on build 3.3.1.74542.

Modules:

- `core/src/game/animation.*` reads, decodes, samples and binds animations;
- `core/src/game/model_export.*` exports them to glTF.

They follow arpg-engine's `d3/anim`. Cloth and attachments, the rest of S6, are not done yet.

## N1. Record

`AnimationDefinition`:

- `snoAppearance`: the model the animation is made for;
- `ePlaybackMode`: 2 loops (the goatman's idle and run); 0 plays once (not checked here);
- `ptPermutations`: variants of the clip, each an `AnimPermutation` with:
  - `flFrameRate` (30 in the goatman's) and `nKeyframeCount`;
  - `dwFlags`, where 0x40 means rotations slerp;
  - `dwWeight`;
  - `wvAvgVel`: clips play in place, and this is the velocity the actor moves at;
  - contact, interrupt and IK frames;
  - an effect group;
  - `ptPayloadData`.

`ptPayloadData` is an external array (07 A1) of one `AnimPayloadData`, in the payload. It holds:

- `ptBoneNames`: one `szName` per bone, the bone's hash;
- `ptRotationCurves`, `ptTranslationCurves` and `ptScaleCurves`: per bone, beside the names, a `ptKeysComp` byte blob;
- per-keyframe arrays for root motion: `pwvNonlinearOffset`, `pflFacingYaw`, `pflRootScale`. The reader decodes them into `Permutation::root_offset`, `facing_yaw` and `root_scale` (and `Clip` carries them); the viewer does not apply them yet.

The record reader with `RecordReader::external` (07 R3a) reads it all from the payload. The blobs come out inline.

## N2. Curve blobs

A frame index is `w` bytes wide: 1 below 256 keyframes, 2 below 65,536, else 4.

- **Rotation:** `[count: w][frames: w × count]`. The keys start at `(w·(count+1)+1) & ~1`. Each key is 4 × int16 / 32767 (x, y, z, w), normalised.
- **Scale:** `[count: w][elem: u8]`; frames from 2w; values from 2w + w·count, aligned up to `elem`. Each value is 3 × `elem`-wide numbers:
  - 1: u8/127 − 1;
  - 2: u16/32767 − 1;
  - 4: f32.
- **Translation:** as scale. With count > 1, a base f32 × 3 sits at `(w+4) & ~3`, and the frames follow it. Each key adds the base.

An empty blob means no curve for that bone and channel.

## N3. Sampling (ours)

At a fractional frame, take the keys around it and blend:

- linear for translation and scale (scale clamped to 0.01–100);
- nlerp for rotation, or slerp with flag 0x40.

Before the first key the first value holds, after the last the last.

A bone without a rotation curve samples the identity. Measured: in 98% of such bones the bind rotation is the identity too (X1), so this agrees with the bind pose.

## N4. Binding to the skeleton

`ptBoneNames[i].szName` equals the skeleton's `Bone::hash` (07 A5).

Sampled values are bone-local, in the same space as the bind pose's `transformParentRel`. Measured at frame 0 (X1):

- translations sit within 10% of the bind's in 91% of bones;
- rotations are within 30° in 82%, and differ where the clip's pose differs from the bind pose.

Bones the clip does not name keep their bind pose. The goatman's skeleton has 101 bones; its clips drive 83.

## N5. Which animations a model has

Each record names its appearance, so an index of group 6 by `snoAppearance` lists a model's animations. Built over the whole group without payloads, it takes **2.5 s**:

- 7,864 appearances have animations, 46,453 in all;
- the most is 2,071 for one appearance (471726);
- the goatman (111885) has 107.

## N6. Exports

- **Clip.** `make_clip()` samples one permutation at every keyframe into tracks by skeleton bone: rotation, translation, and scale when the permutation has scale curves.
- **GLB.** `export_glb(..., clips)` writes clips as glTF animations on the bone nodes (LINEAR). In swprobe, `SW_ANIMS=<id>,<id>` adds them to `model`.
- **Godot.** `SwStorage.model_animations(id)` lists a model's animations (N5). `SwStorage.animation_clip(anim, appearance, permutation)` returns the tracks with Godot's bone names. The viewer builds an `Animation` from them.

## X1. Measurement

`swprobe <game> anims <defs> 800` (an even sample of group 6, 37 s):

- 800 tried: 799 read, 1 encrypted (not yet released), 0 format errors;
- 1,009 permutations (index width 1: 942, 2: 67, 4: 0);
- 216,850 curves, 6,391,458 keys;
- bones 109,809, of which 108,475 (98.8%) bind to the appearance's skeleton;
- frame 0 against the bind pose:
  - rotation curves 99,536, 81,789 within 30° (mean 15.0°);
  - translation curves 108,475, 98,482 within 10%;
  - 8,939 bones have no rotation curve, and 8,755 of them have an identity bind rotation.

The larger sample in X3 agrees.

`swprobe <game> anim <id> <defs>` prints one animation's permutations and this comparison.

## X2. Viewer

The model viewer (07 X7) lists a skinned model's animations under "Animations". It offers play and pause, a time slider, and a variant (permutation) choice. "Show bones" follows the animated pose.

From the command line, `--anim=<id> [--time=<s>]` with `--shot` saves a frame. Viewed on the goatman (`Goatman_melee`):

- **run, at 0.3 s:** hunched forward, legs mid-stride;
- **basic attack, at 0.2 s and 0.5 s:** the wind-up, then a lunge with the arms out.

The mesh follows without tearing.

## X3. Larger sample

`swprobe <game> anims <defs> 6000` (an even sample of group 6, 146 s):

- 6,000 tried: 5,995 read, 5 encrypted (not yet released), 0 format errors;
- 7,385 permutations (index width 1: 6,914, 2: 471, 4: 0);
- 1,591,412 curves, 39,131,978 keys;
- 161 permutations whose appearance is not readable here;
- bones 801,280, of which 790,829 (98.7%) bind to the skeleton;
- frame 0 against the bind pose:
  - rotation curves 723,098, 596,216 within 30° (mean 14.7°);
  - translation curves 790,829, 724,701 within 10%;
  - 67,731 bones have no rotation curve, and 66,643 (98.4%) of them have an identity bind rotation.

## X4. Godot check

`viewer/checks/check_native.gd` also checks that:

- `model_animations` lists the goatman's 107;
- every track of `animation_clip` names a bone of the imported skeleton.

On Godot 4.7.2: 15 checks, 0 failed.

## M8. From one clip to the next

`AnimPermutation.dwBlendTime` is a float, by its size seconds: in 360 permutations of 300 animations 0.133 stands 215 times
(4 frames of 30), 0 79 times, the rest between 0.05 and 0.3. We take it as the time the clip needs to come in over the one
that plays. `flBlendOutOverrideTime` is -1 on 217 of them and 0 on 72; over 0 (0.1 to 0.4) we take it as how long that clip
needs to go, before the next one's own time. HYPOTHESIS, by the names. `eBlendCurve` (1 on 44) is not read: Godot blends
linearly. `ClipAnim.blend`; the rule `anim.blend_by_files` puts back our fixed times (0.05 to 0.2 s).

## M8b. The animation tree

`ActorDefinition.snoAnimTree` names an AnimTreeDefinition (group 67: 90 records, 6,228 actors). `ptNode[]` mixes `ptLeaf[]`: a child's `dwChildIndex` with bit 31 set is a leaf, else a node; `dwRootNode` is the topmost. Nodes of `eNodeType` 2, 8, 0 and 7 choose or mix by `eBlendParam` (0 the speed ahead, 21 the turn in degrees, 5 whether it stands); 1 and 3 lay one thing over another, by `eAnimLayer`: 0 a power's clip, 2 standing, 10 death, HYPOTHESIS: 8 what it does when struck.

We have no such mixer: one clip plays at a time. `viewer/anim_tree.gd` takes from the tree how long a change lasts (rule `anim.blend_by_tree`). HYPOTHESIS: between two leaves the `tBlendIn` of the node where their ways part (standing to walking 0.2 s on most, 0.12 to 0.5 on others; before, the clip's own 0.133), and back from a power or a blow taken the `tBlendOut` of the node that holds the layer (0.1 to 0.4). A clip with a `flBlendOutOverrideTime` goes before it, and a power's clip comes in by its own time.

The gaits stand in the tree at 2, 4 and 7 m/s (monsters) or 0.9, 4.5 and 7 (people): the speeds the archetypes of their families give, by which we choose the clip already.

Not used: the clips of turning, the mixing of two gaits, sync groups, `eBoneWeightSet`, conditions, `eBlendCurve`, `flPlaySpeed` (other than 1 on 14 leaves of 2,172), `tAnimTreeOverride` of 1,111 actors. Not by the tree yet: the hero and the mounts. Check: `check_anim_tree.gd`.

## Not done yet

- Root motion in the viewer is applied (`viewer/models.gd`, M4): while a clip plays, the model
  rotates by `facing_yaw` and translates by `root_offset` (model +X forward, applied after the
  turn). The offset/yaw are interpolated per key. Not verified visually (headless screenshot has
  no renderer), so the axis convention is our reading.
- Permutation choice by weight, contact and interrupt frames, effect groups.
- Animation sets (which clip an actor plays for walk, attack and so on) and animation trees.
- Cloth and attachments (the rest of S6).
