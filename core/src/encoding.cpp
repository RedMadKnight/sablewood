#include "encoding.h"

namespace sw {

Encoding::Encoding(Bytes decoded) : d_(std::move(decoded)) {
	Reader r(d_, "encoding");
	if (d_.size() < 0x16 || d_[0] != 'E' || d_[1] != 'N') r.fail("missing EN signature", 0);
	r.skip(2);
	uint8_t version = r.u8();
	if (version != 1) r.fail("version " + std::to_string(version), 2);
	ckey_size_ = r.u8();
	ekey_size_ = r.u8();
	page_size_ = size_t(r.u16be()) * 1024;
	r.u16be();  // EKey spec page size
	ckey_pages_ = r.u32be();
	r.u32be();  // EKey spec page count
	r.u8();     // flags
	uint32_t espec_size = r.u32be();
	if (ckey_size_ == 0 || ekey_size_ == 0 || page_size_ == 0) r.fail("zero key or page size", 3);
	r.skip(espec_size);
	index_at_ = r.pos();
	r.skip(ckey_pages_ * (size_t(ckey_size_) + 16));  // page index: first key + MD5 of the page
	pages_at_ = r.pos();
	r.skip(ckey_pages_ * page_size_);
}

std::optional<EncodingEntry> Encoding::find(const uint8_t *ckey) const {
	const size_t ie = size_t(ckey_size_) + 16;
	// Binary search for the last page whose first key <= ckey.
	size_t lo = 0, hi = ckey_pages_;
	while (lo < hi) {
		size_t mid = (lo + hi) / 2;
		if (std::memcmp(d_.data() + index_at_ + mid * ie, ckey, ckey_size_) <= 0) lo = mid + 1;
		else hi = mid;
	}
	if (lo == 0) return std::nullopt;
	size_t page = lo - 1;
	const uint8_t *p = d_.data() + pages_at_ + page * page_size_, *end = p + page_size_;
	while (p + 6 + ckey_size_ <= end) {
		uint8_t count = p[0];
		if (count == 0) break;
		size_t esize = 6 + size_t(ckey_size_) + size_t(count) * ekey_size_;
		if (p + esize > end) throw FormatError("encoding: entry runs past its page");
		if (std::memcmp(p + 6, ckey, ckey_size_) == 0) {
			EncodingEntry e;
			e.content_size = rd_be(p + 1, 5);
			e.ekey.assign(p + 6 + ckey_size_, p + 6 + ckey_size_ + ekey_size_);
			e.ekey_count = count;
			return e;
		}
		p += esize;
	}
	return std::nullopt;
}

size_t Encoding::entry_count() const {
	size_t n = 0;
	for (size_t page = 0; page < ckey_pages_; ++page) {
		const uint8_t *p = d_.data() + pages_at_ + page * page_size_, *end = p + page_size_;
		while (p + 6 + ckey_size_ <= end && p[0]) {
			p += 6 + size_t(ckey_size_) + size_t(p[0]) * ekey_size_;
			++n;
		}
	}
	return n;
}

}  // namespace sw
