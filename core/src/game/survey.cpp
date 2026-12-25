#include "survey.h"

#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <map>
#include <set>
#include <unordered_map>

#include "../storage.h"
#include "helper_tables.h"
#include "record.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

namespace {

struct FileSum {
	size_t listed = 0, stored = 0;
	uint64_t bytes = 0, largest = 0;
};

const char *const kParts[] = {"meta", "payload", "paylow", "paymed", "child"};

std::string type_name(const TypeDefs &defs, uint32_t h) {
	const TypeDef *t = defs.find(h);
	return t ? t->name : "?" + std::to_string(h);
}

std::string field_type(const TypeDefs &defs, const FieldDef &f) {
	std::string s;
	for (size_t i = 0; i < f.type.size(); ++i) {
		std::string n = type_name(defs, f.type[i]);
		if (i && n == "DT_NULL") continue;
		s += i ? "<" + n + ">" : n;
	}
	if (f.array_length > 0) s += "[" + std::to_string(f.array_length) + "]";
	return s;
}

bool is_kind(const TypeDefs &defs, const FieldDef &f, Dt dt) {
	for (uint32_t h : f.type) {
		const TypeDef *t = defs.find(h);
		if (t && t->basic && t->dt == dt) return true;
	}
	return false;
}

// SNO links reachable from a type, with the first field path that reaches each group; the same for
// links to balance rows, by balance type.
void links_of(const TypeDefs &defs, const TypeDef &t, const std::string &prefix, int depth, std::set<uint32_t> &open,
			  std::map<int32_t, std::string> &out, std::map<int32_t, std::string> &rows) {
	if (depth > 8 || !open.insert(t.hash).second) return;
	for (auto &f : t.fields) {
		std::string p = prefix.empty() ? f.name : prefix + "." + f.name;
		if ((is_kind(defs, f, Dt::Sno) || is_kind(defs, f, Dt::SnoName)) && f.group >= 0) out.emplace(f.group, p);
		if (is_kind(defs, f, Dt::Gbid) && f.group >= 0) rows.emplace(f.group, p);
		for (uint32_t h : f.type) {
			const TypeDef *sub = defs.find(h);
			if (sub && !sub->basic) links_of(defs, *sub, p, depth + 1, open, out, rows);
		}
	}
	open.erase(t.hash);
}

std::string grouped(uint64_t n) {
	std::string s = std::to_string(n);
	for (int i = int(s.size()) - 3; i > 0; i -= 3) s.insert(size_t(i), ",");
	return s;
}

std::string size_text(uint64_t n) {
	if (n < 1024) return std::to_string(n) + " B";
	if (n < 1024 * 1024) return grouped(n / 1024) + " KB";
	return grouped(n / (1024 * 1024)) + " MB";
}

bool printable(unsigned char c) { return (c >= 0x20 && c < 0x7f) || c == 9 || c == 10; }

}  // namespace

