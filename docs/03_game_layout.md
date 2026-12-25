# 03. The game's own files: paths, SNO header, CoreTOC, shared payloads, hashes

This layer sits on top of 01–02 and is specific to the game. Sources: two public write-ups (`SOURCES.md`) and our own work on the previous game's files. Everything here must be confirmed with `swprobe` on the installed game.

## P. Paths

**P1.** Every game file is addressed by its SNO id, in decimal, with no name and no extension. Status: CHECKED on build 74542 (`swprobe ls`); the prefix `base/` comes from 02, T6. File names are lower-case in our paths. The folders:

| Path | Content |
|---|---|
| `base/meta/<id>` | the record: SNO header (S1) and the type's struct |
| `base/payload/<id>` | large binary data (vertices, pixels, …) |
| `base/paylow/<id>`, `base/paymed/<id>` | lower-detail variants of the payload (e.g. texture mips) |
| `base/child/<id>-<n>` | sub-blobs of a SNO |
| `base/CoreTOC.dat` | id ↔ group ↔ name (S2) |
| `base/CoreTOCReplacedSnosMapping.dat`, `base/DependencyTable*.dat`, `base/ComplexTypeDescriptorSizes.dat` | present on the game, not described yet |
| `base/CoreTOCSharedPayloadsMapping.dat` | shared payloads (S3) |
| `base/EncryptedSNOs.dat`, `base/EncryptedNameDict-0x<key>.dat` | which SNOs are encrypted (S4) |
| `base/StringList-Text-<locale>.dat` (or similar) | texts per locale (later) |

Measured on build 74542: `base/meta` 640,049 files, `base/payload` 278,881, `base/paylow` 121,665, `base/child` 16,179, no `base/paymed`. Locale packages repeat the layout (`plpl_base/meta/...`, `plpl_speech/child/...`).

**P1a. Files listed but not stored**, CHECKED. The manifest lists every file of the build, also those of packages the user did not install. About 4 in 10 `base/payload` files in a sample (and all files of other locales) have EKeys that are not in the local index. In `.product.db` the high-resolution package (`fenris-hd`) is not chosen, which likely accounts for the payloads; this is not proven. The reader reports such a file with `NotFoundError` ("not in the local index"); `swprobe sno` prints "listed, not stored locally".

**P2. Shared payloads.** When a SNO has no payload (missing or empty), read the payload of the SNO it maps to in S3.

**P3. Encrypted SNOs** (about 14 thousand, under about 200 keys) are content the game has not released yet. They are skipped. Their names are blank in CoreTOC.

## S. Tables

**S1. SNO header.** 16 bytes at the start of every meta file, little-endian. SPEC.

| Off | Size | Field |
|---|---|---|
| 0x00 | 4 | signature `0xDEADBEEF` |
| 0x04 | 4 | format hash: the type of the record (0 means: the group's type from CoreTOC) |
| 0x08 | 4 | open |
| 0x0C | 4 | XML hash |

The record's own offsets count from 0x10.

CHECKED on build 74542 for one SNO (`sno 86`, group 1 `Checkpoint`): the signature is there, the three other fields are 0, and the record at 0x10 starts with the SNO's own id (0x56 = 86). How often the format and XML hashes are set is open. A format hash of 0 means the group's (S2).

Groups 42, 44 and 71 have no meta files; their records are in combined files (S6).

**S2. CoreTOC.dat.** CHECKED on build 74542. Little-endian:
- u32 signature `0xBCDE6611`, then u32 group count `N` (182);
- `N` × u32 entry counts, `N` × u32 block offsets, `N` × u32 second counts (equal to the first on this build);
- `N` × u32 format hashes: for each group, the format hash of its record type (04, R1). Group 1 has `0x28fe65a5`, the format hash of `ActorDefinition`. Some empty groups have one too;
- one more u32 (0 on this build);
- the blocks. Block offsets count from the end of that u32. A block is `count` records of 12 bytes (i32 group, i32 SNO id, u32 name offset), followed by NUL-terminated names. Name offsets count from the end of the group's records;
- up to 3 padding bytes at the end of the file.

Measured: 886,443 entries in 133 non-empty groups. Every record's group equals its block's group, and every SNO id is unique. The reader checks the group and fails on a mismatch.

(A first reading on 2026-12-16 placed the format hashes one u32 later. The blocks were found either way, because the total header size is the same.)

The reader still accepts a file without the signature (the previous game's form: no format hashes).

**S3. Shared payload mapping.** CHECKED on build 74542: u32 signature `0xABBA0003`, u32 count, then `count` pairs of (i32 SNO id, i32 id whose payload it shares). The game has 37,267 pairs.

**S4. Encrypted SNO lists.** Open. One write-up gives `0xABCD4567` as the signature of the name dictionaries. Not needed yet.

**S6. Combined meta files**, CHECKED on build 74542 for groups 42 (strings), 44 (textures) and 71 (sound banks), which have no `base/meta/<id>` files.
- Name: `base/<group>-<category>-<locale>.dat`, e.g. `texture-base-global.dat`, `stringlist-text-plpl.dat`. A fifth part `-0x<key>` marks encrypted content.
- u32 signature `0x44CF00F5`, u32 count, then `count` pairs (i32 SNO id, u32 record size).
- Then the records. Each starts at the next multiple of 8 after the end of the previous one, in some groups 8 bytes later. The record starts with its SNO id, which tells the two apart; the reader checks it.
- A record here is the same as a meta file's record without the 16-byte header; the format hash is the group's (S2).

**S5. ComplexTypeDescriptorSizes.dat**, CHECKED on build 74542 (`swprobe cat`). Little-endian:
- u32 signature `0xAABBCCDE`;
- then 12-byte records to the end of the file: u32 type hash, u32 field hash, u32 value.
- A record with field hash 0 gives the size of the type. Other records give a field's offset within the type.
- Type hashes are DJB2 of the type name (H1): `AABB` and `PRSTransform` match. Field hashes are below `0x10000000`, as H1 says for fields.
- Measured: 25,396 records, 3,093 types (each with a size record), at most 529 fields in one type.
- The file gives sizes and offsets only. It has no names (only their hashes) and no field kinds (`DT_*`, D1). A record reader needs those from another source.

## H. Hashes

**H1.** DJB2 with seed 0: `h = h × 33 + byte`, in 32 bits. SPEC.
- Type names: hashed as they are.
- Field names: hashed as they are, then masked with `0x0FFFFFFF`.
- GBID names (rows of balance tables): lower-cased first.
- Published check value: `gbid("ParagonNodeCoreStat_Normal") = 0x42C16A1B`. The tests use it.

## D. Field types (for the generic record reader, next stage)

**D1.** SPEC from one write-up, all little-endian.
- `DT_INT`, `DT_UINT`, `DT_DWORD`, `DT_SNO`, `DT_ENUM`, `DT_GBID` and `DT_FLOAT` take 4 bytes. A `DT_GBID` of `0xFFFFFFFF` means none.
- `DT_CHARARRAY[n]` is inline and NUL-terminated.
- `DT_VARIABLEARRAY` is a 16-byte descriptor: 8 bytes of padding, then i32 data offset (from 0x10) and i32 data size.
- `DT_POLYMORPHIC_VARIABLEARRAY` adds an i32 count and padding. Each element is preceded by an 8-byte type tag.
- `DT_STRING_FORMULA` is 32 bytes: offsets and sizes of the source text and of the compiled form.
- The write-up also uses an 8-byte descriptor form in some records. Which form a field uses must come from the type definitions (next stage), not be guessed.
