# Sablewood (working name)

> **This project is for people who have bought Diablo IV.** It contains no game files and does not
> work without your own installed copy. If you enjoy the game and want to support the people who
> made it, [buy the original](https://diablo4.blizzard.com): they earned it.

An unofficial offline, single-player way to play Diablo IV, meant to be modded: to change what the
game's files give and to build your own versions of the game. It is an engine of its own, built in
[Godot 4](https://godotengine.org) on a plain C++ core, and it reads the game files of a copy you
own, from the installed game folder.

**Mods** are folders laid over the game's files: whole files in place of the game's, or patches that
name only the values and texts to change. The installed game stays untouched. See
[docs/13_mods.md](docs/13_mods.md). Mods are turned on and ordered in the menu. The
engine's own rules (`viewer/rules_default.json`) can also be changed in the running game.

It is work in progress. What runs today:

- the menu: a hero made or chosen, options, key and pad bindings, 14 text languages (speech in the
  installed one);
- the worlds and dungeons of the campaign, streamed round the hero: terrain, props, weather, sound
  and music, people with their talks, cutscenes;
- more than seventy quests of the campaign, gone through on foot by a bot that looks for faults;
- the hero's attacks and skills, monsters, elites and bosses that fight back, companions,
  experience and loot;
- the bag, worn things, tooltips with affix texts, shops, crafters, the chest, the paragon board;
- achievements, renown, tutorials and collections;
- saving and loading, on this machine only.

**[docs/15_supported.md](docs/15_supported.md)** lists what works, what works in part and what is
missing, with how much of the game's files and fields is used so far.

What the game leaves to its servers is played by simple rules of our own, kept in
`viewer/rules_default.json` and changeable in the running game. Much is still missing or only
close to the game; see `docs/00_PLAN.md`.

This repository holds code and documentation. No game files are included, and the project is not
affiliated with or endorsed by Blizzard Entertainment. Diablo is a trademark of Blizzard
Entertainment, Inc. The engine only reads files on disk: it never
writes to the game folder, never touches the running game and never contacts any server.

## Layout

| Folder | Content |
|---|---|
| `core/` | C++17 library with no Godot: storage (`.build.info`, configs, index files, archives, BLTE, encoding, TVFS) and the game layer (`game/`: records, texts, textures, models, animations, worlds, navigation, dungeons). `tests/` builds a synthetic game folder; `tools/swprobe` checks the readers on a real one |
| `native/` | GDExtension (`SwStorage`) over the core; godot-cpp as a submodule |
| `viewer/` | the game itself (`menu.tscn`, `prologue.tscn`), viewers of single files, and `checks/` that run without a window |
| `docs/` | the formats, with the status of every rule, and the sources |

## How to start

**Windows**: run `setup.cmd` (or `setup.cmd -GameDir "C:\Games\<game folder>"`).
**Linux**: run `./setup.sh` (or `./setup.sh --game <game folder>`).

On Windows the script finds the installed game by itself (Battle.net, Steam, the usual folders on
every drive) and offers that folder: press Enter to take it, or type another. It also puts a
**Sablewood** shortcut on the desktop.

The script installs and updates. The first time it asks for the game folder, downloads Godot 4.7.2
and the type definitions (d4data's `definitions.json`, MIT) and checks their hashes, fetches
godot-cpp, finds or offers to install the C++ tools and CMake (Windows), builds the native module,
imports the project and writes `start.cmd` / `start.sh`. Run it again to update: it fetches the
newest version (a git checkout with no local changes), builds the native module again when its
sources are newer, and leaves the rest as it is. Options: `-Yes` (take the folder it found), `-NoShortcut`, `-NoUpdate`, `-NoLaunch`, `-Rebuild`,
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