std::string file_index(Storage &s, SnoStore &st, const TypeDefs &defs, size_t samples) {
	std::unordered_map<int32_t, int32_t> group_of;
	std::map<int32_t, std::vector<const TocEntry *>> by_group;
	for (auto &e : st.toc().entries()) {
		group_of[e.id] = e.group;
		by_group[e.group].push_back(&e);
	}
	std::map<int32_t, std::map<std::string, FileSum>> files;
	std::map<std::string, FileSum> others;   // files outside the per-SNO folders, by their folder
	s.for_each_path([&](const std::string &k, const TvfsFile &f) {
		uint64_t n = 0;
		for (auto &sp : f.spans) n += sp.content_size;
		bool here = !f.spans.empty() && s.local().contains(f.spans[0].ekey);
		FileSum *p = nullptr;
		size_t b = k.compare(0, 5, "base/") == 0 ? k.find('/', 5) : std::string::npos;
		if (b != std::string::npos) {
			std::string kind = k.substr(5, b - 5), id = k.substr(b + 1);
			id = id.substr(0, id.find('-'));
			bool digits = !id.empty() && id.size() < 10 && std::all_of(id.begin(), id.end(), [](char c) { return c >= '0' && c <= '9'; });
			bool known = std::find(std::begin(kParts), std::end(kParts), kind) != std::end(kParts);
			if (digits && known) {
				auto g = group_of.find(std::stoi(id));
				if (g != group_of.end()) p = &files[g->second][kind];
			}
		}
		if (!p) {
			size_t last = k.rfind('/');
			p = &others[last == std::string::npos ? "" : k.substr(0, last)];
		}
		p->listed++;
		p->bytes += n;
		p->largest = std::max(p->largest, n);
		if (here) p->stored++;
	});

	RecordReader rr(defs);
	std::map<int32_t, const TypeDef *> types;
	std::map<int32_t, std::map<int32_t, std::string>> out_links, row_links;
	std::map<int32_t, std::set<int32_t>> in_links;
	for (uint32_t g = 0; g < st.toc().group_count(); ++g) {
		const TypeDef *t = defs.by_format_hash(st.toc().format_hash(int32_t(g)));
		if (!t) continue;
		types[int32_t(g)] = t;
		std::set<uint32_t> open;
		links_of(defs, *t, "", 0, open, out_links[int32_t(g)], row_links[int32_t(g)]);
		for (auto &kv : out_links[int32_t(g)]) in_links[kv.first].insert(int32_t(g));
	}
	// what needs what, from the game's own table
	struct Deps {
		size_t entries = 0, out = 0, in = 0;
		std::map<int32_t, size_t> to;
	};
	std::map<int32_t, Deps> deps;
	if (s.exists("base/DependencyTable.dat")) {
		tables::DependencyTable dt = tables::DependencyTable::parse(s.read("base/DependencyTable.dat"));
		for (auto &e : dt.entries) {
			Deps &d = deps[e.sno.group];
			d.entries++;
			d.out += e.count;
			for (uint32_t k = 0; k < e.count; ++k) {
				d.to[dt.refs[e.first + k].group]++;
				deps[dt.refs[e.first + k].group].in++;
			}
		}
	}
	auto group_name = [&](int32_t g) {
		auto t = types.find(g);
		return std::to_string(g) + (t == types.end() ? "" : " " + t->second->name);
	};

	std::string summary = "| Group | Type | SNOs | Parts |\n|---:|---|---:|---|\n", body;
	for (uint32_t gu = 0; gu < st.toc().group_count(); ++gu) {
		int32_t g = int32_t(gu);
		auto it = by_group.find(g);
		size_t count = it == by_group.end() ? 0 : it->second.size();
		auto ti = types.find(g);
		const TypeDef *t = ti == types.end() ? nullptr : ti->second;
		if (!count && !t) continue;
		std::string name = t ? t->name : "(no type)", parts;
		for (auto &kv : files[g]) parts += (parts.empty() ? "" : ", ") + kv.first;
		summary += "| " + std::to_string(g) + " | " + name + " | " + grouped(count) + " | " + parts + " |\n";
		body += "\n### G" + std::to_string(g) + ". " + name + " (group " + std::to_string(g) + ")\n\n";
		body += "- **Count:** " + grouped(count) + " SNOs.\n";
		if (count) {
			std::string names;
			size_t shown = 0, step = std::max<size_t>(1, count / 8);
			for (size_t i = 0; i < count && shown < 8; i += step) {
				if (it->second[i]->name.empty()) continue;
				names += (shown++ ? ", `" : "`") + it->second[i]->name + "`";
			}
			if (shown) body += "- **Names, e.g.:** " + names + ".\n";
			for (const char *kind : kParts) {
				auto p = files[g].find(kind);
				if (p == files[g].end()) continue;
				body += "- **Files, `" + std::string(kind) + "`:** " + grouped(p->second.listed) + " files, " + size_text(p->second.bytes) +
						", largest " + size_text(p->second.largest) + "; " + grouped(p->second.stored) + " stored.\n";
			}
			size_t ok = 0, bad = 0, other = 0;
			std::vector<size_t> sizes;
			step = std::max<size_t>(1, count / std::max<size_t>(1, samples));
			for (size_t i = 0; i < count; i += step) {
				try {
					int32_t id = it->second[i]->id;
					auto rec = st.record(id);
					if (!rec) {
						++other;
						continue;
					}
					sizes.push_back(rec->size());
					uint32_t h = st.record_format_hash(id);
					if (!defs.by_format_hash(h)) continue;
					rr.read_record(*rec, h);
					++ok;
				} catch (const EncryptedError &) {
					++other;
				} catch (const NotFoundError &) {
					++other;
				} catch (const std::exception &) {
					++bad;
				}
			}
			std::sort(sizes.begin(), sizes.end());
			body += "- **Sample:** " + std::to_string(ok) + " records read, " + std::to_string(bad) + " failed, " + std::to_string(other) +
					" encrypted or missing";
			if (!sizes.empty())
				body += "; record size " + grouped(sizes.front()) + " to " + grouped(sizes.back()) + " bytes, median " + grouped(sizes[sizes.size() / 2]);
			body += ".\n";
		}
		if (t) {
			body += "- **Fields (" + std::to_string(t->fields.size()) + "):**";
			for (size_t i = 0; i < t->fields.size(); ++i) {
				auto &f = t->fields[i];
				body += (i ? ", `" : " `") + f.name + "` " + field_type(defs, f);
				if (f.group >= 0 && is_kind(defs, f, Dt::Sno)) body += " → " + std::to_string(f.group);
			}
			body += ".\n";
			std::string line;
			for (auto &kv : out_links[g]) line += (line.empty() ? "" : "; ") + group_name(kv.first) + " (`" + kv.second + "`)";
			if (!line.empty()) body += "- **Links out (SNO):** " + line + ".\n";
			line.clear();
			for (auto &kv : row_links[g]) line += (line.empty() ? "" : ", ") + std::to_string(kv.first) + " (`" + kv.second + "`)";
			if (!line.empty()) body += "- **Links out (GBID, balance type):** " + line + ".\n";
			line.clear();
			for (int32_t from : in_links[g]) line += (line.empty() ? "" : ", ") + group_name(from);
			if (!line.empty()) body += "- **Linked from:** " + line + ".\n";
		}
		auto dep = deps.find(g);
		if (dep != deps.end()) {
			const Deps &d = dep->second;
			std::vector<std::pair<size_t, int32_t>> to;
			for (auto &kv : d.to) to.push_back({kv.second, kv.first});
			std::sort(to.rbegin(), to.rend());
			body += "- **Dependencies (`DependencyTable.dat`):** " + grouped(d.entries) + " SNOs have an entry, " + grouped(d.out) + " edges out, " +
					grouped(d.in) + " edges in";
			for (size_t i = 0; i < to.size(); ++i) body += (i ? ", " : "; to ") + group_name(to[i].second) + " (" + grouped(to[i].first) + ")";
			body += ".\n";
		}
	}
	std::string rest = "| Folder | Files | Size | Stored |\n|---|---:|---:|---:|\n";
	for (auto &kv : others)
		rest += "| `" + (kv.first.empty() ? std::string("/") : kv.first) + "` | " + grouped(kv.second.listed) + " | " + size_text(kv.second.bytes) + " | " +
				grouped(kv.second.stored) + " |\n";
	return "## Summary\n\n" + summary + "\n## Files outside the SNO folders\n\n" + rest + "\n## Groups\n" + body;
}

