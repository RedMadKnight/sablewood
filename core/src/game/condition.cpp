#include <algorithm>
#include <mutex>
#include <set>
#include <vector>
#include "condition.h"

#include <string>

#include "record.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

namespace {
int32_t ref(const json::Value *v) {
	if (!v || v->is_null()) return -1;
	if (v->is_object()) {
		auto s = v->find("sno");
		return s ? int32_t(s->as_int(-1)) : -1;
	}
	return int32_t(v->as_int(-1));
}

std::mutex watched_mutex;
std::set<std::pair<int32_t, int>> watched;
}  // namespace

bool compares(int64_t have, int op, int64_t asked) {
	switch (op) {
	case 0: return have == asked;
	case 1: return have != asked;
	case 2: return have < asked;
	case 3: return have > asked;
	case 4: return have <= asked;
	case 5: return have >= asked;
	}
	return false;
}

bool callback_watched(int32_t quest, int callback) {
	std::lock_guard<std::mutex> lock(watched_mutex);
	return watched.count({quest, callback}) > 0;
}

bool condition_never(const std::string &type) {
	static const std::set<std::string> never = {
		"AlwaysFalseSubcondition",             // "Generic_Always_True" is its negation
		"ActiveSubzoneModifierSubcondition",   // an event over a part of the world (UberSubzone_Inactive, SME_All_Inactive): the server starts them
		"CommunityModifierSubcondition",       // one for all who play (SME_Hibernal_Inactive), likewise
		"KeyedDungeonIsActiveSubcondition", "KeyedDungeonTypeSubcondition", "DungeonAffixSubcondition",   // a dungeon opened with a key
		"PlayerPlayingChallengerRiftSubcondition",
		"LocalCoopPlayerSubcondition", "PlayerIsInLocalCoopSubcondition",   // a second player at the same screen
		"PTRSubcondition", "BlizzconSubcondition",                          // a game set up for tests or for a show
	};
	return never.count(type) > 0;
}

// "May be begun (1), and is not done (not 3)" of one quest, side by side in an "all of": nine conditions, eight of them on the
// layers of the quests QST_Skov_Athulua_01 to 08, whose own people would be gone the moment the quest begins were 1 that state
// alone (2485937: the captain whom quest 2529180 has the hero talk to). HYPOTHESIS: such a pair holds till the quest is done.
// Where "not under way" (not 2) stands beside them it is asked for by itself.
static bool till_done(const json::Value &n, const json::Value &beside, const QuestProgress &progress) {
	auto whole = [](const json::Value &v, const char *name, int other) {
		auto f = v.find(name);
		return f ? int(f->as_int(other)) : other;
	};
	auto asks_whole_quest = [&](const json::Value &v) {
		auto ty = v.find("__type");
		const std::string t = ty ? ty->as_string() : std::string();
		return (t == "QuestSubcondition" || t == "QuestPartyWideSubcondition") && whole(v, "nStepUID", -1) == -1;
	};
	if (!asks_whole_quest(n) || whole(n, "eState", -1) != 1 || whole(n, "bNegate", 0) != 0) return false;
	const int32_t q = ref(n.find("snoQuest"));
	auto it = progress.quests.find(q);
	if (it == progress.quests.end() || it->second.first != 2) return false;
	bool not_done = false;
	for (auto &o : beside.items)
		if (asks_whole_quest(o) && whole(o, "bNegate", 0) != 0 && ref(o.find("snoQuest")) == q) {
			if (whole(o, "eState", -1) == 2) return false;
			if (whole(o, "eState", -1) == 3) not_done = true;
		}
	return not_done;
}

