#include "vorbis_pcm.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <stdexcept>
#include <thread>

namespace sw::game {
namespace {

constexpr double PI = 3.14159265358979323846;

[[noreturn]] void bad(const char *what) { throw std::runtime_error(std::string("vorbis: ") + what); }

int ilog(uint32_t v) {
	int n = 0;
	while (v) { ++n; v >>= 1; }
	return n;
}

// Bits of a packet, the lowest first. Past the end it gives zeros and says so (a packet may end early: what is not there is silence).
struct Bits {
	const uint8_t *p;
	size_t bits, at = 0;
	bool over = false;
	Bits(const uint8_t *d, size_t n) : p(d), bits(n * 8) {}
	uint32_t get(int n) {
		if (at + size_t(n) > bits) { over = true; at = bits; return 0; }
		uint32_t v = 0;
		for (int got = 0; got < n;) {
			int off = int(at & 7), take = std::min(8 - off, n - got);
			v |= uint32_t((p[at >> 3] >> off) & ((1u << take) - 1)) << got;
			got += take;
			at += size_t(take);
		}
		return v;
	}
	// up to 16 bits without moving on; zeros past the end
	uint32_t peek(int n) const {
		uint32_t v = 0;
		size_t byte = at >> 3, size = bits >> 3;
		for (int i = 0; i < 4; ++i)
			if (byte + size_t(i) < size) v |= uint32_t(p[byte + size_t(i)]) << (8 * i);
		return (v >> (at & 7)) & ((1u << n) - 1);
	}
};

float float32_unpack(uint32_t x) {
	double m = double(x & 0x1fffff);
	if (x & 0x80000000u) m = -m;
	return float(std::ldexp(m, int((x & 0x7fe00000u) >> 21) - 788));
}

struct Codebook {
	static constexpr int FAST = 10;
	int dim = 0, entries = 0;
	std::vector<uint8_t> lengths;
	std::vector<int32_t> fast;                                 // the next FAST bits -> entry * 64 + length, or -1
	struct Long { uint32_t code; int length, entry; };         // codes longer than FAST, as they are read (lowest bit first)
	std::vector<Long> longs;
	std::vector<float> values;                                 // entries * dim, when it stands for vectors
	int only = -1;                                             // the one entry of a book with a single code

	void read(Bits &b) {
		if (b.get(24) != 0x564342) bad("codebook sync");
		dim = int(b.get(16));
		entries = int(b.get(24));
		lengths.assign(size_t(entries), 0);
		if (b.get(1)) {
			int cur = 0, len = int(b.get(5)) + 1;
			while (cur < entries) {
				int n = int(b.get(ilog(uint32_t(entries - cur))));
				if (cur + n > entries || len > 32 || b.over) bad("ordered lengths");
				std::fill_n(lengths.begin() + cur, n, uint8_t(len));
				cur += n;
				++len;
			}
		} else {
			bool sparse = b.get(1) != 0;
			for (auto &l : lengths)
				if (!sparse || b.get(1)) l = uint8_t(b.get(5) + 1);
		}
		codes();
		int type = int(b.get(4));
		if (type == 0) return;
		if (type > 2 || dim == 0) bad("codebook lookup");
		float low = float32_unpack(b.get(32)), step = float32_unpack(b.get(32));
		int value_bits = int(b.get(4)) + 1;
		bool sequence = b.get(1) != 0;
		int64_t many = int64_t(entries) * dim;
		if (type == 1) {
			many = int64_t(std::floor(std::pow(double(entries), 1.0 / dim)));
			auto power = [&](int64_t v) { double r = 1; for (int i = 0; i < dim; ++i) r *= double(v); return r; };
			while (power(many + 1) <= entries) ++many;
			while (many > 0 && power(many) > entries) --many;
		}
		std::vector<uint32_t> mult(static_cast<size_t>(many));
		for (auto &m : mult) m = b.get(value_bits);
		if (b.over) bad("codebook cut short");
		values.assign(size_t(entries) * size_t(dim), 0.0f);
		for (int e = 0; e < entries; ++e) {
			float last = 0;
			int64_t div = 1;
			for (int i = 0; i < dim; ++i) {
				int64_t off = type == 1 ? (e / div) % many : int64_t(e) * dim + i;
				float v = float(mult[size_t(off)]) * step + low + last;
				if (sequence) last = v;
				values[size_t(e) * size_t(dim) + size_t(i)] = v;
				div *= many;
				if (div > entries) div = int64_t(entries) + 1;
			}
		}
	}

