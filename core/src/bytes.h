// Bounds-checked reading of little- and big-endian values, and the error types of the core.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <functional>
#include <stdexcept>
#include <string>
#include <vector>

namespace sw {

using Bytes = std::vector<uint8_t>;

// Data does not match the expected layout.
struct FormatError : std::runtime_error {
	using std::runtime_error::runtime_error;
};

// A BLTE block is encrypted with a key we do not have (content not yet released).
struct EncryptedError : FormatError {
	std::string key_name;  // hex of the 8-byte key name, as stored
	EncryptedError(const std::string &msg, std::string key) : FormatError(msg), key_name(std::move(key)) {}
};

// A file is not in the storage.
struct NotFoundError : std::runtime_error {
	using std::runtime_error::runtime_error;
};

std::string to_hex(const uint8_t *p, size_t n);
Bytes from_hex(const std::string &s);  // throws FormatError on odd length or bad digits

inline uint16_t rd_u16le(const uint8_t *p) { return uint16_t(p[0] | p[1] << 8); }
inline uint32_t rd_u32le(const uint8_t *p) { return uint32_t(p[0]) | uint32_t(p[1]) << 8 | uint32_t(p[2]) << 16 | uint32_t(p[3]) << 24; }
inline uint16_t rd_u16be(const uint8_t *p) { return uint16_t(p[0] << 8 | p[1]); }
inline uint32_t rd_u24be(const uint8_t *p) { return uint32_t(p[0]) << 16 | uint32_t(p[1]) << 8 | p[2]; }
inline uint32_t rd_u32be(const uint8_t *p) { return uint32_t(p[0]) << 24 | uint32_t(p[1]) << 16 | uint32_t(p[2]) << 8 | p[3]; }
inline uint64_t rd_be(const uint8_t *p, size_t n) {
	uint64_t v = 0;
	for (size_t i = 0; i < n; ++i) v = v << 8 | p[i];
	return v;
}

// A cursor over a byte range. Every read checks the end and throws FormatError with the offset.
class Reader {
public:
	Reader(const uint8_t *data, size_t size, std::string what = "data") : d_(data), n_(size), what_(std::move(what)) {}
	explicit Reader(const Bytes &b, std::string what = "data") : Reader(b.data(), b.size(), std::move(what)) {}

	size_t pos() const { return pos_; }
	size_t size() const { return n_; }
	size_t left() const { return n_ - pos_; }
	bool eof() const { return pos_ >= n_; }
	const uint8_t *data() const { return d_; }
	const uint8_t *here() const { return d_ + pos_; }

	void seek(size_t p) {
		if (p > n_) fail("seek past end", p);
		pos_ = p;
	}
	void skip(size_t k) { need(k), pos_ += k; }
	const uint8_t *take(size_t k) {
		need(k);
		const uint8_t *p = d_ + pos_;
		pos_ += k;
		return p;
	}
	uint8_t u8() { return *take(1); }
	uint16_t u16le() { return rd_u16le(take(2)); }
	uint32_t u32le() { return rd_u32le(take(4)); }
	int32_t i32le() { return int32_t(u32le()); }
	uint16_t u16be() { return rd_u16be(take(2)); }
	uint32_t u24be() { return rd_u24be(take(3)); }
	uint32_t u32be() { return rd_u32be(take(4)); }
	uint64_t be(size_t k) { return rd_be(take(k), k); }

	[[noreturn]] void fail(const std::string &msg, size_t at) const {
		throw FormatError(what_ + ": " + msg + " at offset " + std::to_string(at));
	}

private:
	void need(size_t k) const {
		if (k > n_ - pos_) fail("unexpected end (need " + std::to_string(k) + " bytes)", pos_);
	}
	const uint8_t *d_;
	size_t n_;
	size_t pos_ = 0;
	std::string what_;
};

// The first 9 bytes of an encoding key: what local index files and TVFS store.
using Key9 = std::array<uint8_t, 9>;
inline Key9 key9(const uint8_t *p) {
	Key9 k;
	std::memcpy(k.data(), p, 9);
	return k;
}
struct Key9Hash {
	size_t operator()(const Key9 &k) const noexcept {
		uint64_t h = 1469598103934665603ull;
		for (uint8_t b : k) h = (h ^ b) * 1099511628211ull;
		return size_t(h);
	}
};

Bytes read_file(const std::string &path);  // throws NotFoundError when missing

}  // namespace sw
