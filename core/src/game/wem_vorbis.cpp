// Wwise RIFF/RIFX Vorbis (.wem) -> standard Ogg Vorbis, after ww2ogg's algorithm
// (BSD-3-Clause, see THIRD_PARTY.md) and the Vorbis/OGG specification. The codebooks Wwise strips are supplied by the caller
// (packed_codebooks_aoTuV_603.bin); they are data, not code from the game.
#include "wem_vorbis.h"
#include "codebooks_aoTuV_603.h"
#include <cstring>
#include <string>

namespace sw::game {
namespace {

static int ilog(uint32_t v) { int n = 0; while (v) { n++; v >>= 1; } return n; }

static uint32_t crc32_update(uint32_t crc, const uint8_t *p, size_t n) {
	for (size_t i = 0; i < n; i++) {
		crc ^= uint32_t(p[i]) << 24;
		for (int b = 0; b < 8; b++)
			crc = (crc & 0x80000000u) ? (crc << 1) ^ 0x04c11db7u : (crc << 1);
	}
	return crc;
}

// LSB-first bit reader over an in-memory buffer.
struct BitReader {
	const uint8_t *p;
	size_t len;
	size_t bit;   // total bits read
	bool fail;

	BitReader(const uint8_t *p_, size_t len_) : p(p_), len(len_), bit(0), fail(false) {}

	uint32_t read(int n) {
		uint32_t v = 0;
		for (int i = 0; i < n; i++) {
			size_t byte = bit >> 3, off = bit & 7;
			if (byte >= len) { fail = true; return v; }
			v |= uint32_t((p[byte] >> off) & 1) << i;
			bit++;
		}
		return v;
	}
};

// LSB-first bit writer into a byte buffer.
struct BitWriter {
	std::vector<uint8_t> out;
	size_t bit;

	BitWriter() : bit(0) {}

	void write(uint32_t v, int n) {
		for (int i = 0; i < n; i++) {
			size_t byte = bit >> 3, off = bit & 7;
			if (byte >= out.size()) out.push_back(0);
			if ((v >> i) & 1) out[byte] |= uint8_t(1) << off;
			bit++;
		}
	}
	void byte_align() { while (bit & 7) write(0, 1); }
};

struct Codebooks {
	std::vector<uint8_t> data;
	std::vector<uint32_t> offs;

	bool load(const uint8_t *p, size_t n, std::string &err) {
		if (n < 4) { err = "codebook file too small"; return false; }
		uint32_t table = p[n - 4] | (uint32_t(p[n - 3]) << 8) | (uint32_t(p[n - 2]) << 16) | (uint32_t(p[n - 1]) << 24);
		if (table >= n) { err = "bad codebook table pointer"; return false; }
		data.assign(p, p + table);
		for (size_t i = table; i + 4 <= n; i += 4)
			offs.push_back(p[i] | (uint32_t(p[i + 1]) << 8) | (uint32_t(p[i + 2]) << 16) | (uint32_t(p[i + 3]) << 24));
		return true;
	}

	size_t count() const { return offs.empty() ? 0 : offs.size() - 1; }

