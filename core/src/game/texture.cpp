#include "texture.h"

#include <algorithm>
#include <cstring>

#include "../bcn.h"

namespace sw::game {

using K = TexFormat::Kind;

std::optional<TexFormat> tex_format(uint32_t code) {
	switch (code) {
		case 0:
		case 13: return TexFormat{K::BGRA8, 1, 4, false, "B8G8R8A8"};
		case 45:
		case 59: return TexFormat{K::BGRA8, 1, 4, true, "B8G8R8A8_SRGB"};
		case 1:
		case 14:
		case 21:
		case 53: return TexFormat{K::RGBA8, 1, 4, false, "R8G8B8A8"};
		case 61:
		case 67: return TexFormat{K::RGBA8, 1, 4, true, "R8G8B8A8_SRGB"};
		case 7:
		case 20: return TexFormat{K::R8, 1, 1, false, "R8"};
		case 23:
		case 64: return TexFormat{K::A8, 1, 1, false, "A8"};
		case 25:
		case 52: return TexFormat{K::RGBA16F, 1, 8, false, "RGBA16F"};
		case 26: return TexFormat{K::RGBA32F, 1, 16, false, "RGBA32F"};
		case 6: return TexFormat{K::B5G6R5, 1, 2, false, "B5G6R5"};  // 16 bits: red in the top 5, blue in the low 5
		case 9:
		case 10: return TexFormat{K::BC1, 4, 8, false, "BC1"};
		case 46:
		case 47: return TexFormat{K::BC1, 4, 8, true, "BC1_SRGB"};
		case 11: return TexFormat{K::BC2, 4, 16, false, "BC2"};
		case 48: return TexFormat{K::BC2, 4, 16, true, "BC2_SRGB"};
		case 12: return TexFormat{K::BC3, 4, 16, false, "BC3"};
		case 49: return TexFormat{K::BC3, 4, 16, true, "BC3_SRGB"};
		case 41: return TexFormat{K::BC4, 4, 8, false, "BC4"};
		case 42: return TexFormat{K::BC5, 4, 16, false, "BC5"};
		case 43: return TexFormat{K::BC6H_SF16, 4, 16, false, "BC6H_SF16"};
		case 51: return TexFormat{K::BC6H_UF16, 4, 16, false, "BC6H_UF16"};
		case 44: return TexFormat{K::BC7, 4, 16, false, "BC7"};
		case 50: return TexFormat{K::BC7, 4, 16, true, "BC7_SRGB"};
		default: return std::nullopt;
	}
}

namespace {

constexpr uint32_t ROW_ALIGNMENT = 256;              // X2
constexpr uint32_t SIZE_MASK = 0x7FFFFFFFu;          // X2: bit 31 of dwSizeAndFlags is a flag
constexpr uint32_t FLAG_LOW_PAYLOAD = 0x08000000u;   // X2: record flag, levels split into paylow
constexpr uint32_t MAX_LEVELS = 11;                  // X2
constexpr uint32_t CUBE_STRIDE = 11;                 // X2: serTex slots per cube face

uint32_t u32_of(const json::Value *v) { return v ? uint32_t(v->as_int()) : 0; }

void pitch_rows(const TexFormat &f, uint32_t w, uint32_t h, uint32_t &row_bytes, uint32_t &pitch, uint32_t &rows) {
	if (f.block_dim > 1) {
		row_bytes = std::max(1u, (w + 3) / 4) * f.bytes_per_unit;
		rows = std::max(1u, (h + 3) / 4);
	} else {
		row_bytes = w * f.bytes_per_unit;
		rows = h;
	}
	pitch = (row_bytes + ROW_ALIGNMENT - 1) / ROW_ALIGNMENT * ROW_ALIGNMENT;
}

}  // namespace

uint32_t stored_mip_count(const TexFormat &f, uint32_t width, uint32_t height, uint32_t mip_min, uint32_t mip_max) {
	if (mip_max < mip_min || !width || !height) return 0;
	uint32_t top = std::min(mip_max, MAX_LEVELS - 1);
	while (top > mip_min) {
		uint32_t i = top - mip_min;
		if ((width >> i) >= f.block_dim && (height >> i) >= f.block_dim) break;
		--top;
	}
	return top - mip_min + 1;
}

Texture Texture::from_record(int32_t id, const json::Value &r, const Bytes &raw) {
	Texture t;
	t.id = id;
	t.format = u32_of(r.find("eTexFormat"));
	t.width = u32_of(r.find("dwWidth"));
	t.height = u32_of(r.find("dwHeight"));
	t.depth = std::max(1u, u32_of(r.find("dwDepth")));
	t.faces = std::max(1u, u32_of(r.find("dwFaceCount")));
	t.mip_min = u32_of(r.find("dwMipMapLevelMin"));
	t.mip_max = u32_of(r.find("dwMipMapLevelMax"));
	t.record_flags = raw.size() >= 8 ? rd_u32le(raw.data() + 4) : 0;
	if (auto fr = r.find("ptFrame"); fr && fr->is_array())
		for (auto &f : fr->items) {
			TexFrame x;
			x.handle = u32_of(f.find("hImageHandle"));
			auto fl = [&](const char *k) { auto v = f.find(k); return v ? float(v->num) : 0.f; };
			x.u0 = fl("flU0"), x.v0 = fl("flV0"), x.u1 = fl("flU1"), x.v1 = fl("flV1");
			t.frames.push_back(x);
		}
	if (!t.width || !t.height) throw FormatError("texture " + std::to_string(id) + " has no size");
	auto fmt = tex_format(t.format);
	if (!fmt) throw FormatError("texture " + std::to_string(id) + ": unknown format " + std::to_string(t.format));

	struct Slot {
		uint32_t offset, size;
	};
	std::vector<Slot> ser;
	if (auto s = r.find("serTex"); s && s->is_array())
		for (auto &e : s->items) ser.push_back({u32_of(e.find("dwOffset")), u32_of(e.find("dwSizeAndFlags")) & SIZE_MASK});
	if (ser.empty()) throw FormatError("texture " + std::to_string(id) + " has no serTex");

	const bool cube = t.faces == 6;
	uint32_t per_face = cube ? stored_mip_count(*fmt, t.width, t.height, t.mip_min, t.mip_max) : uint32_t(ser.size());
	per_face = std::min(per_face, MAX_LEVELS);

	// X2: levels after a reset of the offset to 0 lie in paylow; the record flag decides
	// whether there is such a split.
	uint32_t hi = per_face;
	bool split = false;
	for (uint32_t i = 1; i < per_face && i < ser.size(); ++i)
		if (ser[i].offset == 0) {
			hi = i, split = true;
			break;
		}
	if (t.record_flags) {
		bool two = (t.record_flags & FLAG_LOW_PAYLOAD) != 0;
		if (two && !split) hi = std::min(1u, per_face);
		if (!two) hi = per_face;
	}

	for (uint32_t face = 0; face < (cube ? 6u : 1u); ++face)
		for (uint32_t lv = 0; lv < per_face; ++lv) {
			uint32_t si = cube ? face * CUBE_STRIDE + lv : lv;
			if (si >= ser.size() || ser[si].size == 0) continue;
			TexLevel l;
			l.level = lv, l.face = face;
			l.width = std::max(1u, t.width >> lv), l.height = std::max(1u, t.height >> lv);
			l.part = lv < hi ? Part::Payload : Part::PayLow;
			l.offset = ser[si].offset, l.size = ser[si].size;
			t.levels.push_back(l);
		}
	return t;
}

const uint8_t *payload_data(const Bytes &part, size_t &size) {
	// X2: a payload part may start with a SNO header (0xDEADBEEF and a format hash).
	if (part.size() >= 16 && rd_u32le(part.data()) == 0xDEADBEEFu && rd_u32le(part.data() + 4) > 0xFFFFu) {
		size = part.size() - 16;
		return part.data() + 16;
	}
	size = part.size();
	return part.data();
}

static const uint8_t *level_bytes_of(const TexFormat &fmt, const TexLevel &lv, const Bytes &part, uint32_t &pitch);

std::vector<uint8_t> level_blocks(const Texture &t, const TexLevel &lv, const Bytes &part, bool *cut_out) {
	auto fmt = tex_format(t.format);
	if (!fmt || fmt->block_dim <= 1) return {};
	uint32_t pitch = 0, row_bytes = 0, rows = 0, p2 = 0;
	const uint8_t *src = level_bytes_of(*fmt, lv, part, pitch);
	pitch_rows(*fmt, lv.width, lv.height, row_bytes, p2, rows);
	std::vector<uint8_t> out(size_t(row_bytes) * rows);
	for (uint32_t r = 0; r < rows; ++r) std::memcpy(out.data() + size_t(r) * row_bytes, src + size_t(r) * pitch, row_bytes);
	if (cut_out) {
		*cut_out = false;
		if (fmt->kind == K::BC1)
			for (size_t b = 0; b + 8 <= out.size() && !*cut_out; b += 8) {
				const uint8_t *p = out.data() + b;
				uint16_t c0 = uint16_t(p[0] | (p[1] << 8)), c1 = uint16_t(p[2] | (p[3] << 8));
				if (c0 > c1) continue;
				uint32_t bits = rd_u32le(p + 4);
				for (int i = 0; i < 16; ++i)
					if (((bits >> (i * 2)) & 3) == 3) {
						*cut_out = true;
						break;
					}
			}
	}
	return out;
}

bool is_hdr(const TexFormat &f) {
	return f.kind == K::BC6H_SF16 || f.kind == K::BC6H_UF16 || f.kind == K::RGBA16F || f.kind == K::RGBA32F;
}

namespace {

// Checks the level against its part and gives the start of its bytes and the row pitch.
const uint8_t *level_bytes(const TexFormat &fmt, const TexLevel &lv, const Bytes &part, uint32_t &pitch) {
	size_t n = 0;
	const uint8_t *base = payload_data(part, n);
	if (size_t(lv.offset) + lv.size > n)
		throw FormatError("level " + std::to_string(lv.level) + " at " + std::to_string(lv.offset) + " size " + std::to_string(lv.size) +
						  " lies past the payload part (" + std::to_string(n) + " bytes)");
	uint32_t row_bytes, rows;
	pitch_rows(fmt, lv.width, lv.height, row_bytes, pitch, rows);
	// The last row needs only its own bytes, not the full pitch.
	if (size_t(pitch) * (rows - 1) + row_bytes > lv.size)
		throw FormatError("level " + std::to_string(lv.level) + " needs " + std::to_string(size_t(pitch) * rows) + " bytes, has " +
						  std::to_string(lv.size));
	return base + lv.offset;
}

std::vector<float> decode_hdr(const TexFormat &fmt, const TexLevel &lv, const uint8_t *src, uint32_t pitch) {
	std::vector<float> out(size_t(lv.width) * lv.height * 4);
	switch (fmt.kind) {
		case K::BC6H_SF16:
		case K::BC6H_UF16:
			bcn::decode_bc6h_image(src, pitch, lv.width, lv.height, fmt.kind == K::BC6H_SF16, out.data());
			break;
		case K::RGBA16F:
			for (uint32_t y = 0; y < lv.height; ++y)
				for (uint32_t x = 0; x < lv.width * 4; ++x)
					out[size_t(y) * lv.width * 4 + x] = bcn::half_to_float(uint16_t(src[size_t(y) * pitch + x * 2] | src[size_t(y) * pitch + x * 2 + 1] << 8));
			break;
		case K::RGBA32F:
			for (uint32_t y = 0; y < lv.height; ++y) std::memcpy(out.data() + size_t(y) * lv.width * 4, src + size_t(y) * pitch, size_t(lv.width) * 16);
			break;
		default: throw FormatError(std::string("not an HDR format: ") + fmt.name);
	}
	return out;
}

std::vector<uint8_t> decode_ldr(const TexFormat &fmt, const TexLevel &lv, const uint8_t *src, uint32_t pitch) {
	std::vector<uint8_t> out(size_t(lv.width) * lv.height * 4);
	auto px = [&](uint32_t x, uint32_t y) { return out.data() + (size_t(y) * lv.width + x) * 4; };
	switch (fmt.kind) {
		case K::BC1: bcn::decode_image(bcn::Kind::BC1, src, pitch, lv.width, lv.height, out.data()); break;
		case K::BC2: bcn::decode_image(bcn::Kind::BC2, src, pitch, lv.width, lv.height, out.data()); break;
		case K::BC3: bcn::decode_image(bcn::Kind::BC3, src, pitch, lv.width, lv.height, out.data()); break;
		case K::BC4: bcn::decode_image(bcn::Kind::BC4, src, pitch, lv.width, lv.height, out.data()); break;
		case K::BC5: bcn::decode_image(bcn::Kind::BC5, src, pitch, lv.width, lv.height, out.data()); break;
		case K::BC7: bcn::decode_image(bcn::Kind::BC7, src, pitch, lv.width, lv.height, out.data()); break;
		case K::BGRA8:
		case K::RGBA8:
			for (uint32_t y = 0; y < lv.height; ++y)
				for (uint32_t x = 0; x < lv.width; ++x) {
					const uint8_t *s = src + size_t(y) * pitch + x * 4;
					uint8_t *d = px(x, y);
					bool bgra = fmt.kind == K::BGRA8;
					d[0] = s[bgra ? 2 : 0], d[1] = s[1], d[2] = s[bgra ? 0 : 2], d[3] = s[3];
				}
			break;
		case K::B5G6R5:
			for (uint32_t y = 0; y < lv.height; ++y)
				for (uint32_t x = 0; x < lv.width; ++x) {
					const uint8_t *s = src + size_t(y) * pitch + x * 2;
					uint32_t v = uint32_t(s[0]) | uint32_t(s[1]) << 8;
					uint32_t r = v >> 11, g = (v >> 5) & 63, b = v & 31;
					uint8_t *d = px(x, y);
					d[0] = uint8_t(r << 3 | r >> 2), d[1] = uint8_t(g << 2 | g >> 4), d[2] = uint8_t(b << 3 | b >> 2), d[3] = 255;
				}
			break;
		case K::R8:
		case K::A8:
			for (uint32_t y = 0; y < lv.height; ++y)
				for (uint32_t x = 0; x < lv.width; ++x) {
					uint8_t v = src[size_t(y) * pitch + x];
					uint8_t *d = px(x, y);
					if (fmt.kind == K::R8) d[0] = d[1] = d[2] = v, d[3] = 255;
					else d[0] = d[1] = d[2] = 0, d[3] = v;
				}
			break;
		default: throw FormatError(std::string("not an 8-bit format: ") + fmt.name);
	}
	return out;
}

TexFormat format_of(const Texture &t) {
	auto f = tex_format(t.format);
	if (!f) throw FormatError("unknown texture format " + std::to_string(t.format));
	return *f;
}

}  // namespace

static const uint8_t *level_bytes_of(const TexFormat &fmt, const TexLevel &lv, const Bytes &part, uint32_t &pitch) {
	return level_bytes(fmt, lv, part, pitch);
}


std::vector<uint8_t> decode_level(const Texture &t, const TexLevel &lv, const Bytes &part) {
	TexFormat fmt = format_of(t);
	uint32_t pitch;
	const uint8_t *src = level_bytes(fmt, lv, part, pitch);
	if (!is_hdr(fmt)) return decode_ldr(fmt, lv, src, pitch);
	auto f = decode_hdr(fmt, lv, src, pitch);
	std::vector<uint8_t> out(f.size());
	for (size_t i = 0; i < f.size(); ++i) {
		float v = f[i] != f[i] ? 0.f : std::clamp(f[i], 0.f, 1.f);  // NaN -> 0
		out[i] = uint8_t(v * 255.f + 0.5f);
	}
	return out;
}

std::vector<float> decode_level_float(const Texture &t, const TexLevel &lv, const Bytes &part) {
	TexFormat fmt = format_of(t);
	uint32_t pitch;
	const uint8_t *src = level_bytes(fmt, lv, part, pitch);
	if (is_hdr(fmt)) return decode_hdr(fmt, lv, src, pitch);
	auto b = decode_ldr(fmt, lv, src, pitch);
	std::vector<float> out(b.size());
	for (size_t i = 0; i < b.size(); ++i) out[i] = b[i] / 255.f;
	return out;
}

}  // namespace sw::game
