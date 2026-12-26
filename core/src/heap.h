// What this library itself holds of the memory: every new and delete of the module (the program or
// the DLL it is linked into) is counted, and what the system says of the whole process beside it.
#pragma once
#include <cstddef>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace sw::heap {

// Bytes held now by all threads, and the most ever; 0 where it is not counted (not MSVC).
int64_t held();
int64_t most();
// `most` counts from what is held now on; what it said till then is returned.
int64_t most_from_now();
// What the calling thread took less what it gave back: the difference round a piece of work is what
// that work keeps, whatever other threads do meanwhile.
int64_t mine();
// Asks the system to take back the empty pages the process's heaps keep (every module's: the engine's
// too); what they hold committed fell by the bytes returned. It holds each heap's lock while it
// works, so it is for a quiet moment. 0 but on Windows.
int64_t give_back();

// The process as the system sees it, by name, in bytes (empty but on Windows): "heaps" given out and
// "heaps_committed" (malloc of every module: the engine, this library, the drivers), "private" pages in
// all and of them the regions of 64 MB and more, 16 to 64, 1 to 16, and smaller; "images", "mapped".
// It walks the address space: some ms to tens of ms, for reports only.
// With `heaps_only` just the first two.
std::vector<std::pair<std::string, int64_t>> process(bool heaps_only = false);

}  // namespace sw::heap
