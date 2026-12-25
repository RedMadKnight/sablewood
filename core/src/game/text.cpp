#include "text.h"

#include "hash.h"

namespace sw::game {

uint32_t label_hash(const std::string &label) { return gbid_hash(label); }

const std::string *StringTable::find(uint32_t hash) const {
	auto it = by_hash.find(hash);
	return it == by_hash.end() ? nullptr : &entries[it->second].text;
}

const std::string *StringTable::find(const std::string &label) const { return find(label_hash(label)); }

StringTable string_table_from_record(int32_t id, const std::string &name, const json::Value &r) {
	auto type = r.find("__type");
	if (!type || type->as_string() != "StringListDefinition")
		throw FormatError("SNO " + std::to_string(id) + " is not a StringListDefinition");
	StringTable t;
	t.id = id;
	t.name = name;
	if (auto a = r.find("arStrings"); a && a->is_array())
		for (auto &e : a->items) {
			StringEntry s;
			if (auto v = e.find("szLabel")) s.label = v->as_string();
			if (auto v = e.find("szText")) s.text = v->as_string();
			if (auto v = e.find("hLabel")) s.hash = uint32_t(v->as_int());
			t.by_hash.emplace(s.hash, t.entries.size());
			t.entries.push_back(std::move(s));
		}
	return t;
}

const StringTable *Texts::list(int32_t id) {
	auto it = cache_.find(id);
	if (it != cache_.end()) return it->second.get();
	std::unique_ptr<StringTable> t;
	auto rec = store_.record(id);
	if (rec) {
		RecordReader rr(defs_);
		auto e = store_.toc().by_id(id);
		t = std::make_unique<StringTable>(
			string_table_from_record(id, e ? e->name : std::string(), rr.read_record(*rec, store_.record_format_hash(id))));
	}
	return cache_.emplace(id, std::move(t)).first->second.get();
}

std::string Texts::group_prefix(int32_t group) const {
	auto td = defs_.by_format_hash(store_.toc().format_hash(group));
	if (!td) return std::string();
	std::string n = td->name;
	const std::string suffix = "Definition";
	if (n.size() > suffix.size() && n.compare(n.size() - suffix.size(), suffix.size(), suffix) == 0) n.resize(n.size() - suffix.size());
	return n;
}

const StringTable *Texts::list_for(int32_t sno_id) {
	auto e = store_.toc().by_id(sno_id);
	if (!e) return nullptr;
	std::string prefix = group_prefix(e->group);
	if (prefix.empty()) return nullptr;
	auto l = store_.toc().by_name(STRING_LIST_GROUP, prefix + "_" + e->name);
	// T2: conversations use the short prefix "Conv".
	if (!l && prefix == "Conversation") l = store_.toc().by_name(STRING_LIST_GROUP, "Conv_" + e->name);
	return l ? list(l->id) : nullptr;
}

std::optional<std::string> Texts::text_for(int32_t sno_id, const std::string &label) {
	auto t = list_for(sno_id);
	if (!t) return std::nullopt;
	auto s = t->find(label);
	return s ? std::optional<std::string>(*s) : std::nullopt;
}

}  // namespace sw::game
