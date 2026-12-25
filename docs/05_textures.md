# 05. Textures

Stage S4. A texture is a SNO of group 44 (Texture). Its record (04) is a `TextureDefinition`; the pixels lie in the SNO's payload parts (03), not in the record. Checked on build 3.3.1.74542.

## X1. Formats (`eTexFormat`)

The codes, as `game::tex_format()` maps them:

| Codes | Format | Bytes per block / pixel |
|---|---|---|
| 0, 13 | B8G8R8A8 | 4 |
| 45, 59 | B8G8R8A8, sRGB | 4 |
| 1, 14, 21, 53 | R8G8B8A8 | 4 |
| 61, 67 | R8G8B8A8, sRGB | 4 |
| 7, 20 | R8 | 1 |
| 23, 64 | A8 (alpha only) | 1 |
| 25, 52 | RGBA16F | 8 |
| 26 | RGBA32F | 16 |
| 6 | B5G6R5 (16 bits: red in the top 5, green 6, blue in the low 5) | 2 |
| 9, 10 / 46, 47 | BC1 / BC1 sRGB | 8 |
| 11 / 48 | BC2 / BC2 sRGB | 16 |
| 12 / 49 | BC3 / BC3 sRGB | 16 |
| 41 | BC4 | 8 |
| 42 | BC5 | 16 |
| 43 / 51 | BC6H signed / unsigned | 16 |
| 44 / 50 | BC7 / BC7 sRGB | 16 |

**Checked:** the sample of X4 found codes 0, 9, 10, 12, 23, 25, 26, 41, 42, 44 (or their pairs), 46, 48, 49 and 50. Every decoded image looks like what its name says (X4).

## X2. Levels in the payload

`serTex` is an array of `{dwOffset, dwSizeAndFlags}`, one per stored level.

- **Size:** bit 31 of `dwSizeAndFlags` is a flag, not part of the size.
- **Rows:** each row of blocks (or of pixels, for uncompressed formats) is padded to a multiple of 256 bytes. **Checked:** SNO 2926 (BC2 sRGB, 400×32) stores 8 rows of 100 blocks × 16 = 1,600 bytes in 14,336 bytes = 8 × 1,792, and 1,792 is 1,600 rounded up to 256.
- **Two parts:** a level is in `payload` until the offsets start again from 0; from that level on, the levels are in `paylow`. Bit 27 (`0x08000000`) of the u32 at record offset 4 says whether the split is used: when that u32 is not 0, the bit decides. The bit is set without a reset only when the first level alone is in `payload`.
- **Part header:** a payload part may start with its own 16-byte SNO header (`0xDEADBEEF`, then a format hash over 0xFFFF). Offsets count after it. The parts of our build read so far have no such header.
- **How many levels:** for a 2D texture, the length of `serTex`. A cube texture (`dwFaceCount` 6) has 11 slots per face, face after face. It stores `min(10, dwMipMapLevelMax)` down to `dwMipMapLevelMin`, but never a level smaller than one 4×4 block for block-compressed formats. **Checked:** all 18 faces of the 3 cube textures in the sample of X4 decode with this layout.
- **Level size:** the width and height of level n are the full size shifted right by n (at least 1).

## X3. Decoding

- `game::decode_level()` gives 8-bit RGBA.
- `game::decode_level_float()` gives 32-bit float RGBA.

By format:

- **BC1–BC5 and BC7** are decoded by `core/src/bcn.cpp`.
  - BC4 gives grey.
  - BC5 gives red and green, with blue 0.
- **A8** gives black with alpha.
- **BC6H (signed and unsigned), RGBA16F and RGBA32F** are HDR formats (`game::is_hdr`). Their values may lie outside 0..1. For 8-bit output they are clamped to 0..1, without tone mapping.
- **sRGB** is a flag only; the bytes are not converted.

Not every texture is a picture. Names ending in `_pos` and `vat_` are vertex animation data: positions per vertex (columns) and frame (rows), mostly in RGBA16F or RGBA32F.

## X4. Measurement

`swprobe <game> textures <defs.json> <count> <out_dir>` reads an even sample of group 44. For each texture it decodes the largest level whose part is stored here, and for a cube texture every face of that level. `SW_TEXFMT=<name>` limits it to one format.

**Sample of 4,000 (every tenth texture):**

