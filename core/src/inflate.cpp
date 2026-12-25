#include "inflate.h"

namespace sw {

namespace {

struct NeedInput {};  // the input stopped inside the stream
struct BadData {
	const char *message;
};

class Bits {
public:
	Bits(const uint8_t *data, size_t size) :
			data_(data), size_(size) {}

	uint32_t take(int count) {  // LSB first, as deflate stores its fields
		while (have_ < count) {
			if (pos_ >= size_) {
				throw NeedInput{};
			}
			buffer_ |= uint64_t(data_[pos_++]) << have_;
			have_ += 8;
		}
		uint32_t value = uint32_t(buffer_ & ((uint64_t(1) << count) - 1));
		buffer_ >>= count;
		have_ -= count;
		return value;
	}

	void align() {  // drop the bits left of the current byte
		buffer_ = 0;
		have_ = 0;
	}

	size_t pos() const { return pos_; }
	size_t left() const { return size_ - pos_; }
	const uint8_t *here() const { return data_ + pos_; }
	void skip(size_t count) { pos_ += count; }

	uint8_t byte() {
		if (pos_ >= size_) {
			throw NeedInput{};
		}
		return data_[pos_++];
	}

private:
	const uint8_t *data_;
	size_t size_;
	size_t pos_ = 0;
	uint64_t buffer_ = 0;
	int have_ = 0;
};

// A canonical Huffman code: how many codes of each length, and the symbols in code order.
struct Huffman {
	int16_t count[16] = {};
	int16_t symbol[320] = {};

	void build(const uint8_t *lengths, int n) {
		for (int16_t &c : count) {
			c = 0;
		}
		for (int i = 0; i < n; i++) {
			count[lengths[i]]++;
		}
		count[0] = 0;
		int left = 1;
		for (int len = 1; len < 16; len++) {
			left <<= 1;
			left -= count[len];
			if (left < 0) {
				throw BadData{ "invalid code lengths set" };  // over-subscribed
			}
		}
		int16_t offsets[16];
		offsets[1] = 0;
		for (int len = 1; len < 15; len++) {
			offsets[len + 1] = int16_t(offsets[len] + count[len]);
		}
		for (int i = 0; i < n; i++) {
			if (lengths[i] != 0) {
				symbol[offsets[lengths[i]]++] = int16_t(i);
			}
		}
	}

	int decode(Bits &bits) const {
		int code = 0, first = 0, index = 0;
		for (int len = 1; len < 16; len++) {
			code |= int(bits.take(1));
			int n = count[len];
			if (code - n < first) {
				return symbol[index + (code - first)];
			}
			index += n;
			first += n;
			first <<= 1;
			code <<= 1;
		}
		throw BadData{ "invalid code" };
	}
};

const uint16_t LENGTH_BASE[29] = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
	35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
const uint8_t LENGTH_EXTRA[29] = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
	3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
const uint16_t DIST_BASE[30] = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
	257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
const uint8_t DIST_EXTRA[30] = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
	7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };
const uint8_t CLEN_ORDER[19] = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };

void codes(Bits &bits, std::vector<uint8_t> &out, const Huffman &lit, const Huffman &dist) {
	for (;;) {
		int sym = lit.decode(bits);
		if (sym < 256) {
			out.push_back(uint8_t(sym));
			continue;
		}
		if (sym == 256) {
			return;
		}
		sym -= 257;
		if (sym >= 29) {
			throw BadData{ "invalid literal/length code" };
		}
		size_t length = LENGTH_BASE[sym] + bits.take(LENGTH_EXTRA[sym]);
		int d = dist.decode(bits);
		if (d >= 30) {
			throw BadData{ "invalid distance code" };
		}
		size_t distance = DIST_BASE[d] + bits.take(DIST_EXTRA[d]);
		if (distance > out.size()) {
			throw BadData{ "invalid distance too far back" };
		}
		size_t from = out.size() - distance;
		for (size_t i = 0; i < length; i++) {
			out.push_back(out[from + i]);
		}
	}
}

void stored(Bits &bits, std::vector<uint8_t> &out) {
	bits.align();
	uint32_t len = bits.byte();
	len |= uint32_t(bits.byte()) << 8;
	uint32_t nlen = bits.byte();
	nlen |= uint32_t(bits.byte()) << 8;
	if (len != (~nlen & 0xFFFF)) {
		throw BadData{ "invalid stored block lengths" };
	}
	size_t here = len < bits.left() ? len : bits.left();
	out.insert(out.end(), bits.here(), bits.here() + here);
	bits.skip(here);
	if (here < len) {
		throw NeedInput{};
	}
}

