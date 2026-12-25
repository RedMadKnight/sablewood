// TVFS: the manifest that names the files of a build (docs/02_tvfs.md, T1-T6).
#pragma once

#include <functional>
#include <string>
#include <vector>

#include "bytes.h"

namespace sw {

struct TvfsSpan {
	Key9 ekey{};
	uint32_t content_offset = 0;  // where this span sits in the file
	uint32_t content_size = 0;
};

struct TvfsFile {
	std::string path;  // as joined from the path table ('/' between parts)
	std::vector<TvfsSpan> spans;
};

struct TvfsHeader {
	uint8_t version = 0, header_size = 0, ekey_size = 0, pkey_size = 0;
	uint32_t flags = 0;
	uint32_t path_offset = 0, path_size = 0, vfs_offset = 0, vfs_size = 0, cft_offset = 0, cft_size = 0;
	uint16_t max_depth = 0;
	uint32_t espec_offset = 0, espec_size = 0;
};

// Parses a decoded TVFS file and calls `sink` for every file. Throws FormatError.
TvfsHeader tvfs_parse(const Bytes &data, const std::function<void(TvfsFile &&)> &sink);

}  // namespace sw
