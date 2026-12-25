#include "lz4.h"

namespace sw {

void lz4_decode_block(const uint8_t *data, size_t size, Bytes &out, size_t limit) {
	Reader r(data, size, "lz4 block");
	auto ext_len = [&](size_t base) {
		size_t n = base;
		if (base == 15) {
			uint8_t b;
			do {
				b = r.u8();
				n += b;
			} while (b == 255);
		}
		return n;
	};
	while (!r.eof() && out.size() < limit) {
		uint8_t token = r.u8();
		size_t lit = ext_len(token >> 4);
		const uint8_t *p = r.take(lit);
		out.insert(out.end(), p, p + lit);
		if (r.eof()) break;  // the last sequence has literals only
		size_t offset = r.u16le();
		if (offset == 0 || offset > out.size()) r.fail("bad match offset " + std::to_string(offset), r.pos() - 2);
		size_t len = ext_len(token & 15) + 4;
		size_t from = out.size() - offset;
		for (size_t i = 0; i < len; ++i) out.push_back(out[from + i]);  // may overlap: byte by byte
	}
	if (out.size() > limit) out.resize(limit);
}

}  // namespace sw