	bool rebuild(uint32_t idx, BitWriter &w, std::string &err) const {
		if (idx >= count()) { err = "invalid codebook id"; return false; }
		const uint8_t *cb = data.data() + offs[idx];
		size_t size = offs[idx + 1] - offs[idx];
		BitReader r(cb, size);

		uint32_t dim = r.read(4), entries = r.read(14);
		w.write(0x564342, 24);   // "BCV"
		w.write(dim, 16);
		w.write(entries, 24);

		uint32_t ordered = r.read(1);
		w.write(ordered, 1);
		if (ordered) {
			uint32_t initial = r.read(5);
			w.write(initial, 5);
			uint32_t cur = 0;
			while (cur < entries) {
				uint32_t num = r.read(ilog(entries - cur));
				w.write(num, ilog(entries - cur));
				cur += num;
			}
		} else {
			uint32_t cll = r.read(3), sparse = r.read(1);
			if (cll == 0 || cll > 5) { err = "nonsense codeword length"; return false; }
			w.write(sparse, 1);
			for (uint32_t i = 0; i < entries; i++) {
				bool present = true;
				if (sparse) { present = r.read(1) != 0; w.write(present ? 1 : 0, 1); }
				if (present) { uint32_t len = r.read(cll); w.write(len, 5); }
			}
		}

		uint32_t lookup = r.read(1);
		w.write(lookup, 4);
		if (lookup == 1) {
			uint32_t minv = r.read(32), maxv = r.read(32), vlen = r.read(4), seq = r.read(1);
			w.write(minv, 32); w.write(maxv, 32); w.write(vlen, 4); w.write(seq, 1);
			// book_map_type1_quantvals
			uint32_t vals = 0;
			if (dim != 0) {
				uint32_t bits = ilog(entries);
				vals = entries >> (((bits - 1) * (dim - 1)) / dim);
				for (;;) {
					uint64_t acc = 1, acc1 = 1;
					for (uint32_t j = 0; j < dim; j++) { acc *= vals; acc1 *= (vals + 1); }
					if (acc <= entries && acc1 > entries) break;
					if (acc > entries) vals--; else vals++;
				}
			}
			for (uint32_t j = 0; j < vals; j++) {
				uint32_t v = r.read(vlen + 1);
				w.write(v, vlen + 1);
			}
		}
		if (r.fail) { err = "codebook truncated"; return false; }
		return true;
	}
};

// Ogg page writer.
struct OggWriter {
	BitWriter w;
	uint32_t serial;
	uint32_t seq;
	uint32_t granule;

	OggWriter() : serial(0x5341424c), seq(0), granule(0) {}

	// Flush the current bit stream as one Ogg page.
	void page(uint32_t header_type) {
		w.byte_align();
		std::vector<uint8_t> body = w.out;
		w.out.clear();
		w.bit = 0;

		// build the page (CRC field zeroed), then compute + patch the CRC.
		std::vector<uint8_t> page;
		auto put = [&](const void *d, size_t n) { const uint8_t *b = (const uint8_t *)d; page.insert(page.end(), b, b + n); };
		put("OggS", 4);
		uint8_t ver = 0; put(&ver, 1);
		put(&header_type, 1);
		uint64_t gran = granule;  // granule, little-endian 8B
		put(&gran, 8);
		put(&serial, 4);
		uint32_t s = seq++; put(&s, 4);
		uint32_t crc = 0; put(&crc, 4);
		uint8_t nseg = 0; put(&nseg, 1);

		// lacing values: body split into 255-byte segments (an extra 0 after a full one)
		size_t segs = body.size() / 255 + 1;
		uint8_t nseg_v = uint8_t(segs); page.back() = nseg_v;
		for (size_t i = 0; i < segs; i++) {
			size_t take = body.size() - i * 255;
			uint8_t l = uint8_t(take > 255 ? 255 : take);
			page.push_back(l);
		}
		page.insert(page.end(), body.begin(), body.end());

		uint32_t c = crc32_update(0, page.data(), page.size());
		page[22] = uint8_t(c); page[23] = uint8_t(c >> 8); page[24] = uint8_t(c >> 16); page[25] = uint8_t(c >> 24);

		out.insert(out.end(), page.begin(), page.end());
	}

	std::vector<uint8_t> out;
};

struct Wem {
	const uint8_t *p; size_t len;
	uint16_t channels; uint32_t sample_rate; uint32_t avg_bps;
	uint32_t sample_count;
	uint32_t setup_off, first_audio_off;
	uint32_t blocksize0, blocksize1;
	bool mod_packets, no_granule;
	size_t data_off, data_size;

	Wem(const uint8_t *p_, size_t n) : p(p_), len(n), channels(0), sample_rate(0), avg_bps(0),
		sample_count(0), setup_off(0), first_audio_off(0), blocksize0(0), blocksize1(0),
		mod_packets(false), no_granule(false), data_off(0), data_size(0) {}

	uint16_t r16(size_t o) const { return o + 2 <= len ? uint16_t(p[o] | (p[o + 1] << 8)) : 0; }
	uint32_t r32(size_t o) const { return o + 4 <= len ? p[o] | (uint32_t(p[o + 1]) << 8) | (uint32_t(p[o + 2]) << 16) | (uint32_t(p[o + 3]) << 24) : 0; }

