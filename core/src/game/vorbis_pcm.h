// Ogg Vorbis to stereo PCM, written from the Vorbis I specification (xiph.org/vorbis/doc/Vorbis_I_spec.html).
// The films' sound has six channels, and the engine's player gives the first two alone: the voices, in the middle one, are lost.
#pragma once
#include <cstdint>
#include <cstddef>
#include <string>
#include <vector>

namespace sw::game {

struct StereoPcm {
	int rate = 0;
	int channels = 0;             // of the source
	std::vector<int16_t> samples; // left, right, left, ...
};

// Decodes the whole stream. Six channels are in the order Wwise writes them (front left, front right, middle, low, side left,
// side right); middle and sides are mixed in at -3 dB, the low one is left out. Louder than full scale: the whole is turned down.
// False on error (message in err).
bool vorbis_to_stereo(const uint8_t *ogg, size_t len, StereoPcm &out, std::string &err);

}
