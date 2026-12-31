#include "actor.h"

#include <algorithm>
#include <set>
#include <map>
#include <mutex>
#include <optional>
#include <climits>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "appearance.h"
#include "model_export.h"

#include "../bytes.h"
#include "record.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

using json::Value;

namespace {

int32_t sno_of(const Value *v) {
	if (!v || v->is_null()) return -1;
	if (v->is_object()) {
		auto s = v->find("sno");
		return s ? int32_t(s->as_int(-1)) : -1;
	}
	return int32_t(v->as_int(-1));
}

uint32_t gbid_of(const Value *v) {
	if (!v) return 0;
	if (v->kind == Value::Kind::String) return uint32_t(std::stoul(v->as_string(), nullptr, 0));
	return uint32_t(v->as_int());
}

}  // namespace

ActorInfo actor_from_record(int32_t id, const std::string &name, const Value &r) {
	ActorInfo a;
	a.id = id, a.name = name;
	a.appearance = sno_of(r.find("snoAppearance"));
	if (auto ad = r.find("arActorAppearanceAddOnEntries"); ad && ad->is_array())
		for (auto &e : ad->items) {
			ActorAddOn o;
			o.type = gbid_of(e.find("gbidAddOnType"));
			o.appearance = sno_of(e.find("snoAppearance"));
			if (o.appearance > 0) a.addons.push_back(o);
		}
	if (auto as = r.find("arAnimSets"); as && as->is_array())
		for (auto &e : as->items)
			if (int32_t s = sno_of(&e); s > 0) a.anim_sets.push_back(s);
	if (auto md = r.find("ptMonsterData"); md && md->is_array() && !md->items.empty())
		if (auto g = md->items[0].find("eGender")) a.woman = g->as_int() == 1;
	if (auto nd = r.find("ptNPCData"); nd && nd->is_array() && !nd->items.empty()) {
		a.npc_set = sno_of(nd->items[0].find("snoNPCComponentSet"));
		if (auto gl = nd->items[0].find("tGeneratedLooks"); gl && gl->is_array())
			for (auto &g : gl->items) {
				NpcLook l;
				if (auto n = g.find("sName")) l.name = uint32_t(n->as_int());
				if (auto c = g.find("arComponents"); c && c->is_array())
					for (auto &x : c->items) l.components.push_back(uint32_t(x.as_int()));
				a.npc_looks.push_back(std::move(l));
			}
	}
	if (auto nd = r.find("ptNPCData"); nd && nd->is_array() && !nd->items.empty())
		if (auto lo = nd->items[0].find("ptLoadOuts"); lo && lo->is_array())
			for (auto &l : lo->items) {
				ActorLoadout o;
				o.main_hand = sno_of(l.find("snoMainHand"));
				o.off_hand = sno_of(l.find("snoOffHand"));
				if (o.main_hand > 0 || o.off_hand > 0) a.loadouts.push_back(o);
			}
	return a;
}

ItemLook item_from_record(int32_t id, const std::string &name, const Value &r) {
	ItemLook l;
	l.item = id, l.name = name;
	l.actor = sno_of(r.find("snoActor"));
	l.item_type = sno_of(r.find("snoItemType"));
	return l;
}

const char *npc_part_suffix(int type) {
	static const char *s[] = {"HED", "TRS", "LEG", "HLM"};
	return type >= 0 && type < 4 ? s[type] : "";
}

