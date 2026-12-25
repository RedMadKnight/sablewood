// The text files that say which build is installed: .build.info and the build config (docs/01, C1-C2).
#pragma once

#include <map>
#include <string>
#include <vector>

#include "bytes.h"

namespace sw {

// .build.info: a table separated by '|'. The first row names the columns as "Name!TYPE:size";
// cells are looked up by Name only.
struct BuildInfo {
	std::vector<std::map<std::string, std::string>> rows;
	static BuildInfo parse(const std::string &text);
	// The row with Active = 1 (the first row when no column says so). Throws FormatError when empty.
	const std::map<std::string, std::string> &active() const;
};

// A build or CDN config: lines "key = value value ...", '#' starts a comment.
struct KeyValueConfig {
	std::map<std::string, std::vector<std::string>> values;
	static KeyValueConfig parse(const std::string &text);
	const std::vector<std::string> *get(const std::string &key) const;
	std::string first(const std::string &key) const;  // "" when missing
};

// Data/config/<k0k1>/<k2k3>/<key> under the game folder.
std::string config_path(const std::string &game_dir, const std::string &key_hex);

}  // namespace sw
