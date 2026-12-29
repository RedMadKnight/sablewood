// swsurvey: a map of the game's files (the game writes an index of them too: core/src/game/survey.h).
//
//   swsurvey <game_dir> groups <defs.json> [samples]   one block per SNO group: type, parts, sizes, fields, links
//   swsurvey <game_dir> files [limit]                   paths outside the per-SNO folders, and folder totals
//   swsurvey <game_dir> tables                          check the helper tables (sw_tables.h) against CoreTOC
//   swsurvey <game_dir> deps [locale]                   DependencyTable: edges per group, group to group
//   swsurvey <game_dir> dep <id> [locale]               one SNO's dependencies and dependents
//   swsurvey <game_dir> balancetypes <defs.json>        GameBalance type numbers: row type, tables, row counts
//   swsurvey <game_dir> quest <id> <defs.json>          a quest (group 31): phases, objectives, links (docs/11_quests.md)
//   swsurvey <game_dir> quests <defs.json>              all quests and chains: event types, phase graph checks
//   swsurvey <game_dir> images <defs.json>             every atlas frame: handle, texture, frame, UV (docs/11_ui.md)
//   swsurvey <game_dir> ui <id> <defs.json> [images.txt] [locale]  a UI dialog (group 46) as a control tree
//   swsurvey <game_dir> conv <id> <defs.json> [locale]   a conversation (group 12): node tree with speakers and lines (docs/11_conversations.md)
//   swsurvey <game_dir> convs <defs.json>               all conversations: node types, links, text label checks
//   swsurvey <game_dir> depedges [locale]             every DependencyTable edge: group sno group sno
//   swsurvey <game_dir> tileexits <defs.json>         dungeon tiles: exit mask against standable navigation on each edge (docs/11_dungeons.md)
//   swsurvey <game_dir> dungeon <world> <defs.json> [seed] [length]  our own layout over a dungeon's tile pools: map and chunks
//   swsurvey <game_dir> dungeons <defs.json> [seeds]    the generator on every layout 2 world: pools, roles, failures
//   swsurvey <game_dir> rec <id> <defs.json> [locale]    one record as JSON
//   swsurvey <game_dir> dumpgroup <group> <defs.json> [locale]  every record of a group, one JSON line each: {"id","name","r"}
//   swsurvey <game_dir> convvoice <defs.json> [locale] [locale_index]  conversations against their voice banks (CV5)
//   swsurvey <game_dir> formulas <group> <defs.json>     every text formula in a group: functions, references, attributes (docs/11_powers.md)
//   swsurvey <game_dir> cond <id> <defs.json>           a condition (group 51) as an indented tree
//   swsurvey <game_dir> shape <group> <defs.json> [max] [SW_EXTERNAL=1]   field paths over a whole group:
//                                                       how often each is set, polymorphic types, value ranges
//
// It only reads. Nothing in the game folder is written.
#include <algorithm>
#include <cmath>
#include <cctype>
#include <cstdio>
#include <functional>
#include <iostream>
#include <map>
#include <set>
#include <string>
#include <unordered_map>
#include <vector>

#include "game/balance.h"
#include "game/dungeon.h"
#include "game/helper_tables.h"
#include "game/navigation.h"
#include "game/pathfind.h"
#include "game/record.h"
#include "game/sno_store.h"
#include "game/text.h"
#include "game/types.h"
#include "storage.h"

using namespace sw;
using namespace sw::game;

