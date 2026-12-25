// The link graph between SNOs (docs/06_texts_balance_links.md, L1-L3): every DT_SNO and DT_SNONAME
// field of a record is an edge to another SNO, every DT_GBID field an edge to a balance row.
#pragma once

#include <cstdint>
#include <unordered_map>
#include <vector>

#include "../bytes.h"
#include "types.h"

namespace sw::game {

struct SnoLink {
	int32_t group = -1;  // the group the field names; -1 when it names none
	int32_t id = 0;
};
struct GbidLink {
	int32_t type = -1;  // the GameBalance type the field names
	uint32_t gbid = 0;
};
struct RecordLinks {
	std::vector<SnoLink> snos;
	std::vector<GbidLink> gbids;
};

// Reads a record (without its SNO header) and gathers its references. Throws FormatError.
RecordLinks collect_links(const TypeDefs &defs, const Bytes &record, uint32_t format_hash);

// Edges between SNOs, both ways. Each (from, to) pair is kept once.
class LinkGraph {
public:
	void add(int32_t from, const RecordLinks &links);
	const std::vector<int32_t> &out(int32_t id) const;
	const std::vector<int32_t> &in(int32_t id) const;
	size_t node_count() const { return out_.size(); }
	size_t edge_count() const { return edges_; }
	const std::unordered_map<int32_t, std::vector<int32_t>> &all_out() const { return out_; }

private:
	std::unordered_map<int32_t, std::vector<int32_t>> out_, in_;
	size_t edges_ = 0;
};

}  // namespace sw::game