NpcBody npc_body_from_set(const Value &set, int32_t set_id, const NpcLook *look) {
	NpcBody body;
	body.set = set_id;
	struct App {
		int32_t sno;
		std::string name, suffix;
		int nn;
	};
	std::vector<App> apps;
	if (auto ar = set.find("arAppearances"); ar && ar->is_array())
		for (auto &a : ar->items) {
			App x{sno_of(&a), "", "", -1};
			if (auto n = a.find("name")) x.name = n->as_string();
			auto u2 = x.name.rfind('_');
			if (u2 != std::string::npos && u2 > 0) {
				x.suffix = x.name.substr(u2 + 1);
				auto u1 = x.name.rfind('_', u2 - 1);
				if (u1 != std::string::npos) {
					std::string nn = x.name.substr(u1 + 1, u2 - u1 - 1);
					if (!nn.empty() && nn.find_first_not_of("0123456789") == std::string::npos) x.nn = std::stoi(nn);
				}
			}
			for (auto &c : x.suffix) c = char(std::toupper(static_cast<unsigned char>(c)));
			if (x.sno > 0) apps.push_back(x);
		}
	auto ids = set.find("arNPCComponentIdsPerType");
	auto styles = set.find("arNPCComponentStylesPerType");
	for (int t = 0; t < 4; ++t) {
		const Value *ti = ids && ids->is_array() && size_t(t) < ids->items.size() ? &ids->items[size_t(t)] : nullptr;
		const Value *ts = styles && styles->is_array() && size_t(t) < styles->items.size() ? &styles->items[size_t(t)] : nullptr;
		NpcPart p;
		p.type = t;
		if (look && size_t(t) < look->components.size()) p.component = look->components[size_t(t)];
		else if (ti && !ti->items.empty()) p.component = uint32_t(ti->items[0].as_int());
		if (p.component == 0) continue;  // nothing of this type
		if (ti)
			for (size_t k = 0; k < ti->items.size(); ++k)
				if (uint32_t(ti->items[k].as_int()) == p.component && ts && k < ts->items.size()) p.style = int(ts->items[k].as_int());
		const App *pick = nullptr;
		for (auto &a : apps)
			if (a.suffix == npc_part_suffix(t)) {
				if (p.style >= 0 && a.nn == p.style) {
					pick = &a;
					p.by_style = true;
					break;
				}
				if (!pick) pick = &a;
			}
		if (!pick) continue;
		p.appearance = pick->sno, p.name = pick->name;
		body.parts.push_back(p);
	}
	// A set with no components of any type is a whole person in its appearances (npcM_iosef: one
	// appearance, the four component lists empty; the prologue's monk in the stocks wears it with
	// no tGeneratedLooks): each appearance is worn as it is.
	bool any = false;
	if (ids && ids->is_array())
		for (auto &ti : ids->items) any = any || (ti.is_array() && !ti.items.empty());
	// So is the only appearance of a set whose components it is not named for (npcF_valtha, 1043097: one component for all
	// four types, no _HED, _TRS... in the name; the witch of quest 589390 was a staff in the air).
	if (body.parts.empty() && (!any || apps.size() == 1))
		for (auto &a : apps) {
			NpcPart p;
			p.type = 0;
			p.appearance = a.sno, p.name = a.name;
			body.parts.push_back(p);
		}
	return body;
}

ActorInfo load_actor(SnoStore &st, const TypeDefs &defs, int32_t id) {
	RecordReader rr(defs);
	auto rec = st.record(id);
	if (!rec) throw FormatError("SNO " + std::to_string(id) + " is not in the storage");
	auto e = st.toc().by_id(id);
	return actor_from_record(id, e ? e->name : std::string(), rr.read_record(*rec, st.record_format_hash(id)));
}

std::vector<std::pair<int32_t, int32_t>> anim_set_entries(const Value &set, bool woman) {
	std::vector<std::pair<int32_t, int32_t>> out;
	if (auto l = set.find("ptPowerEntryList"); l && l->is_array())
		for (auto &e : l->items) {
			int32_t p = sno_of(e.find("snoPower")), an = sno_of(e.find("snoAnim"));
			if (int32_t f = woman ? sno_of(e.find("snoFemaleOverrideAnim")) : -1; f > 0) an = f;
			if (p > 0 && an > 0) out.push_back({p, an});
		}
	return out;
}

bool is_woman(SnoStore &st, const ActorInfo &actor) {
	if (actor.woman) return true;
	auto base = st.toc().by_id(actor.appearance);
	if (!base || base->name.size() < 5 || base->name.rfind("_base00") == std::string::npos) return false;
	return base->name[3] == 'F' || base->name[3] == 'f';
}

// An actor's animations by key. The game picks a set by what the actor holds: first the sets
// whose ptWeaponClasses has `weapon_class` (0: nothing in hand; a barbarian's barb_base gives
// barM_HTH_nav_idle, its bar_skills_DW the two axes' barM_DW_nav_idle) and that are not a mount's
// (eActorMountType -1), in the actor's order; then the other sets, for keys those lack.
std::map<std::string, int32_t> actor_animations(SnoStore &st, const TypeDefs &defs, const ActorInfo &actor, int weapon_class) {
	std::map<std::string, int32_t> out;
	RecordReader rr(defs);
	std::vector<std::pair<int32_t, Value>> sets;
	for (int32_t s : actor.anim_sets) {
		auto rec = st.record(s);
		if (rec) sets.push_back({s, rr.read_record(*rec, st.record_format_hash(s))});
	}
	auto fits = [&](const Value &set) {
		auto m = set.find("eActorMountType");
		if (m && m->as_int(-1) != -1) return false;
		auto w = set.find("ptWeaponClasses");
		if (!w || !w->is_array()) return weapon_class == 0;
		// a set that names no weapon class is for whatever is held (the prologue's monk:
		// Frac_Prologue_IosefSeatedDisturbed, first in his list with ptWeaponClasses [], gives
		// his AnimKey_Neutral before NPC_Idle's [0])
		if (w->items.empty()) return true;
		for (auto &x : w->items)
			if (x.as_int(-1) == weapon_class) return true;
		return false;
	};
	const bool woman = is_woman(st, actor);
	for (int pass = 0; pass < 2; ++pass)
		for (auto &s : sets) {
			if (fits(s.second) != (pass == 0)) continue;
			for (auto &pe : anim_set_entries(s.second, woman)) {
				auto e = st.toc().by_id(pe.first);
				std::string name = e ? e->name : std::to_string(pe.first);
				out.emplace(name, pe.second);  // the first set wins
			}
		}
	return out;
}