bool condition_tree_holds(const json::Value &n, const QuestProgress &progress, size_t *unknown) {
	auto ty = n.find("__type");
	std::string t = ty ? ty->as_string() : std::string();
	auto neg = n.find("bNegate");
	bool negate = neg && neg->as_int(0) != 0;
	auto subs = n.find("arConditions");
	bool r = false;
	if (t == "AnyLogicSubcondition" || t == "AllLogicSubcondition") {
		bool all = t == "AllLogicSubcondition";
		r = all;
		if (subs && subs->is_array())
			for (auto &c : subs->items) {
				bool h = condition_tree_holds(c, progress, unknown);
				if (all && !h && !till_done(c, *subs, progress)) r = false;
				if (!all && h) r = true;
			}
	} else if (t == "NotLogicSubcondition") {
		r = subs && subs->is_array() && !subs->items.empty() ? !condition_tree_holds(subs->items[0], progress, unknown) : false;
	} else if (t == "AtLeastLogicSubcondition") {
		// nMinimum of them hold: QST_Step_Arc_KedBardu_LorathStyStart asks for one of three steps of its quest
		auto least = n.find("nMinimum");
		int64_t held = 0;
		if (subs && subs->is_array())
			for (auto &c : subs->items) held += condition_tree_holds(c, progress, unknown);
		r = held >= (least ? least->as_int(1) : 1);
	} else if (t == "QuestSubcondition" || t == "QuestPartyWideSubcondition") {   // (one who plays alone is his party)
		int32_t q = ref(n.find("snoQuest"));
		auto es = n.find("eState");
		auto st = n.find("nStepUID");
		int want = es ? int(es->as_int(-1)) : -1, step = st ? int(st->as_int(-1)) : -1;
		auto it = progress.quests.find(q);
		// The states in the data are 1, 2, 3 (QuestSubcondition.eState over the 7476 records of
		// group 51: 433, 6366 and 1491 times; 0 never). 1 is not "never started" but "open to
		// start": Frac_Prologue_ChapelFire holds from a step of Taiga_03b on, then while Ridge_01,
		// Ridge_02 or Kyovashad_01 is 1 or 2; were 1 every quest not begun, the chapel would burn from
		// the first minute. A quest not listed is 0.
		int have = it == progress.quests.end() ? 0 : it->second.first;
		int at = it == progress.quests.end() ? -1 : it->second.second;
		// eStepComparison 0: the step is that one; 1: it is another. QST_Scos_TendingNature_FollowerPhase asks
		// for steps 3, 8, 14, 51 and 60 at once with 1, which only "not that one" can meet; the chapel's
		// door (Frac_Prologue_ChapelDoor) stands in every step of its quest but 77.
		auto cmp = n.find("eStepComparison");
		bool other = cmp && cmp->as_int(0) == 1;
		// Of a quest that is done (3) the step says nothing, a leftover of the editor's (HYPOTHESIS): 260 of the 358 with one
		// name a step no quest ends in, and QST_Scos_ASoddenPact_DruidSite asks for step 53 of three quests at once. The spirits
		// by the beehives of quest 535877 (756824) stand once 523697 is done "in step 150".
		r = have == want && (step == -1 || want == 3 || (step == at) != other);
	} else if (t == "QuestCallbackSubcondition" || t == "QuestPartyWideCallbackSubcondition" || t == "CampaignCallbackSubcondition") {
		// (HYPOTHESIS: the campaign's asks the same; its fields are the same eight)
		// How many events a callback of a step has had. HYPOTHESIS, from how the 293 are put together: it holds in
		// that step alone. "Any(step 47, 205, ..., callback of 172)" name the other steps one by one, also where the
		// count is asked to be 0 or below 3, which would hold there anyway were a step not in play a count of 0.
		int32_t q = ref(n.find("snoQuest"));
		auto whole = [&](const char *name, int other) {
			auto f = n.find(name);
			return f ? int(f->as_int(other)) : other;
		};
		int step = whole("nStepUID", -1), callback = whole("nCallbackUID", -1);
		{
			std::lock_guard<std::mutex> lock(watched_mutex);
			watched.insert({q, callback});
		}
		auto it = progress.quests.find(q);
		if (it != progress.quests.end() && it->second.first == 2 && (step == -1 || it->second.second == step)) {
			int have = 0;
			if (auto c = progress.counts.find(q); c != progress.counts.end())
				if (auto f = c->second.find(callback); f != c->second.end()) have = f->second;
			r = compares(have, whole("eComp", 0), whole("nCount", 0));
		}
	} else if (t == "PrivateGameSubcondition") {
		r = !progress.open_to_all;   // the layers of the story are those of a private game, until the land is through with it
	} else if (t == "PublicGameSubcondition") {
		r = progress.open_to_all;
	} else if (t == "GameVariableIsSetSubcondition" || t == "PlayerVariableIsSetSubcondition") {
		// The game's server sets them and no record says when: none is set (OURS). One that asks for a variable not to
		// be set holds then: Asgail stands in Braestaig by "not done with the quest, not the variable, a private game" (772302).
		r = false;
	} else if (condition_never(t)) {
		r = false;
	} else if (t == "SeasonSubcondition" && progress.season > 0) {
		// The season is the server's; which one it is here is told (OURS). eComparisonOp is 0 in all 283: that season is on.
		auto op = n.find("eComparisonOp");
		r = compares(progress.season, op ? int(op->as_int(0)) : 0, ref(n.find("snoSeason")));
	} else if (t == "QuestChainSubcondition") {
		// eState 1: the chain is under way (QST_Skov_Athulua_Campaign_ArcActive), 2: it is done (the 172 with 2 are
		// ..._Complete, ..._Post, ..._Finished); no other is in the data. One not begun is neither.
		auto es = n.find("eState");
		int want = es ? int(es->as_int(-1)) : -1;
		auto it = progress.quests.find(ref(n.find("snoQuestChain")));
		r = want == (it == progress.quests.end() ? 0 : it->second.first);
	} else {
		if (unknown) ++*unknown;
		return false;
	}
	return r != negate;
}