	// The codes: each entry takes the lowest free one of its length.
	void codes() {
		fast.assign(size_t(1) << FAST, -1);
		uint32_t next[33] = {};
		int used = 0, last = -1;
		for (int e = 0; e < entries; ++e)
			if (lengths[size_t(e)]) { ++used; last = e; }
		if (used == 1) { only = last; return; }
		bool first = true;
		for (int e = 0; e < entries; ++e) {
			int len = lengths[size_t(e)];
			if (!len) continue;
			uint32_t code;
			if (first) {
				code = 0;
				for (int i = 1; i <= len; ++i) next[i] = 1u << (32 - i);
				first = false;
			} else {
				int z = len;
				while (z > 0 && !next[z]) --z;
				if (z == 0) bad("codebook overfull");
				code = next[z];
				next[z] = 0;
				for (int y = len; y > z; --y) next[y] = code + (1u << (32 - y));
			}
			uint32_t turned = 0;      // the code stands from the highest bit; the packet has its first bit lowest
			for (int i = 0; i < len; ++i) turned |= ((code >> (31 - i)) & 1u) << i;
			if (len <= FAST) {
				for (uint32_t k = turned; k < (1u << FAST); k += 1u << len) fast[k] = e * 64 + len;
			} else {
				longs.push_back({turned, len, e});
			}
		}
		std::sort(longs.begin(), longs.end(), [](const Long &x, const Long &y) { return x.length < y.length; });
		// by their first FAST bits, so that few are looked at
		starts.assign((size_t(1) << FAST) + 1, 0);
		std::stable_sort(longs.begin(), longs.end(), [](const Long &x, const Long &y) { return (x.code & ((1u << FAST) - 1)) < (y.code & ((1u << FAST) - 1)); });
		for (auto &l : longs) ++starts[(l.code & ((1u << FAST) - 1)) + 1];
		for (size_t i = 1; i < starts.size(); ++i) starts[i] += starts[i - 1];
	}
	std::vector<uint32_t> starts;

	int entry(Bits &b) const {
		if (only >= 0) { b.get(lengths[size_t(only)]); return b.over ? -1 : only; }
		uint32_t head = b.peek(FAST);
		int32_t f = fast[head];
		if (f >= 0) {
			b.get(f & 63);
			return b.over ? -1 : f >> 6;
		}
		if (starts.empty()) return -1;
		uint32_t low = b.peek(16), high = 0;
		if (b.at + 16 < b.bits) {
			Bits more = b;
			more.at += 16;
			high = more.peek(16);
		}
		uint32_t all = low | (high << 16);
		for (uint32_t i = starts[head]; i < starts[head + 1]; ++i) {
			const Long &l = longs[i];
			uint32_t mask = l.length == 32 ? 0xffffffffu : (1u << l.length) - 1;
			if ((all & mask) == l.code) {
				b.get(l.length);
				return b.over ? -1 : l.entry;
			}
		}
		b.over = true;
		return -1;
	}
	const float *vector(int e) const { return &values[size_t(e) * size_t(dim)]; }
};

struct Floor {
	std::vector<int> part_class, dims, subs, master, xs, order, low, high;
	std::vector<std::vector<int>> books;
	int mult = 1;