| Format | Decoded | Failed |
|---|---|---|
| BC4 | 1,921 | 0 |
| BC1 sRGB | 948 | 0 |
| BC5 | 627 | 0 |
| BC3 sRGB | 279 | 0 |
| BC1 | 86 | 0 |
| BC3 | 42 | 0 |
| BC7 sRGB | 35 | 0 |
| RGBA16F | 29 | 0 |
| B8G8R8A8, RGBA32F | 3 each | 0 |
| BC7 | 2 | 0 |
| BC2 sRGB | 1 | 0 |

61 textures had no record. Every texture with a record had a stored level. The sample had 3 cube textures (1 BC1, 2 RGBA16F), and all 18 faces decoded.

**All BC6H textures (`SW_TEXFMT`):**

| Format | Decoded | Failed |
|---|---|---|
| BC6H unsigned | 9 | 0 |
| BC6H signed | 23 | 0 |

The signed BC6H textures include 17 cube textures, and all 102 of their faces decoded. Over the whole group, 2,540 textures had no record. One record, SNO 2084425 (`procgen_character_toxified_shaderfx_noise`, 512×512), has the format code 6, the only one in the game.

**Format 6.** It stores 2 bytes per pixel: level 1 (256×256) takes 131,072 bytes. The record's `rgbavalAvgColor` decides the layout among the 16-bit ones:

| Layout | Mean of level 1 (R, G, B, A) |
|---|---|
| record | 0.183, 0.503, 0.257, 1 |
| **5-6-5, red high** | **0.178, 0.503, 0.264, 1** |
| 5-6-5, blue high | 0.264, 0.503, 0.178, 1 |
| 4-4-4-4 | 0.417, 0.480, 0.319, 0.173 |
| 1-5-5-5 | 0.309, 0.487, 0.264, 0.062 |
| R8G8 | 0.471, 0.187, 0, 1 |

So code 6 is B5G6R5 (`K::B5G6R5`): each channel is widened to 8 bits by repeating its top bits.

**The whole group (2026-12-19):** `swprobe … textures <defs> 1000000` decoded the largest stored level of every texture with a record: 146,795 of 146,795, in 18 formats.

| Format | Decoded | Cube textures (faces) |
|---|---:|---|
| BC4 | 70,429 | |
| BC1 sRGB | 36,245 | 62 (372) |
| BC5 | 23,171 | |
| BC3 sRGB | 10,140 | 2 (12) |
| BC1 | 3,083 | 25 (150) |
| BC3 | 1,555 | |
| BC7 sRGB | 1,109 | 2 (12) |
| RGBA16F | 735 | 34 (204) |
| B8G8R8A8 | 110 | |
| BC7 | 110 | 2 (12) |
| RGBA32F | 29 | |
| BC6H signed | 23 | 17 (102) |
| B8G8R8A8 sRGB | 22 | |
| BC2 sRGB | 17 | |
| BC6H unsigned | 9 | |
| R8 | 6 | |
| A8, B5G6R5 | 1 each | |

Every face of the 144 cube textures decoded too. One BC1 texture (2009246) failed with an allocation error while other tools ran beside it, and decoded alone. 2,540 TOC entries of the group have no record.

Often only level 1 is stored, because level 0 is in the high-resolution pack (03), which is not installed.

**Viewed, all look right:**

- the UI meter `2DUIBreathMeter` (a blue and a red bar);
- a goatman weapon;
- a minimap mask;
- colour gradients;
- the brightness calibration screen `2DUI_BrightnessScreen_Highs` (BC6H): rocks lit by a blue light;
- a face of the Uffizi gallery light probe `uffizi_f32_pbr` (signed BC6H cube);
- the vertex animation data `IGC_SLD_1290_Petals_pos` (RGBA16F).

## Use

- `swprobe <game> texture <id> <defs.json> <out_prefix>` writes every stored level as `<out_prefix>_<face>_<level>.png`.
- The PNG writer (`core/src/png.cpp`) writes uncompressed deflate blocks. Its files are large, and that is enough for checking images.
- In Godot: `SwStorage.texture_image(id, level, hdr)` returns a Dictionary with `width`, `height`, `level`, `format`, `hdr` and `rgba`. `rgba` holds bytes for `Image.FORMAT_RGBA8`, or with `hdr` true, floats for `Image.FORMAT_RGBAF`. The binding compiles; it was not run (no Godot runs on this laptop).