HeroStyle hero_style;
std::string hero_start_set;

// M15: a hero's armour parts by slot and style number: "<lp><family><nn><slot>" (lower case).
static std::array<std::map<int, const TocEntry *>, 5> armour_parts(const std::map<std::string, const TocEntry *> &names, const std::string &lp) {
	std::array<std::map<int, const TocEntry *>, 5> out;
	for (auto &kv : names) {
		const std::string &n = kv.first;
		for (int k = 0; k < 5; ++k) {
			size_t sl = std::strlen(ARMOUR_SLOTS[k]);
			if (n.size() <= lp.size() + sl || n.compare(n.size() - sl, sl, ARMOUR_SLOTS[k]) != 0) continue;
			std::string mid = n.substr(lp.size(), n.size() - lp.size() - sl);
			size_t d = mid.find_first_of("0123456789");
			if (d == 0 || d == std::string::npos || mid.find_first_not_of("0123456789", d) != std::string::npos) continue;
			out[size_t(k)].emplace(std::atoi(mid.c_str() + d), kv.second);
		}
	}
	return out;
}

// The hero's part names (lower case) and their prefix "<prefix>_", or an empty prefix.
static std::map<std::string, const TocEntry *> hero_part_names(SnoStore &st, const ActorInfo &actor, std::string &lp) {
	std::map<std::string, const TocEntry *> names;
	lp.clear();
	auto base = st.toc().by_id(actor.appearance);
	if (!base) return names;
	std::string prefix = base->name;
	auto cut = prefix.rfind("_base00");
	if (cut == std::string::npos) return names;
	prefix.resize(cut);
	for (auto &c : prefix) c = char(std::tolower(static_cast<unsigned char>(c)));
	lp = prefix + "_";
	for (auto &e : st.toc().entries()) {
		if (e.group != base->group || e.name.size() <= lp.size()) continue;
		std::string n = e.name;
		for (auto &c : n) c = char(std::tolower(static_cast<unsigned char>(c)));
		if (n.compare(0, lp.size(), lp) == 0) names.emplace(n, &e);
	}
	return names;
}

std::array<std::vector<WardrobeItem>, 5> wardrobe(SnoStore &st, const TypeDefs &defs, const ActorInfo &hero) {
	std::array<std::vector<WardrobeItem>, 5> out;
	std::string lp;
	auto names = hero_part_names(st, hero, lp);
	if (lp.empty()) return out;
	auto styles = armour_parts(names, lp);
	// an item's name begins with its kind, or has it after an expansion's or a season's mark ("X2_Boots_Generic_base17"); the
	// item type (snoItemType) says the slot. Those that begin with it come first: of one style the first item met is kept.
	static const std::pair<const char *, int> kinds[] = {{"helm_", 0}, {"chest_", 1}, {"gloves_", 2}, {"pants_", 3}, {"legs_", 3}, {"boots_", 4}};
	static const std::pair<const char *, int> types[] = {{"Helm", 0}, {"ChestArmor", 1}, {"Gloves", 2}, {"Legs", 3}, {"Pants", 3}, {"Boots", 4}};
	std::array<std::set<int>, 5> seen;
	RecordReader rr(defs);
	rr.sno_name = [&](int32_t id) {
		auto e = st.toc().by_id(id);
		return e ? e->name : std::string();
	};
	std::array<std::vector<const TocEntry *>, 2> named;
	for (auto &e : st.toc().entries()) {
		if (e.group != ITEM_GROUP) continue;
		std::string n = e.name;
		for (auto &c : n) c = char(std::tolower(static_cast<unsigned char>(c)));
		int first = -1;
		for (auto &k : kinds) {
			if (n.compare(0, std::strlen(k.first), k.first) == 0) first = 0;
			else if (first < 0 && n.find(std::string("_") + k.first) != std::string::npos) first = 1;
		}
		if (first >= 0) named[size_t(first)].push_back(&e);
	}
	auto all = named[0];
	all.insert(all.end(), named[1].begin(), named[1].end());
	for (const TocEntry *ep : all) {
		const TocEntry &e = *ep;
		try {
			auto rec = st.record(e.id);
			if (!rec) continue;
			auto r = rr.read_record(*rec, st.record_format_hash(e.id));
			int slot = -1;
			if (auto t = r.find("snoItemType"))
				if (auto tn = t->find("name"))
					for (auto &k : types)
						if (tn->str == k.first) slot = k.second;
			if (slot < 0) continue;
			int style = 0;
			if (auto v = r.find("dwComponentStyle")) style = int(v->as_int());
			auto part = styles[size_t(slot)].find(style);
			if (style <= 0 || part == styles[size_t(slot)].end() || !seen[size_t(slot)].insert(style).second) continue;
			WardrobeItem w;
			w.item = e.id, w.style = style, w.item_name = e.name;
			w.appearance = part->second->id, w.part_name = part->second->name;
			if (auto d = r.find("ptInitialDyes"); d && d->is_array())
				for (auto &x : d->items)
					if (int32_t id = sno_of(&x); id > 0) w.dyes.push_back(id);
			out[size_t(slot)].push_back(std::move(w));
		} catch (const std::exception &) {
			// encrypted or unreadable: left out
		}
	}
	for (auto &v : out) std::sort(v.begin(), v.end(), [](const WardrobeItem &a, const WardrobeItem &b) { return a.style < b.style; });
	return out;
}

