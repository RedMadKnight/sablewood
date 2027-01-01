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

	// What of the field's triangles lies in each of `boxes` ([Transform3D of the box's middle, its Vector3 size]): for each
	// box the arrays of a mesh's surface, empty where it touches none. A point carries its place in the box, 0 to 1 a side
	// (UV: X and Z, UV2.x: Y), a third value of its box as it is (UV2.y; -2 without: the least cosine between the ground's
	// normal and the box's Y at which the shader still draws it), the box's own X (the tangent) and its Y (the colour, half and a half). The triangles come
	// whole: what sticks out of the box the shader leaves away (viewer/decals.gd).
	static godot::Array patches(const godot::Dictionary &field, const godot::Array &boxes);

	// What is strewn over the field (docs/09 W4g). `kinds`: STREW_ROW numbers for each plant or stone: {layer << 2 |
	// biome, the caller's own number for its model, radius, chance, scale from, its span, the same along X, Y and Z,
	// height over the ground from, its span, tilt at most, turn from, its span, least and greatest slope (greatest < 0:
	// any), 1 when it grows only on slopes facing {altitude, azimuth, tolerance}}. Comes back in squares of `each`
	// cells: [[model's number, the numbers of a MultiMesh (12 each), how many]...]. The same seed strews the same.
	static godot::Array strew(const godot::Dictionary &field, const godot::PackedFloat32Array &kinds, int each, double share, int seed);

protected:
	static void _bind_methods();
};
