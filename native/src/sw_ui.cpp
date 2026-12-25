#include "sw_ui.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/rect2.hpp>

#include "game/text.h"

using namespace godot;

namespace {

String S(const std::string &s) { return String::utf8(s.c_str(), int64_t(s.size())); }

Dictionary style_dict(const sw::game::UiStyle &s) {
	Dictionary d;
	d["type"] = S(s.type);
	Dictionary num, images, snos, colors;
	for (auto &kv : s.num) num[S(kv.first)] = kv.second;
	for (auto &kv : s.images) images[S(kv.first)] = int64_t(kv.second);
	for (auto &kv : s.snos) snos[S(kv.first)] = kv.second;
	for (auto &kv : s.colors) colors[S(kv.first)] = Color(kv.second[0], kv.second[1], kv.second[2], kv.second[3]);
	d["num"] = num;
	d["images"] = images;
	d["snos"] = snos;
	d["colors"] = colors;
	d["text"] = S(s.text);
	d["text_label"] = S(s.text_label);
	d["text_list"] = s.text_list;
	d["text_hash"] = int64_t(s.text_hash);
	d["parent_ui"] = s.parent_ui;
	d["parent_hash"] = int64_t(s.parent_hash);
	d["template_ui"] = s.template_ui;
	d["template_hash"] = int64_t(s.template_hash);
	return d;
}

Dictionary control_dict(const sw::game::UiControl &c) {
	Dictionary d;
	d["name"] = S(c.name);
	d["style"] = style_dict(c.style);
	Array ov;
	for (auto &o : c.overrides) {
		Dictionary e;
		e["path"] = S(o.path);
		e["style"] = style_dict(o.style);
		ov.push_back(e);
	}
	d["overrides"] = ov;
	Array ch;
	for (auto &x : c.children) ch.push_back(control_dict(x));
	d["children"] = ch;
	return d;
}

}  // namespace

int64_t SwUi::build_frames(Ref<SwStorage> storage) {
	if (storage.is_null() || !storage->sno() || !storage->defs_) {
		error_ = "open a game folder and load definitions first";
		return 0;
	}
	try {
		frames_ = sw::game::ui_frame_index(*storage->sno(), *storage->defs_);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return int64_t(frames_.size());
}

Dictionary SwUi::frame(int64_t handle) const {
	Dictionary d;
	auto it = frames_.find(uint32_t(handle));
	if (it == frames_.end()) return d;
	auto &f = it->second;
	d["texture"] = f.texture;
	d["frame"] = f.frame;
	d["uv"] = Rect2(f.u0, f.v0, f.u1 - f.u0, f.v1 - f.v0);
	d["width"] = f.width;
	d["height"] = f.height;
	return d;
}

Dictionary SwUi::dialog(Ref<SwStorage> storage, int id) {
	Dictionary d;
	if (storage.is_null() || !storage->sno() || !storage->defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		sw::game::Texts texts(*storage->sno(), *storage->defs_);
		auto dl = sw::game::load_ui_dialog(*storage->sno(), *storage->defs_, id, &texts);
		d["id"] = dl.id;
		d["name"] = S(dl.name);
		d["root"] = control_dict(dl.root);
		Array t;
		for (auto &x : dl.templates) t.push_back(control_dict(x));
		d["templates"] = t;
		Array st;
		for (auto &x : dl.styles) {
			Dictionary e;
			e["name"] = S(x.first);
			e["style"] = style_dict(x.second);
			st.push_back(e);
		}
		d["styles"] = st;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Dictionary SwUi::tiled_style(Ref<SwStorage> storage, int id) {
	Dictionary d;
	if (storage.is_null() || !storage->sno() || !storage->defs_) return d;
	try {
		auto t = sw::game::load_tiled_style(*storage->sno(), *storage->defs_, id);
		d["type"] = S(t.type);
		d["scale"] = t.scale;
		d["padding"] = t.padding;
		Dictionary images, num, arrays;
		for (auto &kv : t.images) images[S(kv.first)] = int64_t(kv.second);
		for (auto &kv : t.num) num[S(kv.first)] = kv.second;
		for (auto &kv : t.arrays) {
			Array a;
			for (int32_t v : kv.second) a.push_back(v);
			arrays[S(kv.first)] = a;
		}
		d["images"] = images;
		d["num"] = num;
		d["arrays"] = arrays;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

PackedByteArray SwUi::font(Ref<SwStorage> storage, int id) {
	PackedByteArray out;
	if (storage.is_null() || !storage->sno()) return out;
	try {
		auto b = storage->sno()->try_read(sw::game::Part::Payload, id);
		if (!b) return out;
		// The font file starts at its sfnt header after a short header of the payload: the version
		// (0x00010000, "true" or "OTTO"), numTables, and searchRange = 16 * the largest power of two
		// not above numTables. The first 0x00010000 is not always it (it is also the payload's own).
		for (size_t i = 0; i + 12 <= b->size() && i < 1024; ++i) {
			const uint8_t *p = b->data() + i;
			bool ver = (p[0] == 0 && p[1] == 1 && p[2] == 0 && p[3] == 0) || (p[0] == 't' && p[1] == 'r' && p[2] == 'u' && p[3] == 'e') ||
					   (p[0] == 'O' && p[1] == 'T' && p[2] == 'T' && p[3] == 'O');
			if (!ver) continue;
			unsigned tables = unsigned(p[4]) << 8 | p[5], range = unsigned(p[6]) << 8 | p[7];
			if (tables == 0 || tables > 64) continue;
			unsigned pow2 = 1;
			while (pow2 * 2 <= tables) pow2 *= 2;
			if (range != pow2 * 16) continue;
			out.resize(int64_t(b->size() - i));
			memcpy(out.ptrw(), p, b->size() - i);
			break;
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

void SwUi::_bind_methods() {
	ClassDB::bind_method(D_METHOD("build_frames", "storage"), &SwUi::build_frames);
	ClassDB::bind_method(D_METHOD("frame", "handle"), &SwUi::frame);
	ClassDB::bind_method(D_METHOD("dialog", "storage", "id"), &SwUi::dialog);
	ClassDB::bind_method(D_METHOD("tiled_style", "storage", "id"), &SwUi::tiled_style);
	ClassDB::bind_method(D_METHOD("font", "storage", "id"), &SwUi::font);
	ClassDB::bind_method(D_METHOD("get_error"), &SwUi::get_error);
}