namespace {
// every item's type, actor, classes and mount or companion, read once per storage (12,501 records)
struct ItemRow {
	int32_t item;
	std::string name, actor, type;
	std::array<bool, 8> usable;
	int32_t mount = -1, companion = -1;
};
std::mutex item_rows_lock;
const std::vector<ItemRow> &item_rows(SnoStore &st, const TypeDefs &defs) {
	static const SnoStore *cached_for = nullptr;
	static std::vector<ItemRow> rows;
	if (cached_for != &st) {
		rows.clear();
		RecordReader rr(defs);
		rr.sno_name = [&](int32_t id) {
			auto e = st.toc().by_id(id);
			return e ? e->name : std::string();
		};
		for (auto &e : st.toc().entries()) {
			if (e.group != ITEM_GROUP) continue;
			try {
				auto rec = st.record(e.id);
				if (!rec) continue;
				auto r = rr.read_record(*rec, st.record_format_hash(e.id));
				ItemRow row{e.id, e.name, {}, {}, {}};
				if (auto a = r.find("snoActor"))
					if (auto n = a->find("name")) row.actor = n->str;
				if (auto t = r.find("snoItemType"))
					if (auto n = t->find("name")) row.type = n->str;
				if (auto u = r.find("fUsableByClass"); u && u->is_array())
					for (size_t i = 0; i < 8 && i < u->items.size(); ++i) row.usable[i] = u->items[i].as_int() != 0 || u->items[i].num != 0;
				row.mount = sno_of(r.find("snoMount"));
				row.companion = sno_of(r.find("snoCompanion"));
				if (!row.actor.empty() && !row.type.empty()) rows.push_back(std::move(row));
			} catch (const std::exception &) {
				// encrypted or unreadable: left out
			}
		}
		cached_for = &st;
	}
	return rows;
}
}  // namespace

std::array<std::vector<GearItem>, 3> wardrobe_gear(SnoStore &st, const TypeDefs &defs, int player_class) {
	std::lock_guard<std::mutex> guard(item_rows_lock);
	auto &rows = item_rows(st, defs);
	static const std::set<std::string> one_hand{"Sword", "Axe", "Mace", "Dagger", "Wand", "Flail", "Scythe"};
	static const std::set<std::string> two_hand{"Sword2H", "Axe2H", "Mace2H", "Mace2HDruid", "Bow", "Crossbow", "Crossbow2H", "Staff",
	                                           "StaffSorcerer", "StaffDruid", "Polearm", "Scythe2H", "Glaive", "Quarterstaff",
	                                           "Amazon_Spear", "Sword_Phase_Blade", "Axe_Berserker_Axe"};
	static const std::set<std::string> off_hand{"Shield", "Focus", "OffHandTotem", "FocusBookOffHand", "DaggerOffHand", "ShieldHTH", "Amazon_Shield"};
	std::array<std::vector<GearItem>, 3> out;
	std::array<std::set<std::string>, 3> seen;
	for (auto &r : rows) {
		if (player_class >= 0 && player_class < 8 && !r.usable[size_t(player_class)]) continue;
		auto add = [&](int k) {
			if (seen[size_t(k)].insert(r.actor).second) out[size_t(k)].push_back({r.item, r.name, r.actor, r.type});
		};
		if (one_hand.count(r.type) || two_hand.count(r.type)) add(0);
		if (one_hand.count(r.type) || off_hand.count(r.type)) add(1);
		if (r.type == "CosmeticBack") add(2);
	}
	for (auto &v : out) std::sort(v.begin(), v.end(), [](const GearItem &a, const GearItem &b) { return a.actor_name < b.actor_name; });
	return out;
}

