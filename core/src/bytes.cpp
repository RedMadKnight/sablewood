#include "bytes.h"

#include <cstdio>

namespace sw {

std::string to_hex(const uint8_t *p, size_t n) {
	static const char *digits = "0123456789abcdef";
	std::string s(n * 2, '0');
	for (size_t i = 0; i < n; ++i) {
		s[2 * i] = digits[p[i] >> 4];
		s[2 * i + 1] = digits[p[i] & 15];
	}
	return s;
}

static int hex_digit(char c) {
	if (c >= '0' && c <= '9') return c - '0';
	if (c >= 'a' && c <= 'f') return c - 'a' + 10;
	if (c >= 'A' && c <= 'F') return c - 'A' + 10;
	return -1;
}

Bytes from_hex(const std::string &s) {
	if (s.size() % 2) throw FormatError("hex string of odd length: " + s);
	Bytes out(s.size() / 2);
	for (size_t i = 0; i < out.size(); ++i) {
		int hi = hex_digit(s[2 * i]), lo = hex_digit(s[2 * i + 1]);
		if (hi < 0 || lo < 0) throw FormatError("bad hex digit in: " + s);
		out[i] = uint8_t(hi << 4 | lo);
	}
	return out;
}

Bytes read_file(const std::string &path) {
	FILE *f = std::fopen(path.c_str(), "rb");
	if (!f) throw NotFoundError("cannot open " + path);
	Bytes out;
	uint8_t buf[1 << 16];
	size_t k;
	while ((k = std::fread(buf, 1, sizeof buf, f)) > 0) out.insert(out.end(), buf, buf + k);
	std::fclose(f);
	return out;
}

}  // namespace sw
