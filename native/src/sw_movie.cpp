#include "sw_movie.h"

#include <godot_cpp/core/class_db.hpp>

#include <cstdint>
#include <cstring>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#endif

using namespace godot;

namespace {
// The library's calls as its export table names them. The handle's first fields are the
// picture's width, height, frame count, frame number, last frame, frame rate and its divisor.
using BinkOpenFn = void *(__stdcall *)(const char *, uint32_t);
using BinkVoidFn = void (__stdcall *)(void *);
using BinkIntFn = int32_t (__stdcall *)(void *);
using BinkCopyFn = int32_t (__stdcall *)(void *, void *, int32_t, uint32_t, uint32_t, uint32_t, uint32_t);
using BinkTrackFn = void (__stdcall *)(uint32_t, uint32_t *);
const uint32_t OPEN_SOUND_TRACKS = 0x4000; // the tracks set before opening are the ones opened: none
const uint32_t SURFACE_RGBX = 5; // 32 bits a pixel; the bytes come blue first (seen: the skull is bone and blood, not teal), turned to red first below
} // namespace

SwMovie::~SwMovie() { close(); }

bool SwMovie::open(const String &library, const String &file, int shrink) {
	close();
#ifdef _WIN32
	shrink_ = shrink >= 4 ? 4 : (shrink >= 2 ? 2 : 1);
	HMODULE lib = LoadLibraryExW((const wchar_t *)library.utf16().get_data(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
	if (!lib) {
		error_ = "the video library could not be loaded: " + library;
		return false;
	}
	lib_ = lib;
	fn_open_ = (void *)GetProcAddress(lib, "BinkOpen");
	fn_close_ = (void *)GetProcAddress(lib, "BinkClose");
	fn_do_ = (void *)GetProcAddress(lib, "BinkDoFrame");
	fn_next_ = (void *)GetProcAddress(lib, "BinkNextFrame");
	fn_copy_ = (void *)GetProcAddress(lib, "BinkCopyToBuffer");
	fn_track_ = (void *)GetProcAddress(lib, "BinkSetSoundTrack");
	if (!fn_open_ || !fn_close_ || !fn_do_ || !fn_next_ || !fn_copy_) {
		error_ = "the video library lacks a call this reader needs";
		close();
		return false;
	}
	if (fn_track_) ((BinkTrackFn)fn_track_)(0, nullptr); // no sound from the library: the cutscene plays its own
	CharString path = file.utf8();
	bink_ = ((BinkOpenFn)fn_open_)(path.get_data(), OPEN_SOUND_TRACKS);
	if (!bink_) {
		error_ = "the movie could not be opened: " + file;
		close();
		return false;
	}
	const uint32_t *head = (const uint32_t *)bink_;
	w_ = int(head[0]);
	h_ = int(head[1]);
	frames_ = int(head[2]);
	fps_ = head[6] ? double(head[5]) / double(head[6]) : 0.0;
	if (w_ <= 0 || h_ <= 0 || w_ > 8192 || h_ > 8192 || frames_ <= 0 || fps_ <= 0.0) {
		error_ = "the movie's size or length is not readable";
		close();
		return false;
	}
	out_w_ = w_ / shrink_;
	out_h_ = h_ / shrink_;
	full_.assign(size_t(w_) * size_t(h_) * 4, 0);
	at_ = 0;
	error_ = "";
	return true;
#else
	(void)library;
	(void)file;
	(void)shrink;
	error_ = "movies are read with the game's video library, on Windows only";
	return false;
#endif
}

void SwMovie::close() {
#ifdef _WIN32
	if (bink_ && fn_close_) ((BinkVoidFn)fn_close_)(bink_);
	bink_ = nullptr;
	if (lib_) FreeLibrary((HMODULE)lib_);
	lib_ = nullptr;
#endif
	full_.clear();
	full_.shrink_to_fit();
	w_ = h_ = out_w_ = out_h_ = frames_ = at_ = 0;
}

bool SwMovie::skip_frame() {
#ifdef _WIN32
	if (!bink_ || at_ >= frames_) return false;
	((BinkIntFn)fn_do_)(bink_);
	((BinkVoidFn)fn_next_)(bink_);
	at_++;
	return true;
#else
	return false;
#endif
}

PackedByteArray SwMovie::next_frame() {
	PackedByteArray out;
#ifdef _WIN32
	if (!bink_ || at_ >= frames_) return out;
	((BinkIntFn)fn_do_)(bink_);
	((BinkCopyFn)fn_copy_)(bink_, full_.data(), int32_t(w_ * 4), uint32_t(h_), 0, 0, SURFACE_RGBX);
	((BinkVoidFn)fn_next_)(bink_);
	at_++;
	out.resize(int64_t(out_w_) * out_h_ * 4);
	unsigned char *dst = out.ptrw();
	const unsigned char *src = full_.data();
	if (shrink_ == 1) {
		for (size_t i = 0, n = size_t(w_) * h_; i < n; i++) {
			dst[i * 4] = src[i * 4 + 2];
			dst[i * 4 + 1] = src[i * 4 + 1];
			dst[i * 4 + 2] = src[i * 4];
			dst[i * 4 + 3] = 255;
		}
		return out;
	}
	// the mean of every shrink x shrink block
	const int s = shrink_, div = s * s;
	for (int y = 0; y < out_h_; y++) {
		for (int x = 0; x < out_w_; x++) {
			unsigned sum[3] = { 0, 0, 0 };
			for (int yy = 0; yy < s; yy++) {
				const unsigned char *p = src + (size_t(y * s + yy) * w_ + size_t(x * s)) * 4;
				for (int xx = 0; xx < s; xx++, p += 4) {
					sum[0] += p[2];
					sum[1] += p[1];
					sum[2] += p[0];
				}
			}
			unsigned char *d = dst + (size_t(y) * out_w_ + x) * 4;
			d[0] = (unsigned char)(sum[0] / div);
			d[1] = (unsigned char)(sum[1] / div);
			d[2] = (unsigned char)(sum[2] / div);
			d[3] = 255;
		}
	}
#endif
	return out;
}

// The next frame as the library gives it, whole and blue first; pack() makes the picture of it, on any thread.
PackedByteArray SwMovie::next_raw() {
	PackedByteArray out;
#ifdef _WIN32
	if (!bink_ || at_ >= frames_) return out;
	out.resize(int64_t(w_) * h_ * 4);
	((BinkIntFn)fn_do_)(bink_);
	((BinkCopyFn)fn_copy_)(bink_, out.ptrw(), int32_t(w_ * 4), uint32_t(h_), 0, 0, SURFACE_RGBX);
	((BinkVoidFn)fn_next_)(bink_);
	at_++;
#endif
	return out;
}

// A frame of next_raw at the reader's size, red first, three bytes a pixel. Touches nothing but the frame.
PackedByteArray SwMovie::pack(const PackedByteArray &raw) const {
	PackedByteArray out;
	if (w_ <= 0 || raw.size() != int64_t(w_) * h_ * 4) return out;
	out.resize(int64_t(out_w_) * out_h_ * 3);
	unsigned char *d = out.ptrw();
	const unsigned char *src = raw.ptr();
	const size_t row = size_t(w_) * 4;
	if (shrink_ == 1) {
		for (size_t i = 0, n = size_t(w_) * h_; i < n; i++, d += 3, src += 4) {
			d[0] = src[2];
			d[1] = src[1];
			d[2] = src[0];
		}
		return out;
	}
	if (shrink_ == 2) {
		for (int y = 0; y < out_h_; y++) {
			const unsigned char *a = src + size_t(y) * 2 * row, *b = a + row;
			for (int x = 0; x < out_w_; x++, a += 8, b += 8, d += 3) {
				d[0] = (unsigned char)((a[2] + a[6] + b[2] + b[6]) >> 2);
				d[1] = (unsigned char)((a[1] + a[5] + b[1] + b[5]) >> 2);
				d[2] = (unsigned char)((a[0] + a[4] + b[0] + b[4]) >> 2);
			}
		}
		return out;
	}
	for (int y = 0; y < out_h_; y++) {
		for (int x = 0; x < out_w_; x++, d += 3) {
			unsigned sum[3] = { 0, 0, 0 };
			for (int yy = 0; yy < 4; yy++) {
				const unsigned char *p = src + size_t(y * 4 + yy) * row + size_t(x) * 16;
				for (int xx = 0; xx < 4; xx++, p += 4) {
					sum[0] += p[2];
					sum[1] += p[1];
					sum[2] += p[0];
				}
			}
			for (int c = 0; c < 3; c++) d[c] = (unsigned char)(sum[c] >> 4);
		}
	}
	return out;
}

void SwMovie::_bind_methods() {
	ClassDB::bind_method(D_METHOD("next_raw"), &SwMovie::next_raw);
	ClassDB::bind_method(D_METHOD("pack", "raw"), &SwMovie::pack);
	ClassDB::bind_method(D_METHOD("open", "library", "file", "shrink"), &SwMovie::open, DEFVAL(1));
	ClassDB::bind_method(D_METHOD("close"), &SwMovie::close);
	ClassDB::bind_method(D_METHOD("get_width"), &SwMovie::get_width);
	ClassDB::bind_method(D_METHOD("get_height"), &SwMovie::get_height);
	ClassDB::bind_method(D_METHOD("get_frames"), &SwMovie::get_frames);
	ClassDB::bind_method(D_METHOD("get_fps"), &SwMovie::get_fps);
	ClassDB::bind_method(D_METHOD("get_frame"), &SwMovie::get_frame);
	ClassDB::bind_method(D_METHOD("get_error"), &SwMovie::get_error);
	ClassDB::bind_method(D_METHOD("next_frame"), &SwMovie::next_frame);
	ClassDB::bind_method(D_METHOD("skip_frame"), &SwMovie::skip_frame);
}
