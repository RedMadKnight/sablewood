// The encoding table: content key (CKey, MD5 of the decoded file) to encoding key (EKey) (docs/01, E1-E3).
#pragma once

#include <optional>

#include "bytes.h"

namespace sw {

struct EncodingEntry {
	uint64_t content_size = 0;
	Bytes ekey;  // the first (preferred) encoding key
	size_t ekey_count = 0;
};

class Encoding {
public:
	explicit Encoding(Bytes decoded);  // the BLTE-decoded file; throws FormatError

	std::optional<EncodingEntry> find(const uint8_t *ckey) const;
	size_t page_count() const { return ckey_pages_; }
	size_t entry_count() const;  // walks every page (slow, for checks)

private:
	Bytes d_;
	uint8_t ckey_size_ = 16, ekey_size_ = 16;
	size_t page_size_ = 0, ckey_pages_ = 0;
	size_t index_at_ = 0, pages_at_ = 0;
};

}  // namespace sw
