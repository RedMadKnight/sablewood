#include "patch.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <functional>
#include <limits>
#include <map>
#include <memory>

#include "record.h"

namespace sw::game {

using json::Value;

namespace {

constexpr uint32_t FLAG_EXTERNAL_ARRAY = 0x200000 | 0x400000;  // record.cpp R3: data kept outside the record

struct Place {
	size_t at = 0;
	const TypeDef *type = nullptr;
	int32_t length = -1;  // DT_CHARARRAY's
	int32_t group = -1;   // DT_SNO's
	bool external = false;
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

uint32_t get(const Bytes &b, size_t at) {
	if (at > b.size() || 4 > b.size() - at) throw FormatError("the field lies outside the record");
	return rd_u32le(b.data() + at);
}

// A record with where its values lie.
struct Read {
	std::map<std::string, Place> places;
	Value root;
	Read(const Bytes &b, uint32_t fmt, const TypeDefs &defs) {
		RecordReader rr(defs);
		rr.on_place = [&](const std::string &path, size_t at, const TypeDef &t, const FieldDef *f) {
			places[path] = Place{at, &t, f ? f->array_length : -1, f ? f->group : -1, f && (f->flags & FLAG_EXTERNAL_ARRAY)};
		};
		root = rr.read_record(b, fmt);
	}
};

// A list's element: the list, its elements' number, the element's place among them and its bytes.
struct Element {
	std::string list;
	Place head;            // the list's own field: its data's place, size (and number) at +8, +12 (+16)
	bool poly = false;     // R3: one 8-byte slot per element before the elements
	size_t data = 0, size = 0, count = 0, index = 0, begin = 0, end = 0;
};

Element element(const Bytes &b, const Read &r, const std::string &asked) {
	const std::string path = resolved(r.root, asked);
	const size_t open = path.rfind('[');
	if (open == std::string::npos || path.back() != ']') throw FormatError("names no element of a list");
	Element e;
	e.list = path.substr(0, open);
	e.index = std::stoul(path.substr(open + 1));
	auto head = r.places.find(e.list);
	auto own = r.places.find(path);
	if (head == r.places.end() || own == r.places.end()) throw FormatError("this part of a value cannot be changed alone");
	e.head = head->second;
	e.poly = e.head.type->dt == Dt::PolymorphicVariableArray;
	if (!e.head.type->basic || (!e.poly && e.head.type->dt != Dt::VariableArray)) throw FormatError(e.list + " has a fixed number of elements");
	if (e.head.external) throw FormatError(e.list + " lies in the payload");
	e.data = get(b, e.head.at + 8), e.size = get(b, e.head.at + 12);
	if (e.data > b.size() || e.size > b.size() - e.data) throw FormatError("the list lies outside the record");
	while (r.places.count(e.list + "[" + std::to_string(e.count) + "]")) ++e.count;
	if (e.poly && e.count != get(b, e.head.at + 16)) throw FormatError(e.list + " is not read whole");
	e.begin = own->second.at;
	auto next = r.places.find(e.list + "[" + std::to_string(e.index + 1) + "]");
	e.end = next != r.places.end() ? next->second.at : e.data + e.size;
	if (e.begin < e.data || e.end < e.begin || e.end > e.data + e.size) throw FormatError("the element lies outside its list");
	return e;
}

// Copies `size` bytes at `at` behind the record's end; the copy's place.
size_t copy_behind(Bytes &b, size_t at, size_t size) {
	while (b.size() % 16) b.push_back(0);
	const size_t to = b.size();
	if (to + size > size_t(std::numeric_limits<int32_t>::max())) throw FormatError("the record grows too large");
	b.resize(to + size);
	std::memcpy(b.data() + to, b.data() + at, size);
	return to;
}

// Adds the copy of an element; the new one's path.
std::string add_element(Bytes &b, uint32_t fmt, const TypeDefs &defs, const Read &r, const std::string &like) {
	const Element e = element(b, r, like);
	const size_t old_end = b.size(), one = e.end - e.begin;
	size_t to;
	if (e.poly) {
		// the slots, one more of them, then the elements
		const size_t slots = e.count * 8;
		Bytes data(b.begin() + e.data, b.begin() + e.data + slots);
		data.insert(data.end(), b.begin() + e.data + e.index * 8, b.begin() + e.data + e.index * 8 + 8);
		data.insert(data.end(), b.begin() + e.data + slots, b.begin() + e.data + e.size);
		data.insert(data.end(), b.begin() + e.begin, b.begin() + e.end);
		while (b.size() % 16) b.push_back(0);
		to = b.size();
		b.insert(b.end(), data.begin(), data.end());
		put(b, e.head.at + 12, data.size(), 4);
		put(b, e.head.at + 16, e.count + 1, 4);
	} else {
		const Bytes copy(b.begin() + e.begin, b.begin() + e.end);
		to = copy_behind(b, e.data, e.size);
		b.insert(b.end(), copy.begin(), copy.end());
		put(b, e.head.at + 12, e.size + one, 4);
	}
	put(b, e.head.at + 8, to, 4);
	// its own lists, and theirs, are still those of the element it was copied from
	const std::string path = e.list + "[" + std::to_string(e.count) + "]";
	for (bool shared = true; shared;) {
		shared = false;
		const Read now(b, fmt, defs);
		for (auto &p : now.places) {
			if (p.first.compare(0, path.size(), path) != 0 || p.second.external || !p.second.type->basic) continue;
			const Dt dt = p.second.type->dt;
			if (dt != Dt::VariableArray && dt != Dt::PolymorphicVariableArray && dt != Dt::TagMap) continue;
			const size_t at = get(b, p.second.at + 8), size = get(b, p.second.at + 12);
			if (int32_t(size) < 1 || at >= old_end || p.second.at < old_end) continue;  // copied, or its holder is not yet
			if (dt == Dt::TagMap) throw FormatError(p.first + " is a table of tags, which cannot be copied");
			put(b, p.second.at + 8, copy_behind(b, at, size), 4);
			shared = true;
		}
	}
	return path;
}

void remove_element(Bytes &b, const Read &r, const std::string &path) {
	const Element e = element(b, r, path);
	size_t end = e.data + e.size;
	auto take = [&](size_t from, size_t to) {
		std::memmove(b.data() + from, b.data() + to, end - to);
		end -= to - from;
	};
	take(e.begin, e.end);
	if (e.poly) {
		take(e.data + e.index * 8, e.data + e.index * 8 + 8);
		put(b, e.head.at + 16, e.count - 1, 4);
	}
	put(b, e.head.at + 12, end - e.data, 4);
}

}  // namespace

Bytes patch_record(const Bytes &record, uint32_t fmt, const TypeDefs &defs, const std::vector<FieldPatch> &patches,
				   std::vector<std::string> &wrong) {
	Bytes out = record;
	auto read = std::make_unique<Read>(record, fmt, defs);
	auto set = [&](const std::string &path, const Value &value) {
		auto it = read->places.find(resolved(read->root, path));
		if (it == read->places.end()) throw FormatError("this part of a value cannot be set alone");
		put_value(out, it->second, value);
	};
	for (auto &p : patches) {
		Bytes before = out;
		try {
			if (p.what == FieldPatch::What::Set) {
				set(p.path, p.value);
				continue;
			}
			// the elements are named as they stand after the changes before this one
			read = std::make_unique<Read>(out, fmt, defs);
			if (p.what == FieldPatch::What::Remove) {
				remove_element(out, *read, p.path);
			} else {
				const std::string added = add_element(out, fmt, defs, *read, p.path);
				read = std::make_unique<Read>(out, fmt, defs);
				for (auto &f : p.value.fields) try {
					set(added + (f.first.compare(0, 1, "[") == 0 || f.first.empty() ? "" : ".") + f.first, f.second);
				} catch (const std::exception &x) {
					throw FormatError("the new element's " + f.first + ": " + x.what());
				}
			}
			read = std::make_unique<Read>(out, fmt, defs);
		} catch (const std::exception &e) {
			out = std::move(before);
			if (p.what != FieldPatch::What::Set) read = std::make_unique<Read>(out, fmt, defs);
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
		const Value *add = r.find("add"), *remove = r.find("remove");
		if ((!set && !add && !remove) || (set && !set->is_object()) || (add && !add->is_array()) || (remove && !remove->is_array())) {
			wrong.push_back(who + ": needs \"set\" with names and values, or a list \"add\" or \"remove\"");
			continue;
		}
		const std::string by = who + " (" + e->name + ")";
		std::vector<FieldPatch> given;
		for (size_t k = 0; add && k < add->items.size(); ++k) {
			const Value *like = add->items[k].is_object() ? add->items[k].find("like") : nullptr;
			const Value *with = like ? add->items[k].find("set") : nullptr;
			if (!like || like->kind != Value::Kind::String || (with && !with->is_object()))
				wrong.push_back(by + ": add: needs \"like\", the path of an element, and \"set\" with names and values");
			else
				given.push_back(FieldPatch{like->str, with ? *with : json::make_object(), by + ": add", FieldPatch::What::Add});
		}
		if (set)
			for (auto &f : set->fields) given.push_back(FieldPatch{f.first, f.second, by});
		for (size_t k = 0; remove && k < remove->items.size(); ++k) {
			if (remove->items[k].kind != Value::Kind::String) wrong.push_back(by + ": remove: needs paths of elements");
			else given.push_back(FieldPatch{remove->items[k].str, Value(), by + ": remove", FieldPatch::What::Remove});
		}
		if (given.empty()) continue;
		auto &all = out[e->id];
		all.insert(all.end(), given.begin(), given.end());
	}
}

}  // namespace sw::game
