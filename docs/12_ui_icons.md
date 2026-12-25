# 12. UI icons (2d_table.dat)

Stage S3/S8 helper. `base/misc/2d_table.dat` resolves a UI image handle
(`hImageHandle`, a 32-bit value used in UI records, item icons, power icons
and emblems — `11_ui.md`, `11_items.md`, `11_powers.md`) to a texture and a
frame within that texture's atlas. Checked on build 3.3.1.74542.

Module: `core/src/game/ui_icons.{h,cpp}` (`sw::tables::IconIndex`).

## IC1. Layout

```
u32 magic      0xBBCC0005
repeat:
  u32 hImageHandle
  i32 snoTexture     (SNO group 33, TextureDefinition)
  i32 frameIndex     (frame within the texture's ptFrame atlas)
```

- Header is **4 bytes** (the magic), then records start immediately. There are
  `(size - 4) / 12` records.
- Measured: 32,614 entries, 6,527 distinct textures, 32,613 distinct handles
  (LL2 in `11_loadlists.md`). Entries are sorted by `snoTexture` (ascending),
  but the reader does not depend on the order.

## IC2. Use

- `IconIndex::parse(bytes)` reads and indexes the table. It throws
  `FormatError` on a wrong magic or a size that is not `4 + 12 * N`.
- `find(handle)` returns the matching `{handle, texture, frame}` or `nullptr`.
- The frame index is used together with the texture's `ptFrame` array
  (`11_ui.md` UI4) to get the UV rectangle of an icon.

## IC3. Check

- `swprobe <game> icons` prints the counts; `swprobe <game> icons <hex>` resolves
  one handle. Measured on the game: `32,614 entries, 32,613 distinct handles`;
  `f9b3ecf3 -> texture 2926 frame 0`.
- The reader is unit-tested on synthetic bytes (`core/tests/ui_icons_test.cpp`):
  parse, lookup, bad magic and a trailing byte both throw.