	void read(Bits &b, size_t book_count) {
		if (b.get(16) != 1) bad("floor type");
		int parts = int(b.get(5)), most = -1;
		for (int i = 0; i < parts; ++i) { part_class.push_back(int(b.get(4))); most = std::max(most, part_class.back()); }
		for (int c = 0; c <= most; ++c) {
			dims.push_back(int(b.get(3)) + 1);
			subs.push_back(int(b.get(2)));
			master.push_back(subs.back() ? int(b.get(8)) : -1);
			books.emplace_back();
			for (int k = 0; k < (1 << subs.back()); ++k) books.back().push_back(int(b.get(8)) - 1);
			if (master.back() >= int(book_count)) bad("floor book");
			for (int k : books.back()) if (k >= int(book_count)) bad("floor book");
		}
		mult = int(b.get(2)) + 1;
		int range = int(b.get(4));
		xs = {0, 1 << range};
		for (int c : part_class)
			for (int k = 0; k < dims[size_t(c)]; ++k) xs.push_back(int(b.get(range)));
		order.resize(xs.size());
		for (size_t i = 0; i < xs.size(); ++i) order[i] = int(i);
		std::sort(order.begin(), order.end(), [&](int x, int y) { return xs[size_t(x)] < xs[size_t(y)]; });
		low.assign(xs.size(), 0);
		high.assign(xs.size(), 1);
		for (size_t i = 2; i < xs.size(); ++i)
			for (size_t j = 0; j < i; ++j) {
				if (xs[j] < xs[i] && xs[j] > xs[size_t(low[i])]) low[i] = int(j);
				if (xs[j] > xs[i] && xs[j] < xs[size_t(high[i])]) high[i] = int(j);
			}
	}

	// The heights as they stand in the packet; false: the channel is silent.
	bool heights(Bits &b, const std::vector<Codebook> &all, std::vector<int> &y) const {
		static const int RANGES[4] = {256, 128, 86, 64};
		if (!b.get(1) || b.over) return false;
		int wide = ilog(uint32_t(RANGES[mult - 1] - 1));
		y.clear();
		y.push_back(int(b.get(wide)));
		y.push_back(int(b.get(wide)));
		for (int c : part_class) {
			int bits = subs[size_t(c)], value = 0;
			if (bits) value = all[size_t(master[size_t(c)])].entry(b);
			if (b.over) return false;
			for (int k = 0; k < dims[size_t(c)]; ++k) {
				int book = books[size_t(c)][size_t(value & ((1 << bits) - 1))];
				value >>= bits;
				y.push_back(book >= 0 ? all[size_t(book)].entry(b) : 0);
				if (b.over) return false;
			}
		}
		return true;
	}

	static int point(int x0, int y0, int x1, int y1, int x) {
		int dy = y1 - y0, off = std::abs(dy) * (x - x0) / (x1 - x0);
		return dy < 0 ? y0 - off : y0 + off;
	}

	void apply(std::vector<int> y, float *out, int n, const float *table) const {
		static const int RANGES[4] = {256, 128, 86, 64};
		int range = RANGES[mult - 1];
		std::vector<char> used(xs.size(), 0);
		used[0] = used[1] = 1;
		for (size_t i = 2; i < xs.size(); ++i) {
			size_t l = size_t(low[i]), h = size_t(high[i]);
			int guess = point(xs[l], y[l], xs[h], y[h], xs[i]), v = y[i];
			int up = range - guess, down = guess, room = 2 * std::min(up, down);
			if (v) {
				used[l] = used[h] = used[i] = 1;
				if (v >= room) y[i] = up > down ? v - down + guess : guess - v + up - 1;
				else y[i] = v & 1 ? guess - (v + 1) / 2 : guess + v / 2;
			} else {
				y[i] = guess;
			}
		}
		int lx = 0, ly = std::clamp(y[0], 0, range - 1) * mult;
		for (size_t k = 1; k < order.size(); ++k) {
			size_t i = size_t(order[k]);
			if (!used[i]) continue;
			int hx = xs[i], hy = std::clamp(y[i], 0, range - 1) * mult;
			line(lx, ly, hx, hy, out, n, table);
			lx = hx;
			ly = hy;
		}
		for (int x = lx; x < n; ++x) out[x] *= table[ly];
	}

