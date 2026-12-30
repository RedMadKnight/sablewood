// A movie of the game's (MovieDefinition, group 102: a Bink 2 file among the record's child files),
// decoded by the video library that stands in the game's own folder (bink2w64.dll). The library
// is the game's and is loaded from there at run time: nothing of it is in this repository.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <vector>

class SwMovie : public godot::RefCounted {
	GDCLASS(SwMovie, godot::RefCounted)

public:
	SwMovie() = default;
	~SwMovie() override;

	// library: the full path of bink2w64.dll; file: the movie on disk. shrink: every frame is
	// given at 1/shrink of its size (1, 2 or 4).
	bool open(const godot::String &library, const godot::String &file, int shrink);
	void close();
	int get_width() const { return out_w_; }
	int get_height() const { return out_h_; }
	int get_frames() const { return frames_; }
	double get_fps() const { return fps_; }
	int get_frame() const { return at_; }
	godot::String get_error() const { return error_; }
	// The next frame as RGBA8 (width x height), empty after the last one.
	godot::PackedByteArray next_frame();
	godot::PackedByteArray next_raw();
	godot::PackedByteArray pack(const godot::PackedByteArray &raw) const;
	// Moves on without giving the picture (a frame the player is late for).
	bool skip_frame();

protected:
	static void _bind_methods();

private:
	void *lib_ = nullptr;
	void *bink_ = nullptr;
	int w_ = 0, h_ = 0, out_w_ = 0, out_h_ = 0, frames_ = 0, at_ = 0, shrink_ = 1;
	double fps_ = 0.0;
	std::vector<unsigned char> full_;
	godot::String error_;
	void *fn_open_ = nullptr, *fn_close_ = nullptr, *fn_do_ = nullptr, *fn_next_ = nullptr, *fn_copy_ = nullptr,
			*fn_track_ = nullptr;
};
