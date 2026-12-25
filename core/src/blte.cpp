#include "blte.h"

#include "inflate.h"
#include "lz4.h"

namespace sw {

static void decode_chunk(const uint8_t *p, size_t n, size_t logical, Bytes &out, BlteInfo *info, int depth);

static void decode_blob(const uint8_t *data, size_t size, Bytes &out, BlteInfo *info, int depth) {
	if (depth > 4) throw FormatError("BLTE: nesting too deep");
	Reader r(data, size, "BLTE");
	if (size < 8 || std::memcmp(data, "BLTE", 4) != 0) r.fail("missing BLTE signature", 0);
	r.skip(4);
	uint32_t header_size = r.u32be();
	if (header_size == 0) {  // B2: one chunk, no table
		decode_chunk(data + 8, size - 8, 0, out, info, depth);
		return;
	}
	uint8_t table_format = r.u8();
	size_t entry_size;
	if (table_format == 0x0F) entry_size = 24;
	else if (table_format == 0x10) entry_size = 40;
	else r.fail("unknown chunk table format " + std::to_string(table_format), 8);
	uint32_t count = r.u24be();
	if (count == 0) r.fail("empty chunk table", 9);
	if (header_size < 12 + size_t(count) * entry_size || header_size > size) r.fail("header size does not fit the chunk table", 4);
	size_t at = header_size;
	for (uint32_t i = 0; i < count; ++i) {
		const uint8_t *e = r.take(entry_size);
		uint32_t raw = rd_u32be(e), logical = rd_u32be(e + 4);
		if (raw == 0 || raw > size - at) r.fail("chunk " + std::to_string(i) + " runs past the end", at);
		size_t before = out.size();
		decode_chunk(data + at, raw, logical, out, info, depth);
		if (out.size() - before != logical)
			r.fail("chunk " + std::to_string(i) + " decoded to " + std::to_string(out.size() - before) + " bytes, table says " + std::to_string(logical), at);
		at += raw;
	}
	if (at != size) r.fail(std::to_string(size - at) + " bytes after the last chunk", at);
}

static void decode_chunk(const uint8_t *p, size_t n, size_t logical, Bytes &out, BlteInfo *info, int depth) {
	if (n == 0) throw FormatError("BLTE: empty chunk");
	char mode = char(p[0]);
	if (info) info->chunk_count++, info->modes.push_back(mode);
	const uint8_t *body = p + 1;
	size_t len = n - 1;
	switch (mode) {
	case 'N':
		out.insert(out.end(), body, body + len);
		return;
	case 'Z': {
		InflateResult z = zlib_inflate(body, len, logical);
		if (!z.error.empty()) throw FormatError("BLTE zlib chunk: " + z.error);
		if (!z.eof) throw FormatError("BLTE zlib chunk: stream cut short");
		out.insert(out.end(), z.out.begin(), z.out.end());
		return;
	}
	case '4': {  // B3 (hypothesis on framing): header, then LZ4 block data up to the stated size
		Reader r(body, len, "BLTE lz4 chunk");
		r.u8();  // header version
		uint64_t size = r.be(8);
		uint8_t shift = r.u8();
		if (shift < 5 || shift > 16) r.fail("block shift out of range", 9);
		size_t before = out.size();
		Bytes tmp;
		lz4_decode_block(r.here(), r.left(), tmp, size_t(size));
		if (tmp.size() != size) r.fail("lz4 data decoded to " + std::to_string(tmp.size()) + " bytes, header says " + std::to_string(size), 0);
		out.insert(out.end(), tmp.begin(), tmp.end());
		(void)before;
		return;
	}
	case 'F':
		decode_blob(body, len, out, info, depth + 1);
		return;
	case 'E': {
		Reader r(body, len, "BLTE encrypted chunk");
		uint8_t name_len = r.u8();
		const uint8_t *name = r.take(name_len);
		throw EncryptedError("BLTE: chunk encrypted with key " + to_hex(name, name_len), to_hex(name, name_len));
	}
	default:
		throw FormatError("BLTE: unknown chunk mode 0x" + to_hex(p, 1));
	}
}

Bytes blte_decode(const uint8_t *data, size_t size, size_t expected_size, BlteInfo *info) {
	Bytes out;
	if (expected_size) out.reserve(expected_size);
	decode_blob(data, size, out, info, 0);
	if (expected_size && out.size() != expected_size)
		throw FormatError("BLTE: decoded " + std::to_string(out.size()) + " bytes, expected " + std::to_string(expected_size));
	return out;
}

}  // namespace sw
