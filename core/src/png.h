// A minimal PNG writer (8-bit RGBA, uncompressed deflate blocks) for checking decoded images.
#pragma once

#include <cstdint>
#include <string>

#include "bytes.h"

namespace sw::png {

Bytes encode_rgba(const uint8_t *rgba, uint32_t width, uint32_t height);
void write_rgba(const std::string &path, const uint8_t *rgba, uint32_t width, uint32_t height);  // throws on I/O errors

}  // namespace sw::png