std::vector<std::string> first_use_order(const std::vector<std::string> &raw, size_t from, size_t to) {
	std::vector<std::string> out;
	to = std::min(to, raw.size());
	for (size_t z = from; z < to; z += 64) {
		size_t end = std::min(z + 64, to);
		for (size_t g = (end - z + 7) / 8; g-- > 0;) {
			size_t a = z + g * 8, m = std::min(a + 4, end), e = std::min(a + 8, end);
			for (size_t i = m; i-- > a;) out.push_back(raw[i]);
			for (size_t i = e; i-- > m;) out.push_back(raw[i]);
		}
	}
	return out;
}

std::vector<std::string> attribute_strings(const std::string &path) {
	std::ifstream f(std::filesystem::u8path(path), std::ios::binary);
	std::vector<char> b((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
	// the first attribute's name with the second's close by
	static const std::string first("\0Axe_Bad_Data\0", 14), second("\0Stash_Slots_Total\0", 19), last = "Item_Unmodifiable";
	auto at = b.begin();
	for (;; ++at) {
		at = std::search(at, b.end(), first.begin(), first.end());
		if (at == b.end()) return {};
		auto lo = at - std::min<ptrdiff_t>(300, at - b.begin()), hi = at + std::min<ptrdiff_t>(300, b.end() - at);
		if (std::search(lo, hi, second.begin(), second.end()) != hi) break;
	}
	size_t c = size_t(at - b.begin()), lo = c > 0x2000 ? c - 0x2000 : 0, hi = std::min(b.size(), c + 0xe000);
	std::vector<std::string> raw;
	std::string s;
	for (size_t i = lo; i < hi; ++i) {
		if (printable((unsigned char)b[i])) {
			s += b[i];
			continue;
		}
		if (s.size() >= 2 && b[i] == 0) raw.push_back(s);
		s.clear();
	}
	size_t x = size_t(std::find(raw.begin(), raw.end(), first.substr(1, 12)) - raw.begin());
	size_t e = size_t(std::find(raw.begin(), raw.end(), last) - raw.begin());
	if (x < 62 || x == raw.size() || e == raw.size()) return {};
	size_t start = x - 62, whole = start + (e - start) / 64 * 64;
	std::vector<std::string> out = first_use_order(raw, start, whole);
	// the last batch shares its strings with others: its groups are aligned on the last name,
	// the second in the second half of its group
	size_t tail = whole + ((e - whole) + 3) % 8;
	std::vector<std::string> end = first_use_order(raw, tail, tail + 64);
	out.insert(out.end(), end.begin(), end.end());
	auto from = std::find(out.begin(), out.end(), first.substr(1, 12));
	return std::vector<std::string>(from, out.end());
}

}  // namespace sw::game