namespace {

struct PartStats {
	size_t listed = 0, stored = 0;
	uint64_t bytes = 0;  // content size as listed
	uint64_t max_bytes = 0;
};

struct GroupFiles {
	PartStats meta, payload, paylow, paymed, child;
	std::set<int32_t> child_ids;
};

bool all_digits(const std::string &s) {
	return !s.empty() && std::all_of(s.begin(), s.end(), [](char c) { return c >= '0' && c <= '9'; });
}

uint64_t listed_size(const TvfsFile &f) {
	uint64_t n = 0;
	for (auto &sp : f.spans) n += sp.content_size;
	return n;
}

std::string type_name(const TypeDefs &defs, uint32_t h) {
	const TypeDef *t = defs.find(h);
	return t ? t->name : "?" + std::to_string(h);
}

std::string field_type(const TypeDefs &defs, const FieldDef &f) {
	std::string s;
	for (size_t i = 0; i < f.type.size(); ++i) {
		std::string n = type_name(defs, f.type[i]);
		if (i) {
			if (n == "DT_NULL") continue;
			s += "<" + n + ">";
		} else {
			s = n;
		}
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

// SNO and GBID links reachable from a type, with the first field path that reaches each.
void collect_links(const TypeDefs &defs, const TypeDef &t, const std::string &prefix, int depth, std::set<uint32_t> &seen,
				   std::map<int32_t, std::string> &sno, std::map<int32_t, std::string> &gbid) {
	if (depth > 8 || !seen.insert(t.hash).second) return;
	for (auto &f : t.fields) {
		std::string p = prefix.empty() ? f.name : prefix + "." + f.name;
		if (is_kind(defs, f, Dt::Sno) || is_kind(defs, f, Dt::SnoName)) {
			if (!sno.count(f.group)) sno[f.group] = p;
		}
		if (is_kind(defs, f, Dt::Gbid)) {
			if (!gbid.count(f.group)) gbid[f.group] = p;
		}
		for (uint32_t h : f.type) {
			const TypeDef *sub = defs.find(h);
			if (sub && !sub->basic) collect_links(defs, *sub, p, depth + 1, seen, sno, gbid);
		}
	}
	seen.erase(t.hash);  // allow the same type under another path, but not recursion
}

void print_part(const char *name, const PartStats &p) {
	if (!p.listed) return;
	std::printf("  %s: listed %zu, stored %zu, listed bytes %llu, largest %llu\n", name, p.listed, p.stored,
				(unsigned long long)p.bytes, (unsigned long long)p.max_bytes);
}

// shape: statistics of field paths over many records. Arrays become "[]"; a polymorphic element
// adds its __type to the path's type set.
struct PathStat {
	size_t seen = 0, set = 0;  // set: not null, not 0, not empty
	size_t max_items = 0, items = 0;
	std::map<std::string, size_t> types;
	std::map<int64_t, size_t> ints;  // small value histogram for numbers (first 24 distinct)
};

void shape_walk(const json::Value &v, const std::string &path, std::map<std::string, PathStat> &st) {
	PathStat &p = st[path];
	p.seen++;
	switch (v.kind) {
	case json::Value::Kind::Null: break;
	case json::Value::Kind::Bool: p.set += v.b; break;
	case json::Value::Kind::Number:
		p.set += v.num != 0;
		if (p.ints.size() < 24 || p.ints.count(v.integer)) p.ints[v.integer]++;
		break;
	case json::Value::Kind::String: p.set += !v.str.empty(); break;
	case json::Value::Kind::Array:
		p.set += !v.items.empty();
		p.items += v.items.size();
		p.max_items = std::max(p.max_items, v.items.size());
		for (auto &it : v.items) shape_walk(it, path + "[]", st);
		break;
	case json::Value::Kind::Object: {
		p.set++;
		// A typed element inside the record (a polymorphic one) names its fields under its type.
		std::string base = path;
		if (const json::Value *t = v.find("__type")) {
			p.types[t->str]++;
			if (!path.empty()) base += "<" + t->str + ">";
		}
		for (auto &kv : v.fields)
			if (kv.first != "__type") shape_walk(kv.second, base + "." + kv.first, st);
		break;
	}
	}
}

// cond: one node of a condition tree (docs/11_conditions.md). Logic nodes (All, Any, AtLeast, Not)
// hold arConditions; every other node is a test whose remaining fields are its parameters.
void print_condition(const json::Value &n, int depth) {
	const json::Value *t = n.find("__type");
	std::string type = t ? t->str : "?";
	const std::string suffix = "Subcondition";
	if (type.size() > suffix.size() && type.compare(type.size() - suffix.size(), suffix.size(), suffix) == 0)
		type.resize(type.size() - suffix.size());
	const json::Value *neg = n.find("bNegate");
	std::printf("%*s%s%s", depth * 2, "", neg && neg->as_int() ? "NOT " : "", type.c_str());
	for (auto &kv : n.fields) {
		const std::string &k = kv.first;
		if (k == "__type" || k == "dwType" || k == "nMaxDepth" || k == "bNegate" || k == "arConditions" || k.rfind("dwPadding", 0) == 0) continue;
		const json::Value &v = kv.second;
		if (v.is_null()) continue;
		if (v.is_object() && v.find("sno")) {
			const json::Value *nm = v.find("name");
			std::printf(" %s=%lld:%s", k.c_str(), (long long)v.find("sno")->as_int(), nm ? nm->str.c_str() : "");
		} else if (v.kind == json::Value::Kind::Number) {
			std::printf(" %s=%g", k.c_str(), v.num);
		} else if (v.kind == json::Value::Kind::String) {
			std::printf(" %s=\"%s\"", k.c_str(), v.str.c_str());
		} else {
			std::string o;
			json::write(o, v, 0);
			if (o.size() > 120) o = o.substr(0, 117) + "...";
			std::printf(" %s=%s", k.c_str(), o.c_str());
		}
	}
	std::printf("\n");
	if (const json::Value *c = n.find("arConditions"))
		for (auto &ch : c->items) print_condition(ch, depth + 1);
}

// quest: the parts of a QuestDefinition a re-implementation needs, in reading order.
std::string sno_ref(const json::Value *v) {
	if (!v || v->is_null()) return "-";
	const json::Value *id = v->find("sno"), *nm = v->find("name");
	return std::to_string(id ? id->as_int() : 0) + ":" + (nm ? nm->str : "");
}
int64_t int_of(const json::Value &o, const char *k, int64_t def = 0) {
	const json::Value *v = o.find(k);
	return v ? v->as_int(def) : def;
}
std::string filters_text(const json::Value &smm) {
	std::string out;
	if (const json::Value *fs = smm.find("arEventFilters"))
		for (auto &f : fs->items) {
			const json::Value *pm = f.find("pMessageFilter");
			std::string t = "?";
			if (pm && !pm->items.empty())
				if (const json::Value *ty = pm->items[0].find("__type")) t = ty->str;
			if (t.rfind("ScriptEventParam", 0) == 0) t = t.substr(16);
			std::string extra;
			if (pm && !pm->items.empty())
				for (auto &kv : pm->items[0].fields) {
					if (kv.first == "__type" || kv.first == "dwType" || kv.first == "eParamType" || kv.second.is_null()) continue;
					if (kv.second.is_object() && kv.second.find("sno")) extra += " " + kv.first + "=" + sno_ref(&kv.second);
					else if (kv.second.kind == json::Value::Kind::Number && kv.second.num != 0) {
						char b[64];
						std::snprintf(b, sizeof b, " %s=%g", kv.first.c_str(), kv.second.num);
						extra += b;
					}
				}
			char key[32];
			std::snprintf(key, sizeof key, "%08llx", (unsigned long long)uint32_t(int_of(f, "tKey")));
			out += " [" + std::string(key) + " " + t + extra + "]";
		}
	return out;
}

void print_quest(const json::Value &q) {
	std::printf("  type %lld, player type %lld, event type %lld, vignette %lld, repeat %lld, bounty type %lld tier %lld, flags %lld\n",
				(long long)int_of(q, "eQuestType"), (long long)int_of(q, "ePlayerQuestType"), (long long)int_of(q, "eEventQuestType"),
				(long long)int_of(q, "eVignetteType"), (long long)int_of(q, "eRepeatType"), (long long)int_of(q, "eBountyType"),
				(long long)int_of(q, "eBountyTier"), (long long)int_of(q, "dwFlags"));
	std::printf("  start world %s, level area %s, start condition %s\n", sno_ref(q.find("snoWorldStartLocation")).c_str(),
				sno_ref(q.find("snoLevelArea")).c_str(), sno_ref(q.find("snoStartCondition")).c_str());
	if (const json::Value *r = q.find("arRequiredCompletedQuests"))
		for (auto &x : r->items) std::printf("  requires %s\n", sno_ref(&x).c_str());
	const json::Value *ph = q.find("arQuestPhases");
	if (!ph) return;
	for (auto &p : ph->items) {
		std::printf("  phase %lld (type %lld, flags %lld)\n", (long long)int_of(p, "dwUID"), (long long)int_of(p, "eType"),
					(long long)int_of(p, "dwFlags"));
		const json::Value *sets = p.find("arCallbackSets");
		if (!sets) continue;
		for (auto &cs : sets->items) {
			std::string to = "no link";
			if (const json::Value *l = cs.find("ptLink"))
				if (!l->items.empty()) to = "phase " + std::to_string(int_of(l->items[0], "dwDestinationPhaseUID"));
			std::printf("    set %lld -> %s%s\n", (long long)int_of(cs, "dwUID"), to.c_str(),
						int_of(cs, "bGiveFirstTimeReward") ? " (first-time reward)" : "");
			if (const json::Value *cbs = cs.find("arCallbacks"))
				for (auto &cb : cbs->items) {
					const json::Value *smm = cb.find("tScriptMessageMap");
					std::printf("      objective %lld: event %lld x%lld", (long long)int_of(cb, "dwUID"),
								smm ? (long long)int_of(*smm, "eEventType") : -1LL, (long long)int_of(cb, "nNeeded"));
					if (cb.find("snoWorld") && !cb.find("snoWorld")->is_null()) std::printf(" world %s", sno_ref(cb.find("snoWorld")).c_str());
					if (smm && smm->find("snoCondition") && !smm->find("snoCondition")->is_null())
						std::printf(" condition %s", sno_ref(smm->find("snoCondition")).c_str());
					if (smm) std::printf("%s", filters_text(*smm).c_str());
					std::printf("\n");
				}
		}
	}
}

// ui: a UIDialogDefinition as a tree of controls (docs/11_ui.md).
struct ImageRef {
	int32_t tex = 0;
	int frame = 0;
	float u0 = 0, v0 = 0, u1 = 0, v1 = 0;
};
std::unordered_map<uint32_t, ImageRef> load_images(const std::string &path) {
	std::unordered_map<uint32_t, ImageRef> m;
	FILE *f = std::fopen(path.c_str(), "r");
	if (!f) return m;
	unsigned h;
	ImageRef r;
	while (std::fscanf(f, "%x %d %d %f %f %f %f%*[^\n]", &h, &r.tex, &r.frame, &r.u0, &r.v0, &r.u1, &r.v1) == 7) m.emplace(h, r);
	std::fclose(f);
	return m;
}
// A bindable property is {value, data_store, data_path, formatter_id}; this gives its value.
const json::Value *bindable(const json::Value *v) {
	if (v && v->is_object())
		if (const json::Value *x = v->find("value")) return x;
	return v;
}
// All optional fields of a style, flattened: hOptional*Fields maps and tFont's map.
void style_fields(const json::Value &st, std::map<std::string, const json::Value *> &out) {
	for (auto &kv : st.fields) {
		if (kv.first.rfind("hOptional", 0) == 0 && kv.second.is_object())
			for (auto &x : kv.second.fields) out[x.first] = &x.second;
		else if (kv.first == "tFont")
			if (const json::Value *m = kv.second.find("hOptionalUIControlFontFields"))
				for (auto &x : m->fields) out[x.first] = &x.second;
	}
}
struct UiPrinter {
	SnoStore &st;
	game::Texts &texts;
	std::unordered_map<uint32_t, ImageRef> &images;
	std::string name(int64_t id) {
		auto e = st.toc().by_id(int32_t(id));
		return std::to_string(id) + ":" + (e ? e->name : std::string("?"));
	}
	std::string image(uint32_t h) {
		char b[160];
		auto it = images.find(h);
		if (it == images.end()) {
			std::snprintf(b, sizeof b, "%08x(?)", h);
			return b;
		}
		auto &r = it->second;
		std::snprintf(b, sizeof b, "%08x=%s#%d uv(%.4f,%.4f,%.4f,%.4f)", h, name(r.tex).c_str(), r.frame, r.u0, r.v0, r.u1, r.v1);
		return b;
	}
	std::string text(const json::Value *h) {
		h = bindable(h);
		if (!h || !h->is_object()) return "";
		const json::Value *l = h->find("snoStringList"), *lab = h->find("szLabel");
		int64_t sl = l ? (l->find("sno") ? l->find("sno")->as_int() : l->as_int()) : 0;
		uint32_t hash = lab ? uint32_t(lab->as_int()) : 0;
		if (!sl && !hash) return "";
		std::string out = name(sl) + "/" + [&] { char b[16]; std::snprintf(b, sizeof b, "%08x", hash); return std::string(b); }();
		if (const game::StringTable *t = sl ? texts.list(int32_t(sl)) : nullptr) {
			auto it = t->by_hash.find(hash);
			if (it != t->by_hash.end()) {
				std::string x = t->entries[it->second].text;
				if (x.size() > 60) x = x.substr(0, 60) + "...";
				out += " \"" + t->entries[it->second].label + "\" = \"" + x + "\"";
			}
		}
		return out;
	}
	std::string handle(const json::Value *h) {
		if (!h || !h->is_object()) return "";
		const json::Value *u = h->find("snoUI"), *c = h->find("szControlName");
		int64_t ui = u ? (u->find("sno") ? u->find("sno")->as_int() : u->as_int()) : 0;
		uint32_t cn = c ? uint32_t(c->as_int()) : 0;
		if (!ui && !cn) return "";
		char b[16];
		std::snprintf(b, sizeof b, "%08x", cn);
		return name(ui) + "/" + b;
	}
	void control(const json::Value &c, int depth, int max_depth) {
		std::string ind(size_t(depth) * 2, ' ');
		const json::Value *nm = c.find("szName");
		std::string type = "?";
		std::map<std::string, const json::Value *> f;
		const json::Value *style = nullptr;
		if (const json::Value *is = c.find("ptInlineStyle"))
			if (!is->items.empty()) {
				style = &is->items[0];
				if (const json::Value *t = style->find("__type")) type = t->str;
				style_fields(*style, f);
			}
		if (type.rfind("UI", 0) == 0) type = type.substr(2);
		if (type.size() > 5 && type.compare(type.size() - 5, 5, "Style") == 0) type.resize(type.size() - 5);
		std::printf("%s%s [%s]", ind.c_str(), nm ? nm->str.c_str() : "", type.c_str());
		if (style) {
			std::string p = handle(style->find("hParentStyle"));
			if (!p.empty()) std::printf(" style<-%s", p.c_str());
		}
		auto num = [&](const char *k) -> std::string {
			auto it = f.find(k);
			if (it == f.end()) return "";
			const json::Value *v = bindable(it->second);
			if (!v || v->is_object()) return "";
			char b[48];
			std::snprintf(b, sizeof b, " %s=%g", k, v->num);
			return b;
		};
		std::string geo;
		for (const char *k : {"nLeft", "nTop", "nRight", "nBottom", "nWidth", "nHeight", "eHorizontalAnchoring", "eVerticalAnchoring", "dwAlpha"}) geo += num(k);
		if (!geo.empty()) std::printf("%s", geo.c_str());
		for (const char *k : {"hImageFrame", "hImageFrameMouseOver", "hImageFramePressed", "hImageFrameDisable", "hMaskImage"}) {
			auto it = f.find(k);
			if (it == f.end()) continue;
			const json::Value *v = bindable(it->second);
			if (v && v->is_object()) v = v->find("hImageHandle");
			if (v && v->num != 0) std::printf("\n%s    %s %s", ind.c_str(), k, image(uint32_t(int64_t(v->num))).c_str());
		}
		for (const char *k : {"snoTiledStyle", "snoBtnTiledStyleNormal", "snoFont", "snoMaterial", "snoBGAnim", "snoOnOpenSound"}) {
			auto it = f.find(k);
			if (it == f.end()) continue;
			const json::Value *v = bindable(it->second);
			int64_t id = v ? (v->is_object() && v->find("sno") ? v->find("sno")->as_int() : int64_t(v->num)) : 0;
			if (id > 0) std::printf("\n%s    %s %s", ind.c_str(), k, name(id).c_str());
		}
		if (auto it = f.find("dwFontSize"); it != f.end()) std::printf(" fontsize=%g", bindable(it->second)->num);
		for (const char *k : {"hText", "hTooltipText"}) {
			auto it = f.find(k);
			if (it == f.end()) continue;
			std::string t = text(it->second);
			if (!t.empty()) std::printf("\n%s    %s %s", ind.c_str(), k, t.c_str());
		}
		if (auto it = f.find("hTemplate"); it != f.end()) {
			std::string t = handle(it->second);
			if (!t.empty()) std::printf("\n%s    template %s", ind.c_str(), t.c_str());
		}
		for (auto &kv : f) {
			if (kv.first.rfind("tOn", 0) != 0 || !kv.second->is_object()) continue;
			const json::Value *bc = kv.second->find("behaviorContainerSno"), *mn = kv.second->find("behaviorMessageName");
			int64_t b = bc ? (bc->find("sno") ? bc->find("sno")->as_int() : int64_t(bc->num)) : 0;
			uint32_t m = mn ? uint32_t(int64_t(mn->num)) : 0;
			const json::Value *ty = kv.second->find("__type");
			if (b > 0 || m) std::printf("\n%s    %s -> %s msg %08x%s", ind.c_str(), kv.first.c_str(), b > 0 ? name(b).c_str() : "-", m,
										ty ? (" (" + ty->str + ")").c_str() : "");
		}
		if (auto it = f.find("tObjectBinding"); it != f.end()) {
			const json::Value *ds = it->second->find("sDataStore"), *dp = it->second->find("sDataPath");
			if ((ds && !ds->str.empty()) || (dp && !dp->str.empty()))
				std::printf("\n%s    binding %s:%s", ind.c_str(), ds ? ds->str.c_str() : "", dp ? dp->str.c_str() : "");
		}
		if (const json::Value *tic = c.find("ptTemplateInstanceConfig"))
			for (auto &cfg : tic->items)
				if (const json::Value *ov = cfg.find("tStyleOverrides"))
					for (auto &o : ov->items) {
						const json::Value *path = o.find("szPathToControl"), *ts = o.find("tStyle");
						std::map<std::string, const json::Value *> of;
						if (ts && !ts->items.empty()) style_fields(ts->items[0], of);
						std::string line;
						for (auto &kv : of) {
							const json::Value *v = bindable(kv.second);
							if (kv.first.rfind("hImage", 0) == 0 && v && v->is_object() && v->find("hImageHandle")) {
								uint32_t h = uint32_t(int64_t(v->find("hImageHandle")->num));
								if (h) line += " " + kv.first + " " + image(h);
							} else if (kv.first == "hText") {
								std::string t = text(kv.second);
								if (!t.empty()) line += " hText " + t;
							} else if (v && !v->is_object() && !v->is_array() && v->num != 0)
								line += " " + kv.first + "=" + [&] { char b[32]; std::snprintf(b, sizeof b, "%g", v->num); return std::string(b); }();
						}
						std::printf("\n%s    override %s:%s", ind.c_str(), path ? path->str.c_str() : "", line.c_str());
					}
		std::printf("\n");
		if (const json::Value *ch = c.find("arChildren")) {
			if (depth + 1 > max_depth) {
				if (!ch->items.empty()) std::printf("%s  (%zu children)\n", ind.c_str(), ch->items.size());
				return;
			}
			for (auto &x : ch->items) control(x, depth + 1, max_depth);
		}
	}
};

// conv: a ConversationDefinition as its node tree.
void print_conv_node(const json::Value &n, int depth, const std::function<std::string(const json::Value *)> &ref,
					 const std::function<std::string(int64_t)> &line_text) {
	std::string ind(size_t(depth) * 2, ' ');
	std::string t = n.find("__type") ? n.find("__type")->str : "?";
	if (t.rfind("Conversation", 0) == 0) t = t.substr(12);
	if (t.size() > 4 && t.compare(t.size() - 4, 4, "Node") == 0) t.resize(t.size() - 4);
	std::printf("%s%s #%lld", ind.c_str(), t.c_str(), (long long)int_of(n, "dwNodeID"));
	int64_t nx = int_of(n, "dwNextNodeID", -1);
	if (nx != -1 && nx != 0xFFFFFFFFLL) std::printf(" next %lld", (long long)nx);
	for (const char *k : {"snoSpeaker", "snoCondition", "snoCannedConversation", "snoSoundOverride"}) {
		const json::Value *v = n.find(k);
		if (v && !v->is_null() && v->find("sno") && v->find("sno")->as_int() > 0) std::printf(" %s=%s", k + 3, ref(v).c_str());
	}
	for (const char *k : {"eSpeakerTarget", "eGender", "ePlayerClass", "dwCannedNodeID", "fIsSkipPoint", "fIsSFX", "dwFlags"}) {
		int64_t v = int_of(n, k, 0);
		if (v != 0 && v != -1) std::printf(" %s=%lld", k, (long long)v);
	}
	if (const json::Value *c = n.find("szComment"); c && !c->str.empty()) std::printf(" // %s", c->str.c_str());
	if (t == "LineSet") std::printf("%s", line_text(int_of(n, "dwNodeID")).c_str());
	std::printf("\n");
	if (const json::Value *ch = n.find("arChildNodes"))
		for (auto &x : ch->items) print_conv_node(x, depth + 1, ref, line_text);
}

std::string sno_label(const CoreToc &toc, int32_t id) {
	const TocEntry *e = toc.by_id(id);
	return e ? std::to_string(e->group) + ":" + e->name : "(not in CoreTOC)";
}

int run_tables(Storage &s, const std::string &cmd, int argc, char **argv) {
	SnoStore st(s);
	const CoreToc &toc = st.toc();
	auto in_toc = [&](const tables::SnoRef &r) {
		const TocEntry *e = toc.by_id(r.id);
		return e ? (e->group == r.group ? 1 : 2) : 0;  // 1 match, 2 other group, 0 missing
	};
	if (cmd == "tables") {
		auto enc = tables::EncryptedSnos::parse(s.read("base/EncryptedSNOs.dat"));
		std::map<int32_t, size_t> eg;
		std::set<uint64_t> keys;
		size_t ok = 0;
		for (auto &e : enc.entries) eg[e.sno.group]++, keys.insert(e.key), ok += in_toc(e.sno) == 1;
		std::printf("EncryptedSNOs: %zu entries, %zu keys, %zu match CoreTOC\n", enc.entries.size(), keys.size(), ok);
		for (auto &kv : eg) std::printf("  group %d: %zu\n", kv.first, kv.second);
		auto rep = tables::ReplacedSnos::parse(s.read("base/CoreTOCReplacedSnosMapping.dat"));
		size_t rin = 0, odd = 0;
		for (auto &e : rep.entries) rin += in_toc(e.sno) != 0, odd += e.a != -1 || e.b != 0;
		std::printf("ReplacedSnosMapping: %zu entries, %zu ids in CoreTOC, %zu with other trailing values\n", rep.entries.size(), rin, odd);
		auto gl = tables::GlobalSnos::parse(s.read("base/GlobalSNO.dat"));
		std::map<int32_t, size_t> firsts;
		ok = 0;
		for (auto &e : gl.entries) firsts[e.first]++, ok += in_toc(e.sno) == 1;
		std::printf("GlobalSNO: %zu entries, %zu match CoreTOC; first value:", gl.entries.size(), ok);
		for (auto &kv : firsts) std::printf(" %d x%zu", kv.first, kv.second);
		std::printf("\n");
		std::vector<std::string> manifests = {"base"};
		s.for_each_path([&](const std::string &k, const TvfsFile &) {
			if (k.find('/') == std::string::npos && k.find('.') == 4 && k.size() <= 11) manifests.push_back(k);
		});
		std::sort(manifests.begin() + 1, manifests.end());
		for (auto &m : manifests) {
			try {
				auto pm = tables::PackageManifest::parse(s.read(m));
				size_t low = 0;
				for (auto &p : pm.payloads) low += p.second == 2;
				std::printf("manifest %s: meta %zu, child %zu, payload %zu (flag 2: %zu), tail %zu\n", m.c_str(), pm.meta.size(),
							pm.children.size(), pm.payloads.size(), low, pm.tail.size());
			} catch (const std::exception &ex) {
				std::printf("manifest %s: %s\n", m.c_str(), ex.what());
			}
		}
		return 0;
	}
	std::string loc = cmd == "dep" ? (argc > 4 ? argv[4] : "") : (argc > 3 ? argv[3] : "");
	auto dt = tables::DependencyTable::parse(s.read(loc.empty() ? "base/DependencyTable.dat" : "base/DependencyTable_" + loc + ".dat"));
	if (cmd == "depedges") {
		// every edge as "group sno group sno", for scripts that follow chains of groups
		for (auto &e : dt.entries)
			for (uint32_t k = 0; k < e.count; ++k) {
				auto &r = dt.refs[e.first + k];
				std::printf("%d %d %d %d\n", e.sno.group, e.sno.id, r.group, r.id);
			}
		return 0;
	}
	if (cmd == "dep") {
		int32_t id = std::stoi(argv[3]);
		for (auto &e : dt.entries) {
			if (e.sno.id != id) continue;
			std::printf("%d %s (group %d): %u dependencies\n", id, sno_label(toc, id).c_str(), e.sno.group, e.count);
			for (uint32_t k = 0; k < e.count; ++k) {
				auto &r = dt.refs[e.first + k];
				std::printf("  -> %d %s\n", r.id, sno_label(toc, r.id).c_str());
			}
		}
		size_t shown = 0, total = 0;
		for (auto &e : dt.entries)
			for (uint32_t k = 0; k < e.count; ++k)
				if (dt.refs[e.first + k].id == id) {
					++total;
					if (shown++ < 40) std::printf("  <- %d %s\n", e.sno.id, sno_label(toc, e.sno.id).c_str());
				}
		std::printf("%zu dependents\n", total);
		return 0;
	}
	size_t emiss = 0, eother = 0, rmiss = 0, rother = 0, shared = 0;
	std::map<std::pair<uint32_t, uint32_t>, size_t> ranges;
	std::map<int32_t, size_t> entries_per_group, edges_out, edges_in, toc_per_group;
	std::map<std::pair<int32_t, int32_t>, size_t> g2g;
	for (auto &e : toc.entries()) toc_per_group[e.group]++;
	for (auto &e : dt.entries) {
		int c = in_toc(e.sno);
		emiss += c == 0, eother += c == 2;
		if (ranges[{e.first, e.count}]++ && e.count) ++shared;
		entries_per_group[e.sno.group]++;
		edges_out[e.sno.group] += e.count;
		for (uint32_t k = 0; k < e.count; ++k) {
			auto &r = dt.refs[e.first + k];
			edges_in[r.group]++;
			g2g[{e.sno.group, r.group}]++;
		}
	}
	for (auto &r : dt.refs) {
		int c = in_toc(r);
		rmiss += c == 0, rother += c == 2;
	}
	std::printf("entries %zu (not in CoreTOC %zu, other group %zu), refs %zu (not in CoreTOC %zu, other group %zu), entries sharing a range %zu\n",
				dt.entries.size(), emiss, eother, dt.refs.size(), rmiss, rother, shared);
	std::set<int32_t> groups;
	for (auto &kv : entries_per_group) groups.insert(kv.first);
	for (auto &kv : edges_in) groups.insert(kv.first);
	for (int32_t g : groups) {
		std::printf("group %d: SNOs %zu, with entry %zu, edges out %zu, edges in %zu; to:", g, toc_per_group[g], entries_per_group[g], edges_out[g], edges_in[g]);
		std::vector<std::pair<size_t, int32_t>> to;
		for (auto &kv : g2g)
			if (kv.first.first == g) to.push_back({kv.second, kv.first.second});
		std::sort(to.rbegin(), to.rend());
		for (auto &t : to) std::printf(" %d(%zu)", t.second, t.first);
		std::printf("\n");
	}
	return 0;
}

}  // namespace

// A map with N (x-) up and E (y+) right: 3 x 3 characters per cell, the tile's letter in the
// middle and its doors on the cell's edges.
static void print_dungeon_map(const dungeon::Layout &l, const std::vector<dungeon::Tile> &tiles) {
	if (l.cell_owner.empty()) return;
	int i0 = 1 << 30, i1 = -(1 << 30), j0 = i0, j1 = i1;
	for (auto &kv : l.cell_owner) {
		i0 = std::min(i0, kv.first.first), i1 = std::max(i1, kv.first.first);
		j0 = std::min(j0, kv.first.second), j1 = std::max(j1, kv.first.second);
	}
	int H = (i1 - i0 + 1) * 3, Wd = (j1 - j0 + 1) * 3;
	std::vector<std::string> g(size_t(H), std::string(size_t(Wd), ' '));
	auto letter = [](dungeon::Role r) {
		switch (r) {
		case dungeon::Role::Entrance: return 'E';
		case dungeon::Role::Boss: return 'B';
		case dungeon::Role::Arena: return 'A';
		case dungeon::Role::Transition: return 'T';
		case dungeon::Role::Poi: return 'P';
		case dungeon::Role::Perimeter: return '.';
		default: return '#';
		}
	};
	for (auto &kv : l.cell_owner) {
		if (kv.second < 0) continue;
		const auto &pl = l.placed[size_t(kv.second)];
		const auto &t = tiles[pl.tile];
		int r = (kv.first.first - i0) * 3 + 1, c = (kv.first.second - j0) * 3 + 1;
		g[size_t(r)][size_t(c)] = letter(t.role);
		if (t.role == dungeon::Role::Perimeter) continue;
		for (int s = 0; s < 4; ++s) {
			if (!(t.mask & dungeon::bit_of_side(s))) continue;
			int seg = t.exit_seg[size_t(s)];
			int ci = s == dungeon::XM ? pl.i : s == dungeon::XP ? pl.i + t.w - 1 : pl.i + seg;
			int cj = s == dungeon::YM ? pl.j : s == dungeon::YP ? pl.j + t.h - 1 : pl.j + seg;
			if (ci != kv.first.first || cj != kv.first.second) continue;
			int rr = r + dungeon::DI[s], cc = c + dungeon::DJ[s];
			g[size_t(rr)][size_t(cc)] = s < 2 ? '|' : '-';
		}
	}
	for (auto &row : g) {
		size_t e = row.find_last_not_of(' ');
		std::printf("  %s\n", e == std::string::npos ? "" : row.substr(0, e + 1).c_str());
	}
}

int main(int argc, char **argv) {
	if (argc < 3) {
		std::fprintf(stderr, "usage: swsurvey <game_dir> groups <defs.json> [samples] | files [limit]\n");
		return 2;
	}
	std::string dir = argv[1], cmd = argv[2];
	try {
		Storage s(dir);
		if (cmd == "files") {
			size_t limit = argc > 3 ? std::stoul(argv[3]) : 5000;
			std::map<std::string, std::pair<size_t, uint64_t>> folders;  // "<root>/<kind>" -> files, bytes
			std::map<std::string, std::pair<size_t, size_t>> stored;     // same key -> listed, stored
			std::vector<std::string> other;
			s.for_each_path([&](const std::string &k, const TvfsFile &f) {
				auto a = k.find('/');
				auto b = a == std::string::npos ? a : k.find('/', a + 1);
				if (b != std::string::npos) {
					std::string kind = k.substr(a + 1, b - a - 1);
					std::string rest = k.substr(b + 1);
					std::string id = rest.substr(0, rest.find('-'));
					if ((kind == "meta" || kind == "payload" || kind == "paylow" || kind == "paymed" || kind == "child") && all_digits(id)) {
						std::string key = k.substr(0, b);
						folders[key].first++;
						folders[key].second += listed_size(f);
						stored[key].first++;
						if (!f.spans.empty() && s.local().contains(f.spans[0].ekey)) stored[key].second++;
						return;
					}
				}
				other.push_back(k);
			});
			for (auto &kv : folders)
				std::printf("folder %s: %zu files, %llu bytes listed, %zu stored locally\n", kv.first.c_str(), kv.second.first,
							(unsigned long long)kv.second.second, stored[kv.first].second);
			std::sort(other.begin(), other.end());
			std::printf("%zu other paths\n", other.size());
			for (size_t i = 0; i < other.size() && i < limit; ++i) {
				auto f = s.find(other[i]);
				bool here = f && !f->spans.empty() && s.local().contains(f->spans[0].ekey);
				std::printf("%s\t%llu\t%s\n", other[i].c_str(), (unsigned long long)(f ? listed_size(*f) : 0), here ? "stored" : "not-stored");
			}
			return 0;
		}
		if (cmd == "tables" || cmd == "deps" || cmd == "dep" || cmd == "depedges") return run_tables(s, cmd, argc, argv);
		if (cmd == "balancetypes") {
			SnoStore st(s);
			TypeDefs defs = TypeDefs::load(read_file(argv[3]));
			Balance bal;
			bal.load(st, defs);
			std::map<int32_t, std::vector<const BalanceTable *>> by;
			for (auto &t : bal.tables()) by[t.balance_type].push_back(&t);
			for (auto &kv : by) {
				size_t rows = 0;
				std::set<std::string> types;
				for (auto *t : kv.second) rows += t->rows.items.size(), types.insert(t->type_name);
				std::printf("balance type %d: %zu tables, %zu rows, row type", kv.first, kv.second.size(), rows);
				for (auto &n : types) std::printf(" %s", n.c_str());
				std::printf("; e.g.");
				for (size_t i = 0; i < kv.second.size() && i < 4; ++i) std::printf(" %s", kv.second[i]->sno_name.c_str());
				std::printf("\n");
			}
			return 0;
		}
		if (cmd == "quest" || cmd == "quests") {
			SnoStore st(s);
			TypeDefs defs = TypeDefs::load(read_file(argv[cmd == "quest" ? 4 : 3]));
			RecordReader rr(defs);
			rr.sno_name = [&](int32_t x) {
				auto e = st.toc().by_id(x);
				return e ? e->name : std::string();
			};
			auto read = [&](int32_t id) { return rr.read_record(*st.record(id), st.record_format_hash(id)); };
			if (cmd == "quest") {
				int32_t id = std::stoi(argv[3]);
				std::printf("%d %s\n", id, sno_label(st.toc(), id).c_str());
				print_quest(read(id));
				return 0;
			}
			std::map<int64_t, size_t> events, ptypes, linkdest_ok;
			std::map<std::string, size_t> notes;
			size_t quests = 0, phases = 0, sets = 0, cbs = 0, links = 0, bad_links = 0, self_links = 0, unreachable = 0,
				   first_not_zero = 0, no_end = 0, cyclic = 0, ends = 0, multi_set_phases = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 31) continue;
				json::Value q = read(e.id);
				++quests;
				const json::Value *ph = q.find("arQuestPhases");
				if (!ph || ph->items.empty()) continue;
				std::map<int64_t, std::vector<int64_t>> next;  // phase -> destination phases (-1: end)
				for (auto &p : ph->items) next[int_of(p, "dwUID")];
				if (int_of(ph->items[0], "dwUID") != 0) ++first_not_zero;
				bool has_end = false;
				for (auto &p : ph->items) {
					++phases;
					ptypes[int_of(p, "eType")]++;
					int64_t uid = int_of(p, "dwUID");
					const json::Value *ss = p.find("arCallbackSets");
					if (ss && ss->items.size() > 1) ++multi_set_phases;
					if (!ss) continue;
					for (auto &cs : ss->items) {
						++sets;
						const json::Value *l = cs.find("ptLink");
						if (l && !l->items.empty()) {
							++links;
							int64_t d = int_of(l->items[0], "dwDestinationPhaseUID");
							if (!next.count(d)) ++bad_links;
							if (d == uid) ++self_links;
							next[uid].push_back(d);
						} else {
							next[uid].push_back(-1);
							has_end = true, ++ends;
						}
						if (const json::Value *c = cs.find("arCallbacks"))
							for (auto &cb : c->items) {
								++cbs;
								if (const json::Value *m = cb.find("tScriptMessageMap")) {
									int64_t ev = int_of(*m, "eEventType");
									events[ev]++;
									char k[96];
									if (const json::Value *fs = m->find("arEventFilters"))
										for (auto &f : fs->items)
											if (const json::Value *pm = f.find("pMessageFilter"))
												if (!pm->items.empty())
													if (const json::Value *ty = pm->items[0].find("__type")) {
														std::snprintf(k, sizeof k, "event %03lld param %s", (long long)ev, ty->str.c_str() + (ty->str.rfind("ScriptEventParam", 0) == 0 ? 16 : 0));
														notes[k]++;
													}
								}
							}
					}
				}
				if (!has_end) ++no_end;
				// reachability from the start phases (eType 1; the first phase when there is none), and cycles
				std::map<int64_t, int> per_type;
				for (auto &p : ph->items) per_type[int_of(p, "eType")]++;
				for (int t = 0; t <= 4; ++t) notes["per quest: eType " + std::to_string(t) + " phases " + std::to_string(std::min(per_type[t], 3))]++;
				std::set<int64_t> seen;
				std::vector<int64_t> stack;
				for (auto &p : ph->items)
					if (int_of(p, "eType") == 1) stack.push_back(int_of(p, "dwUID"));
				if (stack.empty()) stack.push_back(int_of(ph->items[0], "dwUID"));
				while (!stack.empty()) {
					int64_t x = stack.back();
					stack.pop_back();
					if (x < 0 || !seen.insert(x).second) continue;
					for (int64_t d : next[x]) stack.push_back(d);
				}
				unreachable += ph->items.size() - std::min(ph->items.size(), seen.size());
				std::set<int64_t> alt_targets;
				for (auto &p : ph->items) alt_targets.insert(int_of(p, "dwAlternateTextPhaseUID", -1));
				std::set<int64_t> has_in;
				for (auto &kv : next)
					for (int64_t d : kv.second) has_in.insert(d);
				for (size_t pi = 0; pi < ph->items.size(); ++pi) {
					auto &p = ph->items[pi];
					int64_t uid = int_of(p, "dwUID"), et = int_of(p, "eType");
					std::string k = "eType " + std::to_string(et);
					notes[k + (seen.count(uid) ? " reachable" : " not reachable")]++;
					notes[k + (has_in.count(uid) ? " has incoming" : " no incoming")]++;
					notes[k + (pi == 0 ? " first" : "")]++;
					if (alt_targets.count(uid) && int_of(p, "dwAlternateTextPhaseUID", -1) != uid) notes[k + " is another phase's alternate text"]++;
					const json::Value *ss = p.find("arCallbackSets");
					notes[k + " sets " + std::to_string(ss ? std::min<size_t>(ss->items.size(), 3) : 0)]++;
				}
				std::map<int64_t, int> color;
				bool cyc = false;
				std::function<void(int64_t)> dfs = [&](int64_t x) {
					color[x] = 1;
					for (int64_t d : next[x]) {
						if (d < 0 || !next.count(d)) continue;
						if (color[d] == 1) cyc = true;
						else if (color[d] == 0) dfs(d);
					}
					color[x] = 2;
				};
				dfs(int_of(ph->items[0], "dwUID"));
				cyclic += cyc;
			}
			std::printf("quests %zu, phases %zu, callback sets %zu, objectives %zu, links %zu (to a missing phase %zu, to itself %zu), sets with no link %zu\n",
						quests, phases, sets, cbs, links, bad_links, self_links, ends);
			std::printf("first phase uid not 0: %zu; quests with no ending set: %zu; phases not reachable from the first: %zu; quests with a cycle: %zu; phases with more than one set: %zu\n",
						first_not_zero, no_end, unreachable, cyclic, multi_set_phases);
			std::printf("phase eType:");
			for (auto &kv : ptypes) std::printf(" %lld:%zu", (long long)kv.first, kv.second);
			std::printf("\nobjective eEventType (%zu values):", events.size());
			for (auto &kv : events) std::printf(" %lld:%zu", (long long)kv.first, kv.second);
			std::printf("\n");
			for (auto &kv : notes) std::printf("  %s: %zu\n", kv.first.c_str(), kv.second);
			// chains
			size_t chains = 0, steps = 0, missing = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 96) continue;
				json::Value c = read(e.id);
				++chains;
				if (const json::Value *a = c.find("arSteps"))
					for (auto &stp : a->items) {
						++steps;
						const json::Value *q = stp.find("snoQuest");
						if (!q || q->is_null() || !st.toc().by_id(int32_t(q->find("sno")->as_int()))) ++missing;
					}
			}
			std::printf("chains %zu, steps %zu, steps with no quest in CoreTOC %zu\n", chains, steps, missing);
			return 0;
		}
		if (cmd == "images") {
			SnoStore st(s);
			TypeDefs defs = TypeDefs::load(read_file(argv[3]));
			RecordReader rr(defs);
			size_t tex = 0, with = 0, frames = 0, failed = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 44) continue;
				++tex;
				auto rec = st.record(e.id);
				if (!rec) continue;
				json::Value r;
				try {
					r = rr.read_record(*rec, st.record_format_hash(e.id));
				} catch (...) {
					++failed;
					continue;
				}
				const json::Value *fr = r.find("ptFrame");
				if (!fr || fr->items.empty()) continue;
				++with;
				int w = int(r.find("dwWidth") ? r.find("dwWidth")->num : 0), h = int(r.find("dwHeight") ? r.find("dwHeight")->num : 0);
				int i = 0;
				for (auto &x : fr->items) {
					++frames;
					auto g = [&](const char *k) { const json::Value *v = x.find(k); return v ? v->num : 0.0; };
					std::printf("%08x %d %d %.6f %.6f %.6f %.6f %d %d %s\n", uint32_t(int64_t(g("hImageHandle"))), e.id, i++, g("flU0"), g("flV0"), g("flU1"),
								g("flV1"), w, h, e.name.c_str());
				}
			}
			std::fprintf(stderr, "textures %zu, with frames %zu, frames %zu, not read %zu\n", tex, with, frames, failed);
			return 0;
		}
		if (cmd == "ui") {
			SnoStore st(s);
			if (argc > 6) st.set_locale(argv[6]);
			TypeDefs defs = TypeDefs::load(read_file(argv[4]));
			RecordReader rr(defs);
			auto images = load_images(argc > 5 ? argv[5] : "");
			game::Texts texts(st, defs);
			UiPrinter up{st, texts, images};
			std::vector<int32_t> ids;
			if (std::string(argv[3]) == "all") {
				for (auto &e : st.toc().entries())
					if (e.group == 46) ids.push_back(e.id);
			} else
				ids.push_back(std::stoi(argv[3]));
			const char *outdir = std::getenv("SW_UI_OUT");  // with "all": one file per dialog in this folder
			for (int32_t id : ids) {
			FILE *redirect = nullptr;
			if (outdir) redirect = std::freopen((std::string(outdir) + "/" + std::to_string(id) + ".txt").c_str(), "w", stdout);
			(void)redirect;
			json::Value r = rr.read_record(*st.record(id), st.record_format_hash(id));
			std::printf("%s\n", up.name(id).c_str());
			int maxd = 99;
			if (const char *e = std::getenv("SW_UI_DEPTH")) maxd = std::atoi(e);
			if (const json::Value *root = r.find("tUIRoot")) up.control(*root, 0, maxd);
			if (const json::Value *t = r.find("tTemplates")) {
				std::printf("templates: %zu\n", t->items.size());
				if (std::getenv("SW_UI_TEMPLATES"))
					for (auto &x : t->items) up.control(x, 1, maxd);
				else
					for (auto &x : t->items) std::printf("  %s\n", x.find("szName") ? x.find("szName")->str.c_str() : "");
			}
			if (const json::Value *p = r.find("ptStyles")) {
				std::printf("styles: %zu\n", p->items.size());
				for (auto &x : p->items) {
					const json::Value *ps = x.find("ptStyle");
					std::string ty = ps && !ps->items.empty() && ps->items[0].find("__type") ? ps->items[0].find("__type")->str : "";
					std::printf("  %s [%s]\n", x.find("szStyleName") ? x.find("szStyleName")->str.c_str() : "", ty.c_str());
				}
			}
			std::fflush(stdout);
			}
			return 0;
		}
		if (cmd == "conv") {
			SnoStore st(s);
			if (argc > 5) st.set_locale(argv[5]);
			TypeDefs defs = TypeDefs::load(read_file(argv[4]));
			RecordReader rr(defs);
			rr.sno_name = [&](int32_t x) {
				auto e = st.toc().by_id(x);
				return e ? e->name : std::string();
			};
			game::Texts texts(st, defs);
			int32_t id = std::stoi(argv[3]);
			json::Value c = rr.read_record(*st.record(id), st.record_format_hash(id));
			std::printf("%d %s type %lld flags %lld\n", id, sno_label(st.toc(), id).c_str(), (long long)int_of(c, "eConvType"),
						(long long)int_of(c, "dwFlags"));
			const game::StringTable *tab = texts.list_for(id);
			std::printf("string list: %s (%zu entries)\n", tab ? (std::to_string(tab->id) + ":" + tab->name).c_str() : "none",
						tab ? tab->entries.size() : size_t(0));
			std::set<std::string> used;
			// Labels (docs/11_conversations.md CV3): Line<id>.<speaker hex> and VoiceDir<id>.<speaker hex>, where <id>
			// is the LineSet node's id and <speaker hex> the speaker SNO id in upper-case hex.
			auto line_text = [&](int64_t node) -> std::string {
				if (!tab) return "";
				std::string out;
				std::string a = "Line" + std::to_string(node) + ".", b = "VoiceDir" + std::to_string(node) + ".";
				for (auto &e : tab->entries) {
					bool line = e.label.rfind(a, 0) == 0, dir = e.label.rfind(b, 0) == 0;
					if (!line && !dir) continue;
					used.insert(e.label);
					std::string x = e.text;
					if (x.size() > 90) x = x.substr(0, 90) + "...";
					out += "\n      " + std::string(line ? "" : "(direction) ") + "[" + e.label + "] " + x;
				}
				return out;
			};
			if (const json::Value *r = c.find("arRootNodes"))
				for (auto &n : r->items) print_conv_node(n, 1, sno_ref, line_text);
			if (tab)
				for (auto &e : tab->entries)
					if (!used.count(e.label)) std::printf("  unmatched label [%s] %s\n", e.label.c_str(), e.text.substr(0, 80).c_str());
			return 0;
		}
		if (cmd == "convs") {
			SnoStore st(s);
			TypeDefs defs = TypeDefs::load(read_file(argv[3]));
			RecordReader rr(defs);
			game::Texts texts(st, defs);
			std::map<std::string, size_t> n;
			std::map<std::string, size_t> missing_next_kind;
			std::map<int64_t, size_t> ctype, target, pclass, gender;
			std::map<std::string, size_t> label_kinds;
			for (auto &e : st.toc().entries()) {
				if (e.group != 12) continue;
				json::Value c;
				try {
					c = rr.read_record(*st.record(e.id), st.record_format_hash(e.id));
				} catch (...) {
					n["not read"]++;
					continue;
				}
				n["conversations"]++;
				ctype[int_of(c, "eConvType")]++;
				std::set<int64_t> ids;
				std::vector<std::pair<int64_t, int64_t>> nexts;          // node -> next
				std::map<int64_t, std::set<int64_t>> lineset_speakers;  // LineSet id -> speakers of it and its lines
				std::function<void(const json::Value &, int)> walk = [&](const json::Value &x, int depth) {
					std::string t = x.find("__type") ? x.find("__type")->str : "?";
					if (n["node " + t]++ == 0) std::printf("first %s in %d\n", t.c_str(), e.id);
					n["depth " + std::to_string(std::min(depth, 4))]++;
					int64_t id = int_of(x, "dwNodeID");
					if (!ids.insert(id).second) n["duplicate node id"]++;
					int64_t nx = int_of(x, "dwNextNodeID", -1);
					if (nx > 0 && nx != 0xFFFFFFFFLL) nexts.push_back({id, nx});
					auto spk = [&](const json::Value &y) {
						const json::Value *v = y.find("snoSpeaker");
						if (!v) return int64_t(0);
						return v->find("sno") ? v->find("sno")->as_int() : v->as_int();
					};
					if (t == "ConversationLineSetNode") {
						lineset_speakers[id].insert(spk(x));
						if (const json::Value *ch = x.find("arChildNodes")) {
							n["lines per set " + std::to_string(std::min<size_t>(ch->items.size(), 5))]++;
							for (auto &l : ch->items) lineset_speakers[id].insert(spk(l));
						}
					}
					if (t == "ConversationLineNode") {
						target[int_of(x, "eSpeakerTarget")]++;
						pclass[int_of(x, "ePlayerClass")]++;
						gender[int_of(x, "eGender")]++;
						if (const json::Value *so = x.find("snoSoundOverride"); so && so->find("sno") && so->find("sno")->as_int() > 0) n["line with sound override"]++;
					}
					if (const json::Value *v = x.find("snoCondition"); v && v->find("sno") && v->find("sno")->as_int() > 0) n["node with condition " + t]++;
					if (const json::Value *ch = x.find("arChildNodes"))
						for (auto &y : ch->items) walk(y, depth + 1);
				};
				if (const json::Value *r = c.find("arRootNodes"))
					for (auto &x : r->items) walk(x, 0);
				for (auto &p : nexts)
					if (!ids.count(p.second)) {
						n["next to a missing node"]++;
						missing_next_kind[p.second == 0 ? "to 0" : (p.second < 0x10000 ? "small id" : "large id")]++;
					}
				const game::StringTable *tab = texts.list_for(e.id);
				if (!tab) {
					n["conversation without string list"]++;
					continue;
				}
				std::set<int64_t> sets_with_text;
				for (auto &se : tab->entries) {
					const std::string &l = se.label;
					std::string kind;
					size_t dot = l.find('.');
					std::string pre = l.substr(0, dot);
					size_t d = 0;
					while (d < pre.size() && !std::isdigit((unsigned char)pre[d])) ++d;
					std::string word = pre.substr(0, d);
					if (dot == std::string::npos || d == pre.size()) {
						label_kinds["other: " + (word.empty() ? l.substr(0, 12) : word)]++;
						continue;
					}
					int64_t node = std::atoll(pre.c_str() + d);
					std::string hex = l.substr(dot + 1);
					int64_t spk = std::strtoll(hex.c_str(), nullptr, 16);
					auto it = lineset_speakers.find(node);
					if (it == lineset_speakers.end()) label_kinds[word + ": no such LineSet"]++;
					else if (it->second.count(spk)) {
						label_kinds[word + ": LineSet and speaker match"]++;
						if (word == "Line") sets_with_text.insert(node);
					} else
						label_kinds[word + ": LineSet ok, speaker differs"]++;
				}
				n["LineSets"] += lineset_speakers.size();
				n["LineSets with a Line text"] += sets_with_text.size();
			}
			for (auto &kv : n) std::printf("%s: %zu\n", kv.first.c_str(), kv.second);
			for (auto &kv : label_kinds) std::printf("label %s: %zu\n", kv.first.c_str(), kv.second);
			for (auto &kv : missing_next_kind) std::printf("missing next %s: %zu\n", kv.first.c_str(), kv.second);
			auto dump = [](const char *t, std::map<int64_t, size_t> &m) {
				std::printf("%s:", t);
				for (auto &kv : m) std::printf(" %lld:%zu", (long long)kv.first, kv.second);
				std::printf("\n");
			};
			dump("eConvType", ctype);
			dump("line eSpeakerTarget", target);
			dump("line ePlayerClass", pclass);
			dump("line eGender", gender);
			return 0;
		}
		if (cmd == "dumpgroup") {
			SnoStore st(s);
			if (argc > 5) st.set_locale(argv[5]);
			int32_t group = std::stoi(argv[3]);
			TypeDefs defs = TypeDefs::load(read_file(argv[4]));
			RecordReader rr(defs);
			rr.sno_name = [&](int32_t x) {
				auto e = st.toc().by_id(x);
				return e ? e->name : std::string();
			};
			size_t n = 0, failed = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != group) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					std::string out = "{\"id\":" + std::to_string(e.id) + ",\"name\":";
					json::write_string(out, e.name);
					out += ",\"r\":";
					json::write(out, rr.read_record(*rec, st.record_format_hash(e.id)), -1);
					out += "}";
					std::printf("%s\n", out.c_str());
					++n;
				} catch (...) {
					++failed;
				}
			}
			std::fprintf(stderr, "group %d: %zu records, %zu not read\n", group, n, failed);
			return 0;
		}
		if (cmd == "tileexits") {
			// For each scene with eDRLGTileType: standable columns along the four edges of its tile,
			// x- (west of x=0), x+, y-, y+, in a band 2 m deep, any height.
			SnoStore st(s);
			TypeDefs defs = TypeDefs::load(read_file(argv[3]));
			RecordReader rr(defs);
			for (auto &e : st.toc().entries()) {
				if (e.group != 33) continue;
				json::Value r;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					r = rr.read_record(*rec, st.record_format_hash(e.id));
				} catch (...) {
					continue;
				}
				const json::Value *t = r.find("eDRLGTileType");
				if (!t || t->as_int() == 0) continue;
				double tx = r.find("flTileX")->num, ty = r.find("flTileY")->num;
				std::vector<game::NavCell> cells;
				try {
					cells = game::load_navigation(st, defs, e.id);
				} catch (...) {
				}
				game::NavGrid g;
				g.add(cells, {0, 0, 0}, {0, 0, 0, 1});
				int nx = int(tx / game::NavGrid::STEP), ny = int(ty / game::NavGrid::STEP);
				// columns with a standing place at the tile's heights, joined 4-way into regions; the
				// largest region's contact with each edge (within 1 m) is what we print
				const json::Value *bb = r.find("aabbBounds");
				int z0 = -64, z1 = 64;
				if (bb && bb->find("wp") && bb->find("wvExt")) {
					double cz = bb->find("wp")->items[2].num, ez = bb->find("wvExt")->items[2].num;
					z0 = int(std::floor((cz - ez - 1) / game::NavGrid::STEP));
					z1 = int(std::ceil((cz + ez + 1) / game::NavGrid::STEP));
				}
				std::vector<int> reg(size_t(nx) * ny, -1);
				std::vector<char> st_ok(size_t(nx) * ny, 0);
				for (int y = 0; y < ny; ++y)
					for (int x = 0; x < nx; ++x)
						for (int z = z0; z <= z1; ++z)
							if (g.standable(x, y, z)) {
								st_ok[size_t(y) * nx + x] = 1;
								break;
							}
				int best = -1;
				size_t best_n = 0;
				int nreg = 0;
				std::vector<int> stack;
				for (int i = 0; i < nx * ny; ++i) {
					if (!st_ok[i] || reg[i] >= 0) continue;
					size_t n = 0;
					stack.push_back(i);
					reg[i] = nreg;
					while (!stack.empty()) {
						int k = stack.back();
						stack.pop_back();
						++n;
						int x = k % nx, y = k / nx;
						const int nb[4][2] = {{x - 1, y}, {x + 1, y}, {x, y - 1}, {x, y + 1}};
						for (auto &q : nb) {
							if (q[0] < 0 || q[1] < 0 || q[0] >= nx || q[1] >= ny) continue;
							int j = q[1] * nx + q[0];
							if (st_ok[j] && reg[j] < 0) reg[j] = nreg, stack.push_back(j);
						}
					}
					if (n > best_n) best_n = n, best = nreg;
					++nreg;
				}
				size_t side[4] = {0, 0, 0, 0}, mid[4] = {0, 0, 0, 0};  // x-, x+, y-, y+; mid: the middle third of the edge only
				for (int y = 0; y < ny; ++y)
					for (int x = 0; x < nx; ++x) {
						if (reg[size_t(y) * nx + x] != best) continue;
						if (x <= 1) side[0]++;
						if (x >= nx - 2) side[1]++;
						if (y <= 1) side[2]++;
						if (y >= ny - 2) side[3]++;
						bool mid_y = y >= ny / 3 && y < ny - ny / 3, mid_x = x >= nx / 3 && x < nx - nx / 3;
						if (x <= 1 && mid_y) mid[0]++;
						if (x >= nx - 2 && mid_y) mid[1]++;
						if (y <= 1 && mid_x) mid[2]++;
						if (y >= ny - 2 && mid_x) mid[3]++;
					}
				// the sides the tile's map shows open (bits as eDRLGTileType's), -1: no map
				int shown = -1;
				try {
					dungeon::EdgeContact ec = dungeon::tile_edge_contact(st, defs, e.id, r);
					if (ec.map) {
						shown = 0;
						for (int s2 = 0; s2 < 4; ++s2) shown |= ec.shown[size_t(s2)] ? dungeon::bit_of_side(s2) : 0;
					}
				} catch (...) {
				}
				std::printf("map %d\t", shown);
				std::printf("%d\t%lld\t%g\t%g\t%zu\t%zu\t%zu\t%zu\t%zu\t%zu\t%zu\t%zu\t%zu\t%s\n", e.id, (long long)t->as_int(), tx, ty, cells.size(), side[0], side[1],
							side[2], side[3], mid[0], mid[1], mid[2], mid[3], e.name.c_str());
			}
			return 0;
		}
		if (cmd == "barriers") {
			// Shut doors that nothing we read opens, and the breakable twins that stand at the same place (docs/11 QD4q).
			SnoStore st(s);
			TypeDefs defs = TypeDefs::load(read_file(argv[3]));
			RecordReader rr(defs);
			auto flag = [](const json::Value *v, const char *k) {
				auto f = v ? v->find(k) : nullptr;
				return f ? int(f->as_int(0)) : 0;
			};
			auto first = [](const json::Value *v) -> const json::Value * { return v && v->is_array() && !v->items.empty() ? &v->items[0] : nullptr; };
			auto sno = [](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return v->find("sno") ? int32_t(v->find("sno")->as_int(-1)) : -1;
				return int32_t(v->as_int(-1));
			};
			auto name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string("?");
			};
			struct Kind {
				bool door = false, breaks = false, shuts = false, disabled = false, operable = false, guarded = false;
				int32_t prefab = -1;
			};
			std::map<int32_t, Kind> kinds;
			size_t unread = 0;
			auto kind_of = [&](int32_t id) -> const Kind & {
				if (auto it = kinds.find(id); it != kinds.end()) return it->second;
				Kind k;
				try {
					if (auto rec = st.record(id)) {
						auto v = rr.read_record(*rec, st.record_format_hash(id));
						auto g = first(v.find("ptGizmoData"));
						std::string t = g && g->find("__type") ? g->find("__type")->as_string() : std::string();
						k.door = t == "DoorGizmoData", k.breaks = t == "BreakableContainerGizmoData";
						k.shuts = flag(first(v.find("ptCollData")), "eNavBehavior") == 1;
						k.disabled = flag(g, "fGizmoStartsDisabled") != 0, k.operable = flag(g, "fGizmoPlayerOperable") != 0;
						k.guarded = flag(first(v.find("ptServerData")), "fInvulnerable") != 0;
						k.prefab = sno(v.find("snoPrefabAttachment"));
					}
				} catch (const std::exception &) {
					++unread;
				}
				return kinds[id] = k;
			};
			// what quests name: markers and actors
			std::set<std::pair<int32_t, int32_t>> marks;
			std::set<int32_t> actors;
			std::function<void(const json::Value &)> gather = [&](const json::Value &v) {
				if (v.is_object()) {
					if (auto h = v.find("snoMarkerSet")) marks.insert({sno(h), int32_t(v.find("nID") ? v.find("nID")->as_int(-1) : -1)});
					if (auto a = v.find("snoActor")) actors.insert(sno(a));
					for (auto &kv : v.fields) gather(kv.second);
				} else if (v.is_array())
					for (auto &c : v.items) gather(c);
			};
			for (auto &e : st.toc().entries())
				if (e.group == 31) try {
						if (auto rec = st.record(e.id)) gather(rr.read_record(*rec, st.record_format_hash(e.id)));
					} catch (const std::exception &) {
					}
			// The table of dependencies does not name what a marker set places: the doors' ids are looked for in the sets' bytes.
			std::set<int32_t> doors;
			for (auto &e : st.toc().entries())
				if (e.group == 1 && kind_of(e.id).door && kind_of(e.id).shuts) doors.insert(e.id);
			std::map<std::string, size_t> n;
			for (auto &e : st.toc().entries()) {
				if (e.group != 24) continue;
				bool any = false;
				try {
					auto rec = st.record(e.id);
					for (size_t k = 0; rec && k + 4 <= rec->size() && !any; k += 4) {
						int32_t x;
						std::memcpy(&x, rec->data() + k, 4);
						any = doors.count(x) > 0;
					}
				} catch (const std::exception &) {
				}
				if (!any) continue;
				json::Value v;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					v = rr.read_record(*rec, st.record_format_hash(e.id));
				} catch (const std::exception &) {
					continue;
				}
				auto ms = v.find("tMarkerSet");
				if (!ms || !ms->is_array()) continue;
				auto place = [](const json::Value &m, int k) {
					auto t = m.find("transform");
					auto w = t ? t->find("wp") : nullptr;
					return w && w->items.size() == 3 ? w->items[size_t(k)].num : 0.0;
				};
				for (auto &m : ms->items) {
					int32_t a = sno(m.find("snoname"));
					auto b = first(m.find("ptBase"));
					if (a <= 0 || !b || !st.toc().by_id(a) || st.toc().by_id(a)->group != 1) continue;
					const Kind d = kind_of(a);
					if (!d.door || !d.shuts) continue;
					++n["doors that shut a way"];
					auto g = first(b->find("ptActorGizmoData"));
					auto gd = g ? first(g->find("ptDoorGizmoData")) : nullptr;
					auto base = g ? first(g->find("ptMarkerBaseGizmoData")) : nullptr;
					auto gc = g ? first(g->find("ptGizmoConditionData")) : nullptr;
					auto sd = first(b->find("ptServerData"));
					if (flag(gd, "fDoorOpen")) {
						++n["  open"];
						continue;
					}
					bool disabled = d.disabled || flag(base, "fGizmoStartsDisabled");
					if (d.operable && !disabled) {
						++n["  the player opens them"];
						continue;
					}
					if (sno(gc ? gc->find("snoGizmoCondition") : nullptr) > 0 || sno(sd ? sd->find("snoPhasingVisibilityCondition") : nullptr) > 0) {
						++n["  with a condition of their own"];
						continue;
					}
					const int32_t id = m.find("nID") ? int32_t(m.find("nID")->as_int(-1)) : -1;
					if (marks.count({e.id, id}) || actors.count(a)) {
						++n["  named by a quest"];
						continue;
					}
					auto gr = sd ? sd->find("arActorGroups") : nullptr;
					const bool grouped = gr && gr->is_array() && !gr->items.empty();
					int32_t twin = -1;
					bool same = false;
					for (auto &o : ms->items) {
						int32_t t = sno(o.find("snoname"));
						if (&o == &m || t <= 0 || !st.toc().by_id(t) || st.toc().by_id(t)->group != 1) continue;
						double far = 0;
						for (int k = 0; k < 3; ++k) far += (place(o, k) - place(m, k)) * (place(o, k) - place(m, k));
						if (far > 0.25) continue;
						if (kind_of(t).breaks) twin = t, same = kind_of(t).prefab > 0 && kind_of(t).prefab == d.prefab;
					}
					++n[grouped ? "  nobody opens them: with an actor group" : "  nobody opens them"];
					if (d.prefab > 0) ++n[grouped ? "    of those with a group: wear a prefab" : "    wear a prefab"];
					if (twin > 0) ++n[same ? "    with a breakable twin of the same prefab" : "    with another breakable at the place"];
					std::printf("%d:%d\t%s\t%d %s\ttwin %d %s\t%s%s%s\n", e.id, id, name(e.id).c_str(), a, name(a).c_str(), twin, twin > 0 ? name(twin).c_str() : "",
								grouped ? "grouped " : "", d.guarded ? "guarded " : "", same ? "same prefab" : d.prefab > 0 ? "wears a prefab" : "");
				}
			}
			for (auto &kv : n) std::printf("== %s: %zu\n", kv.first.c_str(), kv.second);
			// breakables that shut a way and wear a prefab, and actors made in such pairs
			std::map<int32_t, std::pair<int32_t, int32_t>> pairs;
			for (auto &kv : kinds) {
				if (kv.second.prefab <= 0 || !kv.second.shuts) continue;
				if (kv.second.door) pairs[kv.second.prefab].first = kv.first;
				if (kv.second.breaks) pairs[kv.second.prefab].second = kv.first;
			}
			for (auto &kv : pairs)
				if (kv.second.first && kv.second.second)
					std::printf("== a prefab worn by a door and a breakable: %d %s: %s, %s\n", kv.first, name(kv.first).c_str(), name(kv.second.first).c_str(), name(kv.second.second).c_str());
			std::printf("== %zu actors read, %zu could not be; %td shut doors\n", kinds.size(), unread, std::count_if(kinds.begin(), kinds.end(), [](auto &k) { return k.second.door && k.second.shuts; }));
			return 0;
		}
		if (cmd == "dungeon" || cmd == "dungeons") {
			SnoStore st(s);
			TypeDefs defs = TypeDefs::load(read_file(argv[cmd == "dungeon" ? 4 : 3]));
			auto edges = dungeon::dungeon_edges(s);
			dungeon::SceneTileCache tc(st, defs);
			if (cmd == "dungeon") {
				int32_t world = std::stoi(argv[3]);
				uint64_t seed = argc > 5 ? std::stoull(argv[5]) : 1;
				dungeon::Params p;
				if (argc > 6) p.main_length = std::stoi(argv[6]);
				dungeon::DungeonPools d = dungeon::dungeon_pools(world, edges, tc);
				auto e = st.toc().by_id(world);
				std::printf("world %d %s: %zu pools, %zu tiles\n", world, e ? e->name.c_str() : "?", d.pools.size(), d.tiles.size());
				for (int32_t pid : d.pools) {
					std::printf("  pool %d %s:", pid, d.pool_role[pid].c_str());
					for (auto &t : d.tiles)
						if (t.pool == pid) std::printf(" %s(%d%s)", t.name.c_str(), t.mask, t.must ? ", its own" : "");
					std::printf("\n");
				}
				std::map<std::string, size_t> by_role;
				for (auto &t : d.tiles) by_role[dungeon::role_name(t.role)]++;
				std::printf("  tiles by role:");
				for (auto &kv : by_role) std::printf(" %s %zu", kv.first.c_str(), kv.second);
				std::printf("\n");
				for (auto &t : d.tiles) {
					if (!t.joins) continue;
					std::printf("  joins two sets: %s (%d):", t.name.c_str(), t.mask);
					for (int s = 0; s < 4; ++s) {
						auto se = t.exit_set[size_t(s)] ? st.toc().by_id(t.exit_set[size_t(s)]) : nullptr;
						if (se) std::printf(" %s %s", s == 0 ? "x-" : s == 1 ? "x+" : s == 2 ? "y-" : "y+", se->name.c_str());
					}
					std::printf("\n");
				}
				dungeon::Generator gen(d.tiles, p);
				dungeon::Layout l = gen.run(seed);
				std::printf("seed %llu: %s, %zu tiles placed, %zu joints, %zu bad, %zu open exits", (unsigned long long)seed, l.ok ? "ok" : "FAILED",
							l.placed.size(), l.joints, l.bad_joints, l.open_exits);
				for (auto &n : l.notes) std::printf("; %s", n.c_str());
				std::printf("\n");
				print_dungeon_map(l, d.tiles);
				std::printf("chunks (scene, name, role, mask, position in metres):\n");
				for (auto &pl : l.placed) {
					const auto &t = d.tiles[pl.tile];
					std::printf("  %d\t%s\t%s\t%d\t%d %d 0\tset %d\n", t.id, t.name.c_str(), dungeon::role_name(t.role), t.mask, pl.i * 32, pl.j * 32, t.set);
				}
				return 0;
			}
			int seeds = argc > 4 ? std::stoi(argv[4]) : 3;
			std::map<std::string, size_t> fails, pool_roles, modes;
			size_t worlds = 0, runs = 0, ok = 0, joints = 0, bad = 0, open = 0, seams = 0, joiners = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 48) continue;
				auto rg = edges.equal_range(e.id);
				bool dungeon_world = false;
				for (auto it = rg.first; it != rg.second; ++it) dungeon_world |= it->second.group == 83;
				if (!dungeon_world) continue;
				++worlds;
				dungeon::DungeonPools d = dungeon::dungeon_pools(e.id, edges, tc);
				for (auto &kv : d.pool_role) pool_roles[kv.second]++;
				std::string why;
				size_t wok = 0, wseams = 0;
				std::string how;
				for (int k = 1; k <= seeds; ++k) {
					dungeon::Generator gen(d.tiles, dungeon::Params{});
					dungeon::Layout l = gen.run(uint64_t(k));
					++runs;
					joints += l.joints, bad += l.bad_joints, open += l.open_exits, seams += l.seams, wseams += l.seams;
					for (auto &n : l.notes)
						if (n.rfind("sets ", 0) == 0) how += n + " ";
					for (auto &pl : l.placed) joiners += d.tiles[pl.tile].joins;
					if (l.bad_joints || l.open_exits)
						how += "seed " + std::to_string(k) + ": " + std::to_string(l.bad_joints) + " bad, " + std::to_string(l.open_exits) + " open (" + (l.notes.empty() ? "" : l.notes.back()) + ") ";
					if (l.ok) {
						++ok, ++wok;
						for (auto &n : l.notes) modes[n]++;
					}
					else {
						std::string n = l.notes.empty() ? "joint check" : l.notes.back();
						fails[n]++;
						if (why.empty()) why = n;
					}
				}
				std::printf("%d\t%s\tpools %zu\ttiles %zu\tok %zu/%d\t%s\tseams %zu %s\n", e.id, e.name.c_str(), d.pools.size(), d.tiles.size(), wok, seeds, why.c_str(), wseams, how.c_str());
			}
			std::printf("== %zu dungeon worlds, %zu runs, %zu ok; joints %zu, bad %zu, open exits %zu\n", worlds, runs, ok, joints, bad, open);
			std::printf("== sets of tiles: %zu joints where two meet without a tile made for it, %zu tiles that join two\n", seams, joiners);
			std::printf("== pools by role (counted per world):");
			for (auto &kv : pool_roles) std::printf(" %s %zu", kv.first.c_str(), kv.second);
			std::printf("\n== notes of good runs:");
			for (auto &kv : modes) std::printf(" [%s] %zu", kv.first.c_str(), kv.second);
			std::printf("\n== failures:");
			for (auto &kv : fails) std::printf(" [%s] %zu", kv.first.c_str(), kv.second);
			std::printf("\n");
			return 0;
		}
		if (cmd == "misc" || cmd == "loadlist") {
			// base/misc: loadlists.dat (SNO buckets), 2d_table.dat (image handle -> texture, frame),
			// preloadhelpers.dat (section table). docs/11_loadlists.md.
			auto u32 = [](const Bytes &b, size_t o) {
				uint32_t v = 0;
				if (o + 4 <= b.size()) std::memcpy(&v, b.data() + o, 4);
				return v;
			};
			auto i32 = [&](const Bytes &b, size_t o) { return (int32_t)u32(b, o); };
			Bytes ll = s.read("base/misc/loadlists.dat");
			uint32_t n = u32(ll, 12);
			size_t base = 16 + 24 * (size_t)n;
			if (u32(ll, 0) != 0xAABB0008u || base > ll.size()) throw std::runtime_error("loadlists: unexpected header");
			size_t items = (ll.size() - base) / 8;
			if (cmd == "loadlist") {
				SnoStore st(s);
				uint32_t k = (uint32_t)std::stoul(argv[3]);
				if (k >= n) throw std::runtime_error("no such list");
				size_t r = 16 + 24 * (size_t)k;
				std::printf("list %u: kind %d a %d b %d c %d, %d items\n", k, i32(ll, r), i32(ll, r + 4), i32(ll, r + 8),
				            i32(ll, r + 12), i32(ll, r + 20));
				for (int32_t i = 0; i < i32(ll, r + 20); i++) {
					size_t o = base + 8 * ((size_t)i32(ll, r + 16) + i);
					auto e = st.toc().by_id(i32(ll, o + 4));
					std::printf("%d\t%d\t%s\n", i32(ll, o), i32(ll, o + 4), e ? e->name.c_str() : "");
				}
				return 0;
			}
			std::map<int32_t, std::pair<size_t, size_t>> kinds;  // kind -> lists, items
			size_t next = 0;
			bool contiguous = true;
			for (uint32_t k = 0; k < n; k++) {
				size_t r = 16 + 24 * (size_t)k;
				if ((size_t)i32(ll, r + 16) != next) contiguous = false;
				next += (size_t)i32(ll, r + 20);
				kinds[i32(ll, r)].first++;
				kinds[i32(ll, r)].second += (size_t)i32(ll, r + 20);
			}
			std::set<int32_t> distinct;
			for (size_t i = 0; i < items; i++) distinct.insert(i32(ll, base + 8 * i + 4));
			std::printf("loadlists: %u lists, %zu items, %zu distinct SNOs, contiguous %s\n", n, items, distinct.size(),
			            contiguous && next == items ? "yes" : "no");
			for (auto &kv : kinds) std::printf("  kind %d: %zu lists, %zu items\n", kv.first, kv.second.first, kv.second.second);
			Bytes t2 = s.read("base/misc/2d_table.dat");
			size_t tn = (t2.size() - 4) / 12;
			bool sorted = true;
			for (size_t i = 1; i < tn; i++)
				if (i32(t2, 4 + 12 * i + 4) < i32(t2, 4 + 12 * (i - 1) + 4)) sorted = false;
			std::printf("2d_table: magic %08x, %zu entries (handle, texture SNO, frame), sorted by texture %s\n", u32(t2, 0), tn,
			            sorted ? "yes" : "no");
			Bytes ph = s.read("base/misc/preloadhelpers.dat");
			std::printf("preloadhelpers: head %08x, %zu bytes\n", u32(ph, 0), ph.size());
			for (size_t o = 12; o + 16 <= ph.size() && !u32(ph, o + 8) && !u32(ph, o + 12) && u32(ph, o) < ph.size(); o += 16)
				std::printf("  section %zu: offset %u, %u bytes\n", (o - 12) / 16, u32(ph, o), u32(ph, o + 4));
			return 0;
		}
		if (cmd == "rec") {
			SnoStore st(s);
			if (argc > 5) st.set_locale(argv[5]);
			TypeDefs defs = TypeDefs::load(read_file(argv[4]));
			RecordReader rr(defs);
			rr.sno_name = [&](int32_t x) {
				auto e = st.toc().by_id(x);
				return e ? e->name : std::string();
			};
			int32_t id = std::stoi(argv[3]);
			auto rec = st.record(id);
			if (!rec) {
				std::printf("no record for %d\n", id);
				return 1;
			}
			std::string out;
			json::write(out, rr.read_record(*rec, st.record_format_hash(id)));
			std::printf("%s\n", out.c_str());
			return 0;
		}
		if (cmd == "convvoice") {
			SnoStore st(s);
			std::string loc = argc > 4 ? argv[4] : "plpl";
			size_t li = argc > 5 ? size_t(std::stoi(argv[5])) : 14;
			st.set_locale(loc);
			TypeDefs defs = TypeDefs::load(read_file(argv[3]));
			RecordReader rr(defs);
			std::unordered_map<std::string, int32_t> bank_by_name;
			for (auto &e : st.toc().entries())
				if (e.group == 71) bank_by_name[e.name] = e.id;
			auto sno_of = [](const json::Value *v) -> int64_t {
				if (!v) return 0;
				return v->find("sno") ? v->find("sno")->as_int() : v->as_int();
			};
			std::map<std::string, size_t> n;
			int shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 12) continue;
				n["conversations"]++;
				auto bi = bank_by_name.find(e.name);
				if (bi == bank_by_name.end()) {
					n["no bank of the same name"]++;
					continue;
				}
				auto brec = st.record(bi->second);
				if (!brec) {
					n["bank has no record in base or " + loc]++;
					continue;
				}
				json::Value b = rr.read_record(*brec, st.record_format_hash(bi->second));
				const json::Value *pc = b.find("ptContent");
				if (!pc || pc->items.empty()) continue;
				std::string bt = pc->items[0].find("__type") ? pc->items[0].find("__type")->str : "?";
				n["bank type " + bt]++;
				const json::Value *smp = pc->items[0].find("ptConversationSamples");
				if (!smp) continue;
				json::Value c = rr.read_record(*st.record(e.id), st.record_format_hash(e.id));
				// Line nodes in tree order: (speaker, display times in locale li)
				std::vector<std::pair<int64_t, std::vector<double>>> sets;
				std::function<void(const json::Value &)> walk = [&](const json::Value &x) {
					std::string t = x.find("__type") ? x.find("__type")->str : "";
					if (t == "ConversationLineNode") {
						std::vector<double> dts;
						const json::Value *tdt = x.find("tDisplayTimes");
						if (tdt && tdt->items.size() > li)
							if (const json::Value *a = tdt->items[li].find("flDisplayTime"))
								for (auto &v : a->items) dts.push_back(v.num);
						sets.push_back({sno_of(x.find("snoSpeaker")), dts});
					}
					if (const json::Value *ch = x.find("arChildNodes"))
						for (auto &y : ch->items) walk(y);
				};
				if (const json::Value *r = c.find("arRootNodes"))
					for (auto &x : r->items) walk(x);
				size_t k = smp->items.size();
				n["samples"] += k;
				n["Line nodes"] += sets.size();
				if (k == sets.size()) n["conversations with samples == Line nodes"]++;
				size_t m = std::min(k, sets.size()), sp_ok = 0, dur_ok = 0;
				for (size_t i = 0; i < m; ++i) {
					const json::Value &sm = smp->items[i];
					if (sno_of(sm.find("snoSpeaker")) == sets[i].first) ++sp_ok;
					const json::Value *d = sm.find("flDuration");
					if (d)
						for (double t : sets[i].second)
							if (std::fabs(d->num - t) < 0.01) {
								++dur_ok;
								break;
							}
				}
				n["pairs in order"] += m;
				n["pairs: same speaker"] += sp_ok;
				n["pairs: duration == display time"] += dur_ok;
				if (k == sets.size() && sp_ok == m && dur_ok == m) n["conversations matching fully"]++;
				else if (shown++ < 5)
					std::printf("differs: %d %s samples %zu Line nodes %zu speaker ok %zu duration ok %zu\n", e.id, e.name.c_str(), k, sets.size(), sp_ok, dur_ok);
			}
			for (auto &kv : n) std::printf("%s: %zu\n", kv.first.c_str(), kv.second);
			return 0;
		}
		if (cmd == "formulas") {
			SnoStore st(s);
			int32_t group = std::stoi(argv[3]);
			TypeDefs defs = TypeDefs::load(read_file(argv[4]));
			RecordReader rr(defs);
			std::map<std::string, size_t> fn, attr, kinds, table, root;
			std::map<std::string, std::string> attr_example;
			size_t recs = 0, failed = 0, formulas = 0, empty = 0, numeric = 0, sf_out_of_range = 0, sf_refs = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != group) continue;
				json::Value r;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					r = rr.read_record(*rec, st.record_format_hash(e.id));
				} catch (...) {
					++failed;
					continue;
				}
				++recs;
				size_t nsf = 0;
				if (const json::Value *sf = r.find("ptScriptFormulas")) nsf = sf->items.size();
				std::function<void(const json::Value &, const std::string &)> walk = [&](const json::Value &v, const std::string &path) {
					if (v.is_object()) {
						const json::Value *f = v.find("formula");
						if (f && f->kind == json::Value::Kind::String) {
							++formulas;
							const std::string &x = f->str;
							if (x.empty()) { ++empty; return; }
							bool num = x.find_first_not_of("0123456789.-+ e") == std::string::npos;
							if (num) { ++numeric; return; }
							root[path]++;
							// tokens
							for (size_t i = 0; i < x.size();) {
								char ch = x[i];
								if (std::isalpha((unsigned char)ch) || ch == '_') {
									size_t j = i;
									while (j < x.size() && (std::isalnum((unsigned char)x[j]) || x[j] == '_' || x[j] == '.' || x[j] == '#' || x[j] == '"' ||
															(x[j] == ' ' && j > 0 && x[j - 1] == '.' ) || (x[j] == ' ' && std::count(x.begin() + i, x.begin() + j, '"') % 2 == 1)))
										++j;
									std::string tok = x.substr(i, j - i);
									size_t k = j;
									while (k < x.size() && x[k] == ' ') ++k;
									bool call = k < x.size() && x[k] == '(';
									if (call) {
										fn[tok]++;
										kinds["function call"]++;
										if (tok == "Table") {
											size_t a = k + 1, b = x.find(',', a);
											if (b != std::string::npos) {
												std::string arg = x.substr(a, b - a);
												arg.erase(std::remove(arg.begin(), arg.end(), ' '), arg.end());
												table[arg]++;
											}
										}
									} else if (tok.rfind("SF_", 0) == 0 && tok.find('.') == std::string::npos) {
										kinds["SF_n (script formula)"]++;
										++sf_refs;
										if (size_t(std::atoi(tok.c_str() + 3)) >= nsf) ++sf_out_of_range;
									} else {
										std::string head = tok.substr(0, tok.find_first_of(".#"));
										if (tok.find('.') != std::string::npos) {
											kinds["dotted: " + head]++;
											if (!attr_example.count("." + head)) attr_example["." + head] = tok;
										} else {
											std::string base = tok.substr(0, tok.find('#'));
											if (base == "true" || base == "false") kinds["true/false"]++;
											else {
												kinds[tok.find('#') != std::string::npos ? "name#parameter" : "name"]++;
												attr[base]++;
												if (!attr_example.count(base)) attr_example[base] = tok;
											}
										}
									}
									i = j;
								} else
									++i;
							}
							return;
						}
						for (auto &kv : v.fields) walk(kv.second, path.empty() ? kv.first : path + "." + kv.first);
					} else if (v.is_array())
						for (auto &x : v.items) walk(x, path + "[]");
				};
				walk(r, "");
			}
			std::printf("group %d: records %zu, not read %zu, formula fields %zu (empty %zu, plain numbers %zu, expressions %zu)\n", group, recs, failed,
						formulas, empty, numeric, formulas - empty - numeric);
			std::printf("SF_n references %zu, of which past the record's ptScriptFormulas %zu\n", sf_refs, sf_out_of_range);
			auto top = [](const char *t, std::map<std::string, size_t> &m, size_t k, std::map<std::string, std::string> *ex = nullptr) {
				std::vector<std::pair<size_t, std::string>> v;
				for (auto &kv : m) v.push_back({kv.second, kv.first});
				std::sort(v.rbegin(), v.rend());
				std::printf("%s (%zu distinct):", t, v.size());
				for (size_t i = 0; i < v.size() && i < k; ++i) {
					std::printf(" %s:%zu", v[i].second.c_str(), v[i].first);
					if (ex && ex->count(v[i].second) && (*ex)[v[i].second] != v[i].second) std::printf("(%s)", (*ex)[v[i].second].c_str());
				}
				std::printf("\n");
			};
			top("kinds", kinds, 60, &attr_example);
			top("functions", fn, 60);
			top("Table first argument", table, 40);
			top("names", attr, 120, &attr_example);
			top("fields holding expressions", root, 40);
			return 0;
		}
		if (cmd == "cond") {
			SnoStore st(s);
			int32_t id = std::stoi(argv[3]);
			TypeDefs defs = TypeDefs::load(read_file(argv[4]));
			RecordReader rr(defs);
			rr.sno_name = [&](int32_t x) {
				auto e = st.toc().by_id(x);
				return e ? e->name : std::string();
			};
			auto rec = st.record(id);
			if (!rec) throw NotFoundError("no record for SNO " + std::string(argv[3]));
			json::Value v = rr.read_record(*rec, st.record_format_hash(id));
			std::printf("%d %s\n", id, sno_label(st.toc(), id).c_str());
			if (const json::Value *r = v.find("ptRootCondition"))
				for (auto &n : r->items) print_condition(n, 1);
			return 0;
		}
		if (cmd == "shape") {
			SnoStore st(s);
			int32_t group = std::stoi(argv[3]);
			TypeDefs defs = TypeDefs::load(read_file(argv[4]));
			size_t max = argc > 5 ? std::stoul(argv[5]) : 100000;
			RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			std::map<std::string, PathStat> stats;
			size_t n = 0, bad = 0;
			std::vector<int32_t> ids;
			for (auto &e : st.toc().entries())
				if (e.group == group) ids.push_back(e.id);
			size_t step = std::max<size_t>(1, ids.size() / max);
			for (size_t i = 0; i < ids.size(); i += step) {
				try {
					auto rec = st.record(ids[i]);
					if (!rec) continue;
					std::optional<Bytes> ext;
					rr.external = nullptr;
					if (std::getenv("SW_EXTERNAL")) {
						ext = st.try_read(Part::Payload, ids[i]);
						if (ext) rr.external = &*ext;
					}
					shape_walk(rr.read_record(*rec, st.record_format_hash(ids[i])), "", stats);
					++n;
				} catch (const std::exception &) {
					++bad;
				}
			}
			std::printf("group %d: %zu records read, %zu not read\n", group, n, bad);
			for (auto &kv : stats) {
				const PathStat &p = kv.second;
				std::printf("%s\tseen %zu\tset %zu", kv.first.empty() ? "(root)" : kv.first.c_str(), p.seen, p.set);
				if (p.items) std::printf("\titems %zu max %zu", p.items, p.max_items);
				if (!p.types.empty()) {
					std::printf("\ttypes");
					for (auto &t : p.types) std::printf(" %s:%zu", t.first.c_str(), t.second);
				}
				if (!p.ints.empty() && p.ints.size() <= 12) {
					std::printf("\tvalues");
					for (auto &t : p.ints) std::printf(" %lld:%zu", (long long)t.first, t.second);
				}
				std::printf("\n");
			}
			return 0;
		}
		if (cmd != "groups" || argc < 4) throw NotFoundError("unknown command");
		size_t samples = argc > 4 ? std::stoul(argv[4]) : 25;
		SnoStore st(s);
		TypeDefs defs = TypeDefs::load(read_file(argv[3]));
		RecordReader rr(defs);

		std::unordered_map<int32_t, int32_t> group_of;
		std::map<int32_t, std::vector<const TocEntry *>> by_group;
		for (auto &e : st.toc().entries()) {
			group_of[e.id] = e.group;
			by_group[e.group].push_back(&e);
		}
		// One pass over base/ for the per-SNO folders.
		std::map<int32_t, GroupFiles> files;
		size_t orphans = 0;
		s.for_each_path([&](const std::string &k, const TvfsFile &f) {
			if (k.compare(0, 5, "base/") != 0) return;
			auto b = k.find('/', 5);
			if (b == std::string::npos) return;
			std::string kind = k.substr(5, b - 5), rest = k.substr(b + 1);
			std::string ids = rest.substr(0, rest.find('-'));
			if (!all_digits(ids)) return;
			int32_t id = std::stoi(ids);
			auto g = group_of.find(id);
			if (g == group_of.end()) {
				++orphans;
				return;
			}
			GroupFiles &gf = files[g->second];
			PartStats *p = kind == "meta" ? &gf.meta : kind == "payload" ? &gf.payload : kind == "paylow" ? &gf.paylow
						   : kind == "paymed" ? &gf.paymed : kind == "child" ? &gf.child : nullptr;
			if (!p) return;
			uint64_t n = listed_size(f);
			p->listed++;
			p->bytes += n;
			p->max_bytes = std::max(p->max_bytes, n);
			if (!f.spans.empty() && s.local().contains(f.spans[0].ekey)) p->stored++;
			if (kind == "child") gf.child_ids.insert(id);
		});
		std::map<int32_t, size_t> shared_from, shared_to;
		for (auto &kv : st.shared().map) {
			auto a = group_of.find(kv.first);
			if (a != group_of.end()) shared_from[a->second]++;
		}
		std::printf("ids in base/ folders with no CoreTOC entry: %zu\n", orphans);

		for (uint32_t g = 0; g < st.toc().group_count(); ++g) {
			uint32_t fmt = st.toc().format_hash(int32_t(g));
			auto it = by_group.find(int32_t(g));
			size_t count = it == by_group.end() ? 0 : it->second.size();
			const TypeDef *t = defs.by_format_hash(fmt);
			if (!count && !t) continue;
			std::printf("\n=== group %u: %s (format %08x), %zu SNOs\n", g, t ? t->name.c_str() : "(no type)", fmt, count);
			if (t) {
				const TypeDef *byg = nullptr;
				for (auto &kv : defs.all())
					if (kv.second.sno_group == int32_t(g)) byg = &kv.second;
				if (byg && byg != t) std::printf("  note: definitions give group %u to %s\n", g, byg->name.c_str());
			}
			if (count) {
				size_t named = 0;
				for (auto *e : it->second) named += !e->name.empty();
				std::printf("  named %zu, blank names %zu\n", named, count - named);
				GroupFiles &gf = files[int32_t(g)];
				print_part("meta", gf.meta);
				print_part("payload", gf.payload);
				print_part("paylow", gf.paylow);
				print_part("paymed", gf.paymed);
				if (gf.child.listed) {
					print_part("child", gf.child);
					std::printf("  child: %zu SNOs have child files\n", gf.child_ids.size());
				}
				if (shared_from[int32_t(g)]) std::printf("  shared payload mapping: %zu SNOs\n", shared_from[int32_t(g)]);
				// names: spread sample
				std::printf("  names:");
				size_t shown = 0, step = std::max<size_t>(1, count / 8);
				for (size_t i = 0; i < count && shown < 8; i += step) {
					if (it->second[i]->name.empty()) continue;
					std::printf(" %d:%s", it->second[i]->id, it->second[i]->name.c_str());
					++shown;
				}
				std::printf("\n");
				// records: spread sample
				size_t ok = 0, bad = 0, enc = 0, none = 0, other_fmt = 0, ext = 0;
				std::vector<size_t> sizes;
				std::set<std::string> other_fmts;
				std::string first_error;
				step = std::max<size_t>(1, count / samples);
				for (size_t i = 0; i < count; i += step) {
					int32_t id = it->second[i]->id;
					try {
						auto rec = st.record(id);
						if (!rec) {
							++none;
							continue;
						}
						sizes.push_back(rec->size());
						uint32_t rf = st.record_format_hash(id);
						if (rf != fmt) {
							++other_fmt;
							other_fmts.insert(type_name(defs, rf));
							const TypeDef *rt = defs.by_format_hash(rf);
							if (rt) other_fmts.insert(rt->name);
						}
						if (!defs.by_format_hash(rf)) continue;
						RecordStats stats;
						rr.read_record(*rec, rf, &stats);
						ext += stats.external_arrays;
						++ok;
					} catch (const EncryptedError &) {
						++enc;
					} catch (const NotFoundError &) {
						++none;
					} catch (const std::exception &ex) {
						if (bad++ == 0) first_error = "SNO " + std::to_string(id) + ": " + ex.what();
					}
				}
				std::sort(sizes.begin(), sizes.end());
				std::printf("  sample records: read %zu, failed %zu, encrypted %zu, missing %zu, other header format %zu",
							ok, bad, enc, none, other_fmt);
				if (!sizes.empty())
					std::printf(", size min %zu median %zu max %zu", sizes.front(), sizes[sizes.size() / 2], sizes.back());
				if (ext) std::printf(", external arrays %zu", ext);
				std::printf("\n");
				for (auto &n : other_fmts) std::printf("  header format type: %s\n", n.c_str());
				if (!first_error.empty()) std::printf("  first error: %s\n", first_error.c_str());
			}
			if (t) {
				std::printf("  type size %u, %zu fields:", t->size, t->fields.size());
				for (auto &f : t->fields) {
					std::printf(" %s:%s", f.name.c_str(), field_type(defs, f).c_str());
					if (f.group >= 0 && (is_kind(defs, f, Dt::Sno) || is_kind(defs, f, Dt::SnoName) || is_kind(defs, f, Dt::Gbid)))
						std::printf("(g%d)", f.group);
				}
				std::printf("\n");
				std::map<int32_t, std::string> sno, gbid;
				std::set<uint32_t> seen;
				collect_links(defs, *t, "", 0, seen, sno, gbid);
				if (!sno.empty()) {
					std::printf("  sno links:");
					for (auto &kv : sno) std::printf(" g%d(%s)", kv.first, kv.second.c_str());
					std::printf("\n");
				}
				if (!gbid.empty()) {
					std::printf("  gbid links:");
					for (auto &kv : gbid) std::printf(" bt%d(%s)", kv.first, kv.second.c_str());
					std::printf("\n");
				}
			}
		}
		return 0;
	} catch (const std::exception &e) {
		std::fprintf(stderr, "error: %s\n", e.what());
		return 1;
	}
}
