#include "balance.h"

#include <cstdlib>

#include "hash.h"
#include "record.h"

namespace sw::game {

void Balance::load(SnoStore &store, const TypeDefs &defs, BalanceStats *st) {
	BalanceStats local;
	BalanceStats &s = st ? *st : local;
	RecordReader rr(defs);
	for (auto &e : store.toc().entries()) {
		if (e.group != BALANCE_GROUP) continue;
		++s.snos;
		std::optional<Bytes> rec;
		try {
			rec = store.record(e.id);
		} catch (const NotFoundError &) {
		}
		if (!rec) {
			++s.no_record;
			continue;
		}
		json::Value v;
		try {
			v = rr.read_record(*rec, store.record_format_hash(e.id));
		} catch (const std::exception &ex) {
			if (s.failed++ == 0) s.first_failure = std::to_string(e.id) + ": " + ex.what();
			continue;
		}
		auto type = v.find("eGameBalanceType");
		auto data = v.find("ptData");
		if (!data || !data->is_array()) continue;
		for (auto &t : data->items) {
			BalanceTable bt;
			bt.sno = e.id;
			bt.sno_name = e.name;
			bt.balance_type = type ? int32_t(type->as_int()) : -1;
			if (auto n = t.find("__type")) bt.type_name = n->as_string();
			if (auto r = t.find("tEntries"); r && r->is_array()) bt.rows = *r;
			else bt.rows = json::make_array();
			++s.tables;
			size_t ti = tables_.size();
			for (size_t ri = 0; ri < bt.rows.items.size(); ++ri) {
				++s.rows;
				auto h = bt.rows.items[ri].find("tHeader");
				if (!h) continue;
				auto name = h->find("szName");
				auto gbid = h->find("gbid");
				if (!name) continue;
				++s.named_rows;
				uint32_t computed = gbid_hash(name->as_string());
				uint32_t stored = computed;
				if (gbid && gbid->kind == json::Value::Kind::String) stored = uint32_t(std::strtoul(gbid->as_string().c_str(), nullptr, 16));
				if (stored == computed) {
					++s.gbid_matches_name;
				} else if (s.gbid_differs++ == 0) {
					s.first_difference = name->as_string() + " in " + e.name;
				}
				if (by_gbid_.count(stored)) ++s.duplicate_gbids;
				by_gbid_.emplace(stored, BalanceRow{ti, ri, name->as_string()});
			}
			tables_.push_back(std::move(bt));
		}
	}
}

const BalanceRow *Balance::row(uint32_t gbid, int32_t balance_type) const {
	auto range = by_gbid_.equal_range(gbid);
	for (auto it = range.first; it != range.second; ++it)
		if (balance_type < 0 || tables_[it->second.table].balance_type == balance_type) return &it->second;
	return nullptr;
}

}  // namespace sw::game