RiderAnims rider_anims(SnoStore &st, const TypeDefs &defs, const ActorInfo &hero, int mount_type) {
	RiderAnims out;
	RecordReader rr(defs);
	rr.sno_name = [&](int32_t id) {
		auto e = st.toc().by_id(id);
		return e ? e->name : std::string();
	};
	auto base = st.toc().by_id(hero.appearance);
	if (!base || base->name.size() < 4) return out;
	auto lower = [](std::string t) {
		for (auto &c : t) c = char(std::tolower(static_cast<unsigned char>(c)));
		return t;
	};
	// the class's riding sets: "<cls>_mount..." (cls the base appearance's first three letters), told
	// apart by eActorMountType
	std::string prefix = lower(base->name.substr(0, 3)) + "_mount";
	bool female = base->name[3] == 'F' || base->name[3] == 'f';
	for (auto &e : st.toc().entries()) {
		if (e.group != ANIM_SET_GROUP) continue;
		std::string n = lower(e.name);
		if (n.compare(0, prefix.size(), prefix) != 0) continue;
		try {
			auto rec = st.record(e.id);
			if (!rec) continue;
			auto r = rr.read_record(*rec, st.record_format_hash(e.id));
			auto t = r.find("eActorMountType");
			if (!t || int(t->as_int()) != mount_type) continue;
			out.anim_set = e.id, out.set_name = e.name;
			if (auto l = r.find("ptPowerEntryList"); l && l->is_array())
				for (auto &x : l->items) {
					auto p = x.find("snoPower");
					auto pn = p ? p->find("name") : nullptr;
					if (!pn) continue;
					int32_t a = sno_of(x.find("snoAnim")), fa = sno_of(x.find("snoFemaleOverrideAnim"));
					int32_t pick = female && fa > 0 ? fa : a;
					if (pick > 0) out.anims[pn->str] = pick;
				}
			break;
		} catch (const std::exception &) {
		}
	}
	return out;
}

std::array<std::vector<MountGearItem>, 4> mount_gear(SnoStore &st, const TypeDefs &defs) {
	std::lock_guard<std::mutex> guard(item_rows_lock);
	auto &rows = item_rows(st, defs);
	RecordReader rr(defs);
	rr.sno_name = [&](int32_t id) {
		auto e = st.toc().by_id(id);
		return e ? e->name : std::string();
	};
	auto name_of = [&](int32_t id) {
		auto e = id > 0 ? st.toc().by_id(id) : nullptr;
		return e ? e->name : std::string();
	};
	// the body a name is for: mount appearances and armour end in _horse, _cat or _chimera
	auto body_of = [](const std::string &n) -> std::string {
		for (const char *b : {"horse", "cat", "chimera"})
			if (n.find(std::string("_") + b) != std::string::npos) return b;
		return {};
	};
	std::array<std::vector<MountGearItem>, 4> out;
	std::array<std::set<int32_t>, 4> seen;
	for (auto &r : rows) {
		MountGearItem m;
		m.item = r.item, m.item_name = r.name, m.type_name = r.type;
		int k = -1;
		if (r.type == "MountItem" && r.mount > 0) {
			k = 0, m.target = r.mount;
			try {  // the mount actor's own appearance names its body
				if (auto rec = st.record(r.mount)) {
					auto a = rr.read_record(*rec, st.record_format_hash(r.mount));
					m.body = body_of(name_of(sno_of(a.find("snoAppearance"))));
				}
			} catch (const std::exception &) {
			}
		} else if (r.type == "HorseArmor" || r.type == "CatArmor" || r.type == "Trophy") {
			// the worn model is the appearance named as the item's actor (its own actor shows the
			// dropped item)
			auto e = st.toc().by_name(APPEARANCE_GROUP, r.actor);
			if (!e) continue;
			k = r.type == "Trophy" ? 2 : 1, m.target = e->id;
			m.body = r.type == "HorseArmor" ? "horse" : r.type == "CatArmor" ? "cat" : "";
		} else if (r.type == "CompanionItem" && r.companion > 0) {
			k = 3, m.target = r.companion;
		}
		if (k < 0 || !seen[size_t(k)].insert(m.target).second) continue;
		m.target_name = name_of(m.target);
		out[size_t(k)].push_back(std::move(m));
	}
	for (auto &v : out)
		std::sort(v.begin(), v.end(), [](const MountGearItem &a, const MountGearItem &b) { return a.target_name < b.target_name; });
	return out;
}