namespace {
std::mutex both_mutex;
std::vector<std::pair<int32_t, int32_t>> both;
}  // namespace

int32_t condition_and(int32_t a, int32_t b) {
	if (a <= 0 || a == b) return b > 0 ? b : -1;
	if (b <= 0) return a;
	std::lock_guard<std::mutex> lock(both_mutex);
	for (size_t i = 0; i < both.size(); ++i)
		if (both[i] == std::make_pair(a, b)) return CONDITION_BOTH + int32_t(i);
	both.emplace_back(a, b);
	return CONDITION_BOTH + int32_t(both.size() - 1);
}

// (kept beside the pairs, its marker set below 0)
int32_t condition_stands(int32_t marker_set, int32_t marker) {
	const std::pair<int32_t, int32_t> p{-marker_set, marker};
	std::lock_guard<std::mutex> lock(both_mutex);
	for (size_t i = 0; i < both.size(); ++i)
		if (both[i] == p) return CONDITION_BOTH + int32_t(i);
	both.push_back(p);
	return CONDITION_BOTH + int32_t(both.size() - 1);
}

int32_t condition_counted(int32_t marker_set, int32_t marker) { return condition_stands(marker_set, -1 - marker); }   // (the marker below 0)

// CONDITION_BOTH, then either the marker set below 0 and the marker, or what both conditions are told as.
std::vector<int32_t> condition_told(int32_t id) {
	if (id < CONDITION_BOTH) return {id};
	std::pair<int32_t, int32_t> p{0, 0};
	{
		std::lock_guard<std::mutex> lock(both_mutex);
		if (size_t(id - CONDITION_BOTH) < both.size()) p = both[size_t(id - CONDITION_BOTH)];
	}
	std::vector<int32_t> out{CONDITION_BOTH};
	if (p.first <= 0) {
		out.push_back(p.first), out.push_back(p.second);
		return out;
	}
	for (int32_t part : {p.first, p.second}) {
		auto t = condition_told(part);
		out.insert(out.end(), t.begin(), t.end());
	}
	return out;
}

namespace {
int32_t told_at(const std::vector<int32_t> &told, size_t &at) {
	if (at >= told.size()) return 0;
	const int32_t v = told[at++];
	if (v != CONDITION_BOTH) return v;
	if (at < told.size() && told[at] < 0) {
		const int32_t set = -told[at++];
		return at < told.size() ? condition_stands(set, told[at++]) : 0;
	}
	const int32_t a = told_at(told, at), b = told_at(told, at);
	return a > 0 && b > 0 ? condition_and(a, b) : 0;
}
}  // namespace

int32_t condition_from(const std::vector<int32_t> &told) {
	size_t at = 0;
	const int32_t id = told_at(told, at);
	return at == told.size() ? id : 0;
}

bool foe_watched(int32_t marker_set, int32_t marker) {
	std::lock_guard<std::mutex> lock(both_mutex);
	return std::find(both.begin(), both.end(), std::make_pair(-marker_set, marker)) != both.end();
}

bool condition_holds(SnoStore &store, const TypeDefs &defs, int32_t id, const QuestProgress &progress, size_t *unknown) {
	if (progress.open.count(id)) return true;
	if (id >= CONDITION_BOTH) {
		std::pair<int32_t, int32_t> p;
		{
			std::lock_guard<std::mutex> lock(both_mutex);
			if (size_t(id - CONDITION_BOTH) >= both.size()) return false;
			p = both[size_t(id - CONDITION_BOTH)];
		}
		if (p.first < 0) {
			auto set = progress.counts.find(-p.first);
			const bool counted = set != progress.counts.end() && set->second.count(p.second < 0 ? -1 - p.second : p.second);
			return counted == (p.second < 0);
		}
		return condition_holds(store, defs, p.first, progress, unknown) && condition_holds(store, defs, p.second, progress, unknown);
	}
	try {
		auto rec = store.record(id);
		if (!rec) return false;
		RecordReader rr(defs);
		json::Value v = rr.read_record(*rec, store.record_format_hash(id));
		auto root = v.find("ptRootCondition");
		if (!root || !root->is_array() || root->items.empty()) return false;
		for (auto &c : root->items)
			if (!condition_tree_holds(c, progress, unknown)) return false;
		return true;
	} catch (const std::exception &) {
		return false;
	}
}

}  // namespace sw::game
