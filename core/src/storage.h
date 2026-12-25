// A game folder opened for reading: .build.info, build config, local storage, encoding and TVFS
// put together, so files can be read by path (docs/01 and docs/02).
#pragma once

#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>

#include "config.h"
#include "encoding.h"
#include "local_storage.h"
#include "tvfs.h"

namespace sw {

struct StorageOptions {
	bool expand_nested = true;  // T6: read nested manifests (vfs-N) into the path map
};

// What a mod's folder laid over the game gave (Storage::add_overlay), paths as normalized.
struct OverlayReport {
	size_t files = 0;
	std::vector<std::string> unknown;   // the game has no file of this path: a new one, or a wrong name
	std::vector<std::string> replaced;  // a folder laid over before gave this path too; this one's stays
};

class Storage {
public:
	// Opens <game_dir> (the folder holding .build.info and Data/). Throws on failure.
	explicit Storage(const std::string &game_dir, StorageOptions opt = {});

	const std::map<std::string, std::string> &build_row() const { return build_row_; }
	const KeyValueConfig &build_config() const { return config_; }
	LocalStorage &local() { return *local_; }
	// The encoding table (content key -> encoding key), 100 MB decoded: read when first asked for.
	// Files are read by path through the encoding keys of the path table, so a game run never asks.
	const Encoding &encoding();

	// Paths are compared lower-case with '/' separators; '\' in a query is accepted.
	static std::string normalize(const std::string &path);
	bool exists(const std::string &path) const {
		const std::string p = normalize(path);
		return overlay_.count(p) != 0 || row_of(p) != nullptr;
	}
	// Lays a folder on disk over the game's files: <folder>/base/meta/123 is read in place of the
	// game's base/meta/123. Of several folders the one laid last wins. The game's own folder is
	// only read. Not guarded: called after opening, before other threads read. What was read
	// before (a SnoStore and what it keeps) does not change by it.
	OverlayReport add_overlay(const std::string &folder);
	bool overlaid(const std::string &path) const { return overlay_.count(normalize(path)) != 0; }
	size_t overlay_count() const { return overlay_.size(); }
	// The game's own file of a path (its path as normalized), none when it has no such file; and
	// how many it has. An overlay does not show in either.
	std::optional<TvfsFile> find(const std::string &path) const;
	size_t file_count() const { return rows_.size(); }
	// Every path that can be read; one only an overlay has comes last, without spans.
	void for_each_path(const std::function<void(const std::string &, const TvfsFile &)> &fn) const;

	Bytes read(const std::string &path);           // throws NotFoundError, FormatError, EncryptedError
	Bytes read_ekey(const uint8_t *ekey9, size_t expected_size = 0);
	Bytes read_ckey(const uint8_t *ckey16);         // through the encoding table

	size_t nested_manifests() const { return nested_read_; }

private:
	Bytes read_config_pair(const std::string &key);  // a "ckey ekey" config entry, decoded
	void add_manifest(const Bytes &data, const std::string &prefix, int depth);

	std::string dir_;
	StorageOptions opt_;
	std::map<std::string, std::string> build_row_;
	KeyValueConfig config_;
	std::unique_ptr<LocalStorage> local_;
	std::unique_ptr<Encoding> encoding_;
	std::unordered_map<Key9, std::string, Key9Hash> nested_;  // EKey of a vfs-N manifest -> its config name
	// The path table, a million files in the game: one row a file, sorted by its normalized path,
	// the paths in one block of text and the spans in one list (as a map of strings it held some
	// hundreds of MB for as long as the game ran).
	struct FileRow {
		uint32_t name_at = 0, name_len = 0, span_at = 0, span_n = 0;
	};
	const FileRow *row_of(const std::string &normalized) const;
	void sort_rows();
	std::vector<char> names_;
	std::vector<FileRow> rows_;
	std::vector<TvfsSpan> spans_;
	std::unordered_map<std::string, std::string> overlay_;  // normalized path -> file on disk (UTF-8)
	size_t nested_read_ = 0;
	std::mutex encoding_lock_;  // the table is made at the first question; taken before LocalStorage's read lock
};

}  // namespace sw
