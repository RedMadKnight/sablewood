// What the engine works out from the installed game once and keeps beside its cache: an index of
// every kind of file (one section per SNO group), and the attribute names as the game's program
// file holds them. Both only read files.
#pragma once
#include <string>
#include <vector>

namespace sw {
class Storage;
}
namespace sw::game {

class SnoStore;
class TypeDefs;

// Markdown: a summary table and one section per SNO group with a record type (count, example
// names, files and sizes, a sample of records read, fields, links out and in). `samples`: how
// many records of a group are read.
std::string file_index(Storage &s, SnoStore &st, const TypeDefs &defs, size_t samples);

// The strings round the attribute names in the program's file `path`, in the order the program
// first uses them: names in the order of their ids, among them the formulas (each after its
// attribute) and the parameter kinds. Starts at the first attribute. Empty when the file does
// not hold them in the expected way (another build).
std::vector<std::string> attribute_strings(const std::string &path);

// The order itself, apart from the file: the compiler lays strings out in batches of 64, the
// batch's groups of 8 last to first, each half of a group backwards. `raw` as they lie.
std::vector<std::string> first_use_order(const std::vector<std::string> &raw, size_t from, size_t to);

}  // namespace sw::game