struct FixedCodes {
	Huffman lit, dist;
	FixedCodes() {
		uint8_t lengths[288];
		for (int i = 0; i < 288; i++) {
			lengths[i] = i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8;
		}
		lit.build(lengths, 288);
		for (int i = 0; i < 30; i++) {
			lengths[i] = 5;
		}
		dist.build(lengths, 30);
	}
};

void fixed_codes(Bits &bits, std::vector<uint8_t> &out) {
	static FixedCodes fixed;  // built once, safely when several threads read archives at a time
	codes(bits, out, fixed.lit, fixed.dist);
}

void dynamic_codes(Bits &bits, std::vector<uint8_t> &out) {
	int nlen = int(bits.take(5)) + 257;
	int ndist = int(bits.take(5)) + 1;
	int ncode = int(bits.take(4)) + 4;
	if (nlen > 286 || ndist > 30) {
		throw BadData{ "too many length or distance symbols" };
	}
	uint8_t lengths[320] = {};
	for (int i = 0; i < ncode; i++) {
		lengths[CLEN_ORDER[i]] = uint8_t(bits.take(3));
	}
	Huffman clen;
	clen.build(lengths, 19);
	int index = 0;
	while (index < nlen + ndist) {
		int sym = clen.decode(bits);
		if (sym < 16) {
			lengths[index++] = uint8_t(sym);
			continue;
		}
		uint8_t value = 0;
		int repeat;
		if (sym == 16) {
			if (index == 0) {
				throw BadData{ "invalid bit length repeat" };
			}
			value = lengths[index - 1];
			repeat = 3 + int(bits.take(2));
		} else if (sym == 17) {
			repeat = 3 + int(bits.take(3));
		} else {
			repeat = 11 + int(bits.take(7));
		}
		if (index + repeat > nlen + ndist) {
			throw BadData{ "invalid bit length repeat" };
		}
		while (repeat--) {
			lengths[index++] = value;
		}
	}
	if (lengths[256] == 0) {
		throw BadData{ "invalid code -- missing end-of-block" };
	}
	Huffman lit, dist;
	lit.build(lengths, nlen);
	dist.build(lengths + nlen, ndist);
	codes(bits, out, lit, dist);
}

uint32_t adler32(const std::vector<uint8_t> &data) {
	uint32_t a = 1, b = 0;
	size_t i = 0, n = data.size();
	while (i < n) {
		size_t stop = i + 5552 < n ? i + 5552 : n;  // no overflow before the modulo
		for (; i < stop; i++) {
			a += data[i];
			b += a;
		}
		a %= 65521;
		b %= 65521;
	}
	return (b << 16) | a;
}

}  // namespace

InflateResult zlib_inflate(const uint8_t *data, size_t size, size_t expected_out) {
	InflateResult result;
	result.out.reserve(expected_out);
	Bits bits(data, size);
	try {
		uint32_t cmf = bits.byte();
		uint32_t flg = bits.byte();
		if (((cmf << 8) | flg) % 31 != 0) {
			throw BadData{ "incorrect header check" };
		}
		if ((cmf & 0x0F) != 8) {
			throw BadData{ "unknown compression method" };
		}
		if ((cmf >> 4) > 7) {
			throw BadData{ "invalid window size" };
		}
		if (flg & 0x20) {
			throw BadData{ "need dictionary" };
		}
		bool last = false;
		while (!last) {
			last = bits.take(1) != 0;
			uint32_t type = bits.take(2);
			if (type == 0) {
				stored(bits, result.out);
			} else if (type == 1) {
				fixed_codes(bits, result.out);
			} else if (type == 2) {
				dynamic_codes(bits, result.out);
			} else {
				throw BadData{ "invalid block type" };
			}
		}
		bits.align();
		uint32_t check = 0;
		for (int i = 0; i < 4; i++) {
			check = (check << 8) | bits.byte();
		}
		if (check != adler32(result.out)) {
			throw BadData{ "incorrect data check" };
		}
		result.eof = true;
		result.consumed = bits.pos();
	} catch (const NeedInput &) {
		result.eof = false;
		result.consumed = bits.pos();
	} catch (const BadData &bad) {
		result.error = bad.message;
	}
	return result;
}

}  // namespace sw
