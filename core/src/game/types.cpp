#include "types.h"

#include "../json.h"

namespace sw::game {

Dt dt_from_name(const std::string &n) {
	static const std::unordered_map<std::string, Dt> m = {
		{"DT_NULL", Dt::Null},
		{"DT_BYTE", Dt::Byte},
		{"DT_WORD", Dt::Word},
		{"DT_INT", Dt::Int},
		{"DT_UINT", Dt::Uint},
		{"DT_ENUM", Dt::Enum},
		{"DT_FLOAT", Dt::Float},
		{"DT_INT64", Dt::Int64},
		{"DT_LONGENUM", Dt::LongEnum},
		{"DT_OPTIONAL", Dt::Optional},
		{"DT_SNO", Dt::Sno},
		{"DT_SNO_NAME", Dt::SnoName},
		{"DT_GBID", Dt::Gbid},
		{"DT_STARTLOC_NAME", Dt::StartLocName},
		{"DT_ACD_NETWORK_NAME", Dt::AcdNetworkName},
		{"DT_SHARED_SERVER_DATA_ID", Dt::SharedServerDataId},
		{"DT_RANGE", Dt::Range},
		{"DT_FIXEDARRAY", Dt::FixedArray},
		{"DT_TAGMAP", Dt::TagMap},
		{"DT_VARIABLEARRAY", Dt::VariableArray},
		{"DT_POLYMORPHIC_VARIABLEARRAY", Dt::PolymorphicVariableArray},
		{"DT_STRING_FORMULA", Dt::StringFormula},
		{"DT_CSTRING", Dt::CString},
		{"DT_CHARARRAY", Dt::CharArray},
		{"DT_RGBACOLOR", Dt::RgbaColor},
		{"DT_RGBACOLORVALUE", Dt::RgbaColorValue},
		{"DT_BCVEC2I", Dt::BcVec2i},
		{"DT_VECTOR2D", Dt::Vector2D},
		{"DT_VECTOR3D", Dt::Vector3D},
		{"DT_VECTOR4D", Dt::Vector4D},
		{"DT_BINDABLEPROPERTY", Dt::BindableProperty},
	};
	auto it = m.find(n);
	return it == m.end() ? Dt::Other : it->second;
}

static uint32_t u32_of(const json::Value *v) { return v ? uint32_t(v->as_int()) : 0; }

TypeDefs TypeDefs::load(const Bytes &text) {
	json::Value root = json::parse(text);
	if (!root.is_object()) throw FormatError("type definitions: the top level is not an object");
	TypeDefs t;
	for (auto &kv : root.fields) {
		const json::Value &o = kv.second;
		TypeDef d;
		d.hash = u32_of(o.find("hash"));
		if (auto n = o.find("name")) d.name = n->as_string();
		auto kind = o.find("type");
		d.basic = kind && kind->as_string() == "basic";
		d.dt = d.basic ? dt_from_name(d.name) : Dt::Other;
		d.size = u32_of(o.find("size"));
		d.flags = u32_of(o.find("flags"));
		d.format_hash = u32_of(o.find("dwFormatHash"));
		if (auto g = o.find("snoGroup")) d.sno_group = int32_t(g->as_int(-1));
		if (auto fs = o.find("fields"); fs && fs->is_array()) {
			for (auto &f : fs->items) {
				FieldDef fd;
				if (auto n = f.find("name")) fd.name = n->as_string();
				fd.hash = u32_of(f.find("hash"));
				if (auto ty = f.find("type"); ty && ty->is_array())
					for (auto &h : ty->items) fd.type.push_back(uint32_t(h.as_int()));
				fd.offset = u32_of(f.find("offset"));
				if (auto a = f.find("arrayLength")) fd.array_length = int32_t(a->as_int(-1));
				fd.flags = u32_of(f.find("flags"));
				if (auto g = f.find("group")) fd.group = int32_t(g->as_int(-1));
				fd.serialized_bits = u32_of(f.find("serializedBitCount"));
				if (fd.type.empty()) throw FormatError("type definitions: field " + fd.name + " of " + d.name + " has no type");
				t.field_names_.emplace(fd.hash, fd.name);
				d.fields.push_back(std::move(fd));
			}
		}
		t.by_name_.emplace(d.name, d.hash);
		if (d.format_hash) t.by_format_.emplace(d.format_hash, d.hash);
		t.types_.emplace(d.hash, std::move(d));
	}
	return t;
}

const TypeDef *TypeDefs::find(uint32_t hash) const {
	auto it = types_.find(hash);
	return it == types_.end() ? nullptr : &it->second;
}

const TypeDef *TypeDefs::by_name(const std::string &name) const {
	auto it = by_name_.find(name);
	return it == by_name_.end() ? nullptr : find(it->second);
}

const TypeDef *TypeDefs::by_format_hash(uint32_t format_hash) const {
	auto it = by_format_.find(format_hash);
	return it == by_format_.end() ? nullptr : find(it->second);
}

const std::string *TypeDefs::field_name(uint32_t field_hash) const {
	auto it = field_names_.find(field_hash);
	return it == field_names_.end() ? nullptr : &it->second;
}

}  // namespace sw::game
