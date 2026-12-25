#include "ui.h"

#include "record.h"
#include "sno_store.h"
#include "text.h"
#include "types.h"

namespace sw::game {

using json::Value;

namespace {

// A bindable property is {value, data_store, data_path, formatter_id}; this gives its value.
const Value *bindable(const Value *v) {
	if (v && v->is_object())
		if (const Value *x = v->find("value")) return x;
	return v;
}

int64_t sno_of(const Value *v) {
	v = bindable(v);
	if (!v) return -1;
	if (v->is_object()) {
		const Value *s = v->find("sno");
		return s ? s->as_int(-1) : -1;
	}
	return v->kind == Value::Kind::Number ? int64_t(v->num) : -1;
}

double num_of(const Value *v) {
	v = bindable(v);
	return v && v->kind == Value::Kind::Number ? v->num : 0;
}

// All optional fields of a style, flattened: hOptional*Fields maps and tFont's map.
void style_fields(const Value &st, std::map<std::string, const Value *> &out) {
	for (auto &kv : st.fields) {
		if (kv.first.rfind("hOptional", 0) == 0 && kv.second.is_object())
			for (auto &x : kv.second.fields) out[x.first] = &x.second;
		else if (kv.first == "tFont") {
			if (const Value *m = kv.second.find("hOptionalUIControlFontFields"))
				for (auto &x : m->fields) out[x.first] = &x.second;
		}
	}
	// a style's own top-level SNOs and enums (Storyboard2: snoStoryboard, eActivateBehavior, ...);
	// an optional field of the same name wins
	for (auto &kv : st.fields) {
		const std::string &k = kv.first;
		bool sno = k.rfind("sno", 0) == 0, en = k.size() > 1 && k[0] == 'e' && k[1] >= 'A' && k[1] <= 'Z';
		if (sno || en) out.emplace(k, &kv.second);
	}
}

void handle_of(const Value *h, int32_t &ui, uint32_t &hash) {
	h = bindable(h);
	if (!h || !h->is_object()) return;
	const Value *u = h->find("snoUI"), *c = h->find("szControlName");
	ui = int32_t(sno_of(u));
	hash = c ? uint32_t(int64_t(c->num)) : 0;
}

UiControl control_from(const Value &c, SnoStore *st, Texts *texts) {
	UiControl out;
	if (const Value *nm = c.find("szName")) out.name = nm->str;
	if (const Value *is = c.find("ptInlineStyle"); is && !is->items.empty()) out.style = ui_style_from(is->items[0], st, texts);
	if (const Value *tic = c.find("ptTemplateInstanceConfig"))
		for (auto &cfg : tic->items)
			if (const Value *ov = cfg.find("tStyleOverrides"))
				for (auto &o : ov->items) {
					UiOverride u;
					if (const Value *p = o.find("szPathToControl")) u.path = p->str;
					if (const Value *ts = o.find("tStyle"); ts && !ts->items.empty()) u.style = ui_style_from(ts->items[0], st, texts);
					out.overrides.push_back(std::move(u));
				}
	if (const Value *ch = c.find("arChildren"))
		for (auto &x : ch->items) out.children.push_back(control_from(x, st, texts));
	return out;
}

}  // namespace

UiStyle ui_style_from(const Value &style, SnoStore *st, Texts *texts) {
	UiStyle s;
	if (const Value *t = style.find("__type")) {
		s.type = t->str;
		if (s.type.rfind("UI", 0) == 0) s.type = s.type.substr(2);
		if (s.type.size() > 5 && s.type.compare(s.type.size() - 5, 5, "Style") == 0) s.type.resize(s.type.size() - 5);
	}
	handle_of(style.find("hParentStyle"), s.parent_ui, s.parent_hash);
	std::map<std::string, const Value *> f;
	style_fields(style, f);
	for (auto &kv : f) {
		const std::string &k = kv.first;
		const Value *v = bindable(kv.second);
		if (!v) continue;
		if (k.rfind("hImage", 0) == 0 || k == "hMaskImage" || k == "hHitMaskImage") {
			const Value *h = v->is_object() ? v->find("hImageHandle") : v;
			if (h && h->num != 0) s.images[k] = uint32_t(int64_t(h->num));
		} else if (k.rfind("sno", 0) == 0) {
			int64_t id = sno_of(v);
			if (id > 0) s.snos[k] = int32_t(id);
		} else if (k == "hText") {
			if (!v->is_object()) continue;
			const Value *l = v->find("snoStringList"), *lab = v->find("szLabel");
			s.text_list = int32_t(sno_of(l));
			s.text_hash = lab ? uint32_t(lab->as_int()) : 0;
			if (texts && s.text_list > 0)
				if (const StringTable *t = texts->list(s.text_list)) {
					auto it = t->by_hash.find(s.text_hash);
					if (it != t->by_hash.end()) s.text = t->entries[it->second].text, s.text_label = t->entries[it->second].label;
				}
		} else if (k == "hTemplate") {
			handle_of(v, s.template_ui, s.template_hash);
		} else if (k.rfind("rgba", 0) == 0 && v->is_array() && v->items.size() >= 4) {
			std::array<float, 4> c{};
			for (int i = 0; i < 4; ++i) c[i] = float(v->items[i].num / 255.0);
			s.colors[k] = c;
		} else if (k == "tMargins" && v->is_object()) {
			for (auto &m : v->fields) s.num["tMargins." + m.first] = num_of(&m.second);
		} else if (v->kind == Value::Kind::Number || v->kind == Value::Kind::Bool) {
			s.num[k] = v->kind == Value::Kind::Bool ? (v->b ? 1 : 0) : v->num;
		}
	}
	(void)st;
	return s;
}

UiDialog load_ui_dialog(SnoStore &st, const TypeDefs &defs, int32_t id, Texts *texts) {
	UiDialog d;
	d.id = id;
	if (auto e = st.toc().by_id(id)) d.name = e->name;
	auto rec = st.record(id);
	if (!rec) throw FormatError("UI dialog " + std::to_string(id) + " is not in the storage");
	RecordReader rr(defs);
	Value r = rr.read_record(*rec, st.record_format_hash(id));
	if (const Value *root = r.find("tUIRoot")) d.root = control_from(*root, &st, texts);
	if (const Value *t = r.find("tTemplates"))
		for (auto &x : t->items) d.templates.push_back(control_from(x, &st, texts));
	if (const Value *ps = r.find("ptStyles"))
		for (auto &x : ps->items) {
			std::string name = x.find("szStyleName") ? x.find("szStyleName")->str : std::string();
			const Value *sv = x.find("ptStyle");
			if (sv && !sv->items.empty()) d.styles.push_back({name, ui_style_from(sv->items[0], &st, texts)});
		}
	return d;
}

UiFrameIndex ui_frame_index(SnoStore &st, const TypeDefs &defs, const std::string &prefix) {
	UiFrameIndex out;
	RecordReader rr(defs);
	for (auto &e : st.toc().entries()) {
		if (e.group != 44 || e.name.compare(0, prefix.size(), prefix) != 0) continue;
		auto rec = st.record(e.id);
		if (!rec) continue;
		Value r;
		try {
			r = rr.read_record(*rec, st.record_format_hash(e.id));
		} catch (const std::exception &) {
			continue;
		}
		const Value *fr = r.find("ptFrame");
		if (!fr || fr->items.empty()) continue;
		int32_t w = int32_t(num_of(r.find("dwWidth"))), h = int32_t(num_of(r.find("dwHeight")));
		int32_t i = 0;
		for (auto &x : fr->items) {
			uint32_t handle = uint32_t(int64_t(num_of(x.find("hImageHandle"))));
			UiFrame f;
			f.texture = e.id, f.frame = i++, f.width = w, f.height = h;
			f.u0 = float(num_of(x.find("flU0"))), f.v0 = float(num_of(x.find("flV0")));
			f.u1 = float(num_of(x.find("flU1"))), f.v1 = float(num_of(x.find("flV1")));
			if (handle) out.emplace(handle, f);
		}
	}
	return out;
}

UiTiledStyle load_tiled_style(SnoStore &st, const TypeDefs &defs, int32_t id) {
	UiTiledStyle t;
	t.id = id;
	auto rec = st.record(id);
	if (!rec) return t;
	RecordReader rr(defs);
	Value r = rr.read_record(*rec, st.record_format_hash(id));
	const Value *wp = r.find("ptWindowPiece");
	if (!wp || wp->items.empty()) return t;
	const Value &p = wp->items[0];
	if (const Value *ty = p.find("__type")) t.type = ty->str;
	int arrays = 0;
	for (auto &kv : p.fields) {
		const std::string &k = kv.first;
		const Value &v = kv.second;
		if (k == "__type" || k == "dwType") continue;
		if (k == "flImageScale") t.scale = float(v.num);
		else if (k == "nPadding") t.padding = int32_t(v.num);
		else if (k.rfind("h", 0) == 0 && v.is_array()) {
			for (size_t i = 0; i < v.items.size(); ++i) t.images[k + std::to_string(i)] = uint32_t(int64_t(v.items[i].num));
		} else if (k.rfind("h", 0) == 0 && v.kind == Value::Kind::Number) {
			t.images[k] = uint32_t(int64_t(v.num));
		} else if (v.is_array()) {
			// NSlice: two unnamed arrays of slice positions, in file order
			std::vector<int32_t> a;
			for (auto &x : v.items) a.push_back(int32_t(x.num));
			t.arrays[arrays++ == 0 ? "slices_a" : "slices_b"] = a;
		} else if (v.kind == Value::Kind::Number) {
			t.num[k] = v.num;
		}
	}
	return t;
}

}  // namespace sw::game
