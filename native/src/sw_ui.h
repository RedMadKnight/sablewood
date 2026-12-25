// SwUi (10 M12): the game's UI dialogs for GDScript, through an open SwStorage.
//
//   var ui := SwUi.new()
//   ui.build_frames(storage)              # atlas frame index of the 2D* textures, once
//   var d: Dictionary = ui.dialog(storage, 1698080)
//   var f: Dictionary = ui.frame(handle)  # {texture, frame, uv: Rect2, width, height}
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

#include "game/ui.h"
#include "sw_storage.h"

namespace godot {

class SwUi : public RefCounted {
	GDCLASS(SwUi, RefCounted)

public:
	// The frame index of the textures named "2D*"; returns the number of frames.
	int64_t build_frames(Ref<SwStorage> storage);
	// {texture, frame, uv: Rect2 (u0, v0, u1 - u0, v1 - v0), width, height}, or {} when unknown.
	Dictionary frame(int64_t handle) const;
	// A dialog: {id, name, root, templates: Array, styles: Array of {name, style}}. A control is
	// {name, style, overrides: Array of {path, style}, children: Array}; a style is {type, num,
	// images, snos, colors, text, text_label, text_list, text_hash, parent_ui, parent_hash,
	// template_ui, template_hash}. Texts in the storage's locale.
	Dictionary dialog(Ref<SwStorage> storage, int id);
	// A tiled style (group 103): {type, scale, padding, images, num, arrays}.
	Dictionary tiled_style(Ref<SwStorage> storage, int id);
	// A font's TrueType bytes (group 19 payload, from its sfnt header), or empty.
	PackedByteArray font(Ref<SwStorage> storage, int id);
	String get_error() const { return error_; }

protected:
	static void _bind_methods();

private:
	sw::game::UiFrameIndex frames_;
	ErrorText error_;
};

}  // namespace godot
