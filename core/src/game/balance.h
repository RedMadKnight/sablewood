// GameBalance tables (docs/06_texts_balance_links.md, G1-G3): the SNOs of group 20 hold
// GameBalanceDefinition records, each a list of typed tables (ptData) of rows (tEntries). Rows
// with a GBIDHeader have a name and a GBID; other records point at them with DT_GBID fields. By
// analogy with arpg-engine's d3/balance, but generic: the rows stay as read by RecordReader.
#pragma once

#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

#include "../json.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

const int32_t BALANCE_GROUP = 20;

struct BalanceTable {
	int32_t sno = 0;          // the GameBalance SNO it lies in
	std::string sno_name;
	int32_t balance_type = 0;  // eGameBalanceType of that SNO (G1)
	std::string type_name;     // e.g. "ExperienceLevel_Table"
	json::Value rows;          // tEntries, an array
};

struct BalanceRow {
	size_t table = 0, row = 0;  // index into Balance::tables(), into its rows
	std::string name;
};

struct BalanceStats {
	size_t snos = 0, no_record = 0, failed = 0, tables = 0, rows = 0, named_rows = 0;
	size_t gbid_matches_name = 0, gbid_differs = 0, duplicate_gbids = 0;
	std::string first_failure, first_difference;
};

class Balance {
public:
	// Reads every SNO of group 20 that has a record here.
	void load(SnoStore &store, const TypeDefs &defs, BalanceStats *stats = nullptr);

	const std::vector<BalanceTable> &tables() const { return tables_; }
	// A row by GBID; nullptr when none. With `balance_type` >= 0 only rows of that type match.
	const BalanceRow *row(uint32_t gbid, int32_t balance_type = -1) const;
	const json::Value &row_value(const BalanceRow &r) const { return tables_[r.table].rows.items[r.row]; }
	size_t row_count() const { return by_gbid_.size(); }

private:
	std::vector<BalanceTable> tables_;
	std::unordered_multimap<uint32_t, BalanceRow> by_gbid_;
};

}  // namespace sw::game
