#pragma once
// Ours. The walk grid's parts kept on the disk between runs: a chunk that stands as it stood when its part was laid
// (scene, place, mask, the layers its scene draws, the answers to the conditions asked) needs none of the game's files
// read for it again. One file a chunk, in a folder of our own; what is damaged, cut or another's is as if it were not there.

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

#include "nav_build.h"

namespace sw::game {

// Raised whenever NavBuild or NavGrid lays a part otherwise than before, or the file is written otherwise.
constexpr uint32_t NAV_STORE_REVISION = 31;   // 2: the scenes' own turned fields lie where they are; 3: a mask's size along y; 4: helpers not drawn; 8: a dungeon tile ends at its own rectangle; 9: conditions told in full; 11: a field with whole sections keeps its holes; 12: flat sections lie at their height; 13: 1.5 m of free voxels are enough to stand; 14: a height is 24 bits; 15: the (Game) layers no list names; 16: hidden places, barriers of a group; 18: helpers that leave the ways alone; 19: blockers of the ambient light; 20: cubes over doors; 21: changed markers of prefabs; 22: blockers are solid within; 23: barriers of quests are blockers; 24: ground that is not drawn is none; 25: what ends below the middle of a voxel does not fill it (W6u2); 26: helpers of either value that leave the ways alone (W6z); 27: the doors of the bosses' halls (W6v2); 28: what the server puts down (W3t; raise it when viewer/server_lays.json changes); 29: headroom over things yields to ground (W6u3); 31: hidden places at their marker's size (W6y), walls of light that yield (W3q)
// The oldest one, whose parts still stand where `stands_as_before` says so of the scene; they are marked anew when
// read. With the next change that touches every scene: 0.
constexpr uint32_t NAV_STORE_BEFORE = 0;

// A part as bytes, and back; null: not one (nothing is thrown).
std::vector<uint8_t> nav_part_bytes(const NavPieces::Kept &k);
std::shared_ptr<const NavPieces::Kept> nav_part_of(const uint8_t *data, size_t size);

struct NavStore {
	std::string folder;      // UTF-8, ends in no slash; empty: nothing is kept. It holds nothing but these files
	uint64_t scenes_as = 0;  // how scenes read now (which of their layers), 0: whole
	// how a file's body is packed and unpacked; none: as it is
	std::function<std::vector<uint8_t>(const std::vector<uint8_t> &)> pack;
	std::function<std::vector<uint8_t>(const uint8_t *, size_t, size_t whole)> unpack;

	// whether a scene's parts are laid as since NAV_STORE_BEFORE (nothing of W3t lies in it); none: no
	std::function<bool(int32_t scene)> stands_as_before;

	std::string file(const NavChunk &c) const;   // its name, without the folder
	bool has(const NavChunk &c) const;           // whether there is such a file (read tells whether it is whole)
	// null: not kept. `why`: what was wrong with a file that is there, empty when there is none
	std::shared_ptr<const NavPieces::Kept> read(const NavChunk &c, std::string *why = nullptr) const;
	bool write(const NavPieces::Kept &k) const;  // under another name first, then renamed
	// The files used the longest ago go until no more than `most` bytes stay, in this folder and those beside it (other
	// versions', other mods'); files of an interrupted write go too. Only files with our ending, only in folders right in
	// the one this folder is in. The bytes that stay.
	uint64_t trim(uint64_t most) const;
};

}  // namespace sw::game
