#include "links.h"

#include <algorithm>

#include "record.h"

namespace sw::game {

RecordLinks collect_links(const TypeDefs &defs, const Bytes &record, uint32_t format_hash) {
	RecordLinks l;
	RecordReader rr(defs);
	rr.on_sno = [&](int32_t group, int32_t id) { l.snos.push_back({group, id}); };
	rr.on_gbid = [&](int32_t type, uint32_t gbid) { l.gbids.push_back({type, gbid}); };
	rr.read_record(record, format_hash);
	return l;
}

void LinkGraph::add(int32_t from, const RecordLinks &links) {
	auto &o = out_[from];
	for (auto &s : links.snos) {
		if (std::find(o.begin(), o.end(), s.id) != o.end()) continue;
		o.push_back(s.id);
		in_[s.id].push_back(from);
		++edges_;
	}
}

static const std::vector<int32_t> &get(const std::unordered_map<int32_t, std::vector<int32_t>> &m, int32_t id) {
	static const std::vector<int32_t> none;
	auto it = m.find(id);
	return it == m.end() ? none : it->second;
}

const std::vector<int32_t> &LinkGraph::out(int32_t id) const { return get(out_, id); }
const std::vector<int32_t> &LinkGraph::in(int32_t id) const { return get(in_, id); }

}  // namespace sw::game