	static void line(int x0, int y0, int x1, int y1, float *out, int n, const float *table) {
		int dy = y1 - y0, adx = x1 - x0, base = dy / adx, step = dy < 0 ? base - 1 : base + 1;
		int ady = std::abs(dy) - std::abs(base) * adx, err = 0, y = y0;
		for (int x = x0; x < x1 && x < n; ++x) {
			if (x > x0) {
				err += ady;
				if (err >= adx) { err -= adx; y += step; } else y += base;
			}
			out[x] *= table[y];
		}
	}
};

struct Residue {
	int type = 0, begin = 0, end = 0, part = 1, classes = 1, book = 0;
	std::vector<std::array<int, 8>> books;

	void read(Bits &b, size_t count) {
		type = int(b.get(16));
		if (type > 2) bad("residue type");
		begin = int(b.get(24));
		end = int(b.get(24));
		part = int(b.get(24)) + 1;
		classes = int(b.get(6)) + 1;
		book = int(b.get(8));
		std::vector<int> set;
		for (int i = 0; i < classes; ++i) {
			int v = int(b.get(3));
			if (b.get(1)) v |= int(b.get(5)) << 3;
			set.push_back(v);
		}
		for (int v : set) {
			std::array<int, 8> one{};
			for (int k = 0; k < 8; ++k) one[size_t(k)] = v & (1 << k) ? int(b.get(8)) : -1;
			for (int k : one) if (k >= int(count)) bad("residue book");
			books.push_back(one);
		}
		if (book >= int(count)) bad("residue book");
	}

	void decode(Bits &b, const std::vector<Codebook> &all, std::vector<float *> &into, const std::vector<char> &silent, int n) const {
		if (type == 2) {
			if (std::all_of(silent.begin(), silent.end(), [](char c) { return c != 0; })) return;
			size_t ch = into.size();
			std::vector<float> woven(size_t(n) * ch, 0.0f);
			std::vector<float *> one = {woven.data()};
			run(b, all, one, {0}, n * int(ch), 1);
			for (size_t c = 0; c < ch; ++c)
				for (int i = 0; i < n; ++i) into[c][i] += woven[size_t(i) * ch + c];
			return;
		}
		run(b, all, into, silent, n, type);
	}

