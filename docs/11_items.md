# 11. File survey, part 11: items, affixes, aspects, attributes

Measured on build 3.3.1.74542 with these `swsurvey` commands, reading from disk only:

- `dumpgroup` on groups 73, 98, 104, 128, 109, 116, 49 and 42 (Polish);
- `formulas 104`;
- `rec` on the balance tables.

Enum meanings are HYPOTHESIS unless stated.

## IT1. Groups

| Group | Type | Read | What |
|---|---|---:|---|
| 73 | `ItemDefinition` | 12,501 of 13,274 | every item: gear, gems, runes, charms, elixirs, quest items, lore books, caches, cosmetics. The 773 unread are exactly the encrypted SNOs (EN1) |
| 98 | `ItemTypeDefinition` | 162 | `Gloves`, `Sword`, `Ring`, `TemperManual`, …: body slots, item labels, class use, hardpoint offsets |
| 104 | `AffixDefinition` | 6,392 | every affix: tempered, talisman, legendary, unique, seasonal, inherent, rank bonuses, runewords |
| 128 | `AspectDefinition` | 608 | an aspect is an affix with an icon: `snoAffix` (607 of 608 set, all resolve), `hIconOverride` |
| 109 | `SetItemBonusDefinition` | 46 | `ptTiers`: talisman set bonuses |
| 116 | `ItemRequirementDefinition` | 32 | |
| 49 | `RecipeDefinition` | 2,414 | crafting, tempering, sanctifying, sigils, potions |
| 100, 145, 169 | crafter, crafter tab, vendor | 13, 32, 22 | |

## IT2. Items

An item (`ItemDefinition`, 95 fields) has:

- `snoActor`, the model on the ground and when worn (12,500 items);
- `snoItemType` (154 types in use: `Helm` 870, `Gloves` 867, `ChestArmor` 866, `Legs` 853, `Boots` 852, `TemperManual` 552, `Quest` 548, `Charm` 391, …);
- `eMagicType`, which takes 5 values. The counts are 10,194, 825, 1,201, 243 and 38. HYPOTHESIS: normal, magic, legendary, unique, mythic;
- `snoBaseItem` (754): the plain item a unique or legendary is built on;
- `arForcedAffixes` (3,695: 3,694 resolve, 1 does not) and `arInherentAffixes` (625, all resolve);
- `fUsableByClass` (8 flags), `nExplicitRequiredLevel`, `nMaxStackSize`, `nBaseCostCurrency`;
- salvage treasure classes per quality (group 52, server);
- dyes, component style, inventory images per class (`tInvImages`, image handles of `11_ui.md` UI4);
- socket, gem and rune fields (`snoRunePower`, `dwRunicPowerAmount`, `eRuneRarity`);
- mount, companion and collectible power;
- `snoRecipe`, `snoUseCondition`;
- `arItemEquipmentCollision`, e.g. a unique that collides with its talisman charm.

**Example.** `Gloves_Unique_Generic_002` is built on `Gloves_Normal_Generic_001`. Its forced affixes are its own `Gloves_Unique_Generic_002` and `S04_Luck`. Its texts are the string list `Item_Gloves_Unique_Generic_002` (`Name`, `Flavor`). The effect text is in `Affix_Gloves_Unique_Generic_002` (`Desc`).

## IT3. Affixes

An affix (`AffixDefinition`, 32 fields) has:

- `eMagicType`, `eAffixType` and `eCategory`;
- `nItemPowerMin` and `nItemPowerMax`, the item power range it may roll in;
- `nWeight`, `gbidAffixFamily`;
- `fAllowedForPlayerClass` and `arAllowedItemLabels`;
- `arMaxLegendaryRanks`;
- `snoPassivePower`, the power that carries the effect (1,421 affixes; IT4);
- `arPowerToModify`, skill tags to add or remove, enable conditions, `bIsTemperedAffix`.

By name prefix:

| Prefix | Affixes |
|---|---:|
| `Tempered` | 2,144 |
| `Talisman` | 1,075 |
| `legendary` | 577 |
| `UNIQUE` | 500 |
| seasonal `S04`/`S10`/`S12`/… | 400+ |
| `SkillRankBonus` | 126 |
| `Runeword` | 88 |
| `PassiveRankBonus` | 77 |
| `UBERUNIQUE` | 66 |
| `INHERENT` | 54 |

**Rolled values.** `ptItemAffixAttributes[]` gives each value as an attribute (`eAttribute`, `nParam`), a value formula (`szAttributeFormula`), and optionally a flat-per-level formula and `gbidFormula`. Over 19,642 formula fields:

- 642 are empty;
- 17,390 are plain numbers;
- 1,610 are expressions, with 14 functions:
  - `CurrentLegendaryRank` (664);
  - `FloatRandomRangeWithIntervalUniqueAffixPityBonus` (348), e.g. `(20, 60, 80)` on `2HMace_Unique_Barb_100`. HYPOTHESIS: step 20, from 60 to 80;
  - `ExpectedLevelForIPower` (247);
  - `SharedRandomFloat` (154);
  - `FloatRangeWithIntervalUniqueAffixPityBonus` (154);
  - `FloatRandomRangeWithInterval` (62);
  - `RandomInt` (36);
  - `Min`, `Max`, `Round`, `Pin`, `FLOOR`.

