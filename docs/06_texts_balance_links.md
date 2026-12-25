# 06. Texts, GameBalance tables and the link graph

Stage S3. Everything here reads records through the generic record reader (04), which loads its type table from d4data's `definitions.json`. The rules below are new. Each was measured on the game, build 3.3.1.74542. None was taken from another project.

Modules:

- `core/src/game/text.*` for texts;
- `core/src/game/balance.*` for GameBalance tables;
- `core/src/game/links.*` for the link graph.

They follow arpg-engine's `d3/text` and `d3/balance`. The difference is that D4 rows stay generic (JSON trees), because the type table already names every field.

## T. Texts

**T1.** A string list is a SNO of group 42 whose record is a `StringListDefinition`. `arStrings` holds the entries, each with `szLabel`, `szText` (UTF-8) and `hLabel`. `hLabel` is the H1 hash (03) of the lower-cased label, the same as a GBID hash.

- Measured: 18,124 entries in 2,988 sampled lists, all matching.
- Texts may hold `{tags}` (`{c_highlight}`, `{s1}`) and `[ms]`-style markers. They are kept as they are.

**T2.** The string list of a SNO is named `<prefix>_<SNO name>`.

- The prefix is the name of the SNO group's root type (04, R1) without `Definition`, for example `ActorDefinition` → `Actor`.
- Conversations (group 12) use `Conv` instead of `Conversation`.

Measured on CoreTOC's 63,966 string lists:

- 53,907 are named after a SNO by the prefix rule.
- 8,248 more are `Conv_` + a conversation's name.
- 3 have a group's prefix but no such SNO.
- The rest have other names: 1,546 without a prefix, `portal_` (42 named after store products, 12 after actors), `MovSub_`/`MovSubCC_` (subtitles of movies), `RareNameStrings`, `CharacterCreate` and others. Those are reached by name or through references (L1). The field `MovieDefinition.snoSubtitles` points at them.

Example, `SW_LOCALE=plpl`: item `Item_1HAxe_Legendary_Generic_001` → its `Name` reads "[ms]Brodaty Topór".

**T3.** Texts are per locale. The combined meta files (03, S6) hold one set per locale, and `SnoStore::set_locale` chooses it. Only the locales the install has are stored locally (03).

## G. GameBalance tables

**G1.** The SNOs of group 20 (222 in this build) have `GameBalanceDefinition` records. Their fields:

- `eGameBalanceType`, the balance type;
- `ptData`, a polymorphic array of tables; each table is a `<Row>_Table` with `dwType` and `tEntries`, the rows.

One balance type is spread over one or more SNOs (`ActorGroup*` are many SNOs of type 24).

**G2.** A row whose type starts with `tHeader: GBIDHeader` has a name (`szName`, a fixed 256-byte text) and a `gbid`. The `gbid` is the H1 hash of the lower-cased name.

- Measured: all 222 SNOs read. Of their 206 tables and 26,230 rows, 24,018 rows have a name, and every one of their GBIDs matches.
- 281 GBIDs occur twice, in tables of different types, so a lookup should give the type.
- Rows without a header (`ExperienceLevel_Table`: one row per level, `nDeltaXP`, `nMaxSkillLevel`, …) are addressed by position.

**G3.** A `DT_GBID` field holds a row's GBID. Its `group` in the type table is the balance type of the row it points at.

- Measured in the sample of L2: all 13,325 balance references found a row of the named type.

Many tables that D3 kept in GameBalance files have SNO groups of their own in D4, for example `ItemTypeDefinition` (98), `AffixDefinition` (104) and `ParagonNodeDefinition` (106). They are records like any other (04).

## L. The link graph

**L1.** A record points at other SNOs through `DT_SNO` fields (4 bytes, the id; the type table gives the field's group) and `DT_SNONAME` fields (group and id). It points at balance rows through `DT_GBID` fields (G3). `RecordReader::on_sno` and `on_gbid` report each one. `collect_links` gathers them, and `LinkGraph` keeps the edges both ways.

**L2.** Measured with `swprobe <game> graph <defs> 300` (at most 300 SNOs per group: 21,160 records, 0 failed):

- 289,536 SNO references and 113,588 distinct edges;
- 264,620 references (91%) point at a SNO of the group their field names;
- 12,159 references come from fields that name no group;
- 2,192 point at ids that are not in CoreTOC (removed or not shipped);
- 10,565 point at a SNO of another group, all from one field. `UIControlHandle.snoUI` names group 42 (string lists) in d4data's table, but always points at a `UIDialogDefinition` (group 46). The table is wrong there.

Conclusion: the target's group is the one CoreTOC gives, not the field's.

The most common references, by group:

| From | To | References |
|---|---|---|
| 21 | 51 | 40,457 |
| 21 | 48 | 23,563 |
| 108 | 106 | 12,852 |
| 152 | 9 | 11,027 |
| 24 | 57 | 10,550 |

## Use

- `swprobe <game> text <id> <defs>`: the entries of a string list, or of a SNO's string list.
- `swprobe <game> texts <defs> [count]`: checks T1 and T2.
- `swprobe <game> balance <defs> [name|0xgbid]`: G1–G2, and one row.
- `swprobe <game> links <id> <defs>`: one record's references.
- `swprobe <game> graph <defs> [per_group] [edges.tsv]`: L2. It can write the edges as `from<TAB>to`.
- `SW_LOCALE` chooses the texts.

In Godot, `SwStorage` has:

- `texts(id)`;
- `text(id, label)`;
- `balance_row_json(name_or_gbid)`;
- `links(id)`;
- `balance_links(id)`.

These compile; they were not run (no Godot runs on this laptop).