	void run(Bits &b, const std::vector<Codebook> &all, std::vector<float *> &into, const std::vector<char> &silent, int n, int how) const {
		int from = std::min(begin, n), to = std::min(end, n), parts = (to - from) / part;
		if (parts <= 0) return;
		const Codebook &cb = all[size_t(book)];
		int words = cb.dim;
		size_t ch = into.size();
		std::vector<std::vector<int>> kinds(ch, std::vector<int>(size_t(parts + words), 0));
		for (int pass = 0; pass < 8; ++pass) {
			for (int p = 0; p < parts;) {
				if (pass == 0)
					for (size_t c = 0; c < ch; ++c) {
						if (silent[c]) continue;
						int e = cb.entry(b);
						if (e < 0) return;
						for (int i = words - 1; i >= 0; --i) { kinds[c][size_t(p + i)] = e % classes; e /= classes; }
					}
				for (int i = 0; i < words && p < parts; ++i, ++p)
					for (size_t c = 0; c < ch; ++c) {
						if (silent[c]) continue;
						int k = books[size_t(kinds[c][size_t(p)])][size_t(pass)];
						if (k < 0) continue;
						const Codebook &v = all[size_t(k)];
						if (v.values.empty()) bad("residue book without values");
						float *out = into[c] + from + p * part;
						if (how == 0) {
							int step = part / v.dim;
							for (int s = 0; s < step; ++s) {
								int e = v.entry(b);
								if (e < 0) return;
								const float *f = v.vector(e);
								for (int d = 0; d < v.dim; ++d) out[s + d * step] += f[d];
							}
						} else {
							for (int s = 0; s < part;) {
								int e = v.entry(b);
								if (e < 0) return;
								const float *f = v.vector(e);
								for (int d = 0; d < v.dim && s < part; ++d) out[s++] += f[d];
							}
						}
					}
			}
		}
	}
};

struct Mapping {
	std::vector<std::pair<int, int>> pairs;      // magnitude, angle
	std::vector<int> mux, floor, residue;
	void read(Bits &b, int channels, size_t floors, size_t residues) {
		if (b.get(16) != 0) bad("mapping type");
		int subs = b.get(1) ? int(b.get(4)) + 1 : 1;
		if (b.get(1)) {
			int steps = int(b.get(8)) + 1, wide = ilog(uint32_t(channels - 1));
			for (int i = 0; i < steps; ++i) {
				int m = int(b.get(wide)), a = int(b.get(wide));
				if (m == a || m >= channels || a >= channels) bad("coupling");
				pairs.push_back({m, a});
			}
		}
		if (b.get(2)) bad("mapping reserved");
		mux.assign(size_t(channels), 0);
		if (subs > 1) for (auto &m : mux) { m = int(b.get(4)); if (m >= subs) bad("mux"); }
		for (int i = 0; i < subs; ++i) {
			b.get(8);
			floor.push_back(int(b.get(8)));
			residue.push_back(int(b.get(8)));
			if (floor.back() >= int(floors) || residue.back() >= int(residues)) bad("submap");
		}
	}
};

// The inverse MDCT of n/2 lines to n samples, by a complex FFT of n/4 points.
struct Imdct {
	int n = 0;
	std::vector<float> c, s;      // the turns of exp(-2 pi i (k + 1/4) / n)
	std::vector<float> wc, ws;    // the FFT's
	std::vector<int> rev;
	std::vector<float> re, im;
	void make(int size) {
		n = size;
		int q = n / 4;
		c.resize(size_t(q)); s.resize(size_t(q)); wc.resize(size_t(q / 2 + 1)); ws.resize(size_t(q / 2 + 1)); rev.resize(size_t(q)); re.resize(size_t(q)); im.resize(size_t(q));
		for (int k = 0; k < q; ++k) { double a = 2 * PI * (k + 0.25) / n; c[size_t(k)] = float(std::cos(a)); s[size_t(k)] = float(std::sin(a)); }
		for (int k = 0; k <= q / 2; ++k) { double a = 2 * PI * k / q; wc[size_t(k)] = float(std::cos(a)); ws[size_t(k)] = float(std::sin(a)); }
		int bits = ilog(uint32_t(q)) - 1;
		for (int i = 0; i < q; ++i) { int r = 0; for (int b = 0; b < bits; ++b) if (i & (1 << b)) r |= 1 << (bits - 1 - b); rev[size_t(i)] = r; }
	}
	void run(const float *x, float *out) {
		int q = n / 4, h = n / 2;
		for (int k = 0; k < q; ++k) {
			float a = x[2 * k], b = x[h - 1 - 2 * k];
			size_t r = size_t(rev[size_t(k)]), i = size_t(k);
			re[r] = a * c[i] + b * s[i];
			im[r] = b * c[i] - a * s[i];
		}
		for (int len = 2; len <= q; len <<= 1) {
			int half = len / 2, step = q / len;
			for (int i = 0; i < q; i += len)
				for (int j = 0; j < half; ++j) {
					float wr = wc[size_t(j * step)], wi = -ws[size_t(j * step)];
					size_t u = size_t(i + j), v = u + size_t(half);
					float tr = re[v] * wr - im[v] * wi, ti = re[v] * wi + im[v] * wr;
					re[v] = re[u] - tr; im[v] = im[u] - ti;
					re[u] += tr; im[u] += ti;
				}
		}
		mid.resize(size_t(h));
		for (int k = 0; k < q; ++k) {
			size_t i = size_t(k);
			float a = re[i] * c[i] + im[i] * s[i], b = im[i] * c[i] - re[i] * s[i];
			mid[size_t(2 * k)] = a;
			mid[size_t(h - 1 - 2 * k)] = -b;
		}
		place(out);
	}
	std::vector<float> mid;
	void place(float *out) const {
		int q = n / 4, h = n / 2;
		// u[i] (i < n/2) = sum x[k] cos(pi / h (i + 1/2)(k + 1/2)), the DCT-IV; out[j] = u[j + n/4], odd round n/2, even round 0
		for (int j = 0; j < n; ++j) {
			int i = j + q;
			out[j] = i < h ? mid[size_t(i)] : i < n ? -mid[size_t(n - 1 - i)] : -mid[size_t(i - n)];
		}
	}
};

// The packets of the first logical stream.
std::vector<std::vector<uint8_t>> packets_of(const uint8_t *d, size_t len, int64_t &frames) {
	std::vector<std::vector<uint8_t>> out;
	std::vector<uint8_t> cur;
	frames = -1;
	size_t at = 0;
	while (at + 27 <= len) {
		if (std::memcmp(d + at, "OggS", 4) != 0) bad("no page");
		int64_t g = 0;
		for (int i = 7; i >= 0; --i) g = int64_t((uint64_t(g) << 8) | d[at + 6 + size_t(i)]);
		size_t segs = d[at + 26], body = at + 27 + segs;
		if (body > len) break;
		for (size_t i = 0; i < segs; ++i) {
			size_t n = d[at + 27 + i];
			if (body + n > len) return out;
			cur.insert(cur.end(), d + body, d + body + n);
			body += n;
			if (n < 255) { out.push_back(std::move(cur)); cur.clear(); }
		}
		if (g >= 0) frames = g;
		at = body;
	}
	return out;
}

struct Decoder {
	int channels = 0, rate = 0, size[2] = {0, 0};
	std::vector<Codebook> books;
	std::vector<Floor> floors;
	std::vector<Residue> residues;
	std::vector<Mapping> maps;
	struct Mode { int big, map; };
	std::vector<Mode> modes;
	Imdct turn[2];
	std::vector<float> slope[2];
	float table[256 * 4 + 1];
	std::vector<std::vector<float>> last;      // the second half of the block before, windowed by the next
	int last_n = 0;

