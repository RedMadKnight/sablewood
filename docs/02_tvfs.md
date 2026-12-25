# 02. TVFS: the file names of a build

TVFS is the manifest that turns paths into encoding keys. The game names every file this way. The build config's `vfs-root` points at the top manifest, and `vfs-1` … `vfs-N` point at nested ones.

All multi-byte fields are big-endian.

**T1. Header**, SPEC.

| Off | Size | Field |
|---|---|---|
| 0x00 | 4 | `"TVFS"` |
| 0x04 | 1 | version, 1 |
| 0x05 | 1 | header size |
| 0x06 | 1 | EKey size (9) |
| 0x07 | 1 | patch key size (9) |
| 0x08 | 4 | flags: 1 CKeys in the container table, 2 encoding-spec table present, 4 patch records, 8 lower-case manifest |
| 0x0C | 4+4 | path table offset, size |
| 0x14 | 4+4 | VFS table offset, size |
| 0x1C | 4+4 | container file table (CFT) offset, size |
| 0x24 | 2 | maximum path depth |
| 0x26 | 4+4 | encoding-spec table offset, size (only with flag 2) |

**T2. Offset width.** An offset into the CFT (or the spec table) takes 1, 2, 3 or 4 bytes. The width is the smallest that holds the table's size: ≤ 0xFF, ≤ 0xFFFF, ≤ 0xFFFFFF, otherwise 4.

The descriptions disagree for a size of 0 (0 bytes or 1 byte). Status: HYPOTHESIS (we use 1). It does not matter in practice, since a manifest with files has a non-empty CFT.

**T3. Path table**, CHECKED on build 74542. The public wiki marks this part as "TODO", so this is our own reading. On the game it yields 188 paths in the root manifest and 1,681,138 in all, every one a sensible file name (`roots`, `ls`).

The table is a list of entries. Each entry has, in order:
1. optionally a `0x00` byte: a separator before the name;
2. unless the next byte is `0xFF`: a length byte, then that many bytes of name;
3. optionally a `0x00` byte: a separator after the name;
4. then one of two things:
   - `0xFF` followed by a u32 node value;
   - or nothing, when the next entry continues the same path. In that case a separator after the name is implied.

How an entry is used:
- An entry **without** a node value adds its name to the path being built, and the walk goes on.
- An entry **with** a node value finishes a path; after it, the path goes back to the enclosing folder's path. The value means:
  - **High bit set**: a folder. The low 31 bits are its length counted from the value's own 4 bytes, so the children take the next `length − 4` bytes. They are walked with the folder's path as prefix.
  - **Otherwise**: a file. The value is a byte offset into the VFS table.

Separators become `/` in our paths. Paths are compared in lower case, with `\` accepted for `/`. Some names in the game's root manifest carry a `\` themselves (`BlizzardBrowser\libcef.dll`); the comparison rule maps it to `/`.

**T4. VFS table entry**, SPEC.
- A u8 count of spans (1–224).
- Then, for each span:
  - u32 offset of the span in the file;
  - u32 decoded size of the span;
  - an offset into the CFT (T2 width).
- Count values above 224 mark deleted, inline or link entries. The reader skips them (they have no storage file).

**T5. CFT entry**, SPEC (only the first field is used): the EKey (9 bytes), then the encoded size, an optional spec offset, the decoded size, an optional CKey and optional patch records. The reader takes the EKey and looks it up in the local index (01, L1).

**T6. Nested manifests**, CHECKED on build 74542.
- A file whose single span has the EKey of one of the build config's `vfs-N` entries is itself a manifest.
- The reader decodes it and adds its files under the outer path plus `/`.
- On the game the root manifest has one such file per package: `base`, and per locale `xxXX_Base`, `xxXX_Speech`, `xxXX_Text` (37 nested manifests in all). So the game's files appear as `base/meta/...`, `plpl_speech/child/...`, and so on.
- The root manifest also has files named `xxXX.base`, `xxXX.speech`, `xxXX.text` whose EKeys are not `vfs-N` entries. What they hold is open; the reader keeps them as plain files.
- `swprobe roots` lists the top manifest without expanding nested ones.

**T7. Reading a file.** Decode each span's blob (01, B) and place it at its offset. A file with one span at offset 0 is the blob itself.