WardrobePose wardrobe_pose(SnoStore &st, const TypeDefs &defs, const ActorInfo &hero, int32_t main, int32_t off) {
	WardrobePose out;
	RecordReader rr(defs);
	rr.sno_name = [&](int32_t id) {
		auto e = st.toc().by_id(id);
		return e ? e->name : std::string();
	};
	auto read = [&](int32_t id) -> std::optional<Value> {
		if (id <= 0) return std::nullopt;
		try {
			auto rec = st.record(id);
			if (!rec) return std::nullopt;
			return rr.read_record(*rec, st.record_format_hash(id));
		} catch (const std::exception &) {
			return std::nullopt;
		}
	};
	// an item's weapon class: its type's eWeaponClass (0 for none)
	auto weapon_class = [&](int32_t item) {
		auto r = read(item);
		if (!r) return 0;
		auto t = read(sno_of(r->find("snoItemType")));
		if (!t) return 0;
		auto w = t->find("eWeaponClass");
		return w ? std::max(0, int(w->as_int())) : 0;
	};
	int m = weapon_class(main), o = weapon_class(off);
	// the pair as the anim sets list it (our reading of which set lists what): 9 two one-handed
	// weapons, 14/15 one-handed with a shield, 16 a shield alone, 25 an off hand alone, 26/30/27
	// a sword, dagger or wand with an off hand (focus or totem)
	bool shield = o == 14 || o == 15 || o == 16, focus = o == 31 || o == 32;
	std::vector<int> want;
	if (m == 0 && o == 0) want = {0};
	else if (m == 0) want = shield ? std::vector<int>{16, 14, 15} : std::vector<int>{25};
	else if (o == 0) want = {m};
	else if (shield) want = {o == 16 ? 14 : o, 28, 14, 15, m};
	else if (focus) want = {m == 2 ? 30 : m == 8 ? 27 : 26, 26, 30, 27, m};
	else want = {9, 29, m};
	out.weapon_class = want.front();
	// the class's wardrobe sets: "<cls>_..._ui_wardrobe", cls the base appearance's first three letters
	auto base = st.toc().by_id(hero.appearance);
	if (!base || base->name.size() < 4) return out;
	auto lower = [](std::string t) {
		for (auto &c : t) c = char(std::tolower(static_cast<unsigned char>(c)));
		return t;
	};
	std::string cls = lower(base->name.substr(0, 3));
	bool female = base->name[3] == 'F' || base->name[3] == 'f';
	std::vector<std::pair<std::vector<int>, const TocEntry *>> sets;
	const std::string tail = "_ui_wardrobe";
	for (auto &e : st.toc().entries()) {
		if (e.group != ANIM_SET_GROUP) continue;
		std::string n = lower(e.name);
		if (n.size() <= cls.size() + tail.size() || n.compare(0, cls.size() + 1, cls + "_") != 0 ||
		    n.compare(n.size() - tail.size(), tail.size(), tail) != 0)
			continue;
		std::vector<int> classes;
		if (auto r = read(e.id))
			if (auto w = r->find("ptWeaponClasses"); w && w->is_array())
				for (auto &x : w->items) classes.push_back(int(x.as_int()));
		sets.push_back({classes, &e});
	}
	const TocEntry *pick = nullptr;
	for (int w : want) {
		for (auto &s : sets)
			if (std::find(s.first.begin(), s.first.end(), w) != s.first.end() ||
			    (w == 0 && s.first.empty())) {
				pick = s.second;
				break;
			}
		if (pick) break;
	}
	if (!pick) return out;
	out.anim_set = pick->id, out.set_name = pick->name;
	if (auto r = read(pick->id))
		if (auto l = r->find("ptPowerEntryList"); l && l->is_array())
			for (auto &e : l->items) {
				auto p = e.find("snoPower");
				std::string pn = p && p->find("name") ? p->find("name")->str : std::string();
				if (pn != "ui_wardrobe_idle") continue;
				int32_t a = sno_of(e.find("snoAnim")), fa = sno_of(e.find("snoFemaleOverrideAnim"));
				out.anim = female && fa > 0 ? fa : a;
				if (auto an = st.toc().by_id(out.anim)) out.anim_name = an->name;
				break;
			}
	return out;
}

