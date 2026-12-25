# 01. Local storage: build info, configs, index files, archives, BLTE, encoding

The layouts of the storage files. Sources: `SOURCES.md`.
They are not checked on the game's files yet.

**Status words**
- **SPEC**: as the public descriptions give it.
- **HYPOTHESIS**: our reading where the descriptions are silent or disagree.
- **CHECK**: what `swprobe` reports on a real folder, to confirm or correct the rule.

## C. Text files

**C1. `.build.info`** (game folder root), SPEC.
- UTF-8 text.
- Cells are separated by `|`.
- The first line names the columns as `Name!TYPE:size`. We use only the part before `!`.
- Each later line is one installed build.
- Use the row whose `Active` cell is `1`.
- Columns we read: `Build Key`, `CDN Key`, `Version`, `Product`.
- CHECK: `swprobe <game> info` prints the active row.

**C2. Build config**, SPEC.
- Location: `Data/config/<k0k1>/<k2k3>/<key>`, where `<key>` is the lower-case `Build Key`.
- Lines have the form `name = value value ...`. A line starting with `#` is a comment.
- Keys we use:
  - `encoding`, `vfs-root` and `vfs-1` … `vfs-N`: a content key (CKey), then an encoding key (EKey).
  - `root` is all zeros in this game. It names its files only through TVFS.
- Where only the CKey is given, look it up in the encoding table (E).

## L. Index files and archives (`Data/data/`)

**L1. Index file** `XXVVVVVVVV.idx`, SPEC.
- `XX` is the bucket (2 hex digits, 0–15). `VVVVVVVV` is the version (8 hex digits). Of each bucket, only the highest version is read.
- Layout, little-endian unless marked:

| Off | Size | Field |
|---|---|---|
| 0x00 | 4 | size of the hashed header (0x10) |
| 0x04 | 4 | hash of the header (Jenkins lookup3; not checked) |
| 0x08 | 2 | version, 7 |
| 0x0A | 1 | bucket |
| 0x0B | 1 | extra bytes, 0 |
| 0x0C | 1 | byte size of the size field (4) |
| 0x0D | 1 | byte size of the location field (5) |
| 0x0E | 1 | byte size of the key (9) |
| 0x0F | 1 | bits of the location used for the offset (30) |
| 0x10 | 8 | maximum archive size |
| 0x18 | 8 | padding |
| 0x20 | 4 | byte length of the entries |
| 0x24 | 4 | hash of the entries (not checked) |
| 0x28 | – | entries |

- The entries block starts at `align16(8 + header hash size)`.
- Each entry, 18 bytes:
  - the first 9 bytes of the EKey;
  - the location, 5 bytes big-endian: archive number = location >> 30, offset = the low 30 bits;
  - the size, 4 bytes little-endian.
- Read the field sizes from each file; do not hard-code them.
- When a key appears twice, the first entry wins.

**L2. Bucket of a key**, SPEC. XOR the 9 key bytes into one byte `x`; the bucket is `(x & 15) ^ (x >> 4)`.

**L3. Archive `data.NNN`**, SPEC; the key reading was CHECKED on build 74542.
- NNN is three decimal digits.
- At the index offset there is a 0x1E-byte header, then the BLTE blob:

| Off | Size | Field |
|---|---|---|
| 0x00 | 16 | EKey, stored byte-reversed |
| 0x10 | 4 | size of header + blob, little-endian; equals the index size |
| 0x14 | 10 | flags and two checksums (not needed for reading) |

- The descriptions disagree on which 9 bytes of the reversed key match the index key. CHECKED: reverse all 16 bytes; the first 9 bytes of the result are the index key (`verify 5000`: 5906 matches this way, 0 the other way). The reader still counts both, so a change in a later build shows up.

**L5. Zero headers**, CHECKED on build 74542. Some index entries point at a header whose 0x1E bytes are all zero, with a valid BLTE blob right behind it (8 of about 3000 files read by `verify 5000`). The reader accepts such a header without the size check and counts it (`zero headers` in `verify`). Why the client writes them is open. `swprobe where <path>` shows the raw bytes.

**L4.** The first 16 records of an archive may be cross-link records without data. The reader never reaches them, because it only follows index entries.

## B. BLTE

**B1. Header**, SPEC.
- `"BLTE"`, then a u32 big-endian header size.
- When the header size is 0: one chunk fills the rest of the blob.
- Otherwise there is a chunk table at offset 8:
  - u8 table format: 0x0F means 24-byte rows; 0x10 means 40-byte rows (with an MD5 of the decoded data);
  - u24 big-endian chunk count;
  - rows: u32 BE stored size (mode byte included), u32 BE decoded size, 16-byte MD5 of the stored chunk.
- Chunks follow one after another from `header size`.

**B2. Chunk modes**, SPEC.
- First byte of the chunk:
  - `N`: plain.
  - `Z`: a zlib stream.
  - `4`: LZ4 (B3).
  - `F`: a nested BLTE blob.
  - `E`: encrypted (B4).
- The decoded size of each chunk must equal its table row. The reader checks this.

**B3. LZ4 chunk**, HYPOTHESIS on framing. Not met yet: in `verify 5000` on build 74542 every first chunk is `N` or `Z`.
- Header: u8 version, u64 BE decoded size, u8 block shift (5–16).
- The rest is read as LZ4 block data until the decoded size is reached.
- How sub-blocks of `1 << shift` bytes are framed is not described anywhere.
- CHECK: `swprobe verify` prints the first-chunk modes. If any are `4` and fail, this rule needs correcting.

**B4. Encrypted chunk**, SPEC.
- Layout: u8 key-name length (8), the key name, u8 IV length (4 or 8), the IV, one cipher letter (`S` for Salsa20, `A` for ARC4), then the ciphertext.
- The reader does not decrypt. It reports the key name (`EncryptedError`).
- Encrypted content is content the game has not released yet. The engine skips it.
- OPEN (unconfirmed observation, separate from the disk format): the shipped executable carries AES and SHA-256 implementations but no Salsa20 or ARC4, so the actual D4 E-mode cipher may be AES with a hash-derived key rather than the Salsa20/ARC4 of the public BLTE spec. Not checked against the real chunk bytes (our reader stops at the key name); to confirm, extend the reader to also read the IV and the cipher letter.

## E. Encoding table

**E1. Header** (after BLTE decoding; big-endian), SPEC.

| Off | Size | Field |
|---|---|---|
| 0 | 2 | `"EN"` |
| 2 | 1 | version 1 |
| 3 | 1 | CKey size (16) |
| 4 | 1 | EKey size (16) |
| 5 | 2 | CKey page size in KiB |
| 7 | 2 | EKey-spec page size in KiB |
| 9 | 4 | CKey page count |
| 13 | 4 | EKey-spec page count |
| 17 | 1 | flags, 0 |
| 18 | 4 | size of the encoding-spec strings |

**E2.** Order after the header:
1. the spec strings;
2. the CKey page index: per page, its first CKey and the MD5 of the page;
3. the CKey pages, each exactly one page size long;
4. the EKey-spec index and pages (the core does not need these).

**E3. CKey page entry**, SPEC.
- u8 key count (0 ends the page), u40 BE decoded size, the CKey, then `count` EKeys.
- The first EKey is the one to use.
- Lookup: binary search the page index on the first key, then scan that page.