**Named formulas.** `gbidFormula` (3,271 values) points into the balance table `AttributeFormulas` (201912, 1,050 rows). All 3,271 resolve by the GBID rule (06 G2).

- A row has 1 to 7 ranges, each starting at an item power (`nItemPowerRangeStart`), with a value clamp and a formula.
- For example, `S04_AffixResistance_Single_Flat` is `5 + ROUND((110/530)*(IPower()-10)) + FloatRandomRangeWithInterval(10, 1, 10)` from item power 0, and another line from 590.

So an affix value is the formula of the range its item power falls in.

## IT4. Attributes

Attributes are numbers in affixes and buffs, and names in formulas and texts. Two kinds:

- **Code attributes**, ids 0 to 1,393 (affixes use up to 1,246; names in the table the game makes at its first start, IT8). Their names are not in the data files. Some can be paired from the data: a unique's affix sets an attribute with `nParam` −1, and its passive power reads `<name>#<affix name>`. Over the 1,421 affixes with a passive power:
  - id 1174 is read as `Affix_Value_1` 901 times, and as another name 141 times;
  - id 1175 is read as `Affix_Value_1` 139 times and `Affix_Value_2` 131 times; it sits mostly in the second slot.

  So 1174 = `Affix_Value_1` and 1175 = `Affix_Value_2`, which agrees with that table. The text reads `[Affix_Value_1|%|]` from the same affix.
- **Data attributes**, ids from 0x80000000. They are named by the balance table `DataAttributes` (1907204, 336 rows):
  - each row has `szName`, `nDataAttribKey` (0x80000000 to 0x8000014F), type (0: 269, 1: 67), parameter type, operator, replication, range and defaults;
  - 321 of 323 such affix attributes resolve, e.g. `Bucketed_Multiplicative_Crit_Damage`, `Global_LuckyHit_DoT`.

## IT5. Texts

Item, affix, power and paragon texts are string lists (`06_texts_balance_links.md` T1) named:

- `Item_<item>` (12,384): `Name`, `Flavor`;
- `Affix_<affix>` (3,362): `Desc`;
- `Power_<power>`, `ParagonNode_<node>`;
- `ItemType_<type>`.

Over 35,142 of these Polish strings, the markup is:

| Markup | Count | What |
|---|---:|---|
| `{c_number}…{/c}`, `{c_important}`, `{c_random}`, `{c_label}`, `{c_resource}`, `{c_mythic}`, `{c_legendary}`, `{c_gold}` | | colour spans |
| `{if:SF.IsMythic}…{else}…{/if}` | 1,710 | conditions |
| `{icon:…}` | 3,206 | icons |
| `{u}…{/u}`, `{b}…{/b}` | | underline, bold |
| `{payload…}`, `{buffduration…}`, `{dot…}`, `{Cooldown Time}`, `{Combat Effect Chance}`, `{Resource Cost}` | | power values |
| `[<expression>\|<format>\|]` | | a value with a format |
| `[ms]`, `[fs]`, `[ns]`, `[p]` | 18,557 | grammatical gender and number of the following word (masculine, feminine, neuter singular; plural). HYPOTHESIS from Polish |

In `[<expression>|<format>|]` the expression uses the same language as PW2, e.g.:

- `[Affix_Value_1|%|]`;
- `[{SF_0}*100|%+|]`;
- `[Affix."Static Value 0"|%|]`;
- `[Max(1,{fortified:FORTIFY_CASTER})|0|]`.

The format is one of `%`, `%+`, `x%`, `1%x`, `0` and others.

So showing a tooltip needs the same evaluator as the powers. Values come from the item's rolled affixes and the power's script formulas.

## IT6. Links

- item → item type, actor, base item, forced and inherent affixes, set bonus (109), recipe (49), runes and gems (powers, 29), mount, companion, treasure classes (52, server), string list `Item_<name>`;
- affix → passive power (29), class requirement, skill tags, `AttributeFormulas` rows, string list `Affix_<name>`, enable conditions (51);
- aspect → affix;
- power formulas → `Affix.<name>."Static Value n"`, `Affix_Value_1#<affix>`, `AffixIsEquipped(SNO.Affix.<name>)`;
- item type → body slots, item labels (matched by `arAllowedItemLabels` of affixes).

## IT7. Reader

- `swsurvey dumpgroup <group> <defs> [locale]` writes the records for scripts like those behind IT2–IT5.
- `swsurvey formulas 104 <defs>` counts the affix formulas.

## IT8. Code attributes set by affixes

The names and formulas of all code attributes are read from the installed game's program at the first start (`viewer/attribute_table.gd`, `core/src/game/survey.cpp`) and kept in `user://index/<version>/attributes_r1.md`. Types, parameter kinds and defaults are numbers in `viewer/attribute_numbers.json`. The game data files never hold an attribute id next to its name:

- `eAttribute` is a plain enum with no value names;
- affixes, paragon nodes, gem effects, collectible powers, item attributes, world tiers, monster tags and blessings hold ids only;
- the power buff type `PowerBuffAttributeModifier` is defined but used by no field.

From the data alone, only 1174 = `Affix_Value_1` and 1175 = `Affix_Value_2` pair, through the unique passives (IT4).

**Affixes use 243 code ids.** The table lists each id set by at least 5 affixes (116 ids). The columns:

- **name**: from that table;
- **parameter**: its parameter kind;
- **affix names, e.g.**: the two most common affix names, with prefixes and tiers cut.

| id | name | affixes | parameter | affix names, e.g. |
|---:|---|---:|---|---|
| 4 | `Strength` | 11 |  | `CoreStat_Strength`, `Transfiguration_CoreStat_Strength` |
| 5 | `Intelligence` | 11 |  | `CoreStat_Intelligence`, `Transfiguration_CoreStat_Intelligence` |
| 6 | `Willpower` | 11 |  | `CoreStat_Willpower`, `Transfiguration_CoreStat_Willpower` |
| 7 | `Dexterity` | 12 |  | `CoreStat_Dexterity`, `Transfiguration_CoreStat_Dexterity` |
| 8 | `Plus_All_Stats` | 1236 |  | `CoreStats_All`, `PassiveRankBonus_Sorc_Lightning_T2_N1_ShockingImpact` |
| 13 | `Strength_Percent_Bonus` | 8 |  | `CoreStat_StrengthPercent`, `Transfiguration_CoreStat_StrengthPercent` |
| 14 | `Intelligence_Percent_Bonus` | 8 |  | `CoreStat_IntelligencePercent`, `CoreStat_IntelligencePercent_HigherHigher` |
| 15 | `Willpower_Percent_Bonus` | 9 |  | `CoreStat_WillpowerPercent`, `CoreStat_WillpowerPercent_Greater_Unique` |
| 16 | `Dexterity_Percent_Bonus` | 6 |  | `CoreStat_DexterityPercent`, `Transfiguration_CoreStat_DexterityPercent` |
| 17 | `All_Stats_Percent_Bonus` | 8 |  | `UBERUNIQUE_CoreStats_AllPercent_Ahavarion`, `CoreStats_AllPercent` |
| 65 | `Bonus_Healing_Received_Percent` | 11 |  | `HealingPercent`, `HealingPercent_VeryBig` |
| 74 | `Resistance` | 103 | Element | `Resistance_Single_Poison`, `Resistance_Single_Lightning` |
| 76 | `Resistance_Bonus_Percent` | 5 | Element | `Runeword_Resistance_Fire_35pct`, `Runeword_Resistance_Poison_35pct` |
| 77 | `Resistance_All` | 17 |  | `Resistance_All`, `ElementalDamageReduction` |
| 78 | `Resistance_All_Bonus` | 19 |  | `Generic_Resistance_All`, `Resistance_All` |
| 79 | `Resistance_All_Bonus_Percent` | 15 |  | `Transfiguration_ResistancePercent`, `UBERUNIQUE_ResistanceMax_All_TyraelsMight` |
| 133 | `Flat_Hitpoints_Max_Bonus` | 9 |  | `Life`, `Life_Flat_Quadruple` |
| 134 | `Flat_Hitpoints_Max_Bonus_Unscaled_By_Player_Health` | 9 |  | `Generic_LifeMax`, `Life` |
| 142 | `Hitpoints_Max_Percent_Bonus` | 23 |  | `LifePercent`, `Transfiguration_LifePercent` |
| 161 | `Resource_Max_Bonus` | 15 | Resource | `Resource_MaxMana`, `Resource_MaxFury` |
| 162 | `Resource_All_Primary_Max_Bonus` | 20 |  | `Resource_Max_AllClasses`, `Runeword_Resource_Max` |
| 164 | `Resource_Max_Percent_Bonus` | 8 | Resource | `Talisman_SealAffix_Set_Barbarian_01_MaxFury`, `Talisman_SealAffix_Set_Druid_03_Maximum_Resource` |
| 166 | `Resource_Regen_Per_Second` | 28 | Resource | `Runeword_ResourceRegen_Flat`, `Resource_Per_Second_Fury` |
| 175 | `Resource_Cost_Reduction_Percent` | 12 | Resource | `Resource_Cost_Reduction_Necromancer`, `Resource_Cost_Reduction_Rogue` |
| 176 | `Resource_Cost_Reduction_Percent_All` | 9 |  | `Generic_Resource_Cost_Reduction`, `Resource_Cost_Reduction_AllClasses` |
| 179 | `Skill_Tag_Resource_Cost_Reduction_Percent` | 5 | Skill Tag | `Resource_CostReduction_Skill_Tag_War_Core`, `Talisman_SealAffix_Set_Barbarian_05_AncientSkillCostReduction` |
| 184 | `Resource_Gain_Bonus_Percent_Per_Power` | 27 | Skill | `Resource_Gain_Rogue_Skill_Puncture`, `Resource_Gain_Spiritborn_RockSplitter` |
| 187 | `Resource_Gain_And_Regen_Bonus_Percent_All_Primary` | 15 |  | `ResourceGain`, `Generic_ResourceGain` |
| 189 | `Primary_Resource_Gain_Bonus_Percent_Per_Weapon_Requirement` | 21 | Item Requirement | `Resource_WithWeapon_Barb_DualWielding`, `Resource_WithWeapon_Barb_2HSlashing` |
| 191 | `Primary_Resource_On_Cast_Per_Skill_Tag` | 25 | Skill Tag | `Resource_After_Tag_Generic_Ultimate`, `Resource_After_Tag_Necro_Macabre` |
| 208 | `Movement_Bonus_Run_Speed` | 38 |  | `Movement_Speed`, `MovementSpeed_Generic` |
| 221 | `Attack_Speed_Percent_Bonus` | 36 |  | `AttackSpeed`, `Generic_AttackSpeed` |
| 222 | `Attack_Speed_Percent_Bonus_For_Power` | 9 | Skill | `AttackSpeed_Druid_Skill_Wolves`, `AttackSpeed_Druid_Skill_Ravens` |
| 223 | `Attack_Speed_Percent_Bonus_Per_Skill_Tag` | 22 | Skill Tag | `AttackSpeed_Druid_Tag_Wolf`, `AttackSpeed_Necro_Tag_Blood` |
| 236 | `Power_Cooldown_Reduction_Percent` | 206 | Skill | `CDR_Skill_Barb_SteelGrasp`, `CDR_Skill_Barb_CalloftheAncients` |
| 237 | `Power_Cooldown_Reduction_Percent_All` | 14 |  | `CooldownReductionCDR`, `Generic_CDR` |
| 238 | `Skill_Tag_Cooldown_Reduction_Percent` | 85 | Skill Tag | `CDR_Tag_Generic_Ultimate`, `CDR_Tag_Rogue_Subterfuge` |
| 252 | `Damage_Percent_All_From_Skills` | 17 |  | `Damage_Generic_All`, `Damage_FullScaling` |
| 253 | `Multiplicative_Damage_Percent_All_From_Skills` | 9 |  | `Boost_Legendary_Damage`, `Boost_Legendary_Damage_Amulet` |
| 254 | `Damage_Type_Percent_Bonus` | 43 | Element | `Damage_Generic_Type_Physical`, `Damage_Generic_Type_Poison` |
| 255 | `Multiplicative_Damage_Type_Percent_Bonus` | 26 | Element | `Transfiguration_DamageTypePercent_Fire`, `Transfiguration_DamageTypePercent_Cold` |
| 256 | `NonPhysical_Damage_Percent_Bonus` | 5 |  | `Damage_Type_Bonus_NonPhysical`, `Damage_Type_Bonus_NonPhysical_Quadruple` |
| 258 | `Damage_Percent_Bonus_To_Targets_Affected_By_Skill_Tag` | 9 | Skill Tag | `Damage_Necro_To_Cursed`, `Damage_Rogue_To_Trapped` |
| 259 | `Damage_Percent_Bonus_Per_Skill_Tag` | 205 | Skill Tag | `Damage_Druid_Tag_Storm`, `Damage_Druid_Tag_Earth` |
| 260 | `Multiplicative_Damage_Percent_Bonus_Per_Skill_Tag` | 74 | Skill Tag | `1HSword_Unique_Warlock`, `Helm_Unique_Warlock` |
| 263 | `Damage_Percent_Bonus_Per_Weapon_Requirement` | 13 | Item Requirement | `Damage_BarbRogue_WithDualWield`, `Damage_Barb_With2HSlash` |
| 273 | `Proc_Flat_Element_Damage_On_Hit` | 41 | Element | `Generic_LuckyHit_FlatDamage_ElementalSurge_Fire`, `Generic_LuckyHit_FlatDamage_ElementalSurge_Cold` |
| 275 | `Crit_Percent_Bonus` | 26 |  | `CritChance`, `CritChanceJewelry` |
| 276 | `Crit_Percent_Bonus_Per_Skill_Tag` | 28 | Skill Tag | `CritChance_Necro_Tag_Bone`, `CritChance_Rogue_Tag_Cutthroat` |
| 280 | `Crit_Percent_Bonus_Vs_CC_Target` | 5 | CC Type | `CritChance_Against_CCd_Stun`, `CritChance_Against_CCd_Fear` |
| 288 | `Crit_Damage_Percent` | 17 |  | `CritDamage`, `CritDamage_Generic_All` |
| 290 | `Crit_Damage_Percent_Per_Skill_Tag` | 22 | Skill Tag | `CritDamage_Necro_Tag_Bone`, `CritDamage_Rogue_Tag_Cutthroat` |
| 314 | `Overpower_Crit_Damage_Bonus_Percent` | 10 |  | `OverpowerDamage`, `OverpowerDamage_Weapon_2HBludgeon` |
| 317 | `Blood_Orb_Pickup_Damage_Percent_Bonus` | 5 |  | `Damage_Necro_AfterBloodOrb`, `BloodOrb_Damage` |
| 318 | `Blood_Orb_Pickup_Damage_Bonus_Duration` | 5 |  | `Damage_Necro_AfterBloodOrb`, `BloodOrb_Damage` |
| 329 | `Trap_Arm_Time_Reduction_Seconds` | 6 |  | `ClassMechanic_Rogue_TrapArmTime`, `Trap_Arm_Time` |
| 331 | `Block_Chance` | 8 |  | `Defensive_Block_Chance_Paladin`, `Block` |
| 339 | `Dodge_Chance_Bonus` | 12 |  | `Generic_Dodge`, `Dodge` |
| 358 | `CC_Duration_Bonus_Percent` | 6 |  | `Duration_Generic_CC_All`, `CC_Duration` |
| 359 | `CC_Duration_Bonus_Percent_Per_Type` | 12 | CC Type | `Duration_Generic_CC_FreezeFrozen`, `Duration_Generic_CC_Stun` |
| 361 | `CC_Duration_Reduction` | 11 |  | `CC_Duration_Reduction_Generic_All`, `CC_Duration_Reduction` |
| 373 | `Thorns_Flat` | 18 |  | `Thorns`, `Thorns_UNIQUE` |
| 387 | `Proc_Resource_On_Hit_Percent_All_Primary` | 5 |  | `Lucky_Hit_Resource`, `Lucky_Hit_Resource_Percent` |
| 390 | `Resource_On_Kill` | 14 | Resource | `Resource_On_Kill_Spirit`, `Resource_On_Kill_Fury` |
| 392 | `Flat_Hitpoints_On_Hit` | 8 |  | `Generic_LuckyHit_HealLife`, `LifePerHit_GIGA` |
| 393 | `Flat_Hitpoints_On_Hit_Unscaled_By_Player_Health` | 8 |  | `LifePerHit`, `Transfiguration_LifePerHit` |
| 397 | `Flat_Hitpoints_On_Kill_Unscaled_By_Player_Health` | 8 |  | `LifeOnKill`, `Talisman_SealAffix_Set_Necromancer_03_LifeOnKill` |
| 417 | `Bonus_Max_Skill_Charges_For_Power` | 13 | Skill | `Charges_Skill_Spiritborn_RazorWings`, `Charges_Skill_Spiritborn_RushingClaw` |
| 473 | `Weapon_Damage_Min` | 21 |  | `Runeword_Weapon_Damage_Flat`, `Fast_Weapon_Damage_1HAxe` |
| 483 | `Armor_Percent` | 12 |  | `Transfiguration_ArmorPercent`, `Armor` |
| 486 | `Armor_Bonus` | 12 |  | `Armor`, `Generic_Armor` |
| 517 | `Item_Granted_Skill_Tree_Reward` | 134 | GBID | `Talisman_SetPower_Pala05`, `Quarterstaff_Unique_Spiritborn` |
| 582 | `NecroArmy_Pet_Type_Inherit_Thorns_Bonus_Pct` | 12 | Necro Unit | `Pet_Necro_InheritThorns_Warrior`, `Pet_Necro_InheritThorns_Mage` |
| 708 | `DOT_DPS_Bonus_Percent` | 12 |  | `Damage_Generic_to_DoT`, `Damage_DoT` |
| 710 | `DOT_DPS_Bonus_Percent_Per_Damage_Type` | 15 | Element | `Damage_Barb_DoT_Bleed`, `Damage_Necro_DoT_Shadow` |
| 737 | `Vulnerable_Health_Damage_Bonus` | 18 |  | `Damage_to_Vulnerable`, `Damage_Generic_to_Vulnerable` |
| 738 | `Multiplicative_Vulnerable_Health_Damage_Bonus` | 6 |  | `Talisman_Charm_Virtue_Wrath`, `Talisman_SealAffix_Set_Spiritborn_04_VulnerableDamage` |
| 748 | `Fortified_Health_Application_Bonus` | 10 |  | `Generic_FortifyGain`, `Defensive_FortifiedHealth_Generation_Paladin` |
| 762 | `Gem_Attributes_Multiplier` | 5 |  | `GemPower2Socket`, `GemPower1Socket` |
| 829 | `Set_Item_Count` | 85 | SNO | `HellfireTorch_Barb`, `HellfireTorch_Druid` |
| 833 | `Unique_Charm_Count_Bonus` | 43 |  | `HellfireTorch_Barb`, `HellfireTorch_Druid` |
| 920 | `On_Hit_CC_Proc_Chance` | 59 | CC Type | `Generic_LuckyHit_Stun`, `Generic_LuckyHit_Slow` |
| 923 | `On_Hit_Vulnerable_Proc_Chance` | 10 |  | `Damage_Generic_LuckHit_Vulnerable`, `Damage_Generic_LuckHit_Vulnerable_BarbRogue` |
| 924 | `On_Hit_Vulnerable_Proc_Duration_Seconds` | 10 |  | `Damage_Generic_LuckHit_Vulnerable`, `Damage_Generic_LuckHit_Vulnerable_BarbRogue` |
| 929 | `Movement_Bonus_On_Elite_Kill` | 8 |  | `MovementSpeed_Generic_AfterEliteKill`, `Elite_Kill_Movement_Speed` |
| 930 | `Movement_Bonus_On_Elite_Kill_Duration` | 8 |  | `MovementSpeed_Generic_AfterEliteKill`, `Elite_Kill_Movement_Speed` |
| 954 | `Damage_Percent_Bonus_Vs_Elites` | 5 |  | `Damage_to_Elite`, `Damage_to_Elite_SpecialScaling` |
| 958 | `Damage_Percent_Bonus_Vs_CC_Target` | 17 | CC Type | `Damage_Generic_to_Frozen`, `Damage_Spiritborn_Type_KnockDown` |
| 960 | `Damage_Percent_Bonus_Vs_CC_All` | 12 |  | `Damage_to_CCd`, `Damage_Generic_to_CCd` |
| 961 | `Multiplicative_Damage_Percent_Bonus_Vs_CC_All` | 6 |  | `Talisman_SealAffix_Set_Druid_04_Damage_To_CrowdControlled`, `Talisman_SealAffix_Set_Sorcerer_02_DamageToCrowdControlledEnemies` |
| 963 | `Damage_Percent_Bonus_Against_Dot_Type` | 17 | Element | `Damage_Generic_To_Poisoned`, `Damage_War_To_Eviscerated` |
| 968 | `Damage_Percent_Bonus_When_Weapon_Swapping` | 5 |  | `Damage_BarbRogue_WithWeaponSwap`, `Damage_WeaponSwap` |
| 969 | `Damage_Percent_Bonus_While_Affected_By_Power` | 22 | Skill | `Damage_Barb_WhileBerserking`, `Damage_Barb_WhileWrathoftheBerserker` |
| 970 | `Damage_Percent_Reduction_From_Dotted_Enemy` | 9 | Element | `DamageReduction_Burning`, `DamageReduction_Bleeding` |
| 975 | `Damage_Percent_Reduction_From_Targets_With_Skill_Tag` | 5 | Skill Tag | `DamageReduction_Trapped`, `DamageReduction_Cursed` |
| 985 | `Power_Damage_Percent_Bonus` | 137 | Skill | `Damage_Necro_Pet_SkeletonMage`, `Damage_Sorc_Skill_IceSpikes` |
| 995 | `Power_Duration_Bonus_Pct` | 13 | Skill | `Duration_Buff_Rogue_InnerSight`, `Duration_Buff_Barb_Berserking` |
| 998 | `Bonus_Percent_Per_Power` | 79 | Skill | `Special_Skill_Barb_SteelGrasp_Stun`, `Special_Skill_Barb_Upheaval_StunOnOverpower` |
| 1008 | `Percent_Bonus_Projectiles_Per_Power` | 7 | Skill | `Special_Skill_Barb_LungingStrike_Healing`, `Resource_After_Skill_Necro_BloodOrb` |
| 1041 | `AoE_Size_Bonus_Per_Power` | 6 | Skill | `legendary_druid`, `Size_Skill_Barb_Rupture` |
| 1044 | `Damage_Bonus_Percent_Per_Combo_Point` | 5 |  | `Special_Skill_Rogue_ComboPoint_BonusDamage`, `Talisman_Charm_Affix_UNIQUE_Special_Skill_Rogue_ComboPoint_BonusDamage` |
| 1060 | `Evade_Max_Charges` | 6 |  | `Evade_Charges`, `INHERENT_Evade_Charges` |
| 1061 | `Evade_Reduce_Cooldown_On_Attack` | 6 |  | `Evade_Attack_Reset`, `INHERENT_Evade_Attack_Reset` |
| 1063 | `Evade_Movement_Speed` | 6 |  | `Evade_MovementSpeed`, `INHERENT_Evade_MovementSpeed_VeryLonger` |
| 1064 | `Evade_Movement_Speed_Duration` | 6 |  | `Evade_MovementSpeed`, `INHERENT_Evade_MovementSpeed_VeryLonger` |
| 1106 | `Damage_Bonus_To_Near` | 8 |  | `Damage_Generic_vs_Close`, `Damage_to_Near` |
| 1108 | `Damage_Bonus_To_Far` | 6 |  | `Damage_Generic_vs_Distant`, `Damage_to_Far` |
| 1118 | `Damage_Bonus_To_Low_Health` | 10 |  | `Damage_Generic_to_LowLife`, `Damage_Spiritborn_Type_Injured` |
| 1126 | `Damage_Reduction` | 17 |  | `DamageReduction`, `Boost_Legendary_Defense` |
| 1158 | `Skill_Rank_Bonus` | 564 | Skill | `SkillRankBonus_Druid_Basic`, `SkillRankBonus_Druid_Core` |
| 1159 | `Skill_Rank_Skill_Tag_Bonus` | 210 | Skill Tag | `SkillRankBonus_Generic_Category_Basic`, `SkillRankBonus_Barb_Category_Brawling` |
| 1160 | `Skill_Rank_All_Bonus` | 11 |  | `Runeword_All_Skills`, `SkillRanksAll` |
| 1208 | `Combat_Effect_Chance_Bonus` | 25 |  | `Luck`, `LuckJewelry` |
| 1210 | `Combat_Effect_Chance_Bonus_Per_Skill` | 12 | Skill | `Luck_Sorc_Hydra`, `Luck_Sorc_IceBlades` |
| 1229 | `Barrier_Bonus_Percent` | 10 |  | `Generic_BarrierGain`, `Barrier_Strength_Percent` |
| 1238 | `Pet_Attack_Speed_Bonus_Percent` | 6 |  | `AttackSpeed_Necro_Pet`, `PetAttackSpeed_Necro` |

