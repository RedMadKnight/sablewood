#include "patch.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <functional>
#include <limits>
#include <map>

#include "record.h"

namespace sw::game {

using json::Value;

namespace {

struct Place {
	size_t at = 0;
	const TypeDef *type = nullptr;
	int32_t length = -1;  // DT_CHARARRAY's
	int32_t group = -1;   // DT_SNO's
};

void put(Bytes &b, size_t at, uint64_t v, size_t n) {
	if (at > b.size() || n > b.size() - at) throw FormatError("the field lies outside the record");
	for (size_t i = 0; i < n; ++i) b[at + i] = uint8_t(v >> (8 * i));
}

int64_t whole(const Value &v, int64_t lo, int64_t hi) {
	int64_t i;
	if (v.kind == Value::Kind::Bool) i = v.b ? 1 : 0;
	else if (v.kind == Value::Kind::Number && std::floor(v.num) == v.num) i = v.integer;
	else throw FormatError("needs a whole number");
	if (i < lo || i > hi) throw FormatError("needs a number from " + std::to_string(lo) + " to " + std::to_string(hi));
	return i;
}

void put_float(Bytes &b, size_t at, const Value &v) {
	if (v.kind != Value::Kind::Number) throw FormatError("needs a number");
	float f = float(v.num);
	uint32_t u;
	std::memcpy(&u, &f, 4);
	put(b, at, u, 4);
}

void put_list(const Value &v, size_t n, const std::function<void(size_t, const Value &)> &one) {
	if (!v.is_array() || v.items.size() != n) throw FormatError("needs a list of " + std::to_string(n));
	for (size_t i = 0; i < n; ++i) one(i, v.items[i]);
}

// A text's place and length at `at`; its bytes go behind the record's end, a zero after them.
void put_text(Bytes &b, size_t at, const Value &v) {
	if (v.kind != Value::Kind::String) throw FormatError("needs a text");
	while (b.size() % 8) b.push_back(0);
	const size_t start = b.size(), size = v.str.size() + 1;
	if (start + size > size_t(std::numeric_limits<int32_t>::max())) throw FormatError("the record grows too large");
	b.insert(b.end(), v.str.begin(), v.str.end());
	b.push_back(0);
	put(b, at, start, 4);
	put(b, at + 4, size, 4);
}

void put_value(Bytes &b, const Place &p, const Value &v) {
	constexpr int64_t I32 = std::numeric_limits<int32_t>::max(), I32L = std::numeric_limits<int32_t>::min();
	constexpr int64_t U32 = std::numeric_limits<uint32_t>::max();
	if (!p.type->basic) throw FormatError("is a group of fields: name one of them");
	switch (p.type->dt) {
		case Dt::Byte: return put(b, p.at, uint64_t(whole(v, 0, 255)), 1);
		case Dt::Word: return put(b, p.at, uint64_t(whole(v, 0, 65535)), 2);
		case Dt::Int:
		case Dt::Enum: return put(b, p.at, uint64_t(whole(v, I32L, U32)), 4);
		case Dt::Uint:
		case Dt::StartLocName: return put(b, p.at, uint64_t(whole(v, I32L, U32)), 4);
		case Dt::Int64:
		case Dt::LongEnum: return put(b, p.at, uint64_t(whole(v, std::numeric_limits<int64_t>::min(), std::numeric_limits<int64_t>::max())), 8);
		case Dt::Float: return put_float(b, p.at, v);
		case Dt::Sno: {
			const Value *id = v.is_object() ? v.find("sno") : &v;
			return put(b, p.at, uint64_t(v.is_null() ? -1 : whole(id ? *id : v, -1, I32)), 4);
		}
		case Dt::SnoName: {
			const Value *id = v.is_object() ? v.find("sno") : &v;
			if (const Value *g = v.is_object() ? v.find("group") : nullptr) put(b, p.at, uint64_t(whole(*g, -1, I32)), 4);
			return put(b, p.at + 4, uint64_t(v.is_null() ? -1 : whole(id ? *id : v, -1, I32)), 4);
		}
		case Dt::Gbid: {
			if (v.is_null()) return put(b, p.at, 0xFFFFFFFFu, 4);
			if (v.kind != Value::Kind::String || v.str.size() < 3 || v.str.size() > 10 || v.str.compare(0, 2, "0x") != 0 ||
				v.str.find_first_not_of("0123456789abcdefABCDEF", 2) != std::string::npos)
				throw FormatError("needs a number written as \"0x1234abcd\"");
			return put(b, p.at, std::stoul(v.str.substr(2), nullptr, 16), 4);
		}
		case Dt::CharArray: {
			if (v.kind != Value::Kind::String || p.length < 1 || v.str.size() >= size_t(p.length))
				throw FormatError("needs a text shorter than " + std::to_string(p.length) + " bytes");
			for (size_t i = 0; i < size_t(p.length); ++i) put(b, p.at + i, i < v.str.size() ? uint8_t(v.str[i]) : 0, 1);
			return;
		}
		case Dt::CString: return put_text(b, p.at + 8, v);
		case Dt::StringFormula: {  // the text is what this engine reads; the compiled form would belong to the old one
			put_text(b, p.at + 8, v.is_object() && v.find("formula") ? *v.find("formula") : v);
			return put(b, p.at + 28, 0, 4);
		}
		case Dt::RgbaColor: return put_list(v, 4, [&](size_t i, const Value &x) { put(b, p.at + i, uint64_t(whole(x, 0, 255)), 1); });
		case Dt::BcVec2i: return put_list(v, 2, [&](size_t i, const Value &x) { put(b, p.at + 4 * i, uint64_t(whole(x, I32L, I32)), 4); });
		case Dt::Vector2D: return put_list(v, 2, [&](size_t i, const Value &x) { put_float(b, p.at + 4 * i, x); });
		case Dt::Vector3D: return put_list(v, 3, [&](size_t i, const Value &x) { put_float(b, p.at + 4 * i, x); });
		case Dt::Vector4D:
		case Dt::RgbaColorValue: return put_list(v, 4, [&](size_t i, const Value &x) { put_float(b, p.at + 4 * i, x); });
		default: throw FormatError("is a " + p.type->name + ", which cannot be set as a whole");
	}
}

std::string shown(const Value &v) {
	if (v.kind == Value::Kind::String) return v.str;
	if (const Value *n = v.is_object() ? v.find("name") : nullptr) return n->str;
	std::string s;
	json::write(s, v, -1);
	return s;
}

// The field at `path` under `v`, or nullptr.
const Value *under(const Value *v, const std::string &path) {
	for (size_t a = 0; v && a <= path.size();) {
		const size_t e = std::min(path.find('.', a), path.size());
		v = v->is_object() ? v->find(path.substr(a, e - a)) : nullptr;
		a = e + 1;
	}
	return v;
}

// The path with every element named by its place.
std::string resolved(const Value &root, const std::string &path) {
	const Value *v = &root;
	std::string out;
	size_t i = 0;
	while (i < path.size()) {
		if (path[i] == '[') {
			const size_t e = path.find(']', i);
			if (e == std::string::npos) throw FormatError("']' is missing");
			const std::string in = path.substr(i + 1, e - i - 1);
			i = e + 1;
			if (!v->is_array()) throw FormatError(out + " is not a list");
			size_t at = v->items.size();
			if (const size_t eq = in.find('='); eq != std::string::npos) {
				const std::string key = in.substr(0, eq), want = in.substr(eq + 1);
				for (size_t k = 0; k < v->items.size(); ++k) {
					const Value *f = under(&v->items[k], key);
					if (!f || shown(*f) != want) continue;
					if (at != v->items.size()) throw FormatError("more than one element of " + out + " has " + in);
					at = k;
				}
				if (at == v->items.size()) throw FormatError("no element of " + out + " has " + in);
			} else {
				if (in.empty() || in.size() > 9 || in.find_first_not_of("0123456789") != std::string::npos) throw FormatError("[" + in + "] is no place in a list");
				at = std::stoul(in);
				if (at >= v->items.size()) throw FormatError(out + " has " + std::to_string(v->items.size()) + " elements");
			}
			v = &v->items[at];
			out += "[" + std::to_string(at) + "]";
			continue;
		}
		if (path[i] == '.') ++i;
		const size_t e = std::min(path.find_first_of(".[", i), path.size());
		const std::string name = path.substr(i, e - i);
		const Value *f = v->is_object() ? v->find(name) : nullptr;
		// a reference shown as nothing, a vector or a text has no fields; the record's own has all
		if (!f) throw FormatError("no field " + (out.empty() ? name : out + "." + name));
		v = f;
		out += out.empty() ? name : "." + name;
		i = e;
	}
	return out;
}

}  // namespace

Bytes patch_record(const Bytes &record, uint32_t fmt, const TypeDefs &defs, const std::vector<FieldPatch> &patches,
				   std::vector<std::string> &wrong) {
	Bytes out = record;
	std::map<std::string, Place> places;
	RecordReader rr(defs);
	rr.on_place = [&](const std::string &path, size_t at, const TypeDef &t, const FieldDef *f) {
		places[path] = Place{at, &t, f ? f->array_length : -1, f ? f->group : -1};
	};
	const Value root = rr.read_record(record, fmt);
	for (auto &p : patches) {
		Bytes before = out;
		try {
			auto it = places.find(resolved(root, p.path));
			if (it == places.end()) throw FormatError("this part of a value cannot be set alone");
			put_value(out, it->second, p.value);
		} catch (const std::exception &e) {
			out = std::move(before);
			wrong.push_back(p.from + ": " + p.path + ": " + e.what());
		}
	}
	return out;
}

void read_patches(const Value &file, const std::string &from, const CoreToc &toc, const TypeDefs &defs, PatchMap &out,
				  std::vector<std::string> &wrong) {
	const Value *records = file.is_object() ? file.find("records") : nullptr;
	if (!records || !records->is_array()) {
		wrong.push_back(from + ": has no list \"records\"");
		return;
	}
	for (size_t i = 0; i < records->items.size(); ++i) {
		const Value &r = records->items[i];
		const std::string who = from + ", record " + std::to_string(i + 1);
		const Value *set = r.find("set"), *sno = r.find("sno"), *group = r.find("group"), *name = r.find("name");
		const TocEntry *e = nullptr;
		if (sno) {
			e = toc.by_id(int32_t(sno->as_int()));
		} else if (group && name) {
			int32_t g = int32_t(group->as_int(-1));
			for (size_t k = 0; group->kind == Value::Kind::String && k < toc.format_hashes().size(); ++k) {
				const TypeDef *t = toc.format_hashes()[k] ? defs.by_format_hash(toc.format_hashes()[k]) : nullptr;
				if (t && (t->name == group->str || t->name == group->str + "Definition")) g = int32_t(k);
			}
			e = toc.by_name(g, name->str);
		}
		if (!e) {
			wrong.push_back(who + ": the game has no such record");
			continue;
		}
		if (!set || !set->is_object()) {
			wrong.push_back(who + ": has no \"set\"");
			continue;
		}
		for (auto &f : set->fields) out[e->id].push_back(FieldPatch{f.first, f.second, who + " (" + e->name + ")"});
	}
}

}  // namespace sw::game
