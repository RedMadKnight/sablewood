// A ground field's mesh (viewer/scenes.gd _terrain_step), made at once: laid in the script it was the longest part of a
// chunk's read, 0.7 to 0.9 s of a field of 96 x 96 m.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

class SwGround : public godot::RefCounted {
	GDCLASS(SwGround, godot::RefCounted)

public:
	// `field`: one of SwStorage.scene_layout's "terrains". The field is cut into squares of `each` cells (0: whole); each
	// that has triangles comes as the arrays of a mesh's surface, with the normals and the tangents of the whole field.
	static godot::Array pieces(const godot::Dictionary &field, int each);

protected:
	static void _bind_methods();
};
