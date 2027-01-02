# 17. Fields of actors and markers

What the records of actors (`ActorDefinition`, group 1: 61,821) and marker sets (`MarkerSetDefinition`, group 24; every twelfth read: 5,786) say that the viewer did not read, counted on build 74542. First what is used since, then what is known and not used, then the rest with its numbers.

**F1. A body where it stands, and of its own shape.** `ActorDefinition.ptCollData[0]`: `eCollisionShape` 0 is no body at all (4,226 of the things of `eType` 2), 2 a box (`aabbCollision`), else a cylinder: `wcylCollision`, or `wcylBounds` with its own centre `wpBase`. 9,527 actors have that centre more than 1 cm from their marker. Of the things that stand still (`eType` 2) 1,645 of 3,948 boxes and 996 cylinders are beside it, 35 of the cylinders by more than their radius: the planks out of a ship's hold (2447361) lie 6 m from theirs, a box of 2 m to each side. Boxes are boxes now, where they stand, and a cylinder beside its marker is a square of the same area there (OURS: the walk's grid knows circles round a marker, and squares). It pushes walkers from where it is, not from the marker. `viewer/body_shape.gd`, `bodies.gd`, `ambient.gd`; rule `play.things_boxes`. The living keep the circle of `wcylBounds`; 813 have a `wcylCollision` larger than it and 271 a smaller one.

**F2. The size of an actor.** `tScaleRange` is [least, what chance adds] (the second number of many is the float leftover of a subtraction, 5.96e-08). 3,404 actors have another than [1, 0]: 1,830 `eType` 1, 506 items (a ring 1.5, a book of lore 0.5), 374 things, 293 models of effects (a fire ball 2.5), a sky box 20. The sphere of its bounds is that of the model as it is in all 1,482 pairs that share a model, so the scale comes on top, and so does the marker's `vecScale` (389 of 607 markers of such actors have 1, 14 the same number). Chance is by the marker, so that a place looks the same each time (OURS). `viewer/actor_size.gd`, and `W2c` of 09_world.md for what markers place. Not done: actors of cutscenes, the trophies of mounts.

**F3. Its kind.** `eVariantType` picks the materials: 07_appearances.md A7c.

**F4. What a blow shows on the one struck. Used: `viewer/hit_looks.gd`, 14_effects.md "What a blow shows".** `GlobalData.ptDefaultHitEffectData[0]` (1360) names effect groups by the kind of damage (physical, fire, lightning, cold, poison, shadow, holy): `arNormalHitEffectGroups` (`actor_getHit_phys` 145948, ...), `arDirectionalHitEffectGroups` (213193, ...), `arDOTEffectGroups` and `arDOTApplicationEffectGroups` (burning, bleeding), `snoMonsterRarityEffectGroup`, `snoShieldBlockEffectGroup`. An actor's own `ptEffectData[0]` (1,043 actors: the heroes, small spiders, followers, breakable barricades) stands in their place, and where it names nothing (a tent, a cage, the hero's skeletons) nothing is shown. Each group has an effect for every body, `ptEffects[].arTopology` against the actor's `eTopology`: of `actor_getHit_phys` 5 is a skeleton's, 7 and 8 a spider's, 10 a ghost's. `PowerPayloadDefinition.ePayloadDefaultHitEffectType` says, by its name, which of them a blow takes when it names none itself (HYPOTHESIS). `flHitFlashPower` (1, 2 or 3) and `flHitFlashMultiplier` (1; 0.5 on 22,418) are the flash of the body struck: the second is used, the first not understood.

**F5. Others with a meaning, NOT USED.** `tAnimTreeOverride`: 1,111 actors put other blends into their animation tree. `flExplosionFactor`: how far pieces fly (0.3 on 1,202, 5 and 6 on brutes). `flAttachmentScaleFactor`: the size of effects hung on a body (0.71 on 2,961 villagers and the like). `ptHitCollisionShapes`: the shapes a blow finds (4,327 actors; their `aPitch` of -1.57 lays a shape along the body, it does not turn the model). `aAbsoluteOrientation`: 307 actors, a headstone among them. `tMatTexProjected` of lights: a picture thrown by the lamp (30,618 of 72,178, mostly a soft round); Godot's projectors need the lamp to cast shadows. `eOverrideFadeSettings`, `arGroupData` and the local transforms of a marker are the editor's or how a prefab was put together.

**F6. Counted over all marker sets, NOT USED.**

- `dwMarkerActorFlags`: 73,691 markers in 8,644 sets. Bits: 4 on 49,308 markers, 16 on 14,570, 32 and 256 on 6,371 each, 2048 on 2,897, 1024 on 1,843, 4096 on 1,824, 2 on 403, 1 on 189, 128 on 97, 8192 on 18, 512 on 8. No clear meaning was found. HYPOTHESIS: 1024 is "a culling level of its own" (it stands with `eCullingLevelOverride` 2 or 3), 1 and 2 "a fade of its own" (with `eFadeMethod` 3 or 4).
- `eOverrideFadeSettings` of a prefab's marker: 3 on 62,311, 1 on 2,925, 2 on 1,609, in 6,076 sets. HYPOTHESIS: two bits, each letting one of the fade's fields be the marker's own.
- `bTriggersOnce`, `arThresholds` belong to `Type_9d7affe`, which is no marker's: it is one of the callbacks of a power's buff. None of the 10,308 powers holds one and no type has a field for it, so the client's files never use it.
- `snoSpawnCondition` is on five actors only and is not read.

**F6. Used since: `viewer/actor_fields.gd` and what it names.** Counts are of 62,623 actors, the value other than the common one.

| Field | How many | What it does here |
|---|---|---|
| `flHitFlashPower` | 25,032 | HYPOTHESIS: the power of the struck one's flash towards the edge (`state_looks.gd`; rule `fight.flash_power`) |
| `ptMsgTriggeredEvents` of message 25, `tImpactVelocityRange`, `eMaterial` | 10,156 | the sound of a falling body or piece as it strikes the ground, by its speed and kind (`ground_sounds.gd`). OURS: what counts as a stroke, how many and how often (`sound.ground*`). HYPOTHESIS: the event's `eMaterial` is the piece's |
| `ptItemData.snoFlippyMouseoverSound`, `snoFlippySoundOverride`, `flLootFlippyLandingHeight` | 6,637; 51; 7,455 | the sound as the cursor comes over a thing on the ground (OURS: within `loot.hover_within` pixels), as it flies out, and how high it lies (`ground_loot.gd`) |
| `ptServerData.fInvulnerable`, `fDisableDamage` | 2,425; 804 | no blow does anything to it |
| `ptServerData.fCannotDie` | 3,412 | its last life stays (training dummies) |
| `ptServerData.fCannotBeTargetedByAI` | 1,916 | nobody led by the computer picks it |
| `dwFlagsEx` bit 16, `unk_d2b5e35` | 984; 510 | falls apart or flies off as the hero comes that near: 945 of the 984 are named "..._Proximity" (`bodies.gd`, `ambient.gd`; rule `world.breaks_near`). HYPOTHESIS: metres |
| `ptBrainData.tAIDisperseData.arTiers` | 160 | the places of companions, mercenaries and summoned ones round a hero (`places_around.gd`; rule `followers.record_places`) |
| `ptProjData.fHugsGround`, `flGravityMultiplier`, `fIgnoreSceneCollision`, `bDeleteOnOwnerDeath` | | a missile along the ground, in an arc, through walls, gone with its owner (`missiles.gd`) |

OURS: the server lifts the flags of `ptServerData` as a quest goes on, which no record tells. So a monster with a rank who strikes back, and one a running quest waits for, can be struck and dies as before (`fight.flags_ranked`); `fight.record_flags` turns all four off.

