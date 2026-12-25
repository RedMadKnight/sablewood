#include "record.h"

#include <algorithm>
#include <cstring>

#include "toc.h"

namespace sw::game {

using json::Value;

namespace {

constexpr uint32_t FLAG_EXTERNAL_ARRAY = 0x200000 | 0x400000;  // R3: array data kept outside the record
constexpr uint32_t FLAG_TAGMAP_SUBTYPE = 0x8000;               // R4: the type carries an element type
constexpr uint32_t POLY_BASE_TYPE = 0x5d4bac71;                // R3: common base of polymorphic elements
constexpr int MAX_DEPTH = 64;

std::string hex32(uint32_t v) {
	char b[12];
	std::snprintf(b, sizeof b, "0x%08x", v);
	return b;
}

float rd_f32(const uint8_t *p) {
	uint32_t u = rd_u32le(p);
	float f;
	std::memcpy(&f, &u, 4);
	return f;
}

int64_t rd_i64(const uint8_t *p) { return int64_t(uint64_t(rd_u32le(p)) | uint64_t(rd_u32le(p + 4)) << 32); }

std::string trimmed(const uint8_t *p, size_t n) {
	while (n > 0 && p[n - 1] == 0) --n;
	return std::string(reinterpret_cast<const char *>(p), n);
}

}  // namespace

struct RecordReader::Ctx {
	const uint8_t *d;
	size_t n;
	RecordStats *st;
	int depth = 0;
	uint32_t poly_type_offset = 0;
	std::string *path = nullptr;  // kept for on_place only

	// A step of the path, taken back at the end of its scope.
	struct Step {
		std::string *path;
		size_t was;
		Step(const Ctx &c, const std::string &name) : path(c.path), was(c.path ? c.path->size() : 0) {
			if (path) *path += (was ? "." : "") + name;
		}
		Step(const Ctx &c, size_t place) : path(c.path), was(c.path ? c.path->size() : 0) {
			if (path) *path += "[" + std::to_string(place) + "]";
		}
		~Step() {
			if (path) path->resize(was);
		}
		Step(const Step &) = delete;
		Step &operator=(const Step &) = delete;
	};

