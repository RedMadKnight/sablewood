#include "bcn.h"

#include <algorithm>
#include <cstring>

#include "bc6h_tables.h"
#include "bc7_tables.h"

namespace sw::bcn {

size_t block_bytes(Kind k) { return k == Kind::BC1 || k == Kind::BC4 ? 8 : 16; }

namespace {

uint16_t u16(const uint8_t *p) { return uint16_t(p[0] | p[1] << 8); }

void rgb565(uint16_t c, int &r, int &g, int &b) {
	r = (c >> 11) & 31, g = (c >> 5) & 63, b = c & 31;
	r = r << 3 | r >> 2, g = g << 2 | g >> 4, b = b << 3 | b >> 2;
}

// The colour half of BC1/BC2/BC3. `four` forces the 4-colour mode (BC2, BC3).
void color_block(const uint8_t *p, uint8_t out[64], bool four) {
	uint16_t c0 = u16(p), c1 = u16(p + 2);
	int pal[4][4];
	rgb565(c0, pal[0][0], pal[0][1], pal[0][2]);
	rgb565(c1, pal[1][0], pal[1][1], pal[1][2]);
	pal[0][3] = pal[1][3] = 255;
	if (four || c0 > c1) {
		for (int i = 0; i < 3; ++i) {
			pal[2][i] = (2 * pal[0][i] + pal[1][i]) / 3;
			pal[3][i] = (pal[0][i] + 2 * pal[1][i]) / 3;
		}
		pal[2][3] = pal[3][3] = 255;
	} else {
		for (int i = 0; i < 3; ++i) pal[2][i] = (pal[0][i] + pal[1][i]) / 2, pal[3][i] = 0;
		pal[2][3] = 255, pal[3][3] = 0;
	}
	uint32_t idx = uint32_t(p[4]) | uint32_t(p[5]) << 8 | uint32_t(p[6]) << 16 | uint32_t(p[7]) << 24;
	for (int i = 0; i < 16; ++i) {
		const int *c = pal[(idx >> (2 * i)) & 3];
		for (int k = 0; k < 4; ++k) out[i * 4 + k] = uint8_t(c[k]);
	}
}

// The 8-byte interpolated single-channel block of BC3/BC4/BC5: writes channel `ch`.
void alpha_block(const uint8_t *p, uint8_t out[64], int ch) {
	int a0 = p[0], a1 = p[1];
	int pal[8] = {a0, a1};
	if (a0 > a1) {
		for (int i = 1; i < 7; ++i) pal[i + 1] = ((7 - i) * a0 + i * a1) / 7;
	} else {
		for (int i = 1; i < 5; ++i) pal[i + 1] = ((5 - i) * a0 + i * a1) / 5;
		pal[6] = 0, pal[7] = 255;
	}
	uint64_t bits = 0;
	for (int i = 0; i < 6; ++i) bits |= uint64_t(p[2 + i]) << (8 * i);
	for (int i = 0; i < 16; ++i) out[i * 4 + ch] = uint8_t(pal[(bits >> (3 * i)) & 7]);
}

// ---- BC7 ----

struct Bits {
	const uint8_t *p;
	unsigned pos = 0;
	unsigned get(unsigned n) {
		unsigned v = 0;
		for (unsigned i = 0; i < n; ++i, ++pos) v |= unsigned((p[pos >> 3] >> (pos & 7)) & 1) << i;
		return v;
	}
};

struct Mode {
	int subsets, partition_bits, rotation_bits, index_sel_bits, color_bits, alpha_bits, endpoint_pbits, shared_pbits,
		index_bits, index2_bits;
};
constexpr Mode MODES[8] = {
	{3, 4, 0, 0, 4, 0, 1, 0, 3, 0}, {2, 6, 0, 0, 6, 0, 0, 1, 3, 0}, {3, 6, 0, 0, 5, 0, 0, 0, 2, 0},
	{2, 6, 0, 0, 7, 0, 1, 0, 2, 0}, {1, 0, 2, 1, 5, 6, 0, 0, 2, 3}, {1, 0, 2, 0, 7, 8, 0, 0, 2, 2},
	{1, 0, 0, 0, 7, 7, 1, 0, 4, 0}, {2, 6, 0, 0, 5, 5, 1, 0, 2, 0},
};
constexpr int W2[4] = {0, 21, 43, 64};
constexpr int W3[8] = {0, 9, 18, 27, 37, 46, 55, 64};
constexpr int W4[16] = {0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64};

const int *weights(int bits) { return bits == 2 ? W2 : bits == 3 ? W3 : W4; }
int interp(int e0, int e1, int w) { return ((64 - w) * e0 + w * e1 + 32) >> 6; }
int expand(int v, int bits) { return bits >= 8 ? v : (v << (8 - bits)) | (v >> (2 * bits - 8)); }

void bc7_block(const uint8_t *p, uint8_t out[64]) {
	int m = 0;
	while (m < 8 && !(p[0] & (1 << m))) ++m;
	if (m == 8) {  // reserved: transparent black
		std::memset(out, 0, 64);
		return;
	}
	const Mode &md = MODES[m];
	Bits b{p};
	b.get(unsigned(m + 1));
	int partition = int(b.get(unsigned(md.partition_bits)));
	int rotation = int(b.get(unsigned(md.rotation_bits)));
	int index_sel = int(b.get(unsigned(md.index_sel_bits)));

	const int ns = md.subsets, ne = ns * 2;
	int ep[6][4] = {};
	for (int ch = 0; ch < 3; ++ch)
		for (int e = 0; e < ne; ++e) ep[e][ch] = int(b.get(unsigned(md.color_bits)));
	for (int e = 0; e < ne; ++e) ep[e][3] = md.alpha_bits ? int(b.get(unsigned(md.alpha_bits))) : 255;

	int cbits = md.color_bits, abits = md.alpha_bits;
	if (md.endpoint_pbits || md.shared_pbits) {
		int pb[6];
		if (md.endpoint_pbits) {
			for (int e = 0; e < ne; ++e) pb[e] = int(b.get(1));
		} else {
			for (int s = 0; s < ns; ++s) pb[2 * s] = pb[2 * s + 1] = int(b.get(1));
		}
		for (int e = 0; e < ne; ++e) {
			for (int ch = 0; ch < 3; ++ch) ep[e][ch] = ep[e][ch] << 1 | pb[e];
			if (abits) ep[e][3] = ep[e][3] << 1 | pb[e];
		}
		++cbits;
		if (abits) ++abits;
	}
	for (int e = 0; e < ne; ++e) {
		for (int ch = 0; ch < 3; ++ch) ep[e][ch] = expand(ep[e][ch], cbits);
		if (abits) ep[e][3] = expand(ep[e][3], abits);
	}

	auto subset_of = [&](int i) { return ns == 1 ? 0 : int(bc7::PARTITION[ns - 1][partition][i]); };
	auto is_anchor = [&](int i) {
		if (i == 0) return true;
		for (int s = 1; s < ns; ++s)
			if (bc7::ANCHOR[ns - 1][partition][s] == i) return true;
		return false;
	};

	int idx[16], idx2[16] = {};
	for (int i = 0; i < 16; ++i) idx[i] = int(b.get(unsigned(md.index_bits - (is_anchor(i) ? 1 : 0))));
	if (md.index2_bits)
		for (int i = 0; i < 16; ++i) idx2[i] = int(b.get(unsigned(md.index2_bits - (i == 0 ? 1 : 0))));

	for (int i = 0; i < 16; ++i) {
		int s = subset_of(i);
		const int *e0 = ep[2 * s], *e1 = ep[2 * s + 1];
		int c[4];
		if (md.index2_bits) {
			int ci = index_sel ? idx2[i] : idx[i], ai = index_sel ? idx[i] : idx2[i];
			int cb = index_sel ? md.index2_bits : md.index_bits, ab = index_sel ? md.index_bits : md.index2_bits;
			for (int ch = 0; ch < 3; ++ch) c[ch] = interp(e0[ch], e1[ch], weights(cb)[ci]);
			c[3] = interp(e0[3], e1[3], weights(ab)[ai]);
		} else {
			const int *w = weights(md.index_bits);
			for (int ch = 0; ch < 4; ++ch) c[ch] = interp(e0[ch], e1[ch], w[idx[i]]);
		}
		if (rotation) std::swap(c[3], c[rotation - 1]);
		for (int k = 0; k < 4; ++k) out[i * 4 + k] = uint8_t(c[k]);
	}
}

}  // namespace

void decode_block(Kind k, const uint8_t *p, uint8_t out[64]) {
	switch (k) {
		case Kind::BC1: color_block(p, out, false); break;
		case Kind::BC2:
			color_block(p + 8, out, true);
			for (int i = 0; i < 16; ++i) {
				int a = (p[i / 2] >> (4 * (i & 1))) & 15;
				out[i * 4 + 3] = uint8_t(a * 17);
			}
			break;
		case Kind::BC3:
			color_block(p + 8, out, true);
			alpha_block(p, out, 3);
			break;
		case Kind::BC4:
			alpha_block(p, out, 0);
			for (int i = 0; i < 16; ++i) out[i * 4 + 1] = out[i * 4 + 2] = out[i * 4], out[i * 4 + 3] = 255;
			break;
		case Kind::BC5:
			alpha_block(p, out, 0);
			alpha_block(p + 8, out, 1);
			for (int i = 0; i < 16; ++i) out[i * 4 + 2] = 0, out[i * 4 + 3] = 255;
			break;
		case Kind::BC7: bc7_block(p, out); break;
	}
}

void decode_image(Kind k, const uint8_t *data, size_t pitch, uint32_t width, uint32_t height, uint8_t *rgba) {
	const size_t bb = block_bytes(k);
	const uint32_t bw = (width + 3) / 4, bh = (height + 3) / 4;
	uint8_t px[64];
	for (uint32_t by = 0; by < bh; ++by)
		for (uint32_t bx = 0; bx < bw; ++bx) {
			decode_block(k, data + by * pitch + bx * bb, px);
			for (uint32_t y = 0; y < 4; ++y) {
				uint32_t yy = by * 4 + y;
				if (yy >= height) break;
				for (uint32_t x = 0; x < 4; ++x) {
					uint32_t xx = bx * 4 + x;
					if (xx >= width) break;
					std::memcpy(rgba + (size_t(yy) * width + xx) * 4, px + (y * 4 + x) * 4, 4);
				}
			}
		}
}

float half_to_float(uint16_t h) {
	uint32_t sign = uint32_t(h & 0x8000) << 16, e = (h >> 10) & 31, m = h & 0x3FF, bits;
	if (e == 0) {
		if (m == 0) {
			bits = sign;
		} else {  // subnormal: normalise
			e = 127 - 15 + 1;
			while (!(m & 0x400)) m <<= 1, --e;
			bits = sign | e << 23 | (m & 0x3FF) << 13;
		}
	} else if (e == 31) {
		bits = sign | 0x7F800000u | m << 13;
	} else {
		bits = sign | (e + 127 - 15) << 23 | m << 13;
	}
	float f;
	std::memcpy(&f, &bits, 4);
	return f;
}

namespace {

int sign_extend(int v, int bits) { return v & (1 << (bits - 1)) ? v | ~((1 << bits) - 1) : v; }

int bc6h_unquantize(int c, int bits, bool sgn) {
	if (sgn) {
		if (bits >= 16) return c;
		bool neg = c < 0;
		if (neg) c = -c;
		int u = c == 0 ? 0 : c >= (1 << (bits - 1)) - 1 ? 0x7FFF : ((c << 15) + 0x4000) >> (bits - 1);
		return neg ? -u : u;
	}
	if (bits >= 15) return c;
	if (c == 0) return 0;
	if (c == (1 << bits) - 1) return 0xFFFF;
	return ((c << 16) + 0x8000) >> bits;
}

uint16_t bc6h_finish(int c, bool sgn) {
	if (sgn) {
		int m = c < 0 ? ((-c) * 31) >> 5 : (c * 31) >> 5;
		return uint16_t((c < 0 ? 0x8000 : 0) | m);
	}
	return uint16_t((c * 31) >> 6);
}

}  // namespace

void decode_bc6h_block(const uint8_t *p, bool sgn, float out[64]) {
	Bits b{p};
	unsigned mode = b.get(2);
	if (mode > 1) mode |= b.get(3) << 2;
	int mi = bc6h::MODE_INDEX[mode];
	auto fail = [&] {
		for (int i = 0; i < 16; ++i) out[i * 4] = out[i * 4 + 1] = out[i * 4 + 2] = 0, out[i * 4 + 3] = 1;
	};
	if (mi < 0) return fail();
	const bc6h::ModeInfo &info = bc6h::MODES[mi];
	const auto &layout = bc6h::LAYOUT[mi];
	// e[end point][channel]: end points A0, B0, A1, B1
	int e[4][3] = {};
	int shape = 0;
	const unsigned header = info.regions ? 82 : 65;
	while (b.pos < header) {
		unsigned at = b.pos;
		if (!b.get(1)) continue;
		const bc6h::Bit &d = layout[at];
		if (d.field == bc6h::D) {
			shape |= 1 << d.bit;
		} else if (d.field >= bc6h::RW && d.field <= bc6h::BZ) {
			int f = d.field - bc6h::RW;  // channel * 4 + end point
			e[f % 4][f / 4] |= 1 << d.bit;
		} else {
			return fail();
		}
	}
	const int ne = info.regions ? 4 : 2;
	for (int ch = 0; ch < 3; ++ch) {
		const int pa = info.prec[0][ch], pd = info.prec[1][ch];
		if (sgn) e[0][ch] = sign_extend(e[0][ch], pa);
		if (sgn || info.transformed)
			for (int k = 1; k < ne; ++k) e[k][ch] = sign_extend(e[k][ch], pd);
		if (info.transformed) {
			const int mask = (1 << pa) - 1;
			for (int k = 1; k < ne; ++k) {
				e[k][ch] = (e[k][ch] + e[0][ch]) & mask;
				if (sgn) e[k][ch] = sign_extend(e[k][ch], pa);
			}
		}
		for (int k = 0; k < ne; ++k) e[k][ch] = bc6h_unquantize(e[k][ch], pa, sgn);
	}
	const int *w = info.regions ? W3 : W4;
	for (int i = 0; i < 16; ++i) {
		bool anchor = i == 0 || (info.regions && bc7::ANCHOR[1][shape][1] == i);
		unsigned n = info.index_bits - (anchor ? 1 : 0);
		if (b.pos + n > 128) return fail();
		int idx = int(b.get(n));
		int r = info.regions ? bc7::PARTITION[1][shape][i] : 0;
		for (int ch = 0; ch < 3; ++ch) {
			int c = (e[2 * r][ch] * (64 - w[idx]) + e[2 * r + 1][ch] * w[idx] + 32) >> 6;
			out[i * 4 + ch] = half_to_float(bc6h_finish(c, sgn));
		}
		out[i * 4 + 3] = 1;
	}
}

void decode_bc6h_image(const uint8_t *data, size_t pitch, uint32_t width, uint32_t height, bool sgn, float *rgba) {
	const uint32_t bw = (width + 3) / 4, bh = (height + 3) / 4;
	float px[64];
	for (uint32_t by = 0; by < bh; ++by)
		for (uint32_t bx = 0; bx < bw; ++bx) {
			decode_bc6h_block(data + by * pitch + bx * 16, sgn, px);
			for (uint32_t y = 0; y < 4 && by * 4 + y < height; ++y)
				for (uint32_t x = 0; x < 4 && bx * 4 + x < width; ++x)
					std::memcpy(rgba + (size_t(by * 4 + y) * width + bx * 4 + x) * 4, px + (y * 4 + x) * 4, 16);
		}
}

}  // namespace sw::bcn