## IT9. What the craftsmen do to a thing

`viewer/crafting.gd` does the recipes (group 49) that change a thing or whose result is drawn. The check is `viewer/checks/check_crafting.tscn`.

**Things described.** An ingredient with `eIngredientType` 1 (905 in all) is any thing that fits `tItemDescription`: `arItemLabels` (HYPOTHESIS: all of them) and `tRequirements`. A span of quality or rune rarity, or a modifier, counts only when its `bDefine…` flag is set. Its words are a text of the list `RecipeIngredientDescriptions` (2358050) found by hash.

| `eRecipeType` | recipes | what is done |
|---:|---:|---|
| 0, 16 | 1,409 | a thing is made |
| 11 | 552 | tempering; no craftsman's tier lists them |
| 12 | 1 | the temperings are given back |
| 14 | 20 | masterworking, named by `GlobalData.tMasterworkData` and `arMasterworkRanks` |
| 18 | 78 | the cube changes a thing (`tItemModificationDescription`) |
| 20 | 3 | the cube turns `dwQuantity` of the same unique into a new one |
| 21 | 99 | a bundle (`arBundledRecipes`): the name of the recipes in it |

**Masterworking.** The refinement recipe raises the quality to `nRefinementCap` (25). `flBonusPerRefinement` (1% each) counts for the base stat and the affixes, as the text `Masterwork_QualityInfo` says. Then one line gets the capstone, and the reroll recipe moves it. The older twelve ranks are not offered.