	void need(size_t off, size_t k) const {
		if (off > n || k > n - off)
			throw FormatError("reads " + std::to_string(k) + " bytes at " + std::to_string(off) + " of a record of " + std::to_string(n));
	}
	uint32_t u32(size_t off) const { return need(off, 4), rd_u32le(d + off); }
	int32_t i32(size_t off) const { return int32_t(u32(off)); }
	// An (offset, size) pair pointing into the record; checked against its end.
	void span(int32_t off, int32_t size, const char *what) const {
		if (off < 0 || size < 0 || size_t(off) > n || size_t(size) > n - size_t(off))
			throw FormatError(std::string(what) + ": data at " + std::to_string(off) + " size " + std::to_string(size) +
							  " outside a record of " + std::to_string(n));
	}
};

const TypeDef &RecordReader::type_of(uint32_t hash) const {
	const TypeDef *t = defs_.find(hash);
	if (!t) throw FormatError("unknown type " + hex32(hash));
	return *t;
}

size_t RecordReader::alignment(const uint32_t *type, size_t ntype, bool in_tagmap, int depth) const {
	if (ntype == 0 || depth > MAX_DEPTH) return 1;
	const TypeDef &t = type_of(type[0]);
	if (!t.basic) {
		size_t a = 1;
		for (auto &f : t.fields) a = std::max(a, alignment(f.type.data(), f.type.size(), false, depth + 1));
		return a;
	}
	switch (t.dt) {
		case Dt::PolymorphicVariableArray:
		case Dt::StringFormula:
		case Dt::VariableArray:
		case Dt::TagMap:
		case Dt::CString: return in_tagmap ? 4 : 8;
		case Dt::CharArray: return 1;
		case Dt::FixedArray:
		case Dt::Optional:
		case Dt::Range: return alignment(type + 1, ntype > 1 ? 1 : 0, false, depth + 1);
		case Dt::SnoName: return 4;
		case Dt::BindableProperty: return 8;
		default: return t.size ? t.size : 1;
	}
}

Value RecordReader::complex(Ctx &c, const TypeDef &t, size_t off, size_t &len) {
	c.need(off, t.size);
	Value o = json::make_object();
	for (auto &f : t.fields) {
		if (keep && !keep(t, f)) continue;
		size_t sub = 0;
		Ctx::Step step(c, f.name);
		try {
			o.fields.emplace_back(f.name, value(c, f.type.data(), f.type.size(), off + f.offset, &f, sub));
		} catch (const FormatError &e) {
			throw FormatError(f.name + "." + e.what());
		}
	}
	len += t.size;
	return o;
}

Value RecordReader::value(Ctx &c, const uint32_t *type, size_t ntype, size_t off, const FieldDef *field, size_t &len) {
	if (ntype == 0) throw FormatError("field without a type");
	if (++c.depth > MAX_DEPTH) throw FormatError("nesting deeper than " + std::to_string(MAX_DEPTH));
	struct Leave {
		Ctx &c;
		~Leave() { --c.depth; }
	} leave{c};

	const TypeDef &t = type_of(type[0]);
	if (c.path && on_place) on_place(*c.path, off, t, field);
	if (!t.basic) return complex(c, t, off, len);

	const bool as_bool = field && field->serialized_bits == 1;
	switch (t.dt) {
		case Dt::Null: return json::make_null();
		case Dt::Byte: {
			c.need(off, 1);
			len += 1;
			return as_bool ? json::make_bool(c.d[off] != 0) : json::make_int(c.d[off]);
		}
		case Dt::Word: {
			c.need(off, 2);
			len += 2;
			uint16_t v = rd_u16le(c.d + off);
			return as_bool ? json::make_bool(v != 0) : json::make_int(v);
		}
		case Dt::Int:
		case Dt::Enum: {
			int32_t v = c.i32(off);
			len += 4;
			return as_bool ? json::make_bool(v != 0) : json::make_int(v);
		}
		case Dt::Uint:
		case Dt::StartLocName: {
			uint32_t v = c.u32(off);
			len += 4;
			return as_bool ? json::make_bool(v != 0) : json::make_int(v);
		}
		case Dt::Float: {
			c.need(off, 4);
			len += 4;
			return json::make_number(rd_f32(c.d + off));
		}
		case Dt::Int64:
		case Dt::LongEnum: {
			c.need(off, 8);
			len += 8;
			int64_t v = rd_i64(c.d + off);
			return as_bool ? json::make_bool(v != 0) : json::make_int(v);
		}
		case Dt::AcdNetworkName:
		case Dt::SharedServerDataId: {
			c.need(off, 8);
			len += 8;
			char b[24];
			std::snprintf(b, sizeof b, "0x%016llx", static_cast<unsigned long long>(rd_i64(c.d + off)));
			return json::make_string(b);
		}
		case Dt::Optional: {
			// R2 (hypothesis): a 4-byte presence flag at the value's own offset.
			bool present = c.i32(off) != 0;
			size_t sub = 0;
			Value v = value(c, type + 1, ntype - 1, off, field, sub);
			len += sub + 4;
			return present ? v : json::make_null();
		}
		case Dt::Sno: {
			int32_t id = c.i32(off);
			len += 4;
			if (id == 0 || id == -1) return json::make_null();
			if (on_sno) on_sno(field ? field->group : -1, id);
			std::string name = sno_name ? sno_name(id) : std::string();
			if (name.empty()) return json::make_int(id);
			Value o = json::make_object();
			o.fields.emplace_back("sno", json::make_int(id));
			o.fields.emplace_back("name", json::make_string(name));
			return o;
		}
		case Dt::SnoName: {
			int32_t group = c.i32(off), id = c.i32(off + 4);
			len += 8;
			if (id == 0 || id == -1) return json::make_null();
			if (on_sno) on_sno(group, id);
			Value o = json::make_object();
			o.fields.emplace_back("sno", json::make_int(id));
			o.fields.emplace_back("group", json::make_int(group));
			if (sno_name) {
				std::string name = sno_name(id);
				if (!name.empty()) o.fields.emplace_back("name", json::make_string(name));
			}
			return o;
		}
		case Dt::Gbid: {
			uint32_t v = c.u32(off);
			len += 4;
			if (v == 0xFFFFFFFFu) return json::make_null();
			if (on_gbid) on_gbid(field ? field->group : -1, v);
			return json::make_string(hex32(v));
		}
		case Dt::Range: {
			size_t sub = 0;
			Value a = json::make_array();
			for (size_t i = 0; i < 2; ++i) {
				Ctx::Step step(c, i);
				a.items.push_back(value(c, type + 1, ntype - 1, off + sub, field, sub));
			}
			len += sub;
			return a;
		}
		case Dt::FixedArray: {
			if (!field || field->array_length < 0) throw FormatError("DT_FIXEDARRAY without a length");
			size_t sub = 0;
			Value a = json::make_array();
			for (int32_t i = 0; i < field->array_length; ++i) {
				Ctx::Step step(c, size_t(i));
				a.items.push_back(value(c, type + 1, ntype - 1, off + sub, field, sub));
			}
			len += sub;
			return a;
		}
		case Dt::CharArray: {
			if (!field || field->array_length < 0) throw FormatError("DT_CHARARRAY without a length");
			c.need(off, size_t(field->array_length));
			len += size_t(field->array_length);
			return json::make_string(trimmed(c.d + off, size_t(field->array_length)));
		}
		case Dt::CString: {
			c.need(off, 16);
			len += 16;
			if (rd_i64(c.d + off) != 0) throw FormatError("DT_CSTRING: padding is not zero");
			int32_t at = c.i32(off + 8), size = c.i32(off + 12);
			if (size < 1) return json::make_string("");
			c.span(at, size, "DT_CSTRING");
			return json::make_string(trimmed(c.d + at, size_t(size)));
		}
		case Dt::StringFormula: {
			c.need(off, 32);
			len += 32;
			int32_t at = c.i32(off + 8), size = c.i32(off + 12), cat = c.i32(off + 24), csize = c.i32(off + 28);
			Value o = json::make_object();
			std::string text;
			if (size > 0) {
				c.span(at, size, "DT_STRING_FORMULA");
				text = trimmed(c.d + at, size_t(size));
			}
			if (csize > 0) c.span(cat, csize, "DT_STRING_FORMULA compiled");
			o.fields.emplace_back("formula", json::make_string(text));
			o.fields.emplace_back("compiled_size", json::make_int(std::max(0, csize)));
			return o;
		}
		case Dt::VariableArray:
		case Dt::PolymorphicVariableArray: {
			const bool poly = t.dt == Dt::PolymorphicVariableArray;
			const size_t desc = poly ? 24 : 16;
			c.need(off, desc);
			len += desc;
			if (c.i32(off) || c.i32(off + 4) || (poly && c.i32(off + 20)))
				throw FormatError(std::string(t.name) + ": padding is not zero");
			int32_t at = c.i32(off + 8), size = c.i32(off + 12), count = poly ? c.i32(off + 16) : -1;
			// The elements, read from `cx` (the record, or the payload for an external array).
			auto items = [&](Ctx &cx) {
				Value a = json::make_array();
				if (size < 1 || (poly && count < 1)) return a;
				cx.span(at, size, t.name.c_str());
				if (bulk && !poly && field && ntype > 1 && !type_of(type[1]).basic)
					if (Value v = bulk(*field, type_of(type[1]), cx.d + at, size_t(size)); !v.is_null()) return v;
				size_t p = size_t(at), end = size_t(at) + size_t(size);
				if (poly) {
					if (size_t(count) * 8 > size_t(size)) throw FormatError("DT_POLYMORPHIC_VARIABLEARRAY: count " + std::to_string(count) + " too large");
					p += size_t(count) * 8;  // R3: one 8-byte slot per element before the elements
					for (int32_t i = 0; i < count && p < end; ++i) {
						uint32_t et = cx.u32(p + cx.poly_type_offset);
						std::vector<uint32_t> types(type, type + ntype);
						types[0] = et;
						size_t sub = 0;
						Ctx::Step step(cx, size_t(i));
						Value v = value(cx, types.data(), types.size(), p, field, sub);
						Value tagged = json::make_object();
						tagged.fields.emplace_back("__type", json::make_string(type_of(et).name));
						for (auto &kv : v.fields) tagged.fields.push_back(std::move(kv));
						a.items.push_back(std::move(tagged));
						if (sub == 0) break;
						p += sub;
					}
				} else {
					while (p < end) {
						size_t sub = 0;
						Ctx::Step step(cx, a.items.size());
						a.items.push_back(value(cx, type + 1, ntype - 1, p, field, sub));
						if (sub == 0) break;
						p += sub;
					}
				}
				return a;
			};
			if (field && (field->flags & FLAG_EXTERNAL_ARRAY)) {
				if (c.st) c.st->external_arrays++;
				// R3a: with the payload at hand, external arrays of structs are read from it; their
				// offsets count from the payload's first byte. Arrays of basic values stay as a range.
				if (external && size > 0 && ntype > 1 && (poly || !type_of(type[1]).basic)) {
					Ctx e{external->data(), external->size(), c.st};
					e.depth = c.depth;
					e.poly_type_offset = c.poly_type_offset;
					return items(e);
				}
				Value o = json::make_object();
				o.fields.emplace_back("external_offset", json::make_int(at));
				o.fields.emplace_back("external_size", json::make_int(size));
				if (poly) o.fields.emplace_back("external_count", json::make_int(count));
				return o;
			}
			return items(c);
		}
		case Dt::TagMap: {
			c.need(off, 16);
			len += 16;
			int32_t at = c.i32(off + 8), size = c.i32(off + 12);
			Value o = json::make_object();
			if (size < 1) return o;
			c.span(at, size, "DT_TAGMAP");
			size_t p = size_t(at), end = size_t(at) + size_t(size);
			int32_t count = c.i32(p);
			p += 4;
			if (count < 0 || size_t(count) * 8 > size_t(size)) throw FormatError("DT_TAGMAP: count " + std::to_string(count) + " too large");
			struct Entry {
				uint32_t name;
				std::vector<uint32_t> types;
			};
			std::vector<Entry> entries(static_cast<size_t>(count));
			for (auto &e : entries) {
				e.name = c.u32(p);
				e.types.push_back(c.u32(p + 4));
				p += 8;
				for (int k = 0; k < 2; ++k) {
					const TypeDef &et = type_of(e.types[size_t(k)]);
					if (!(et.flags & FLAG_TAGMAP_SUBTYPE)) break;
					if (k >= 1 && type_of(e.types[0]).dt == Dt::BindableProperty && type_of(e.types[1]).dt == Dt::CString) break;
					e.types.push_back(c.u32(p));
					p += 4;
				}
			}
			for (auto &e : entries) {
				size_t a = alignment(e.types.data(), e.types.size(), true);
				if (a > 1 && p % a) p += a - p % a;
				if (p >= end) break;
				FieldDef tf;
				tf.hash = e.name;
				const std::string *nm = defs_.field_name(e.name);
				tf.name = nm ? *nm : hex32(e.name);
				tf.type = e.types;
				size_t sub = 0;
				Ctx::Step step(c, tf.name);
				Value v = value(c, tf.type.data(), tf.type.size(), p, &tf, sub);
				if (sub == 0) break;
				o.fields.emplace_back(tf.name, std::move(v));
				p += sub;
			}
			return o;
		}
		case Dt::RgbaColor: {
			c.need(off, 4);
			len += 4;
			Value a = json::make_array();
			for (int i = 0; i < 4; ++i) a.items.push_back(json::make_int(c.d[off + size_t(i)]));
			return a;
		}
		case Dt::BcVec2i: {
			c.need(off, 8);
			len += 8;
			Value a = json::make_array();
			a.items.push_back(json::make_int(c.i32(off)));
			a.items.push_back(json::make_int(c.i32(off + 4)));
			return a;
		}
		case Dt::Vector2D:
		case Dt::Vector3D:
		case Dt::Vector4D:
		case Dt::RgbaColorValue: {
			size_t k = t.dt == Dt::Vector2D ? 2 : t.dt == Dt::Vector3D ? 3 : 4;
			c.need(off, 4 * k);
			len += 4 * k;
			Value a = json::make_array();
			for (size_t i = 0; i < k; ++i) a.items.push_back(json::make_number(rd_f32(c.d + off + 4 * i)));
			return a;
		}
		case Dt::BindableProperty: {
			// R2: two strings, formatter id, padding, flags, padding (48 bytes), then the value,
			// then padding to 8 bytes.
			c.need(off, 48);
			Value o = json::make_object();
			const uint32_t cstr = defs_.by_name("DT_CSTRING") ? defs_.by_name("DT_CSTRING")->hash : 0;
			size_t s1 = 0, s2 = 0;
			{
				Ctx::Step step(c, "data_store");
				o.fields.emplace_back("data_store", value(c, &cstr, 1, off, nullptr, s1));
			}
			{
				Ctx::Step step(c, "data_path");
				o.fields.emplace_back("data_path", value(c, &cstr, 1, off + 16, nullptr, s2));
			}
			o.fields.emplace_back("formatter_id", json::make_int(c.u32(off + 32)));
			size_t sub = 0;
			Ctx::Step step(c, "value");
			o.fields.emplace_back("value", ntype > 1 ? value(c, type + 1, ntype - 1, off + 48, field, sub) : json::make_null());
			size_t total = 48 + sub;
			if ((off + total) % 8) total += 4;
			len += total;
			return o;
		}
		case Dt::Other:
		default: {
			if (c.st) c.st->other_kinds[t.name]++;
			c.need(off, t.size);
			len += t.size;
			return json::make_string(to_hex(c.d + off, t.size));
		}
	}
}

Value RecordReader::read(const uint8_t *data, size_t size, const std::vector<uint32_t> &type, size_t offset, RecordStats *stats) {
	Ctx c{data, size, stats};
	std::string path;
	if (on_place) c.path = &path;
	if (const TypeDef *base = defs_.find(POLY_BASE_TYPE)) {
		for (auto &f : base->fields)
			if (f.name == "dwType") c.poly_type_offset = f.offset;
	}
	size_t len = 0;
	return value(c, type.data(), type.size(), offset, nullptr, len);
}

Value RecordReader::read_meta(const Bytes &meta, uint32_t fallback_format_hash, RecordStats *stats) {
	SnoHeader h = SnoHeader::parse(meta);
	return read_record(Bytes(meta.begin() + SNO_HEADER_SIZE, meta.end()), h.format_hash ? h.format_hash : fallback_format_hash, stats);
}

Value RecordReader::read_record(const Bytes &record, uint32_t fmt, RecordStats *stats) {
	const TypeDef *t = defs_.by_format_hash(fmt);
	if (!t) throw FormatError("no record type for format hash " + hex32(fmt));
	Value v = read(record.data(), record.size(), {t->hash}, 0, stats);
	Value o = json::make_object();
	o.fields.emplace_back("__type", json::make_string(t->name));
	for (auto &kv : v.fields) o.fields.push_back(std::move(kv));
	return o;
}

}  // namespace sw::game
