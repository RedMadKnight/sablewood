#pragma once
// S9 G8. Conditions (ConditionDefinition, group 74?) as far as quest progress decides them: a tree
// of logic subconditions (Any, All, Not) over QuestSubcondition leaves. Markers name one in
// ptServerData[].snoPhasingVisibilityCondition: the actor shows only while it holds (docs/10 M19).

#include <cstdint>
#include <map>
#include <utility>

#include "../json.h"

namespace sw::game {

class SnoStore;
class TypeDefs;

// Quest progress: quest -> (state, step uid). A quest not listed has not started (state 1).
// States in the data (QuestSubcondition.eState, group 51: 1, 2 and 3 occur, 0 never).
// HYPOTHESIS: 1 not started (our reading), 2 in progress, 3 completed.
// A quest chain stands in the same map by its own id: state 1 under way, 2 done.
struct QuestProgress {
	std::map<int32_t, std::pair<int, int>> quests;
	std::map<int32_t, std::map<int, int>> counts;   // quest -> callback of its present step -> events had
};

// How `have` stands to `asked` (eComparisonOp, eComp): 0 equal, 1 not equal, 2 less, 3 greater, 4 at most, 5 at least.
bool compares(int64_t have, int op, int64_t asked);
// Whether a condition read so far asks for this callback's count (QuestCallbackSubcondition): only then is
// anything to be decided again when it goes up. From any thread.
bool callback_watched(int32_t quest, int callback);

// Whether a condition tree holds. Subconditions we cannot decide (any type but the logic ones and
// those of quests, their callbacks and chains) count as false and add to `unknown`.
bool condition_tree_holds(const json::Value &node, const QuestProgress &progress, size_t *unknown = nullptr);
// The same for a ConditionDefinition record by id. A record that cannot be read does not hold.
bool condition_holds(SnoStore &store, const TypeDefs &defs, int32_t id, const QuestProgress &progress, size_t *unknown = nullptr);

// G8a. Both conditions at once: a layer's own (MarkerSetDefinition.snoCampaignEnableCondition) and a
// marker's. Returns one of them when the other is absent (<= 0) or the same, else an id from
// CONDITION_BOTH up, which only this process knows; condition_holds takes such an id too.
const int32_t CONDITION_BOTH = 0x40000000;
int32_t condition_and(int32_t a, int32_t b);

}  // namespace sw::game