**The cube.** HYPOTHESIS, from the recipes' names and texts:

- `eItemModificationAction`: 0 a line more, 1 a line for another, 2 a greater line, 6 values drawn again, 7 a line less, 8 transfigured, 9 made legendary, 10 given `eItemQualityModifier`;
- `eAffixSelectorType`: 0 any, 1 `eAffixCategory`, 2 family, 4 skill tag, 5 tag;
- `dwExcludedAffixTypes`: a bit per kind of line that is left out;
- `arTransfigureActions` are drawn by `dwWeight`, and `flChanceToMakeUnmodifiable` may close the thing for good.

**Drawn results.** The treasure classes are not in the client, so the draw is OURS. The records still say from what: a rune without a power stands for the runes of its `eRuneRarity`; an item with `snoRandomItemTreasureClass` for those of its type and `eMagicType`; three things of a label for another of that label; a set's charm for another of its `snoSetItemBonus`. For 49 of the cube's 1,136 makings nothing says what comes out (the super gems, tributes, `Collection_…Mats`, the necromancer's off-hand), and they are not offered.

**Enchanting.** `arEnchantCostScalarDeltas` (from 0 changes 2, from 5: 1, from 10: 0.5) raises the gold. HYPOTHESIS: each earlier change adds its delta to 1.

**OURS:** every tempering of the tier `vendors.temper_tier` is known; the cube raises a thing that has no room for a line (`vendors.cube_raises`); the cheapest things of the bag go besides the chosen one.

**The tabs.** `viewer/ui_craft_tabs.gd` draws the template each tab's record names (`hPanelTemplate`): `TemperItems_Template`, `MasterworkItems_Template`, `Template_Cube`. The rule `vendors.work_templates` turns back to the earlier list of rows.

- Tempering: a category is a row of the balance table `TemperedItemLabelGroups` (`temperingData.gbidItemLabelGroup`: `hIcon`; its name is `<szName>_Name` of the list 1841404). A click opens its recipes, each with the lines it may give and their ranges.
- The cube: `arCrafterTabs.bShowHeader` is 0, so the tab has no header and starts higher. The twelve slots show the thing, the other things taken and the materials. A recipe has its picture (`hHoradricCubeRecipeIcon`), and stands under the name of its outermost bundle. The tab's record has no text, so its name is `HoradricCubeTitle` of the list 2317129.
- HYPOTHESIS: which text of the lists `Crafting` and `HoradricCube` stands where and when (by the labels' names).
- OURS: the cube's recipe panel stands inside the window at its right edge (the game's anchor is outside it), the result stays `vendors.cube_summary_seconds`, a recipe that cannot be paid is fainter (`vendors.cube_short_alpha`), and the thing is chosen before the recipe.
- Not drawn: the particles of the cube's effects, the tutorial button's page.

**Where the cube stands.** Of all 69,437 marker sets one holds its actor (2330743): `Skov_Temis (Town_Temis_Base)` (2125791), at (2576.0, -472.7, 31.5) of the common world, 6.6 m from the town's stash. Its `snoPhasingVisibilityCondition` shows it once the quest `QST_Skov_Skartara_07` (2167400) is done (HYPOTHESIS: `eState` 3 is done). The layer `Town_Temis_HoradricCube` with the same condition is empty. One can walk up to it from the town's shops (`viewer/checks/check_cube_place.tscn`).

**The ranks of a tempering.** `temperingData.gbidRecipeFamily` is one number for the recipes that are the ranks of one tempering: 187 families of 552 recipes, 178 with three ranks, 9 without the lowest. Of each family one rank is offered, that of `vendors.temper_tier`, or the lowest there is.

**Tributes of the Undercity.** 23 recipes of type 9 (the Spirit Brazier, `eCrafterType` 8) name a tribute (`snoTributeItem`), the kind of dungeon (`gbidKeyedDungeonType`), its tiers (`tSigilTierRange`: 2 and one more, so 2 to 3) and when it may be offered (`snoActiveCondition`: Torment). What a tribute opens: `11_dungeons.md`.

**Not read:** `bShowLockedRecipe` (1 in seven reputation recipes of past seasons), `arDungeonTuningEffects` (the bargains offered beside a tribute, rows of DungeonTuningEffect 2043017: the affix, its picture, its price; each changes only the reward at the dungeon's end, which the server gives), and of group 116 `unk_901b272` (1 in four labels: two weapons at once, slashing, bludgeoning, any of the arsenal).

## IT10. What things do in a fight

`viewer/hero_effects.gd`, called by `combat.gd`. The numbers of the blow itself are in `stats.gd`.

**Lucky hits.** "If a Skill has a Lucky Hit Chance of 50%, and an effect a 20% chance", it happens 10% of the time (`LoadscreenTips` TIP030).

- The skill's chance is `PowerDefinition.tCombatEffectChance` in hundredths, or `arPayloads[].tCombatEffectOverride` where `bHasCombatEffectOverride` is set. 176 of the classes' 198 skills have one.
- `Combat_Effect_Chance_Bonus`, its kinds per element and per skill, and the one behind a barrier make more of it. HYPOTHESIS: they multiply the skill's chance, up to a whole.
- Each effect is drawn by itself. What it may be: a control (`On_Hit_CC_Proc_Chance`, `On_Crit_CC_Proc_Chance`), vulnerable, weakened, an execution of a plain foe of little life, life, resource, flat damage of an element, bleeding, more damage for a time.
- Chances of life and resource are `GlobalData.flProcHitpointsOnHitChance` and `flProcResourceOnHitChance` (0.15). The 2 seconds of a control and the 40% of flat damage stand only in the lines' texts (list 4080) and are read from there. A chill is `flChillProcAmount` (34).
- A blow of summoned ones counts, a mercenary's does not. HYPOTHESIS: damage over time is no lucky hit; flat damage is dealt as told.
- OURS: a lucky slow is the globals' medium one (`fight.lucky_slow`), for no record says which.
- Berserking by a lucky hit, and "a Random Crowd Control Effect" (2 seconds, from the line's text). Knocking back (`On_Hit_Knockback_Proc_Chance`) too, but no affix of the game carries that line; the distance is a mercenary's push (OURS).
- The lucky hits of powers ("Lucky Hit: ... up to a n% chance to ...") are read from their sentences: `11_powers.md` "What a sentence gives".

**Thorns.** `Thorns_Flat_Total`, more while Fortify is no less than his life, times what the core number gives skills. One whose direct blow meets the hero takes them; a dodged blow and one on an immune hero wake none. HYPOTHESIS: they are physical and never critical.

**Life.** `Bonus_Healing_Received_Percent` counts for all that heals the hero: potions, wells, powers, Fortify (HYPOTHESIS), life on hits and kills and each second. Potions have `Potion_Bonus_Heal_Percent` besides. What a point of Willpower adds is a formula of the attribute table whose number is in no file: OURS, 0 (`fight.core_healing_per_point`).

**Summoned ones.** The kind is `PowerDefinition.arPetSpawns[].gbidType`; the necromancer's army has its three in `PlayerClassDefinition.tNecroData.arNecroArmyUnitTypes[]` (0 warriors, 1 mages, 2 the golem, by their place). Counted: their damage, how often they strike, how fast they go, and what the hero gains while one of the army is out (damage; armour, HYPOTHESIS: a factor of the whole). Their life, armour, resistances and thorns count for those who can be hurt (`11_powers.md` "Whom a skill calls").

**Speed.** `Movement_Bonus_Run_Speed`, and for a time after an elite's or any kill and a potion. The attribute table caps it (`Movement_Scalar_Cap`), with no number in any record read: OURS, twice the plain speed (`hero.speed_most`).

Rules that put these off: `fight.lucky_hits`, `fight.thorns`, `fight.life_lines`, `hero.speed_of_things`. The check is `viewer/checks/check_hero_effects.tscn`. Not seen in a window.
