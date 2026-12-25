# Sablewood (working name)

An engine for an isometric action RPG, built in [Godot 4](https://godotengine.org) on a plain C++
core. It reads the game files of a copy you own, from the installed game folder. Today it opens
the storage, names every file and reads it; a small browser scene shows paths, CoreTOC groups and
SNO records. See `docs/00_PLAN.md` for the stages.

This repository holds code and documentation. No game files are included, and the project is not
affiliated with or endorsed by any game publisher. The engine only reads files on disk: it never
writes to the game folder, never touches the running game and never contacts any server.

## Layout

| Folder | Content |
|---|---|
| `core/` | C++17 library with no Godot: storage (`.build.info`, configs, index files, archives, BLTE, encoding, TVFS) and the game layer (`game/`: SNO paths, header, CoreTOC, shared payloads, hashes). `tests/` builds a synthetic game folder; `tools/swprobe` checks the readers on a real one |
| `native/` | GDExtension (`SwStorage`) over the core; godot-cpp as a submodule |
| `viewer/` | the browser scene |
| `docs/` | the formats, with the status of every rule, and the sources |

## How to start

**Windows**: run `setup.cmd` (or `setup.cmd -GameDir "C:\Games\<game folder>"`).
**Linux**: run `./setup.sh` (or `./setup.sh --game <game folder>`).

The script installs and updates. The first time it asks for the game folder, downloads Godot 4.7.2
and the type definitions (d4data's `definitions.json`, MIT) and checks their hashes, fetches
godot-cpp, finds or offers to install the C++ tools and CMake (Windows), builds the native module,
imports the project and writes `start.cmd` / `start.sh`. Run it again to update: it fetches the
newest version (a git checkout with no local changes), builds the native module again when its
sources are newer, and leaves the rest as it is. Options: `-NoUpdate`, `-NoLaunch`, `-Rebuild`,
`-Defs <file>` (on Linux `--no-update`, `--no-launch`, `--rebuild`, `--defs <file>`).

By hand:

```
git submodule update --init
cmake -S core -B core/build && cmake --build core/build --config Release
core/build/Release/swcore_tests
cmake -S native -B native/build && cmake --build native/build --config Release
```

Then open the project in Godot 4.7 and run it with `-- --game=<game folder>`.

At its first start with a version of the game, the engine works out two files from the installed
copy and keeps them in `user://index/<version>/`: `attributes_r1.md` (the attributes' names and
formulas, which the item texts need) and `files_r1.md` (an index of every kind of record: counts,
sizes, fields, links). It takes some seconds, once.

## Checking on the game

`swprobe <game folder> info | roots | ls | cat | verify | toc | sno`: see `docs/00_PLAN.md`.

## License

MIT, see `LICENSE`. godot-cpp is MIT (its own license in `native/godot-cpp`). Notices of other
third-party material: `THIRD_PARTY.md`.