std::vector<HeroPart> hero_body(SnoStore &st, const ActorInfo &actor) {
	std::vector<HeroPart> out;
	auto base = st.toc().by_id(actor.appearance);
	if (!base) return out;
	out.push_back({base->name, actor.appearance});
	std::string prefix = base->name;
	auto cut = prefix.rfind("_base00");
	if (cut == std::string::npos) return out;
	prefix.resize(cut);
	// names are matched without case (palM_p01); a class with no base01 armour takes its first
	// set (lowest SNO) that has all four pieces (the paladin: crft44)
	auto lower = [](std::string t) {
		for (auto &c : t) c = char(std::tolower(static_cast<unsigned char>(c)));
		return t;
	};
	std::map<std::string, const TocEntry *> names;
	std::string lp = lower(prefix) + "_";
	for (auto &e : st.toc().entries())
		if (e.group == base->group && lower(e.name).compare(0, lp.size(), lp) == 0) names.emplace(lower(e.name), &e);
	std::string set = hero_start_set.empty() ? std::string("base01") : lower(hero_start_set);
	auto has_set = [&](const std::string &s) {
		for (const char *k : {"_trs", "_glv", "_leg", "_bts"})
			if (!names.count(lp + s + k)) return false;
		return true;
	};
	if (!has_set(set)) {
		int32_t best = INT32_MAX;
		for (auto &kv : names) {
			const std::string &n = kv.first;
			if (n.size() < lp.size() + 4 || n.compare(n.size() - 4, 4, "_trs") != 0) continue;
			std::string s = n.substr(lp.size(), n.size() - lp.size() - 4);
			if (kv.second->id < best && has_set(s)) best = kv.second->id, set = s;
		}
	}
	// the chosen face and hair style, when the hero has that part
	auto pick = [&](char kind, int n) {
		char b[8];
		std::snprintf(b, sizeof b, "%c%02d", kind, n);
		return n >= 0 && names.count(lp + b) ? std::string(b) : std::string(1, kind) + "01";
	};
	std::vector<std::string> parts{pick('p', hero_style.face), pick('h', hero_style.hair)};
	if (hero_style.beard > 0) {
		char b[8];
		std::snprintf(b, sizeof b, "b%02d", hero_style.beard);
		parts.push_back(b);
	}
	for (const std::string &part : parts)
		if (auto it = names.find(lp + part); it != names.end()) out.push_back({it->second->name, it->second->id});
	// the armour: the default set, or per slot the style picked in the wardrobe (M15)
	if (hero_style.armour) {
		auto styles = armour_parts(names, lp);
		for (int k = 0; k < 5; ++k) {
			int want = hero_style.armour_style[size_t(k)];
			const TocEntry *e = nullptr;
			if (want > 0) {
				if (auto it = styles[size_t(k)].find(want); it != styles[size_t(k)].end()) e = it->second;
			} else if (want == 0 && k != 0) {
				if (auto it = names.find(lp + set + ARMOUR_SLOTS[k]); it != names.end()) e = it->second;
			}
			if (e) out.push_back({e->name, e->id});
		}
	}
	if (hero_style.jewelry >= 0) {
		// named the other way round: "jwl00_rogF"
		char b[16];
		std::snprintf(b, sizeof b, "jwl%02d_", hero_style.jewelry);
		std::string want = b + lower(prefix);
		for (auto &e : st.toc().entries())
			if (e.group == base->group && e.name.size() == want.size() && lower(e.name) == want) {
				out.push_back({e.name, e.id});
				break;
			}
	}
	return out;
}

HeroSkin hero_skin(SnoStore &st, const TypeDefs &defs, const std::vector<HeroPart> &parts) {
	HeroSkin out;
	RecordReader rr(defs);
	rr.sno_name = [&](int32_t id) {
		auto e = st.toc().by_id(id);
		return e ? e->name : std::string();
	};
	std::set<int32_t> seen;
	bool base_carrier = false;
	auto lower_has = [](std::string t, const char *part) {
		for (auto &c : t) c = char(std::tolower(static_cast<unsigned char>(c)));
		return t.find(part) != std::string::npos;
	};
	for (auto &p : parts) {
		Appearance a;
		try {
			Bytes payload;
			a = load_appearance(st, defs, p.appearance, payload);
		} catch (const std::exception &) {
			continue;
		}
		for (auto &m : a.materials) {
			if (m.looks.empty() || m.looks[0].material <= 0 || !seen.insert(m.looks[0].material).second) continue;
			int32_t id = m.looks[0].material;
			auto rec = st.record(id);
			if (!rec) continue;
			MaterialParams mp;
			try {
				mp = material_params(rr.read_record(*rec, st.record_format_hash(id)));
			} catch (const std::exception &) {
				continue;
			}
			std::string color;
			for (auto &t : mp.textures)
				if (t.slot == SLOT_COLOR) color = t.name;
			if (color == "black") out.stand_ins.push_back(id);
			else if (is_hero_skin_shader(mp.shader_name) && lower_has(color, "_bod_")) {
				// a part's carrier wins over the base's own skin (the barbarian has only the latter)
				if (out.carrier < 0 || (&p != &parts.front() && base_carrier)) out.carrier = id, base_carrier = &p == &parts.front();
			}
		}
	}
	return out;
}

namespace {

float num_of(const Value *v, float def) { return v && v->kind == Value::Kind::Number ? float(v->num) : def; }

json::Value read_sno(SnoStore &st, const TypeDefs &defs, int32_t id) {
	auto rec = st.record(id);
	if (!rec) throw NotFoundError("no record for SNO " + std::to_string(id));
	RecordReader rr(defs);
	return rr.read_record(*rec, st.record_format_hash(id));
}

}  // namespace

