# 04. Records: type definitions and the generic record reader

Stage S2. A record is the part of a meta file after its 16-byte SNO header (03, S1). Its layout is given by a type, and types are described by a definitions table. Checked on build 3.3.1.74542.

## R1. The definitions table

A JSON object; each member is one type, keyed by its hash.

| Key | Meaning |
|---|---|
| `hash` | DJB2 of the name (03, H1) |
| `name` | e.g. `ActorDefinition`, `DT_INT` |
| `type` | `"basic"` (a field kind, R2) or `"complex"` (a struct) |
| `size` | size in bytes |
| `flags` | bit `0x8000`: the type carries an element type (R4) |
| `fields` | complex types: every field, inherited ones included |
| `dwFormatHash`, `snoGroup` | for the root type of a SNO group: the format hash that selects it |

A field has `name`, `hash` (masked as in H1), `type` (a list of type hashes: the outer type, then its element types; `DT_NULL` fills unused places), `offset`, `arrayLength`, `flags`, `group` (SNO group of a `DT_SNO`, balance type of a `DT_GBID`) and `serializedBitCount`.

**Checked against the game (03, S5):** the table has 3,037 struct types and 48 basic ones. All 3,037 structs are in the game's size table. Sizes agree for all but 3 UI types (`UIUpdateArgs`, `UIIDArg`, `UIActionArgs`); field offsets agree for all but one field (`UIUpdateArgs.deltaTime`). The game has 56 struct types the table lacks, and one hidden field in 1,155 polymorphic types (hash `0x75434b0`) that the table does not list. Records of our build read without errors with it (see the measurement below), so the differences do not touch the record types used so far.

**The root type of a record:** the SNO header's format hash, or when it is 0 the format hash of the SNO's group from CoreTOC (03, S2). The type whose `dwFormatHash` equals it. All 133 non-empty groups have a type in the table.

## R2. Field kinds (basic types)

All little-endian. "Element" means the next type in the field's type list. Offsets inside a record count from the start of the record (after the SNO header).

| Kind | Size | Reading |
|---|---|---|
| `DT_BYTE`, `DT_WORD` | 1, 2 | unsigned; a boolean when `serializedBitCount` is 1 |
| `DT_INT`, `DT_ENUM` | 4 | signed; `DT_INT` is a boolean when `serializedBitCount` is 1 |
| `DT_UINT`, `DT_STARTLOC_NAME` | 4 | unsigned |
| `DT_FLOAT` | 4 | IEEE single |
| `DT_INT64`, `DT_LONGENUM` | 8 | signed |
| `DT_ACD_NETWORK_NAME`, `DT_SHARED_SERVER_DATA_ID` | 8 | opaque 64-bit value |
| `DT_SNO` | 4 | SNO id; 0 and −1 mean none |
| `DT_SNO_NAME` | 8 | i32 group, then i32 SNO id |
| `DT_GBID` | 4 | hash of a balance row name (03, H1); `0xFFFFFFFF` means none |
| `DT_VECTOR2D/3D/4D`, `DT_RGBACOLORVALUE` | 8/12/16/16 | floats |
| `DT_RGBACOLOR` | 4 | four bytes |
| `DT_BCVEC2I` | 8 | two i32 |
| `DT_CHARARRAY` | `arrayLength` | inline text, NUL-padded |
| `DT_FIXEDARRAY` | `arrayLength` × element | elements one after another |
| `DT_RANGE` | 2 × element | two elements one after another |
| `DT_OPTIONAL` | element + 4 | HYPOTHESIS: an i32 presence flag at the value's own offset; non-zero means present |
| `DT_CSTRING` | 16 | 8 zero bytes, i32 offset, i32 size; text with trailing NULs |
| `DT_STRING_FORMULA` | 32 | i32 offset and i32 size of the source text at +8/+12; of the compiled form at +24/+28 |
| `DT_VARIABLEARRAY` | 16 | 8 zero bytes, i32 offset, i32 size in bytes; the elements fill that range |
| `DT_POLYMORPHIC_VARIABLEARRAY` | 24 | as above, then i32 count and 4 zero bytes (R3) |
| `DT_TAGMAP` | 16 | as `DT_VARIABLEARRAY`; the data is R4 |
| `DT_BINDABLEPROPERTY` | 48 + element | two `DT_CSTRING` (data store, data path), u32 formatter id, padding, u32 flags, padding, then the element, then padding to 8 |
| `DT_NULL` | 0 | nothing |

Other basic types (`DT_TIME`, `DT_ANGLE`, `DT_MASS`, …) are read as raw bytes of their size; the reader counts them. None appeared in the measurement below.

The reader checks the padding of descriptors and every offset and size against the end of the record, and fails with the field path when they do not fit.

## R3. Arrays

- **External arrays.** A field whose flags have bit `0x200000` or `0x400000` keeps its array data outside the record (in the SNO's payload, by its name). The reader reports the offset, size and count and does not follow them. Which part holds the data is open.
- **Polymorphic arrays.** After the descriptor's offset come `count` slots of 8 bytes (meaning open), then the elements. Each element starts with the fields of the common base type (hash `0x5d4bac71`); its field `dwType` is the hash of the element's real type. The element's size is that type's size.

## R4. Tag maps

A variable set of named values.
- At the data offset: i32 count, then `count` entries. An entry is u32 field-name hash and u32 type hash, then up to two more u32 element type hashes: one more while the last type read has flag `0x8000`. Exception: after `DT_BINDABLEPROPERTY` with element `DT_CSTRING` no third hash follows.
- Then the values, in entry order. Each starts at the alignment of its type: 4 for descriptor kinds (`DT_CSTRING`, arrays, tag maps, formulas) inside a tag map, 1 for `DT_CHARARRAY`, the element's alignment for fixed arrays, optionals and ranges, 4 for `DT_SNO_NAME`, 8 for `DT_BINDABLEPROPERTY`, the size for other basic types, and the largest field alignment for structs (there descriptor kinds count 8).
- Names come from the field names of the definitions table; unknown hashes are shown in hex.

## Measured on build 3.3.1.74542

`swprobe <game> records <definitions.json> 50` reads up to 50 records spread over each group:
- first run (20 per group, meta files only): 2,523 records read, **0 failed**, 1,319 external arrays, no raw-byte kinds. Groups 42 (strings), 44 (textures) and 71 (sound banks) had no meta files: their records are in combined files (03, S6).
- second run (50 per group, combined files included, `SW_LOCALE=plpl`): **5,621 records read, 0 failed**, 2,932 external arrays, 6 combined files, no raw-byte kinds. 42 SNOs had no record (neither a meta file nor an entry in a combined file of `global` or `plpl`); which ones and why is open.
- Spot checks: `record 86` gives `ActorDefinition` `Checkpoint` with appearance `Symbol_Checkpoint`, cylinder bounds 4 × 1.25 and its collision data. A string list from `stringlist-text-plpl.dat` gives Polish text (`"Piętro"`, `"Czas"`).

## swprobe

```
swprobe <game> record <id> <definitions.json>             one record as JSON
swprobe <game> records <definitions.json> [per_group]      sweep over all groups
```

`SW_LOCALE` (default `enus`) chooses the locale of combined files, e.g. `plpl`.
