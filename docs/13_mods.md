# 13. Mods

A mod is a folder laid over the game's files. The installed game is only read, never written.
No mod may hold files that are not its author's to give away: share changes, not the game's files.

## Folder

`user://mods/<folder>/` (Windows: `%APPDATA%\Godot\app_userdata\<project name>\mods`):

| Path | Content |
|---|---|
| `mod.json` | `name`, `version`, `game` (the game's version it was made for), `text`; each may be missing |
| `files/` | whole files, by the game's own paths: `files/base/meta/<SNO id>`, `files/base/payload/<SNO id>` |
| `patches/*.json` | changed fields and texts of records, by name; taken in the order of the files' names |
| `rules.json` | values for the project's own rules, `{"<rule>": value}`; the names are in `viewer/rules_default.json`. A value the player set in the menu ("Reguły własne") comes before a mod's |

`user://mods/order.json` lists the folders that are on, for example `["first", "second"]`. For one
run: `--mods=first,second`; `--mods=` turns all off. A folder that is not listed is off.

An example is in `examples/mods/example`: copy the folder to `user://mods/` and add `"example"` to
`order.json`, or turn it on in the menu, under DevTools, "Mody" (that screen writes `order.json`). A change
of the choice holds from the next start.

A saved game notes the mods it was last played with. When they differ from those that are on, the
menu says which and asks before it plays.

## Patches

```json
{"records": [
	{"group": "Power", "name": "<the record's name>", "set": {"<field>": 5}},
	{"sno": 4080, "set": {"arStrings[szLabel=<label>].szText": "A new text"}}
]}
```

The record is named by its number, or by its group and name. The fields are named as the record
reader shows them (04): names joined by dots; a list's element by its place, `ptData[0]`, or by one
of its fields, `arStrings[szLabel=Name]`.

| Field | Value |
|---|---|
| number, enumeration, flag | a number (`true`/`false` for a flag); refused when it does not fit |
| text, formula | a text of any length; a formula's compiled form is dropped, the engine reads the text |
| reference to a record | its number, or `null` |
| table row reference (`0x...`) | the number as a text, `"0x1234abcd"`, or `null` |
| vector, colour | a list with all its parts |
| a list as a whole, a table of tags, what lies in the payload part | **cannot be changed yet** |

Elements of a list are added and taken out:

```json
{"sno": 4080,
 "add": [{"like": "arStrings[szLabel=<label>]", "set": {"szLabel": "<new>", "szText": "A new text"}}],
 "remove": ["arStrings[szLabel=<other>]"]}
```

A new element is a copy of the one named by `like`, with the fields of `set` changed; it goes to
the list's end. Of one record's changes `add` comes first, then `set`, then `remove`; each names the
elements as they stand by then.

What cannot be done is left out and named in the log; the rest is done.

## Rules

1. Of two mods that give the same file, the later one wins. The log counts such files.
2. A record given as `base/meta/<id>` wins over the same record in a combined file (03 S6).
3. A payload given for a SNO that shares another's (03 S3) is used for that SNO alone.
4. A texture's small levels lie in `base/paylow/<id>`: a mod that changes `base/payload/<id>` alone
   leaves them as they were.
5. Patches are made over the whole files, those of all mods; of two changes of one field the later
   one wins.
6. What the engine works out once and keeps on disk is kept apart for every set of mods (by the
   folders' names, order, and their files' sizes and times). Models and films made without mods
   serve too while the mods change no files and only records that tell in neither (`mods.gd`
   `NOT_IN_MODELS`: texts, powers, quests, balance tables ...). The kept files of the two sets of
   mods used last stay (rule `mods.kept_sets`), older ones are taken away. The attribute table and the file index
   in `user://index/` are always made from the game without mods.

## Where it is done

`Storage::add_overlay` (`core/src/storage.h`): every read by path goes through `Storage::read`, so
records, textures, models, sounds and texts need nothing of their own. `viewer/mods.gd` reads the
folders; `viewer/game.gd` lays them after the game is opened.

Patches are made in `SnoStore::record` (`core/src/game/sno_store.h`, `patch.h`) on the record's own
bytes, so what reads a record sees them, in C++ and in the scripts alike. What searches the files'
bytes without `record` does not (`SwStorage::prefabs_naming`).

Checked on the game: `viewer/checks/check_mods.gd`.
