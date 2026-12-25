#include "png.h"

#include <algorithm>
#include <cstdio>

namespace sw::png {

namespace {

uint32_t crc32(const uint8_t *p, size_t n, uint32_t c = 0) {
	static uint32_t table[256];
	static bool ready = false;
	if (!ready) {
		for (uint32_t i = 0; i < 256; ++i) {
			uint32_t v = i;
			for (int k = 0; k < 8; ++k) v = v & 1 ? 0xEDB88320u ^ (v >> 1) : v >> 1;
			table[i] = v;
		}
		ready = true;
	}
	c = ~c;
	for (size_t i = 0; i < n; ++i) c = table[(c ^ p[i]) & 0xFF] ^ (c >> 8);
	return ~c;
}

void be32(Bytes &b, uint32_t v) {
	for (int s = 24; s >= 0; s -= 8) b.push_back(uint8_t(v >> s));
}

void chunk(Bytes &out, const char *type, const Bytes &data) {
	be32(out, uint32_t(data.size()));
	size_t start = out.size();
	out.insert(out.end(), type, type + 4);
	out.insert(out.end(), data.begin(), data.end());
	be32(out, crc32(out.data() + start, out.size() - start));
}

}  // namespace

Bytes encode_rgba(const uint8_t *rgba, uint32_t width, uint32_t height) {
	Bytes raw;  // filter byte 0 before every row
	raw.reserve(size_t(height) * (size_t(width) * 4 + 1));
	for (uint32_t y = 0; y < height; ++y) {
		raw.push_back(0);
		raw.insert(raw.end(), rgba + size_t(y) * width * 4, rgba + size_t(y + 1) * width * 4);
	}
	Bytes z = {0x78, 0x01};  // zlib header, stored blocks
	uint32_t a = 1, b = 0;
	for (uint8_t v : raw) a = (a + v) % 65521, b = (b + a) % 65521;
	for (size_t pos = 0; pos < raw.size() || pos == 0;) {
		size_t n = std::min<size_t>(65535, raw.size() - pos);
		bool last = pos + n >= raw.size();
		z.push_back(last ? 1 : 0);
		z.push_back(uint8_t(n)), z.push_back(uint8_t(n >> 8));
		z.push_back(uint8_t(~n)), z.push_back(uint8_t(~n >> 8));
		z.insert(z.end(), raw.begin() + long(pos), raw.begin() + long(pos + n));
		pos += n;
		if (last) break;
	}
	be32(z, b << 16 | a);

	Bytes out = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};
	Bytes ihdr;
	be32(ihdr, width), be32(ihdr, height);
	ihdr.push_back(8), ihdr.push_back(6), ihdr.push_back(0), ihdr.push_back(0), ihdr.push_back(0);
	chunk(out, "IHDR", ihdr);
	chunk(out, "IDAT", z);
	chunk(out, "IEND", {});
	return out;
}

void write_rgba(const std::string &path, const uint8_t *rgba, uint32_t width, uint32_t height) {
	Bytes b = encode_rgba(rgba, width, height);
	FILE *f = std::fopen(path.c_str(), "wb");
	if (!f) throw NotFoundError("cannot write " + path);
	size_t n = std::fwrite(b.data(), 1, b.size(), f);
	std::fclose(f);
	if (n != b.size()) throw FormatError("short write to " + path);
}

}  // namespace sw::png
