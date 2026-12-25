# Sources

Pages and projects used. Licence notices: `THIRD_PARTY.md`.

| Source | Used for |
|---|---|
| wowdev.wiki: CASC, TACT, BLTE, TVFS (https://wowdev.wiki/CASC, /TACT, /BLTE, /TVFS) | 01 (index files, archives, BLTE, encoding, configs), 02 (TVFS header, VFS and container tables) |
| WiseOwl.Casc, `docs/casc-diablo4-format.md` and `docs/casc-format.md` (https://github.com/WiseOwlSoftware/WiseOwl.Casc, MIT) | 01 C1–C2; 03 P1–P2, S1, S3, H1, D1; the path-table walk in 02 T3 (as a lead) |
| D4AssetBrowser wiki, "Asset formats" (https://github.com/trappuss/D4AssetBrowser/wiki/Asset-formats) | 03: folder names, counts of groups, entries, encrypted SNOs and shared payloads; claims checked on our data: hair colour order (10 M11, agrees), marking mask channels (red and green equal in the masks read), normal map green (07 A2c, disagrees: our measurement says OpenGL); ideas for the data browser (10 M14): channel view, BC5 Z on export |
| d4data README (https://github.com/DiabloTools/d4data) | meaning of DT_SNO and DT_GBID (for S2) |
| d4data `definitions.json` (MIT, commit a611a3a, build 3.3.0.74415), kept outside the repository | 04 R1: the type table the record reader loads at run time |
| Microsoft DirectXTex `BC6HBC7.cpp` (MIT) | the BC7 partition and anchor tables (`core/src/bc7_tables.h`) and the BC6H mode tables (`core/src/bc6h_tables.h`), both spec tables; BC6H decoding steps read there (05 X3) |
| ww2ogg (https://github.com/hcs64/ww2ogg, BSD-3-Clause) | `core/src/game/wem_vorbis.*` and the packed codebooks (`core/src/game/codebooks_aoTuV_603.h`) |
| Our own description of the previous game (`D3_opis/02_index_files.md`) | 03 S2 (CoreTOC shape, hypothesis) |

Where sources disagree, the rule says so and is marked HYPOTHESIS until checked.
