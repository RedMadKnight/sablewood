#include <mutex>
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
}  // namespace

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
				if (all && !h) r = false;
				if (!all && h) r = true;
			}
	} else if (t == "NotLogicSubcondition") {
		r = subs && subs->is_array() && !subs->items.empty() ? !condition_tree_holds(subs->items[0], progress, unknown) : false;
	} else if (t == "QuestSubcondition") {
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
		r = have == want && (step == -1 || (step == at) != other);
	} else if (t == "PrivateGameSubcondition") {
		r = true;  // a campaign played alone: the layers of the story are those of a private game
	} else if (t == "PublicGameSubcondition") {
		r = false;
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

bool condition_holds(SnoStore &store, const TypeDefs &defs, int32_t id, const QuestProgress &progress, size_t *unknown) {
	if (id >= CONDITION_BOTH) {
		std::pair<int32_t, int32_t> p;
		{
			std::lock_guard<std::mutex> lock(both_mutex);
			if (size_t(id - CONDITION_BOTH) >= both.size()) return false;
			p = both[size_t(id - CONDITION_BOTH)];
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