PlayerLooks player_looks(SnoStore &st, const TypeDefs &defs, int32_t actor) {
	PlayerLooks out;
	auto r = read_sno(st, defs, actor);
	auto pd = r.find("ptPlayerData");
	if (!pd || !pd->is_array() || pd->items.empty()) return out;
	const Value &p = pd->items[0];
	out.player_class = int(p.find("ePlayerClass") ? p.find("ePlayerClass")->as_int(-1) : -1);
	out.gender = int(p.find("eGender") ? p.find("eGender")->as_int(-1) : -1);
	if (auto ch = p.find("arSkinColorChoices"); ch && ch->is_array())
		for (auto &c : ch->items) {
			SkinColorChoice k;
			k.tint.on = true;
			k.tint.base = int(c.find("eBase") ? c.find("eBase")->as_int() : 0);
			k.tint.hue = num_of(c.find("flHue"), 0), k.tint.saturation = num_of(c.find("flSaturation"), 0);
			k.tint.value = num_of(c.find("flValue"), 0), k.tint.darken = num_of(c.find("flDarken"), 1);
			if (auto u = c.find("rgbaUIDisplayColor"); u && u->is_array())
				for (size_t i = 0; i < 4 && i < u->items.size(); ++i) k.ui[i] = uint8_t(u->items[i].as_int());
			if (auto l = c.find("szLabel")) k.label = l->as_string();
			out.skin.push_back(std::move(k));
		}
	return out;
}

std::vector<HairColor> hair_colors(SnoStore &st, const TypeDefs &defs) {
	std::vector<HairColor> out;
	for (auto &e : st.toc().entries()) {
		if (e.group != HAIR_COLOR_GROUP) continue;
		try {
			auto r = read_sno(st, defs, e.id);
			auto c = r.find("rgbaColors");
			if (!c || !c->is_array() || c->items.size() < 3) continue;
			HairColor h;
			h.id = e.id, h.name = e.name;
			h.sort = int(r.find("nSortOrder") ? r.find("nSortOrder")->as_int() : 0);
			for (int i = 0; i < 3; ++i) {  // HAIR_STOPS: stored dark, bright, mid
				const auto &it = c->items[HAIR_STOPS[i]];
				for (int k = 0; k < 3 && k < int(it.items.size()); ++k) h.colors[i][k] = uint8_t(it.items[k].as_int());
			}
			if (auto u = r.find("fUsableByClass"); u && u->is_array())
				for (size_t i = 0; i < 8 && i < u->items.size(); ++i) h.usable[i] = u->items[i].as_int() != 0;
			out.push_back(std::move(h));
		} catch (const std::exception &) {
		}
	}
	std::stable_sort(out.begin(), out.end(), [](const HairColor &a, const HairColor &b) { return a.sort != b.sort ? a.sort < b.sort : a.id < b.id; });
	return out;
}

NpcBody npc_body(SnoStore &st, const TypeDefs &defs, const ActorInfo &actor, size_t look) {
	if (actor.npc_set <= 0) return {};
	RecordReader rr(defs);
	rr.sno_name = [&](int32_t id) {
		auto e = st.toc().by_id(id);
		return e ? e->name : std::string();
	};
	auto rec = st.record(actor.npc_set);
	if (!rec) throw FormatError("SNO " + std::to_string(actor.npc_set) + " is not in the storage");
	auto set = rr.read_record(*rec, st.record_format_hash(actor.npc_set));
	return npc_body_from_set(set, actor.npc_set, look < actor.npc_looks.size() ? &actor.npc_looks[look] : nullptr);
}

ItemLook item_look(SnoStore &st, const TypeDefs &defs, int32_t item) {
	RecordReader rr(defs);
	auto read = [&](int32_t id) -> json::Value {
		auto rec = st.record(id);
		if (!rec) throw FormatError("SNO " + std::to_string(id) + " is not in the storage");
		return rr.read_record(*rec, st.record_format_hash(id));
	};
	auto e = st.toc().by_id(item);
	ItemLook l = item_from_record(item, e ? e->name : std::string(), read(item));
	if (l.actor > 0) l.appearance = sno_of(read(l.actor).find("snoAppearance"));
	return l;
}

std::map<int32_t, std::vector<ActorInfo>> actor_index(SnoStore &st, const TypeDefs &defs) {
	std::map<int32_t, std::vector<ActorInfo>> out;
	RecordReader rr(defs);
	for (auto &e : st.toc().entries()) {
		if (e.group != ACTOR_GROUP) continue;
		try {
			auto rec = st.record(e.id);
			if (!rec) continue;
			ActorInfo a = actor_from_record(e.id, e.name, rr.read_record(*rec, st.record_format_hash(e.id)));
			if (a.appearance > 0) out[a.appearance].push_back(std::move(a));
		} catch (const std::exception &) {
			// encrypted or unreadable: left out
		}
	}
	return out;
}

}  // namespace sw::game