**F7. Looked at whole and NOT used.** `arSortedEventIndices` (18,960): the order of the events, worked out from them. `ePickStyle` (3,295), the other bits of `dwFlagsEx`, `eSheathPreference` (1 on 316 guards and fighters, 2 on 2,385 townsfolk): nothing says what a value means. `flAttachmentScaleFactor` (3,622): whether it is for the weapon or for effects cannot be told without the game's picture. `arRTPCOverrides` (1,260): numbers for the sound engine's own curves. `aAbsoluteOrientation` (307): the fixed heading of things a power puts down. `eCullingLevel` (214): how soon a thing is left out of the picture. `tHairStateDefault` (2 on 626 helms, 1 on 41, 3 on 2): that hair is cut or hidden, but no record names the cut hair's mesh. `hPortraitImage` and the minimap's fields: on a few dozen each, for windows that are not made. `ptMountData.snoMountPowerOverride` (64): mounts' own skills. `flNoSpawnRadius` is 0 on all.

## The rest, by what differs

A row is a field named nowhere in the code, when at least 20 values are not the commonest one. "Values" counts each place the field stands in.

### Actors

| Field | Records | Values | Not the commonest | The commonest values |
|---|---|---|---|---|
| `ActorDefinition.dwNPCComponentNameHash` | 170 | 122,067 | 121,593 | `2870456002` 474; `2870455908` 430; `4013392505` 277 |
| `ActorDefinition.dwStyle` | 170 | 121,237 | 118,504 | `3` 2,733; `4` 2,701; `120` 2,582 |
| `ActorDefinition.dwDetailHash` | 170 | 105,404 | 104,299 | `121412186` 1,105; `140344397` 1,019; `4026341` 993 |
| `ActorDefinition.aabbAppearanceBoundingBox` (the picture's box; the appearance gives it itself) | 61,821 | 61,821 | 60,749 | `{"wp": [-7.4505806e-09, 0, 0], "wvExt"` 1,072; `{"wp": [0, 0, 0], "wvExt": [0.00499999` 1,070; `{"wp": [0.00155218691, 0.0017972365, 0` 706 |
| `ActorDefinition.wpCenter` ((of that sphere)) | 61,821 | 196,371 | 59,132 | `[0, 0, 0]` 137,239; `[-7.4505806e-09, 0, 0]` 11,765; `[0.00155218691, 0.0017972365, 0.259069` 706 |
| `ActorDefinition.wsBounds` (the sphere of the picture, unscaled (F2)) | 61,821 | 61,821 | 50,070 | `{"wpCenter": [-7.4505806e-09, 0, 0], "` 11,751; `{"wpCenter": [0, 0, 0], "wdRadius": 0.` 1,070; `{"wpCenter": [0.00155218691, 0.0017972` 706 |
| `ActorDefinition.dwSlotHash` | 170 | 119,966 | 26,710 | `110143` 93,256; `130201` 8,236; `121048` 6,650 |
| `ActorDefinition.flHitFlashPower` (the flash of one struck: for the fight) | 61,819 | 61,819 | 25,032 | `1` 36,787; `2` 24,868; `3` 77 |
| `ActorDefinition.flHitFlashMultiplier` (the flash of one struck: for the fight) | 61,809 | 61,809 | 24,938 | `1` 36,871; `0.5` 22,418; `0.649999976` 1,161 |
| `ActorDefinition.arSortedEventIndices` | 28,655 | 28,655 | 19,807 | `[0, 1, 2]` 8,848; `[0]` 6,433; `[0, 1]` 5,546 |
| `ActorDefinition.flFloatLiteral` | 1,092 | 18,890 | 14,722 | `-90` 4,168; `90` 4,168; `7` 2,319 |
| `ActorDefinition.tTriangle` | 1,086 | 13,065 | 12,665 | `{"wp0": [0, 90], "wp1": [2, 0], "wp2":` 400; `{"wp0": [0, 0], "wp1": [2, -90], "wp2"` 400; `{"wp0": [0, 90], "wp1": [0, 0], "wp2":` 400 |
| `ActorDefinition.wp0` | 1,086 | 13,065 | 10,941 | `[0, 0]` 2,124; `[0, 90]` 2,082; `[2, 90]` 1,072 |
| `ActorDefinition.dwDisintegrative` | 1,086 | 13,065 | 10,805 | `10` 2,260; `4` 2,098; `7` 2,004 |
| `ActorDefinition.nChildIndex1` | 1,086 | 12,891 | 10,709 | `2` 2,182; `1` 2,139; `5` 2,113 |
| `ActorDefinition.tBlendCase` | 1,111 | 14,258 | 10,434 | `{"eParam": 37, "nIntLiteral": 0, "flFl` 3,824; `{"eParam": 37, "nIntLiteral": 0, "flFl` 2,281; `{"eParam": 37, "nIntLiteral": 0, "flFl` 1,648 |
| `ActorDefinition.nChildIndex2` | 1,086 | 11,837 | 9,668 | `4` 2,169; `3` 2,124; `7` 2,055 |
| `ActorDefinition.tSecondaryBlendCase` | 1,111 | 14,258 | 8,594 | `{"eParam": 37, "nIntLiteral": 0, "flFl` 5,664; `{"eParam": 37, "nIntLiteral": 0, "flFl` 4,166; `{"eParam": 37, "nIntLiteral": 0, "flFl` 4,089 |
| `ActorDefinition.snoFlippyMouseoverSound` (the sound of pointing at an item on the ground) | 7,152 | 7,152 | 6,314 | `{"sno": 1093108, "name": "Play_UI_INV_` 838; `{"sno": 1093127, "name": "Play_UI_INV_` 706; `{"sno": 1093088, "name": "Play_UI_INV_` 698 |
| `ActorDefinition.vBoneLocalOffset` | 52,898 | 110,284 | 4,561 | `[0, 0, 0]` 105,723; `[0.699999988, 0, 0]` 2,056; `[-0.25, 0, 0]` 476 |
| `ActorDefinition.ptBrainData` | 7,723 | 7,723 | 3,698 | `[{"eDefaultBrain": 2, "eBehaviorType":` 4,025; `[{"eDefaultBrain": 2, "eBehaviorType":` 2,815; `[{"eDefaultBrain": 14, "eBehaviorType"` 817 |
| `ActorDefinition.szMonsterCategory` | 16,646 | 16,646 | 3,659 | `3321043346` 12,987; `126377840` 1,192; `4077680` 891 |
| `ActorDefinition.wpLocationPowerSrc` | 61,821 | 61,821 | 3,623 | `[0, 0, 1]` 58,198; `[0, 0, 4]` 2,560; `[0, 0, 0]` 1,032 |
| `ActorDefinition.flAttachmentScaleFactor` (the size of effects hung on it (0.71 on villagers)) | 61,810 | 61,810 | 3,611 | `1` 58,199; `0.709999979` 2,961; `0.699999988` 412 |
| `ActorDefinition.flExplosionFactor` (how far pieces fly (0.3 on 1,141 things, 5 and 6 on brutes)) | 61,796 | 61,796 | 3,253 | `1` 58,543; `0.300000012` 1,202; `0.400000006` 709 |
| `ActorDefinition.ptHitCollisionShapes` (the shapes a blow finds; ours is the body's circle) | 4,327 | 4,327 | 2,859 | `[{"unk_20b45d7": 4294967295, "eType": ` 1,468; `[{"unk_20b45d7": 4294967295, "eType": ` 459; `[{"unk_20b45d7": 4294967295, "eType": ` 436 |
| `ActorDefinition.eMaterial` | 4,673 | 4,673 | 2,836 | `2` 1,837; `4` 911; `1` 511 |
| `ActorDefinition.arUniqueSubObjectNameInfos` | 170 | 27,896 | 2,141 | `[{"eType": 5, "dwFlags": 0, "dwPersona` 25,755; `[{"eType": 5, "dwFlags": 1, "dwPersona` 1,199; `[{"eType": 6, "dwFlags": 0, "dwPersona` 446 |
| `ActorDefinition.ptAIData` | 34,633 | 34,633 | 1,989 | `[{"ptAIBroadcasts": [], "gbidAIPropTyp` 32,644; `[{"ptAIBroadcasts": [], "gbidAIPropTyp` 303; `[{"ptAIBroadcasts": [], "gbidAIPropTyp` 162 |
| `ActorDefinition.gbidAIPropType` | 1,989 | 1,989 | 1,686 | `"0x4ee753c6"` 303; `"0x85a97bc5"` 162; `"0x1f6ba600"` 108 |
| `ActorDefinition.tWeaponData` | 7,475 | 7,475 | 1,582 | `{"eWeaponHitsound": 0, "snoExplosionSn` 5,893; `{"eWeaponHitsound": 1, "snoExplosionSn` 391; `{"eWeaponHitsound": 2, "snoExplosionSn` 386 |
| `ActorDefinition.eAITargetStyleElite` | 2,272 | 2,272 | 1,569 | `8` 703; `9` 604; `11` 508 |
| `ActorDefinition.nSkinColor` | 1,281 | 1,969 | 1,518 | `3` 451; `4` 406; `2` 382 |
| `ActorDefinition.tHairStateDefault` | 7,475 | 7,475 | 1,491 | `{"eHairState": 0, "eBeardState": 0, "e` 5,984; `{"eHairState": 2, "eBeardState": 0, "e` 1,279; `{"eHairState": 1, "eBeardState": 0, "e` 133 |
| `ActorDefinition.snoScript` | 1,468 | 1,468 | 1,377 | `1668212` 91; `330648` 72; `1971581` 55 |
| `ActorDefinition.dwFlagsEx` | 2,349 | 2,349 | 1,369 | `16` 980; `512` 761; `1` 173 |
| `ActorDefinition.tColorSet` | 1,435 | 2,195 | 1,317 | `{"arEquipmentDyes": [null, null, null,` 878; `{"arEquipmentDyes": [{"sno": 2314278, ` 113; `{"arEquipmentDyes": [{"sno": 2314281, ` 113 |
| `ActorDefinition.arEquipmentDyes` | 1,435 | 2,195 | 1,317 | `[null, null, null, null]` 878; `[{"sno": 2314278, "name": "NPC_akar_C"` 112; `[{"sno": 2314281, "name": "NPC_akar_D"` 112 |
| `ActorDefinition.flBlendTime` | 1,111 | 2,986 | 1,271 | `0.200000003` 1,715; `0.0500000007` 616; `0.300000012` 360 |
| `ActorDefinition.snoPowerActivator` | 881 | 1,581 | 1,259 | `{"sno": 955290, "name": "AnimKey_Talk"` 322; `{"sno": 571991, "name": "AnimKey_TestS` 286; `{"sno": 515297, "name": "AnimKey_Talk_` 262 |
| `ActorDefinition.sPropPairingName` | 802 | 1,501 | 1,212 | `512419251` 289; `2350133117` 289; `719800912` 286 |
| `ActorDefinition.tAnimTreeOverride` (pieces put in place of the animation tree's own (1,111 actors)) | 61,821 | 61,821 | 1,111 | `{"ptNodeOverrides": []}` 60,710; `{"ptNodeOverrides": [{"tChildOverride"` 1,111 |
| `ActorDefinition.nHairColor` | 986 | 1,371 | 1,040 | `1` 331; `4` 298; `2` 288 |
| `ActorDefinition.eDefaultBrain` | 7,722 | 7,722 | 882 | `2` 6,840; `14` 882 |
| `ActorDefinition.flDefaultActivateRange` | 855 | 1,555 | 856 | `1.5` 699; `0.5` 272; `1` 177 |
| `ActorDefinition.flBossCameraMaxMoveRatePerSecond` | 7,707 | 7,707 | 839 | `5` 6,868; `20` 828; `50` 8 |
| `ActorDefinition.tMaxBlend` | 1,111 | 1,493 | 808 | `[7, 90]` 685; `[0, 0]` 401; `[5, 90]` 123 |
| `ActorDefinition.snoPowerSelf` | 372 | 1,033 | 724 | `{"sno": 955290, "name": "AnimKey_Talk"` 309; `{"sno": 515298, "name": "AnimKey_Talk_` 289; `{"sno": 573413, "name": "AnimKey_TestS` 286 |
| `ActorDefinition.tBlendOut` | 1,111 | 1,493 | 713 | `{"flBlendTime": 0.200000003, "eBlendCu` 780; `{"flBlendTime": 0.0500000007, "eBlendC` 308; `{"flBlendTime": 0.300000012, "eBlendCu` 201 |
| `ActorDefinition.szBoneName` | 1,090 | 1,423 | 689 | `3185014670` 734; `2686076545` 273; `3185014671` 241 |
| `ActorDefinition.dwDefaultShaderMapOverride` (used since for ghosts: 07 A9ai) | 1,616 | 1,616 | 678 | `5` 938; `6` 131; `17` 110 |
| `ActorDefinition.eBaseElement` | 905 | 905 | 645 | `1` 260; `2` 201; `5` 153 |
| `ActorDefinition.tBlendIn` | 1,111 | 1,493 | 634 | `{"flBlendTime": 0.200000003, "eBlendCu` 859; `{"flBlendTime": 0.0500000007, "eBlendC` 308; `{"flBlendTime": 0.300000012, "eBlendCu` 155 |
| `ActorDefinition.tProjectileActorCollisionShape` | 52,898 | 52,898 | 629 | `{"unk_20b45d7": 4294967295, "eType": 0` 52,269; `{"unk_20b45d7": 4294967295, "eType": 1` 106; `{"unk_20b45d7": 4294967295, "eType": 1` 66 |
| `ActorDefinition.arAIPropPowerPairings` | 930 | 930 | 625 | `[{"snoPowerActivator": {"sno": 955290,` 305; `[{"snoPowerActivator": {"sno": 1182910` 161; `[{"snoPowerActivator": {"sno": 1229651` 108 |
| `ActorDefinition.eBreaksOn` | 352 | 956 | 605 | `1` 351; `2` 320; `3` 174 |
| `ActorDefinition.arDirectionalHitEffectGroups` (see below) | 1,043 | 1,043 | 600 | `[{"sno": 213193, "name": "actor_getHit` 443; `[{"sno": 198903, "name": "actor_getHit` 260; `[{"sno": 1057133, "name": "Player_acto` 154 |
| `ActorDefinition.tChildOverride` | 1,111 | 1,493 | 583 | `{"dwType": 131857979, "dwID": 70, "eNo` 910; `{"dwType": 131857979, "dwID": 198, "eN` 179; `{"dwType": 131857979, "dwID": 0, "eNod` 116 |
| `ActorDefinition.arNormalHitEffectGroups` (see "A blow's effects" below) | 1,043 | 1,043 | 544 | `[{"sno": 145948, "name": "actor_getHit` 499; `[{"sno": 198903, "name": "actor_getHit` 245; `[{"sno": 1056449, "name": "player_acto` 154 |
| `ActorDefinition.unk_d2b5e35` | 61,821 | 61,821 | 510 | `1` 61,311; `0.5` 257; `0.699999988` 73 |
| `ActorDefinition.tMinBlend` | 1,111 | 1,493 | 496 | `[0, -90]` 997; `[0, 0]` 401; `[-6.1500001, -90]` 44 |
| `ActorDefinition.unk_1e3ad71` | 7,687 | 7,687 | 470 | `10` 7,217; `3` 184; `4` 159 |
| `ActorDefinition.eSecondaryBlendParam` | 1,111 | 1,493 | 445 | `21` 1,048; `37` 401; `1` 43 |
| `ActorDefinition.unk_2fc83ba` | 7,688 | 7,688 | 394 | `3` 7,294; `2` 230; `1` 146 |
| `ActorDefinition.ptMovingData` | 7,723 | 7,723 | 363 | `[{"fGenerateFootstepParticles": 0, "un` 7,360; `[{"fGenerateFootstepParticles": 1, "un` 174; `[{"fGenerateFootstepParticles": 1, "un` 157 |
| `ActorDefinition.nOverrideID` | 1,111 | 1,376 | 358 | `70` 1,018; `198` 182; `193` 65 |
| `ActorDefinition.unk_af0baa5` | 34,633 | 34,633 | 327 | `1` 34,306; `3` 160; `99` 87 |
| `ActorDefinition.eSheathPreference` | 2,701 | 2,701 | 316 | `2` 2,385; `1` 316 |
| `ActorDefinition.arMountOffsetsPerType` | 487 | 872 | 313 | `[{"tHardpointLink": {"tInfo": {"dwHash` 559; `[{"tHardpointLink": {"tInfo": {"dwHash` 224; `[{"tHardpointLink": {"tInfo": {"dwHash` 86 |
| `ActorDefinition.unk_6990c4a` | 395 | 395 | 294 | `7` 101; `2` 85; `8` 51 |
| `ActorDefinition.tHardpointOffsetsForMounts` | 7,475 | 7,475 | 263 | `[{"unk_b71ce07": 1, "arMountOffsetsPer` 7,212; `[{"unk_b71ce07": 1, "arMountOffsetsPer` 261; `[{"unk_b71ce07": 0, "arMountOffsetsPer` 2 |
| `ActorDefinition.dwPersona` | 16 | 342 | 228 | `1` 114; `2` 114; `3` 114 |
| `ActorDefinition.arRTPCOverrides` | 1,260 | 1,260 | 227 | `[{"rtpcName": {"uID": 3056726860}, "fl` 1,033; `[{"rtpcName": {"uID": 919771504}, "flV` 110; `[{"rtpcName": {"uID": 3056726860}, "fl` 64 |
| `ActorDefinition.ePickStyle` | 3,295 | 3,295 | 224 | `1` 3,071; `2` 149; `3` 74 |
| `ActorDefinition.dwLookAtTargetingFlags` | 7,673 | 7,673 | 218 | `7` 7,455; `1` 133; `5` 81 |
| `ActorDefinition.unk_4673605` | 745 | 745 | 211 | `0.785000026` 534; `1` 110; `45` 38 |
| `ActorDefinition.unk_cdf7878` | 745 | 745 | 210 | `0.785000026` 535; `45` 148; `1.31772363` 25 |
| `ActorDefinition.eItemUseType` | 408 | 408 | 204 | `64` 204; `77` 121; `61` 57 |
| `ActorDefinition.ptNodeOverrides` | 1,111 | 1,111 | 203 | `[{"tChildOverride": {"dwType": 1318579` 908; `[{"tChildOverride": {"dwType": 1318579` 111; `[{"tChildOverride": {"dwType": 1318579` 35 |
| `ActorDefinition.tValidWindow` | 160 | 350 | 201 | `[3.83972001, 4.36331987]` 149; `[4.71238995, 3.14159012]` 42; `[2.09438992, 2.0943799]` 39 |
| `ActorDefinition.flDist` | 160 | 350 | 199 | `1.79999995` 151; `2.5` 69; `2` 31 |
| `ActorDefinition.sLayer` | 160 | 350 | 199 | `2985231530` 151; `4401048` 39; `1067066187` 23 |
| `ActorDefinition.unk_2392c67` | 153 | 329 | 180 | `0.623331428` 149; `0.698126614` 37; `0.448798597` 23 |
| `ActorDefinition.eNodeType` | 1,111 | 1,264 | 172 | `7` 1,092; `2` 118; `8` 47 |
| `ActorDefinition.nSlots` | 160 | 350 | 172 | `8` 178; `4` 55; `1` 45 |
| `ActorDefinition.flPositioningTolerance` | 160 | 348 | 171 | `0.5` 177; `1` 125; `1.5` 34 |
| `ActorDefinition.aAbsoluteOrientation` (the way a headstone or the like always faces) | 307 | 307 | 168 | `0.785398185` 139; `-1.04719758` 45; `0.52359879` 31 |
| `ActorDefinition.eHairState` | 1,433 | 1,455 | 166 | `2` 1,289; `1` 155; `3` 11 |
| `ActorDefinition.snoPartialRagdollPhysics` | 252 | 252 | 165 | `{"sno": 838393, "name": "Ragdoll_Parti` 87; `{"sno": 2415600, "name": "Ragdoll_Flai` 36; `{"sno": 668953, "name": "RagdollPartia` 30 |
| `ActorDefinition.tAIDisperseData` | 7,723 | 7,723 | 160 | `{"arTiers": []}` 7,563; `{"arTiers": [{"flDist": 1.79999995, "n` 101; `{"arTiers": [{"flDist": 2.5, "nSlots":` 23 |
| `ActorDefinition.rtpcName` | 1,260 | 1,287 | 154 | `{"uID": 3056726860}` 1,133; `{"uID": 919771504}` 129; `{"uID": 0}` 21 |
| `ActorDefinition.tProjectileSceneCollisionShape` | 52,898 | 52,898 | 143 | `{"unk_20b45d7": 4294967295, "eType": 0` 52,755; `{"unk_20b45d7": 4294967295, "eType": 0` 60; `{"unk_20b45d7": 4294967295, "eType": 1` 32 |
| `ActorDefinition.unk_dec81bb` | 7,706 | 7,706 | 141 | `2` 7,565; `2.0999999` 36; `1.60000002` 16 |
| `ActorDefinition.pt2DBlendTriangles` | 1,086 | 1,092 | 134 | `[{"nChildIndex1": 8, "nChildIndex2": 1` 958; `[{"nChildIndex1": 5, "nChildIndex2": 1` 62; `[{"nChildIndex1": 9, "nChildIndex2": 4` 43 |
| `ActorDefinition.eBlendParam` | 261 | 381 | 133 | `1` 248; `5` 117; `37` 7 |
| `ActorDefinition.tClassHairStateOverrides` | 7,475 | 7,475 | 122 | `[{"eHairState": 0, "eBeardState": 0, "` 7,353; `[{"eHairState": -1, "eBeardState": 0, ` 25; `[{"eHairState": -1, "eBeardState": -1,` 21 |
| `ActorDefinition.ptChildren` | 1,111 | 1,493 | 117 | `[{"tBlendCase": {"eParam": 37, "nIntLi` 1,376; `[{"tBlendCase": {"eParam": 37, "nIntLi` 117 |
| `ActorDefinition.snoSummonedEncounterOverridePower` | 368 | 376 | 113 | `{"sno": 448276, "name": "AI_MoveTo"}` 263; `{"sno": 1202837, "name": "AI_ApproachW` 86; `{"sno": 948770, "name": "AI_MoveTo_Act` 17 |
| `ActorDefinition.tCooldown` | 134 | 204 | 109 | `0.100000001` 95; `0.330000013` 22; `8` 22 |
| `ActorDefinition.flRotationAngle` | 273 | 273 | 102 | `0.0698131695` 171; `0.139626339` 74; `0.0872664601` 21 |
| `ActorDefinition.hPortraitImage` | 94 | 94 | 93 | `525199532` 1; `3434072007` 1; `364615525` 1 |
| `ActorDefinition.flLootFlippyLandingHeight` | 7,455 | 7,455 | 86 | `0.100000001` 7,369; `0.5` 53; `0.0500000007` 12 |
| `ActorDefinition.ePowerSyncType` | 377 | 404 | 86 | `1` 318; `2` 86 |
| `ActorDefinition.arUniqueSubObjectNameInfoPerAppearance` | 170 | 170 | 68 | `[{"snoAppearance": {"sno": 1687087, "n` 102; `[{"snoAppearance": {"sno": 1488870, "n` 44; `[{"snoAppearance": {"sno": 425533, "na` 8 |
| `ActorDefinition.hSocketedImage` | 89 | 89 | 67 | `166800306` 22; `1331216966` 8; `2231098112` 1 |
| `ActorDefinition.gbidDefaultAddOnType` | 88 | 88 | 65 | `"0x32ac157d"` 23; `"0xe382f4ea"` 17; `"0xdf7f2ae1"` 13 |
| `ActorDefinition.flBossCameraBiasFromPlayerMax` | 7,701 | 7,701 | 64 | `0.25` 7,637; `0.5` 38; `1` 8 |
| `ActorDefinition.snoMountPowerOverride` | 64 | 64 | 62 | `{"sno": 1880550, "name": "Mount_Carrot` 2; `{"sno": 2596783, "name": "Mount_Carrot` 2; `{"sno": 1515080, "name": "Mount_Spectr` 1 |
| `ActorDefinition.flBossCameraBiasFromPlayerMin` | 7,689 | 7,689 | 60 | `0.25` 7,629; `0.5` 38; `1` 6 |
| `ActorDefinition.ptMountData` | 173 | 173 | 59 | `[{"eMountRarity": 0, "eMountType": 0, ` 114; `[{"eMountRarity": 0, "eMountType": 1, ` 44; `[{"eMountRarity": 0, "eMountType": 2, ` 14 |
| `ActorDefinition.arTiers` | 160 | 160 | 59 | `[{"flDist": 1.79999995, "nSlots": 8, "` 101; `[{"flDist": 2.5, "nSlots": 4, "unk_13f` 23; `[{"flDist": 3.5, "nSlots": 8, "unk_13f` 21 |
| `ActorDefinition.hSocketedActiveImage` | 81 | 81 | 59 | `532325421` 22; `2283360187` 1; `2395044497` 1 |
| `ActorDefinition.tCondition` | 1,124 | 14,314 | 56 | `{"snoCondition": null, "ptInlineCondit` 14,258; `{"snoCondition": null, "ptInlineCondit` 56 |
| `ActorDefinition.unk_c220883` | 746 | 746 | 51 | `360` 695; `18.849556` 16; `3.49065852` 8 |
| `ActorDefinition.flAdditionalRotation` | 273 | 310 | 51 | `1` 259; `0.75` 23; `0.25` 23 |
| `ActorDefinition.flPartialRagdollResponsiveness` | 61,805 | 61,805 | 48 | `0.5` 61,757; `1` 36; `0.25` 4 |
| `ActorDefinition.aPitch` (the tilt of a hit shape, not of the model (-1.57: it lies along the body)) | 3,246 | 3,254 | 47 | `-1.57079637` 3,207; `1.57079637` 30; `2.09439516` 8 |
| `ActorDefinition.unk_6fb4c8e` | 60 | 97 | 46 | `10` 51; `3` 46 |
| `ActorDefinition.tScaleLimit` (how far something may scale it; nothing read says what) | 61,821 | 61,821 | 41 | `[0.850000024, 0.300000012]` 61,780; `[1, 0]` 8; `[0.5, 0]` 5 |
| `ActorDefinition.eJewelryState` | 196 | 241 | 40 | `2` 201; `1` 40 |
| `ActorDefinition.flBossCameraZoomOutroTime` | 7,705 | 7,705 | 38 | `3` 7,667; `2` 15; `0.75` 10 |
| `ActorDefinition.arRotationJoints` | 273 | 273 | 37 | `[{"szBoneName": 3185014671, "flBlendOu` 236; `[{"szBoneName": 2686665001, "flBlendOu` 21; `[{"szBoneName": 3185014670, "flBlendOu` 14 |
| `ActorDefinition.arChildRotationJoints` | 273 | 273 | 37 | `[{"szBoneName": 2686076545, "flAdditio` 236; `[{"szBoneName": 2693194480, "flAdditio` 23; `[{"szBoneName": 2686076545, "flAdditio` 9 |
| `ActorDefinition.dwPrefabShaderMapOverride` | 43 | 43 | 35 | `44` 8; `17` 7; `6` 5 |
| `ActorDefinition.flStepUpHeight` | 52,869 | 52,869 | 34 | `0.5` 52,835; `2` 25; `0.200000003` 5 |
| `ActorDefinition.eCullingLevel` | 214 | 214 | 33 | `2` 181; `3` 27; `1` 6 |
| `ActorDefinition.flMinimapDiscoveryRadius` | 52 | 52 | 30 | `2048` 22; `1024` 9; `60` 6 |
| `ActorDefinition.flBossCameraBiasDistanceMax` | 7,707 | 7,707 | 29 | `15` 7,678; `20` 13; `17` 7 |
| `ActorDefinition.snoSwitchLootItemBeams` | 41 | 41 | 28 | `{"sno": 1751511, "name": "Seasonal_Fli` 13; `{"sno": 2487736, "name": "Generic_Empt` 9; `{"sno": 1491431, "name": "s01_master_i` 5 |
| `ActorDefinition.flBossCameraBiasDistanceMin` | 7,707 | 7,707 | 27 | `5` 7,680; `10` 13; `8` 7 |
| `ActorDefinition.aYaw` | 236 | 393 | 26 | `1.57079637` 367; `-1.57079637` 22; `-0.34906584` 1 |
| `ActorDefinition.snoFlippySoundOverride` | 51 | 51 | 25 | `{"sno": 1374583, "name": "Play_OBJ_Mot` 26; `{"sno": 1367075, "name": "Play_OBJ_Mot` 4; `{"sno": 1011647, "name": "Play_UI_INV_` 3 |
| `ActorDefinition.unk_1627b04` | 7,707 | 7,707 | 24 | `5` 7,683; `17` 7; `12` 4 |
| `ActorDefinition.tHairClippingSphere` | 7,475 | 134,550 | 22 | `{"wpCenter": [0, 0, 0], "wdRadius": 0.` 134,528; `{"wpCenter": [0.100000001, 0, 0.079999` 3; `{"wpCenter": [0.224999994, 0, -0.02500` 2 |
| `ActorDefinition.tHairClippingCylinder` | 7,475 | 134,550 | 22 | `{"wpBase": [0, 0, 0], "wdHeight": 0.20` 134,528; `{"wpBase": [0.119999997, 0, -0.1500000` 2; `{"wpBase": [0.0799999982, 0, -0.5], "w` 2 |
| `ActorDefinition.tHairCylinderRotation` | 7,475 | 134,550 | 20 | `{"x": 0, "y": 0, "z": 0, "w": 1}` 134,530; `{"x": 0.690345526, "y": 0.153045923, "` 4; `{"x": 0, "y": 0.108866878, "z": 0, "w"` 2 |
| `CarryableGizmoData.snoCarryablePower` | 41 | 41 | 23 | `{"sno": 545980, "name": "Carryable_Gen` 18; `{"sno": 1669492, "name": "Carryable_Ga` 3; `{"sno": 1652567, "name": "X1_Raid_Soul` 2 |
| `CarryableReceptacleGizmoData.arCarryables` | 25 | 25 | 24 | `[{"sno": 466092, "name": "Carryable_An` 1; `[{"sno": 480771, "name": "Carryable_Cr` 1; `[{"sno": 527978, "name": "Carryable_De` 1 |
| `DestroyableObjectGizmoData.unk_920c13e` | 14,616 | 14,616 | 315 | `2` 14,301; `5` 315 |
| `DestroyableObjectGizmoData.unk_697e40a` | 14,616 | 14,616 | 315 | `8` 14,301; `20` 315 |
| `DoorGizmoData.unk_6561d12` | 243 | 243 | 60 | `1` 183; `0.5` 11; `0.300000012` 10 |
| `DoorGizmoData.unk_920c13e` | 383 | 383 | 24 | `2` 359; `5` 24 |
| `DoorGizmoData.unk_697e40a` | 383 | 383 | 24 | `8` 359; `20` 24 |
| `QuestChestGizmoData.hGizmoChannelingLabel` | 36 | 36 | 23 | `3074202790` 13; `1051763553` 9; `475190967` 6 |
| `QuestSwitchGizmoData.hGizmoChannelingLabel` | 116 | 116 | 82 | `3372890251` 34; `266396425` 8; `1051763553` 6 |
| `ShrineGizmoData.unk_920c13e` | 259 | 259 | 141 | `2` 118; `3` 104; `4` 29 |
| `ShrineGizmoData.unk_697e40a` | 259 | 259 | 23 | `8` 236; `10` 15; `20` 8 |
| `SignGizmoData.eSignMaterial` | 1,026 | 1,026 | 774 | `11` 252; `13` 173; `15` 129 |
| `SignGizmoData.eSignType` | 1,394 | 1,394 | 138 | `2` 1,256; `3` 111; `4` 13 |
| `SignGizmoData.unk_920c13e` | 1,402 | 1,402 | 92 | `2` 1,310; `5` 92 |
| `SignGizmoData.unk_697e40a` | 1,402 | 1,402 | 92 | `8` 1,310; `20` 92 |
| `SignGizmoData.unk_361e33e` | 1,402 | 1,402 | 30 | `26` 1,372; `7` 30 |
| `SignGizmoData.hImageNotice` | 1,402 | 1,402 | 21 | `{"hImageHandle": 0}` 1,381; `{"hImageHandle": 1854827352}` 1; `{"hImageHandle": 1378925008}` 1 |
| `SpawnerGizmoData.eFacingType` | 573 | 573 | 160 | `1` 413; `3` 132; `2` 28 |
| `SpawnerGizmoData.unk_920c13e` | 2,573 | 2,573 | 147 | `2` 2,426; `5` 147 |
| `SpawnerGizmoData.unk_697e40a` | 2,573 | 2,573 | 147 | `8` 2,426; `20` 147 |
| `SpawnerGizmoData.arPrefabScopedActorGroups` | 130 | 130 | 110 | `["0xc34d7923"]` 20; `["0xc61b586a"]` 15; `["0x16f7742b"]` 14 |
| `SpawnerGizmoData.hFlavorTextOverride` | 146 | 146 | 83 | `819465300` 63; `3276634403` 20; `3894911426` 12 |
| `SpawnerGizmoData.unk_3d07f2f` | 2,573 | 2,573 | 67 | `[0, 0]` 2,506; `[3, 2]` 62; `[2, 2]` 3 |
| `SwitchGizmoData.hGizmoChannelingLabel` | 254 | 254 | 225 | `3372890251` 29; `773940739` 20; `3192187793` 17 |
| `SwitchGizmoData.tSwitchBehaviorData` | 851 | 851 | 37 | `{"eSwitchBehavior": -1}` 814; `{"eSwitchBehavior": 0}` 31; `{"eSwitchBehavior": 1}` 5 |
| `SwitchGizmoData.unk_920c13e` | 851 | 851 | 25 | `2` 826; `5` 25 |
| `SwitchGizmoData.unk_697e40a` | 851 | 851 | 25 | `8` 826; `20` 25 |
| `SwitchGizmoData.snoChannelingEffect` | 29 | 29 | 21 | `{"sno": 2495016, "name": "SoundGroup_S` 8; `{"sno": 2327644, "name": "QST_Switch_X` 4; `{"sno": 1926330, "name": "SoundGroup_Q` 3 |
| `TriggerEventActorPlayAnimation.eAnimBlendOutTimeMode` | 33 | 63 | 29 | `2` 34; `1` 29 |
| `TriggerEventAddEffectGroup.flPowerEffectSizeOverride` | 1,077 | 1,556 | 1,328 | `0.5` 228; `3` 202; `1` 187 |
| `TriggerEventAddEffectGroup.unk_e312e34` | 528 | 757 | 612 | `1` 145; `6` 131; `2` 127 |
| `TriggerEventAddEffectGroup.tEffectGroupHardpointLink` | 12,771 | 23,206 | 289 | `{"tInfo": {"dwHash": 0, "dwHashFlag": ` 22,917; `{"tInfo": {"dwHash": 720395180, "dwHas` 109; `{"tInfo": {"dwHash": 80066341, "dwHash` 72 |
| `TriggerEventAddEffectGroup.flPowerEffectIntensityOverride` | 167 | 249 | 174 | `1` 75; `0.800000012` 34; `5` 24 |
| `TriggerEventAddEffectGroup.flPowerEffectWidthOverride` | 107 | 126 | 73 | `1` 53; `1.5` 30; `100` 8 |
| `TriggerEventAddEffectGroup.flPowerEffectHeightOverride` | 87 | 110 | 62 | `1` 48; `3` 39; `5` 9 |
| `TriggerEventAddEffectGroup.flPowerEffectDurationOverride` | 55 | 57 | 49 | `2` 8; `3` 7; `0.100000001` 6 |
| `TriggerEventAddEffectGroup.flPowerEffectLengthOverride` | 92 | 96 | 44 | `1` 52; `1.5` 19; `500` 4 |
| `TriggerEventAddEffectGroup.ePerformanceBehavior` | 68 | 83 | 24 | `3` 59; `2` 14; `1` 10 |
| `TriggerEventAddObject.eVariantTypeOverride` | 281 | 348 | 277 | `2` 71; `10` 56; `1` 55 |
| `TriggerEventAddObject.unk_e7c25e0` | 1,423 | 1,758 | 171 | `1` 1,587; `2` 98; `4` 44 |
| `TriggerEventAddObject.eMaterial` | 290 | 356 | 157 | `4` 199; `3` 61; `1` 55 |
| `TriggerEventAddObject.ePerformanceBehavior` | 206 | 424 | 67 | `3` 357; `2` 42; `1` 25 |
| `TriggerEventAddObject.tEffectGroupHardpointLink` | 7,443 | 12,331 | 51 | `{"tInfo": {"dwHash": 0, "dwHashFlag": ` 12,280; `{"tInfo": {"dwHash": 3636304447, "dwHa` 22; `{"tInfo": {"dwHash": 80066341, "dwHash` 9 |
| `TriggerEventAddObject.tMatTexProjected` | 27 | 35 | 22 | `{"snoTex": null, "ptTexAnim": [{"__typ` 13; `{"snoTex": {"sno": 333971, "name": "co` 6; `{"snoTex": {"sno": 1818783, "name": "U` 5 |
| `TriggerEventAddObject.dwTriggerFlagsEx` | 4,226 | 7,284 | 20 | `4` 7,264; `5` 18; `1` 2 |
| `TriggerEventSpawnObject.eMaterial` | 7,329 | 9,086 | 6,358 | `2` 2,728; `1` 1,583; `6` 1,148 |
| `TriggerEventSpawnObject.tImpactWeightRange` | 15,080 | 26,527 | 32 | `[0, 0]` 26,495; `[0, 0.5]` 15; `[0.100000001, 9.89999962]` 8 |
| `TriggerGizmoData.snoTriggerEnteredPower` | 52 | 52 | 50 | `{"sno": 1098668, "name": "Sorc_Firewal` 2; `{"sno": 1326166, "name": "World_Secret` 2; `{"sno": 2365999, "name": "S10_Bartuc_B` 2 |
| `TriggerGizmoData.tTriggerData` | 181 | 181 | 42 | `{"tTriggerProxData": {"ptProxData": [{` 139; `{"tTriggerProxData": {"ptProxData": [{` 40; `{"tTriggerProxData": {"ptProxData": [{` 2 |
| `TriggerGizmoData.tTriggerProxData` | 181 | 181 | 42 | `{"ptProxData": [{"__type": "SphereProx` 139; `{"ptProxData": [{"__type": "BoxProximi` 40; `{"ptProxData": [{"__type": "CapsulePro` 2 |
| `UniqueOperatorChestGizmoData.hGizmoChannelingLabel` | 49 | 49 | 21 | `3183266007` 28; `1801520197` 13; `2243102845` 8 |

### Marker sets (one in twelve)

| Field | Records | Values | Not the commonest | The commonest values |
|---|---|---|---|---|
| `MarkerActorData.dwMarkerActorFlags` | 755 | 7,423 | 3,350 | `4` 4,073; `16` 603; `1024` 520 |
| `MarkerActorData.arPrefabScopedActorGroups` | 106 | 650 | 382 | `["0x7d8e32c7"]` 268; `["0xc61b586a"]` 82; `["0x16f7742b"]` 33 |
| `MarkerActorData.eCullingLevelOverride` | 7 | 1,198 | 376 | `2` 822; `3` 376 |
| `MarkerActorData.unk_3d07f2f` | 198 | 1,356 | 314 | `[0, 0]` 1,042; `[0, 3]` 212; `[3, 2]` 40 |
| `MarkerActorData.eFacingType` | 132 | 706 | 284 | `3` 422; `1` 275; `2` 9 |
| `MarkerActorData.tComponent` | 19 | 456 | 201 | `3954547228` 255; `3954547229` 78; `3954547231` 58 |
| `MarkerActorData.ptNPCActorData` | 95 | 642 | 183 | `[{"fRandom": 1, "tColorSet": {"arEquip` 459; `[{"fRandom": 0, "tColorSet": {"arEquip` 113; `[{"fRandom": 0, "tColorSet": {"arEquip` 35 |
| `MarkerActorData.unk_940ff8e` | 12 | 226 | 149 | `2` 77; `1` 70; `3` 66 |
| `MarkerActorData.ptComponents` | 95 | 642 | 115 | `[{"tComponent": 0}, {"tComponent": 0},` 527; `[{"tComponent": 3954547228}, {"tCompon` 52; `[{"tComponent": 3954547229}, {"tCompon` 20 |
| `MarkerActorData.arBakedBoneTransforms` | 4 | 94 | 91 | `[{"szName": 4221476, "transform": {"q"` 3; `[{"szName": 4221476, "transform": {"q"` 2; `[{"szName": 4221476, "transform": {"q"` 2 |
| `MarkerActorData.nSkinColor` | 36 | 156 | 89 | `3` 67; `2` 24; `1` 21 |
| `MarkerActorData.nHairColor` | 35 | 134 | 83 | `3` 51; `5` 25; `4` 24 |
| `MarkerActorData.tColorSet` | 95 | 642 | 71 | `{"arEquipmentDyes": [null, null, null,` 571; `{"arEquipmentDyes": [{"sno": 2364957, ` 19; `{"arEquipmentDyes": [{"sno": 2364959, ` 13 |
| `MarkerActorData.arEquipmentDyes` | 95 | 642 | 71 | `[null, null, null, null]` 571; `[{"sno": 2364957, "name": "NPC_amaz_C"` 9; `[null, {"sno": 1199947, "name": "NPC_h` 7 |
| `MarkerActorData.eTriggerBehavior` | 24 | 67 | 46 | `1` 21; `6` 20; `3` 12 |
| `MarkerActorData.hFlavorTextOverride` | 37 | 44 | 38 | `3366066967` 6; `1162702954` 5; `4277217694` 2 |
| `MarkerActorData.sLookName` | 27 | 80 | 35 | `132192933` 45; `132192934` 22; `67399014` 12 |
| `MarkerActorData.tProximityDetectorPulseIntervalRange` | 201 | 497 | 28 | `[0, 0]` 469; `[1, 0]` 12; `[0.5, 0]` 11 |
| `MarkerBakedAISplineData.unk_644027a` | 17 | 698 | 653 | `1` 45; `0.0261777006` 1; `0.0542178974` 1 |
| `MarkerBakedAISplineData.unk_2e8bbc0` | 18 | 744 | 70 | `[0, 0]` 674; `[7, 5]` 42; `[5, 2]` 7 |
| `MarkerBakedAISplineData.flTotalLength` | 17 | 45 | 44 | `349.453583` 1; `370.547211` 1; `32.405983` 1 |
| `MarkerBakedAISplineData.unk_83cc220` | 18 | 744 | 39 | `[0, 0]` 705; `[0, 1]` 33; `[0, 2]` 5 |
| `MarkerBakedAISplineData.unk_81a5ef8` | 4 | 69 | 28 | `80` 41; `5` 20; `0.200000003` 4 |
| `MarkerBakedSplineData.unk_644027a` | 15 | 1,520 | 1,473 | `1` 47; `0.5` 13; `0.50000006` 12 |
| `MarkerBakedSplineData.flTotalLength` | 15 | 47 | 40 | `0.0199999996` 7; `0.159999996` 3; `0.319999963` 3 |
| `MarkerEffectGroupData.dwMarkerEffectGroupFlags` | 22 | 159 | 89 | `3` 70; `4` 59; `8` 29 |
| `MarkerEffectGroupData.unk_4bf3f6b` | 11 | 71 | 53 | `5` 18; `4` 13; `3` 6 |
| `MarkerEffectGroupData.eLightGroup` | 7 | 69 | 35 | `4` 34; `2` 21; `3` 14 |
| `MarkerHeightFieldData.tNoFXIndicesInfo` | 448 | 10,206 | 8,746 | `{"nIndexOffset": 0, "nIndexCount": 0}` 1,460; `{"nIndexOffset": 12288, "nIndexCount":` 357; `{"nIndexOffset": 6144, "nIndexCount": ` 355 |
| `MarkerHeightFieldData.tTranslucentIndicesInfo` | 448 | 10,206 | 8,544 | `{"nIndexOffset": 0, "nIndexCount": 0}` 1,662; `{"nIndexOffset": 12288, "nIndexCount":` 367; `{"nIndexOffset": 6144, "nIndexCount": ` 363 |
| `MarkerHeightFieldData.arLODs` | 416 | 7,756 | 7,701 | `[{"nIndexOffset": 221184, "nIndexCount` 55; `[{"nIndexOffset": 224256, "nIndexCount` 42; `[{"nIndexOffset": 281088, "nIndexCount` 37 |
| `MarkerHeightFieldData.arBiomes` | 243 | 3,451 | 3,325 | `[{"sno": 364236, "name": "Scos_Foliage` 126; `[{"sno": 1599166, "name": "Naha_Linger` 116; `[{"sno": 368238, "name": "Scos_Grassla` 91 |
| `MarkerHeightFieldData.unk_131b0a2` | 448 | 10,206 | 2,269 | `[0, 0, 0, 0]` 7,937; `[0.00235760608, 0.0568191856, 0, 0]` 2; `[0.222208574, 0.466092914, 0.000364400` 2 |
| `MarkerHeightFieldData.tBakedFlowMapTextureInfo` | 448 | 10,206 | 2,171 | `{"nTextureIndex": -1, "nXOffset": 0, "` 8,035; `{"nTextureIndex": 1, "nXOffset": 0, "n` 105; `{"nTextureIndex": 1, "nXOffset": 136, ` 100 |
| `MarkerHeightFieldData.tBakedGroundFogMaskTextureInfo` | 448 | 10,206 | 924 | `{"nTextureIndex": -1, "nXOffset": 0, "` 9,282; `{"nTextureIndex": 2, "nXOffset": 0, "n` 63; `{"nTextureIndex": 2, "nXOffset": 40, "` 57 |
| `MarkerHeightFieldData.arFogMask` | 448 | 10,206 | 685 | `{"external_offset": 0, "external_size"` 9,521; `{"external_offset": 3784976, "external` 1; `{"external_offset": 3801248, "external` 1 |
| `MarkerHeightFieldData.tOceanIndicesInfo` | 448 | 10,206 | 399 | `{"nIndexOffset": -1, "nIndexCount": 61` 9,807; `{"nIndexOffset": 0, "nIndexCount": 307` 6; `{"nIndexOffset": 0, "nIndexCount": 0}` 5 |
| `MarkerHeightFieldData.arOceanMask` | 448 | 10,206 | 349 | `{"external_offset": 0, "external_size"` 9,857; `{"external_offset": 5857752, "external` 6; `{"external_offset": 470944, "external_` 6 |
| `MarkerHeightFieldData.unk_aae2d5e` | 448 | 10,206 | 291 | `{"nTextureIndex": -1, "nXOffset": 0, "` 9,915; `{"nTextureIndex": 3, "nXOffset": 0, "n` 9; `{"nTextureIndex": 3, "nXOffset": 40, "` 9 |
| `MarkerHeightFieldData.unk_784cc0a` | 15 | 151 | 142 | `0.200000018` 9; `0.0896078497` 8; `0.147454098` 6 |
| `MarkerHeightFieldData.snoOverrideMaterial` | 9 | 65 | 57 | `{"sno": 982136, "name": "Zak_Dark_Terr` 8; `{"sno": 985012, "name": "Zak_Dark_Terr` 8; `{"sno": 985642, "name": "Zak_Dark_Terr` 8 |
| `MarkerHeightFieldData.flAmplitudeRatio` | 127 | 143 | 22 | `0.00499999989` 121; `0.00100000005` 10; `0.100000001` 8 |
| `MarkerLightData.flShadowZBias` | 477 | 6,090 | 3,003 | `1` 3,087; `0.100000001` 2,974; `0.300000012` 26 |
| `MarkerLightData.tMatTexProjected` | 477 | 6,090 | 2,519 | `{"snoTex": null, "ptTexAnim": [{"__typ` 3,571; `{"snoTex": {"sno": 333971, "name": "co` 884; `{"snoTex": {"sno": 329521, "name": "co` 97 |
| `MarkerLightData.dwAffectsFlags` | 460 | 5,458 | 1,644 | `5` 3,814; `4` 1,271; `1` 364 |
| `MarkerLightData.unk_114300f` | 473 | 5,835 | 1,128 | `1` 4,707; `5` 281; `3` 147 |
| `MarkerLightData.tRemapRange` | 477 | 109,620 | 452 | `[0, 1]` 109,168; `[0, 0]` 446; `[0, 2]` 6 |
| `MarkerLightData.flShadowNearPlane` | 477 | 6,090 | 264 | `0.0500000007` 5,826; `1` 74; `0.300000012` 33 |
| `MarkerLightData.eLightGroup` | 28 | 293 | 199 | `2` 94; `3` 84; `1` 70 |
| `MarkerLightData.flShadowZSlopeScaleBias` | 477 | 6,090 | 83 | `1` 6,007; `0.200000003` 67; `0.5` 10 |
| `MarkerLightData.unk_6b1c15` | 477 | 6,090 | 38 | `1` 6,052; `0.5` 24; `2` 4 |
| `MarkerLightData.flShadowFadeStartRatio` | 477 | 6,090 | 31 | `1` 6,059; `0.699999988` 21; `0.400000006` 9 |
| `MarkerPrefabData.tLocalTransform` | 14 | 678 | 655 | `{"q": {"x": -2.98023259e-08, "y": 0.70` 23; `{"q": {"x": -0.50000006, "y": 0.5, "z"` 20; `{"q": {"x": 0, "y": 0, "z": 0, "w": 1}` 18 |
| `MarkerPrefabData.ptGroupData` | 14 | 678 | 598 | `[{"tLocalTransform": {"q": {"x": 0, "y` 80; `[{"tLocalTransform": {"q": {"x": -2.98` 23; `[{"tLocalTransform": {"q": {"x": -0.50` 20 |
| `MarkerPrefabData.vecLocalScale` | 14 | 678 | 515 | `[1, 1, 1]` 163; `[0.75, 0.75, 0.75]` 83; `[0.581058979, 1, 1]` 30 |
| `MarkerReflectionProbeData.unk_4f5b254` | 355 | 606 | 54 | `[0, 0, 0]` 552; `[0.100000001, 0.100000001, 0]` 5; `[0.5, 0.289999992, 0]` 4 |
| `MarkerSetDefinition.dwMarkerPathID` | 846 | 41,032 | 41,013 | `3587107511` 19; `1741195679` 18; `2522680706` 13 |
| `MarkerSetDefinition.tLocalTransform` | 235 | 8,263 | 8,070 | `{"q": {"x": 0, "y": 0, "z": 0, "w": 1}` 193; `{"q": {"x": 0, "y": 0, "z": 0.70710676` 40; `{"q": {"x": 0, "y": 0, "z": 1, "w": 2.` 15 |
| `MarkerSetDefinition.ptGroupData` | 235 | 8,263 | 6,786 | `[{"tLocalTransform": {"q": {"x": 0, "y` 1,477; `[{"tLocalTransform": {"q": {"x": 0, "y` 45; `[{"tLocalTransform": {"q": {"x": 0, "y` 15 |
| `MarkerSetDefinition.vecLocalScale` | 235 | 8,263 | 3,837 | `[1, 1, 1]` 4,426; `[0.939999998, 0.939999998, 0.939999998` 144; `[0.800000012, 0.800000012, 0.800000012` 66 |
| `MarkerSetDefinition.eOverrideFadeSettings` | 648 | 24,184 | 1,898 | `3` 22,286; `1` 1,230; `2` 668 |
| `MarkerSetDefinition.arPrefabDataInfo` | 846 | 846 | 804 | `[{"dwMarkerPathID": 4218009092, "tPref` 42; `[{"dwMarkerPathID": 4218009092, "tPref` 33; `[{"dwMarkerPathID": 4218009092, "tPref` 17 |
| `MarkerSetDefinition.unk_2bbd1d` | 5,786 | 5,786 | 451 | `{"nWidth": 0, "nHeight": 0, "nDepth": ` 5,335; `{"nWidth": 9, "nHeight": 9, "nDepth": ` 45; `{"nWidth": 9, "nHeight": 9, "nDepth": ` 40 |
| `MarkerSetDefinition.wpOrigin` | 5,786 | 5,786 | 451 | `[0, 0, 0]` 5,335; `[0, 0, -10]` 86; `[0, 0, -6]` 79 |
| `MarkerSetDefinition.unk_aa0958e` | 5,786 | 5,786 | 451 | `{"external_offset": 0, "external_size"` 5,335; `{"external_offset": 32, "external_size` 36; `{"external_offset": 32, "external_size` 34 |
| `MarkerSetDefinition.unk_aa09583` | 5,786 | 5,786 | 451 | `{"external_offset": 0, "external_size"` 5,335; `{"external_offset": 4568, "external_si` 23; `{"external_offset": 5216, "external_si` 21 |
| `MarkerSetDefinition.unk_aa0957e` | 5,786 | 5,786 | 451 | `{"external_offset": 0, "external_size"` 5,335; `{"external_offset": 9104, "external_si` 23; `{"external_offset": 10400, "external_s` 21 |
| `MarkerSetDefinition.unk_dd3cf4b` | 5,786 | 5,786 | 451 | `{"external_offset": 0, "external_size"` 5,335; `{"external_offset": 13640, "external_s` 23; `{"external_offset": 15584, "external_s` 21 |
| `MarkerSetDefinition.unk_dd3cf40` | 5,786 | 5,786 | 451 | `{"external_offset": 0, "external_size"` 5,335; `{"external_offset": 20768, "external_s` 21; `{"external_offset": 18176, "external_s` 20 |
| `MarkerSetDefinition.unk_dd3cf3b` | 5,786 | 5,786 | 451 | `{"external_offset": 0, "external_size"` 5,335; `{"external_offset": 25952, "external_s` 21; `{"external_offset": 22712, "external_s` 20 |
| `MarkerSetDefinition.nDepth` | 451 | 451 | 396 | `7` 55; `8` 48; `11` 29 |
| `MarkerSetDefinition.dwSlicePitch` | 451 | 451 | 261 | `648` 190; `5000` 133; `2312` 82 |
| `MarkerSetDefinition.dwPitch` | 451 | 451 | 257 | `72` 194; `200` 133; `136` 91 |
| `MarkerSpawnLocData.tLocalTransform` | 1 | 110 | 104 | `{"q": {"x": 0, "y": 0, "z": -0.9682130` 6; `{"q": {"x": 0, "y": 0, "z": -0.9682130` 6; `{"q": {"x": 0, "y": 0, "z": 0, "w": 1}` 5 |
| `MarkerSpawnLocData.ptGroupData` | 1 | 110 | 90 | `[{"tLocalTransform": {"q": {"x": 0, "y` 20; `[{"tLocalTransform": {"q": {"x": 0, "y` 18; `[{"tLocalTransform": {"q": {"x": 0, "y` 8 |
| `MarkerSpawnLocData.vecLocalScale` | 1 | 110 | 55 | `[0.300000012, 0.300000012, 0.300000012` 55; `[1, 1, 1]` 35; `[0.5, 0.5, 0.5]` 10 |
| `TriggerEventAddEffectGroup.tEffectGroupHardpointLink` | 116 | 2,556 | 42 | `{"tInfo": {"dwHash": 0, "dwHashFlag": ` 2,514; `{"tInfo": {"dwHash": 2377175503, "dwHa` 15; `{"tInfo": {"dwHash": 720395180, "dwHas` 14 |
