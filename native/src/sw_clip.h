// A clip as an Animation (viewer/clip_anim.gd build_for), its keys handed over a track at a time: put in one by one from
// the script the pieces of eight actors that break took 25 s.
#pragma once

#include <godot_cpp/classes/animation.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/node_path.hpp>

class SwClip : public godot::RefCounted {
	GDCLASS(SwClip, godot::RefCounted)

public:
	// `clip`: SwStorage.animation_clip's, with the pieces' tracks beside the bones' (scenes.gd _with_vat); `bones`: the
	// names there are; `shapes`: a shape's name -> the paths of the meshes that have it. [Animation, tracks bound].
	static godot::Array animation(const godot::Dictionary &clip, const godot::NodePath &skeleton, const godot::Dictionary &bones, const godot::Dictionary &shapes);
	// The clip with what stands still in it said once: `rotation` of 4 numbers, `translation` and `scale` of 3, for all its keys.
	static godot::Dictionary compact(const godot::Dictionary &clip);

protected:
	static void _bind_methods();
};