	void head(const std::vector<uint8_t> &p) {
		if (p.size() < 30 || p[0] != 1 || std::memcmp(p.data() + 1, "vorbis", 6) != 0) bad("no identification header");
		channels = p[11];
		rate = int(p[12] | p[13] << 8 | p[14] << 16 | p[15] << 24);
		size[0] = 1 << (p[28] & 15);
		size[1] = 1 << (p[28] >> 4);
		if (channels < 1 || channels > 8 || rate <= 0 || size[0] < 64 || size[1] > 8192 || size[0] > size[1]) bad("identification header");
		for (int k = 0; k < 2; ++k) {
			turn[k].make(size[k]);
			int h = size[k] / 2;
			slope[k].resize(size_t(h));
			for (int i = 0; i < h; ++i) { double w = std::sin(PI / 2 * (i + 0.5) / h); slope[k][size_t(i)] = float(std::sin(PI / 2 * w * w)); }
		}
		// floor1_inverse_dB_table: from -140 dB to 0 in 256 steps (the specification lists it; this is its law)
		for (int i = 0; i < 256; ++i) table[i] = float(std::exp(std::log(1.0649863e-07) * (255 - i) / 255.0));
		for (int i = 256; i < 1025; ++i) table[i] = 1.0f;
		last.assign(size_t(channels), std::vector<float>(size_t(size[1] / 2), 0.0f));
	}
	void setup(const std::vector<uint8_t> &p) {
		if (p.size() < 8 || p[0] != 5) bad("no setup header");
		Bits b(p.data() + 7, p.size() - 7);
		books.resize(b.get(8) + 1);
		for (auto &c : books) c.read(b);
		for (int i = int(b.get(6)) + 1; i > 0; --i) if (b.get(16)) bad("time domain");
		floors.resize(b.get(6) + 1);
		for (auto &f : floors) f.read(b, books.size());
		residues.resize(b.get(6) + 1);
		for (auto &r : residues) r.read(b, books.size());
		maps.resize(b.get(6) + 1);
		for (auto &m : maps) m.read(b, channels, floors.size(), residues.size());
		modes.resize(b.get(6) + 1);
		for (auto &m : modes) {
			m.big = int(b.get(1));
			if (b.get(16) || b.get(16)) bad("mode");
			m.map = int(b.get(8));
			if (m.map >= int(maps.size())) bad("mode");
		}
		if (!b.get(1) || b.over) bad("setup framing");
	}
	// One packet's finished samples, channel after channel, added to `out`; how many.
	int packet(const std::vector<uint8_t> &p, std::vector<std::vector<float>> &out) {
		if (p.empty()) return 0;
		Bits b(p.data(), p.size());
		if (b.get(1)) return 0;
		const Mode &mode = modes.at(b.get(ilog(uint32_t(modes.size() - 1))));
		if (mode.big) b.get(2);      // (the neighbours' sizes: known from the blocks themselves)
		int n = size[mode.big], h = n / 2;
		const Mapping &map = maps[size_t(mode.map)];
		std::vector<std::vector<int>> y(static_cast<size_t>(channels));
		std::vector<char> silent(size_t(channels), 0);
		for (int c = 0; c < channels; ++c) silent[size_t(c)] = !floors[size_t(map.floor[size_t(map.mux[size_t(c)])])].heights(b, books, y[size_t(c)]);
		std::vector<char> skip = silent;
		for (auto &[m, a] : map.pairs) if (!skip[size_t(m)] || !skip[size_t(a)]) skip[size_t(m)] = skip[size_t(a)] = 0;
		std::vector<std::vector<float>> spec(size_t(channels), std::vector<float>(size_t(h), 0.0f));
		for (size_t s = 0; s < map.floor.size(); ++s) {
			std::vector<float *> into;
			std::vector<char> off;
			for (int c = 0; c < channels; ++c)
				if (map.mux[size_t(c)] == int(s)) { into.push_back(spec[size_t(c)].data()); off.push_back(skip[size_t(c)]); }
			if (!into.empty()) residues[size_t(map.residue[s])].decode(b, books, into, off, h);
		}
		for (size_t i = map.pairs.size(); i-- > 0;) {
			auto &m = spec[size_t(map.pairs[i].first)], &a = spec[size_t(map.pairs[i].second)];
			for (size_t k = 0; k < m.size(); ++k) {
				float M = m[k], A = a[k];
				if (M > 0) { if (A > 0) a[k] = M - A; else { a[k] = M; m[k] = M + A; } }
				else { if (A > 0) a[k] = M + A; else { a[k] = M; m[k] = M - A; } }
			}
		}
		std::vector<float> wave(static_cast<size_t>(n));
		int small = std::min(n, last_n), give = last_n ? last_n / 4 + n / 4 : 0;
		for (int c = 0; c < channels; ++c) {
			auto &x = spec[size_t(c)];
			if (silent[size_t(c)]) std::fill(x.begin(), x.end(), 0.0f);
			else floors[size_t(map.floor[size_t(map.mux[size_t(c)])])].apply(y[size_t(c)], x.data(), h, table);
			turn[mode.big].run(x.data(), wave.data());
			auto &old = last[size_t(c)];
			if (last_n) {
				// the two blocks lie with their quarters' middles on one another; the smaller one's slope joins them
				const std::vector<float> &w = slope[small == size[1] ? 1 : 0];
				size_t base = out[size_t(c)].size();
				out[size_t(c)].resize(base + size_t(give));
				float *to = out[size_t(c)].data() + base;
				int old0 = 0, new0 = n / 4 - last_n / 4, join = small / 2;      // sample i of the output: old[i], wave[i + new0]
				int from = last_n / 4 - small / 4;                               // where the slope begins
				for (int i = 0; i < give; ++i) {
					if (i < from) to[i] = old[size_t(i + old0)];
					else if (i < from + join) to[i] = old[size_t(i)] * w[size_t(join - 1 - (i - from))] + wave[size_t(i + new0)] * w[size_t(i - from)];
					else to[i] = wave[size_t(i + new0)];
				}
			}
			std::copy(wave.begin() + h, wave.end(), old.begin());
		}
		last_n = n;
		return give;
	}
};

}

bool vorbis_to_stereo(const uint8_t *ogg, size_t len, StereoPcm &out, std::string &err) {
	try {
		int64_t frames = -1;
		auto packets = packets_of(ogg, len, frames);
		if (packets.size() < 4) bad("no packets");
		Decoder d;
		d.head(packets[0]);
		d.setup(packets[2]);
		out.rate = d.rate;
		out.channels = d.channels;
		// A packet needs nothing of the others but the half before it: parts of the stream are decoded side by side, each from one
		// packet early. Kept at a part of their size that cannot overflow, and turned up at the end.
		const float ROOM = 1.0f / 2.4143f;
		const float M = 0.70710678f;
		struct Part { std::vector<int16_t> samples; float top = 0; std::string err; };
		size_t count = packets.size() - 3, hands = std::clamp<size_t>(std::thread::hardware_concurrency() / 2, 1, 8);
		if (count < 200) hands = 1;
		std::vector<Part> parts(hands);
		auto work = [&](size_t which) {
			Part &mine = parts[which];
			try {
				Decoder own = d;
				std::vector<std::vector<float>> got(static_cast<size_t>(own.channels));
				size_t from = 3 + count * which / hands, to = 3 + count * (which + 1) / hands;
				for (size_t i = which ? from - 1 : from; i < to; ++i) {
					for (auto &g : got) g.clear();
					int n = own.packet(packets[i], got);
					for (int k = 0; k < n; ++k) {
						size_t s = size_t(k);
						float l = got[0][s], r = own.channels > 1 ? got[1][s] : l;
						if (own.channels == 6) {
							l += M * (got[2][s] + got[4][s]);
							r += M * (got[2][s] + got[5][s]);
						}
						mine.top = std::max({mine.top, std::fabs(l), std::fabs(r)});
						mine.samples.push_back(int16_t(std::lround(std::clamp(l * ROOM, -1.0f, 1.0f) * 32767.0f)));
						mine.samples.push_back(int16_t(std::lround(std::clamp(r * ROOM, -1.0f, 1.0f) * 32767.0f)));
					}
				}
			} catch (const std::exception &e) {
				mine.err = e.what();
			}
		};
		std::vector<std::thread> threads;
		for (size_t i = 1; i < hands; ++i) threads.emplace_back(work, i);
		work(0);
		for (auto &t : threads) t.join();
		float top = 0;
		for (auto &p : parts) {
			if (!p.err.empty()) throw std::runtime_error(p.err);
			top = std::max(top, p.top);
			out.samples.insert(out.samples.end(), p.samples.begin(), p.samples.end());
			p.samples = {};
		}
		if (frames > 0 && out.samples.size() > size_t(frames) * 2) out.samples.resize(size_t(frames) * 2);
		float k = 1.0f / (ROOM * std::max(1.0f, top));
		for (auto &v : out.samples) v = int16_t(std::clamp(std::lround(float(v) * k), -32767L, 32767L));
		return true;
	} catch (const std::exception &e) {
		err = e.what();
		return false;
	}
}

}