	bool parse(std::string &err) {
		if (len < 12 || memcmp(p, "RIFF", 4)) { err = "missing RIFF"; return false; }
		if (memcmp(p + 8, "WAVE", 4)) { err = "missing WAVE"; return false; }
		uint32_t riff_size = r32(4) + 8;
		size_t fmt_off = 0, fmt_size = 0, vorb_off = 0, vorb_size = 0;
		size_t off = 12;
		while (off + 8 <= riff_size) {
			uint32_t sz = r32(off + 4);
			if (!memcmp(p + off, "fmt ", 4)) { fmt_off = off + 8; fmt_size = sz; }
			else if (!memcmp(p + off, "vorb", 4)) { vorb_off = off + 8; vorb_size = sz; }
			else if (!memcmp(p + off, "data", 4)) { data_off = off + 8; data_size = sz; }
			off += 8 + sz + (sz & 1);
		}
		if (!fmt_off || !data_off) { err = "expected fmt, data"; return false; }

		if (!vorb_off && fmt_size != 0x42) { err = "expected 0x42 fmt if vorb missing"; return false; }
		if (!vorb_off) { vorb_off = fmt_off + 0x18; vorb_size = 0x2A; }
		if (vorb_off + 0x2A > len) { err = "vorb truncated"; return false; }

		if (r16(fmt_off) != 0xFFFF) { err = "bad codec id"; return false; }
		channels = r16(fmt_off + 2);
		sample_rate = r32(fmt_off + 4);
		avg_bps = r32(fmt_off + 8);

		sample_count = r32(vorb_off);
		uint32_t mod_signal = 0;
		if (vorb_size == 0x2A) {
			no_granule = true;
			mod_signal = r32(vorb_off + 4);
			if (mod_signal != 0x4A && mod_signal != 0x4B && mod_signal != 0x69 && mod_signal != 0x70)
				mod_packets = true;
			setup_off = r32(vorb_off + 0x10);
			first_audio_off = r32(vorb_off + 0x14);
			blocksize0 = 1u << p[vorb_off + 0x28];
			blocksize1 = 1u << p[vorb_off + 0x29];
		} else {
			setup_off = r32(vorb_off + 0x18);
			first_audio_off = r32(vorb_off + 0x1C);
			// header triad present for 0x28/0x2C: not handled here (music uses 0x2A)
			if (vorb_size == 0x28 || vorb_size == 0x2C) { err = "header triad unsupported"; return false; }
			blocksize0 = 1u << p[vorb_off + 0x2C];
			blocksize1 = 1u << p[vorb_off + 0x2D];
		}
		return true;
	}
};

} // namespace

std::vector<uint8_t> wem_to_ogg(const uint8_t *wem, size_t wem_len,
	const uint8_t *codebooks, size_t codebooks_len, std::string &err) {
	Wem w(wem, wem_len);
	if (!w.parse(err)) return {};

	Codebooks cb;
	if (!cb.load(codebooks, codebooks_len, err)) return {};

	BitWriter header_bits;
	OggWriter og;
	og.out.reserve(wem_len + 1024);

	// --- identification packet ---
	{
		header_bits.write(1, 8);
		for (char c : std::string("vorbis")) header_bits.write(uint8_t(c), 8);
		header_bits.write(0, 32);
		header_bits.write(w.channels, 8);
		header_bits.write(w.sample_rate, 32);
		header_bits.write(0, 32);
		header_bits.write(w.avg_bps * 8, 32);
		header_bits.write(0, 32);
		header_bits.write(ilog(w.blocksize0) - 1, 4);
		header_bits.write(ilog(w.blocksize1) - 1, 4);
		header_bits.write(1, 1);
		og.w.out = header_bits.out; og.w.bit = header_bits.bit;
		header_bits.out.clear(); header_bits.bit = 0;
		og.page(2);
	}

	// --- comment packet ---
	{
		header_bits.write(3, 8);
		for (char c : std::string("vorbis")) header_bits.write(uint8_t(c), 8);
		static const char vendor[] = "Sablewood";
		header_bits.write(uint32_t(strlen(vendor)), 32);
		for (size_t i = 0; i < strlen(vendor); i++) header_bits.write(uint8_t(vendor[i]), 8);
		header_bits.write(0, 32);
		header_bits.write(1, 1);
		og.w.out = header_bits.out; og.w.bit = header_bits.bit;
		header_bits.out.clear(); header_bits.bit = 0;
		og.page(0);
	}
	std::vector<bool> mode_blockflag;
	int mode_bits = 0;
	{
		size_t setup_pkt = w.data_off + w.setup_off;
		if (setup_pkt + 2 > wem_len || setup_pkt < w.data_off) { err = "setup packet out of range"; return {}; }
		uint16_t setup_size = uint16_t(wem[setup_pkt] | (wem[setup_pkt + 1] << 8));
		size_t setup_body = setup_pkt + 2;
		if (setup_body + setup_size > wem_len) { err = "setup packet size out of range"; return {}; }
		BitReader ss(wem + setup_body, setup_size);

		header_bits.write(5, 8);
		for (char c : std::string("vorbis")) header_bits.write(uint8_t(c), 8);

		uint32_t codebook_count_less1 = ss.read(8);
		uint32_t codebook_count = codebook_count_less1 + 1;
		header_bits.write(codebook_count_less1, 8);
		for (uint32_t i = 0; i < codebook_count; i++) {
			uint32_t id = ss.read(10);
			if (!cb.rebuild(id, header_bits, err)) return {};
		}

		header_bits.write(0, 6); header_bits.write(0, 16);   // time domain transforms: 0

		// floors (always type 1)
		uint32_t floor_count = ss.read(6) + 1;
		header_bits.write(floor_count - 1, 6);
		std::vector<uint32_t> part_class;
		std::vector<uint32_t> class_dim;
		for (uint32_t i = 0; i < floor_count; i++) {
			header_bits.write(1, 16);   // floor type 1
			uint32_t partitions = ss.read(5);
			header_bits.write(partitions, 5);
			part_class.resize(partitions);
			uint32_t max_class = 0;
			for (uint32_t j = 0; j < partitions; j++) {
				uint32_t c = ss.read(4); header_bits.write(c, 4);
				part_class[j] = c; if (c > max_class) max_class = c;
			}
			class_dim.resize(max_class + 1);
			for (uint32_t j = 0; j <= max_class; j++) {
				uint32_t d = ss.read(3); header_bits.write(d, 3);
				class_dim[j] = d + 1;
				uint32_t sub = ss.read(2); header_bits.write(sub, 2);
				if (sub) {
					uint32_t master = ss.read(8); header_bits.write(master, 8);
				}
				for (uint32_t k = 0; k < (1u << sub); k++) {
					uint32_t bk = ss.read(8); header_bits.write(bk, 8);
				}
			}
			uint32_t mult = ss.read(2); header_bits.write(mult, 2);
			uint32_t rangebits = ss.read(4); header_bits.write(rangebits, 4);
			for (uint32_t j = 0; j < partitions; j++)
				for (uint32_t k = 0; k < class_dim[part_class[j]]; k++) {
					uint32_t x = ss.read(rangebits); header_bits.write(x, rangebits);
				}
		}

		// residues
		uint32_t residue_count = ss.read(6) + 1;
		header_bits.write(residue_count - 1, 6);
		for (uint32_t i = 0; i < residue_count; i++) {
			uint32_t type = ss.read(2); header_bits.write(type, 16);
			uint32_t begin = ss.read(24), end = ss.read(24), psz = ss.read(24), cls = ss.read(6), cbook = ss.read(8);
			header_bits.write(begin, 24); header_bits.write(end, 24); header_bits.write(psz, 24);
			header_bits.write(cls, 6); header_bits.write(cbook, 8);
			uint32_t classifications = cls + 1;
			std::vector<uint32_t> cascade(classifications);
			for (uint32_t j = 0; j < classifications; j++) {
				uint32_t low = ss.read(3); header_bits.write(low, 3);
				uint32_t bitflag = ss.read(1); header_bits.write(bitflag, 1);
				uint32_t high = 0;
				if (bitflag) { high = ss.read(5); header_bits.write(high, 5); }
				cascade[j] = high * 8 + low;
			}
			for (uint32_t j = 0; j < classifications; j++)
				for (int k = 0; k < 8; k++)
					if (cascade[j] & (1 << k)) {
						uint32_t bk = ss.read(8); header_bits.write(bk, 8);
					}
		}

		// mappings
		uint32_t mapping_count = ss.read(6) + 1;
		header_bits.write(mapping_count - 1, 6);
		for (uint32_t i = 0; i < mapping_count; i++) {
			header_bits.write(0, 16);   // mapping type 0
			uint32_t submaps_flag = ss.read(1); header_bits.write(submaps_flag, 1);
			uint32_t submaps = 1;
			if (submaps_flag) { uint32_t sl = ss.read(4); submaps = sl + 1; header_bits.write(sl, 4); }
			uint32_t square = ss.read(1); header_bits.write(square, 1);
			if (square) {
				uint32_t steps = ss.read(8) + 1; header_bits.write(steps - 1, 8);
				int il = ilog(w.channels - 1);
				for (uint32_t j = 0; j < steps; j++) {
					uint32_t mag = ss.read(il), ang = ss.read(il);
					header_bits.write(mag, il); header_bits.write(ang, il);
				}
			}
			uint32_t reserved = ss.read(2); header_bits.write(reserved, 2);
			if (submaps > 1)
				for (uint32_t j = 0; j < w.channels; j++) { uint32_t mux = ss.read(4); header_bits.write(mux, 4); }
			for (uint32_t j = 0; j < submaps; j++) {
				uint32_t tc = ss.read(8); header_bits.write(tc, 8);
				uint32_t fn = ss.read(8); header_bits.write(fn, 8);
				uint32_t rn = ss.read(8); header_bits.write(rn, 8);
			}
		}

		// modes
		uint32_t mode_count = ss.read(6) + 1;
		header_bits.write(mode_count - 1, 6);
		mode_bits = ilog(mode_count - 1);
		mode_blockflag.resize(mode_count);
		for (uint32_t i = 0; i < mode_count; i++) {
			uint32_t bf = ss.read(1); header_bits.write(bf, 1);
			mode_blockflag[i] = bf != 0;
			header_bits.write(0, 16); header_bits.write(0, 16);   // windowtype, transformtype = 0
			uint32_t mapping = ss.read(8); header_bits.write(mapping, 8);
		}
		header_bits.write(1, 1);   // framing
		if ((ss.bit + 7) / 8 != setup_size) { err = "setup header size mismatch"; return {}; }
		og.w.out = header_bits.out; og.w.bit = header_bits.bit;
		header_bits.out.clear(); header_bits.bit = 0;
		og.page(0);
	}

	// --- audio packets ---
	{
		size_t data_end = w.data_off + w.data_size;
		if (data_end > wem_len) data_end = wem_len;   // streamed .wem: the rest is outside this file
		size_t off = w.data_off + w.first_audio_off;
		bool prev_blockflag = false;
		uint32_t granule_pos = 0, prev_blocksize = 0;
		bool first_packet = true;

		while (off < data_end) {
			if (off + 2 > data_end) { err = "packet header out of range"; return {}; }
			uint16_t size; uint32_t granule; size_t payload;
			if (w.no_granule) {
				size = uint16_t(wem[off] | (wem[off + 1] << 8));
				payload = off + 2; granule = 0;
			} else {
				size = uint16_t(wem[off] | (wem[off + 1] << 8));
				granule = w.r32(off + 2);
				payload = off + 6;
			}
			size_t next = payload + size;
			if (payload + size > data_end) { err = "packet out of range"; return {}; }

			// granule
			if (w.no_granule) {
				uint32_t cur_bs = w.blocksize0;
				if (mode_bits > 0 && size > 0) {
					uint32_t first = wem[payload];
					uint32_t mode_num = w.mod_packets ? (first & ((1 << mode_bits) - 1)) : ((first >> 1) & ((1 << mode_bits) - 1));
					if (mode_num < mode_blockflag.size() && mode_blockflag[mode_num]) cur_bs = w.blocksize1;
				}
				if (!first_packet) granule_pos += (prev_blocksize + cur_bs) / 4;
				prev_blocksize = cur_bs;
				first_packet = false;
				og.granule = granule_pos;
			} else {
				og.granule = (granule == 0xFFFFFFFF) ? 1 : granule;
			}

			BitWriter ab;
			if (w.mod_packets) {
				ab.write(0, 1);   // packet type 0 (audio)
				BitReader br(wem + payload, size);
				uint32_t mode_num = br.read(mode_bits);
				ab.write(mode_num, mode_bits);
				uint32_t remainder = br.read(8 - mode_bits);
				bool next_blockflag = false;
				if (mode_num < mode_blockflag.size() && mode_blockflag[mode_num]) {
					next_blockflag = false;
					if (next + 6 <= data_end) {
						uint16_t ns = uint16_t(wem[next] | (wem[next + 1] << 8));
						if (ns > 0) {
							BitReader nb(wem + next + 6, ns);
							uint32_t nm = nb.read(mode_bits);
							if (nm < mode_blockflag.size()) next_blockflag = mode_blockflag[nm];
						}
					}
					ab.write(prev_blockflag ? 1 : 0, 1);
					ab.write(next_blockflag ? 1 : 0, 1);
				}
				prev_blockflag = (mode_num < mode_blockflag.size()) && mode_blockflag[mode_num];
				ab.write(remainder, 8 - mode_bits);
				for (uint32_t i = 1; i < size; i++) ab.write(wem[payload + i], 8);
			} else {
				for (uint32_t i = 0; i < size; i++) ab.write(wem[payload + i], 8);
			}
			og.w.out = ab.out; og.w.bit = ab.bit;
			og.page(next >= data_end ? 4 : 0);

			off = next;
		}
	}

	return std::move(og.out);
}

std::vector<uint8_t> wem_to_ogg_default(const uint8_t *wem, size_t wem_len, std::string &err) {
	return wem_to_ogg(wem, wem_len, kCodebooksAoTuV603, kCodebooksAoTuV603Size, err);
}

std::vector<uint8_t> bank_first_wem(const uint8_t *bnk, size_t len, std::string &err, uint32_t media) {
	// BKHD first (its size field says how long it is), then DIDX and DATA.
	size_t pos = 0;
	size_t didx_off = 0, didx_size = 0, data_off = 0, data_size = 0;
	while (pos + 8 <= len) {
		uint32_t sz = bnk[pos + 4] | (uint32_t(bnk[pos + 5]) << 8) | (uint32_t(bnk[pos + 6]) << 16) | (uint32_t(bnk[pos + 7]) << 24);
		if (!memcmp(bnk + pos, "DIDX", 4)) { didx_off = pos + 8; didx_size = sz; }
		else if (!memcmp(bnk + pos, "DATA", 4)) { data_off = pos + 8; data_size = sz; }
		pos += 8 + sz;
		if (didx_off && data_off) break;
	}
	if (!didx_off || !data_off || didx_size < 12) { err = "bank has no DIDX/DATA"; return {}; }
	// DIDX entry: file id (4) + offset (4) + size (4).
	if (media) {
		size_t end = std::min(didx_off + didx_size, len), at = didx_off;
		while (at + 12 <= end && (bnk[at] | (uint32_t(bnk[at + 1]) << 8) | (uint32_t(bnk[at + 2]) << 16) | (uint32_t(bnk[at + 3]) << 24)) != media) at += 12;
		if (at + 12 > end) { err = "the bank does not hold that media"; return {}; }
		didx_off = at;
	}
	uint32_t off = bnk[didx_off + 4] | (uint32_t(bnk[didx_off + 5]) << 8) | (uint32_t(bnk[didx_off + 6]) << 16) | (uint32_t(bnk[didx_off + 7]) << 24);
	uint32_t sz = bnk[didx_off + 8] | (uint32_t(bnk[didx_off + 9]) << 8) | (uint32_t(bnk[didx_off + 10]) << 16) | (uint32_t(bnk[didx_off + 11]) << 24);
	size_t wem_off = data_off + off;
	if (wem_off + sz > len) { err = "wem out of bank range"; return {}; }
	return std::vector<uint8_t>(bnk + wem_off, bnk + wem_off + sz);
}

} // namespace sw::game
