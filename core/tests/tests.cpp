// Tests of the core readers on synthetic data built by fixture.cpp. Run: swcore_tests
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iostream>
#include <iterator>
#include <string>
#include <thread>

#include "blte.h"
#include "config.h"
#include "fixture.h"
#include "game/hash.h"
#include "game/record.h"
#include "game/sno_store.h"
#include "json.h"
#include "bcn.h"
#include "bc6h_tables.h"
#include "png.h"
#include "game/texture.h"
#include "game/text.h"
#include "game/links.h"
#include "game/appearance.h"
#include "game/model_export.h"
#include "game/animation.h"
#include "game/actor.h"
#include "game/scene.h"
#include "game/condition.h"
#include "game/dungeon.h"
#include "game/collision.h"
#include "game/navigation.h"
#include "game/pathfind.h"
#include "game/nav_build.h"
#include "game/nav_store.h"
#include "game/ui.h"
#include "game/vat.h"
#include "storage.h"

using namespace sw;
using namespace fixture;
namespace fs = std::filesystem;

static int failures = 0, checks = 0;
#define CHECK(cond)                                                                    \
	do {                                                                               \
		++checks;                                                                      \
		if (!(cond)) {                                                                 \
			++failures;                                                                \
			std::cerr << __FILE__ << ":" << __LINE__ << ": CHECK failed: " #cond "\n"; \
		}                                                                              \
	} while (0)

template <class E>
static bool throws(const std::function<void()> &fn) {
	try {
		fn();
	} catch (const E &) {
		return true;
	} catch (...) {
		return false;
	}
	return false;
}

static Bytes pattern(size_t n, int seed) {
	Bytes b(n);
	for (size_t i = 0; i < n; ++i) b[i] = uint8_t((i * 7 + seed * 13 + (i >> 8)) & 0xFF);
	return b;
}

static void test_blte() {
	Bytes data = pattern(300, 1);
	CHECK(blte_decode(blte_single_n(data)) == data);

	Bytes a = pattern(70000, 2), b = pattern(10, 3);
	Bytes rep;
	for (int i = 0; i < 100; ++i) rep.insert(rep.end(), {1, 2, 3, 4});
	BlteInfo info;
	Bytes out = blte_decode(blte_chunks({chunk_z(a), chunk_n(b), chunk_lz4(rep)}), 0, &info);
	Bytes want = a;
	want.insert(want.end(), b.begin(), b.end());
	want.insert(want.end(), rep.begin(), rep.end());
	CHECK(out == want);
	CHECK(info.modes == "ZN4");
	CHECK(throws<FormatError>([&] { blte_decode(blte_single_n(data), 299); }));

	Bytes enc = blte_chunks({chunk_n(b), chunk_e(Bytes{1, 2, 3, 4, 5, 6, 7, 8})});
	bool got = false;
	try {
		blte_decode(enc);
	} catch (const EncryptedError &e) {
		got = e.key_name == "0102030405060708";
	}
	CHECK(got);

	Bytes bad = blte_single_n(data);
	bad[0] = 'X';
	CHECK(throws<FormatError>([&] { blte_decode(bad); }));
	Bytes cut = blte_chunks({chunk_n(b)});
	cut.pop_back();
	CHECK(throws<FormatError>([&] { blte_decode(cut); }));
}

static void test_config() {
	auto bi = BuildInfo::parse("A!STRING:0|Active!DEC:1|Build Key!HEX:16\nx|0|aa\ny|1|bb\n");
	CHECK(bi.rows.size() == 2);
	CHECK(bi.active().at("Build Key") == "bb");
	auto kv = KeyValueConfig::parse("# c\n\nencoding = 11 22\nvfs-root = 33 44\nbuild-name = X\n");
	CHECK(kv.get("encoding")->size() == 2);
	CHECK(kv.first("vfs-root") == "33");
	CHECK(kv.get("nope") == nullptr);
	CHECK(config_path("G", "ABCDEF") == "G/Data/config/ab/cd/abcdef");
}

static void test_hash() {
	// Value published with the hash rules (docs/03, H1).
	CHECK(game::gbid_hash("ParagonNodeCoreStat_Normal") == 0x42C16A1Bu);
	CHECK(game::djb2_0("") == 0);
	CHECK(game::djb2_0("a") == 97);
	CHECK(game::field_hash("x") == (game::djb2_0("x") & 0x0FFFFFFFu));
}

static Bytes coretoc() {
	// 3 groups; group 0 empty, group 1 two entries, group 2 one entry
	struct E { int g, id; std::string name; };
	std::vector<std::vector<E>> groups = {{}, {{1, 7, "Hero_A"}, {1, 8, "Hero_B"}}, {{2, 9, "Tex_C"}}};
	Bytes blocks;
	std::vector<uint32_t> counts, offsets;
	for (auto &g : groups) {
		offsets.push_back(uint32_t(blocks.size()));
		counts.push_back(uint32_t(g.size()));
		Bytes names;
		for (auto &e : g) {
			put_u32le(blocks, uint32_t(e.g));
			put_u32le(blocks, uint32_t(e.id));
			put_u32le(blocks, uint32_t(names.size()));
			names.insert(names.end(), e.name.begin(), e.name.end());
			names.push_back(0);
		}
		blocks.insert(blocks.end(), names.begin(), names.end());
	}
	Bytes b;
	put_u32le(b, 0xBCDE6611);
	put_u32le(b, 3);
	for (auto v : counts) put_u32le(b, v);
	for (auto v : offsets) put_u32le(b, v);
	for (auto v : counts) put_u32le(b, v);
	for (uint32_t g = 0; g < 3; ++g) put_u32le(b, 0xA0000000u + g);  // format hashes
	put_u32le(b, 0);
	b.insert(b.end(), blocks.begin(), blocks.end());
	return b;
}

static void test_storage() {
	fs::path dir = fs::temp_directory_path() / "swcore_test_game";
	fs::remove_all(dir);

	GameFolder g;
	int next = 1;
	auto add = [&](const Bytes &content, Bytes blte) {
		Bytes ek = key16(next++);
		g.add_blob(ek, blte);
		return Span{ek, 0, uint32_t(content.size())};
	};

	Bytes meta7;
	put_u32le(meta7, 0xDEADBEEF);
	put_u32le(meta7, 0x11223344);
	put_u32le(meta7, 0);
	put_u32le(meta7, 0x55667788);
	Bytes body = pattern(40, 9);
	meta7.insert(meta7.end(), body.begin(), body.end());
	Bytes payload8 = pattern(5000, 4);
	Bytes toc = coretoc();
	Bytes shared;
	put_u32le(shared, 0xABBA0003);
	put_u32le(shared, 1);
	put_u32le(shared, 7);  // SNO 7 shares the payload of SNO 8
	put_u32le(shared, 8);
	Bytes part1 = pattern(100, 5), part2 = pattern(60, 6);

	Span s_meta7 = add(meta7, blte_chunks({chunk_z(meta7)}));
	Span s_meta8 = add(meta7, blte_single_n(meta7));
	Span s_pay8 = add(payload8, blte_chunks({chunk_z(Bytes(payload8.begin(), payload8.begin() + 3000)), chunk_n(Bytes(payload8.begin() + 3000, payload8.end()))}));
	Span s_toc = add(toc, blte_single_n(toc));
	Span s_shared = add(shared, blte_single_n(shared));
	Span s_p1 = add(part1, blte_single_n(part1));
	Span s_p2 = add(part2, blte_single_n(part2));
	s_p2.offset = 100;
	Bytes secret = pattern(16, 7);
	Span s_secret = add(secret, blte_chunks({chunk_e(Bytes{9, 9, 9, 9, 9, 9, 9, 9})}));

	// nested manifest with base/payload/8
	Bytes nested = tvfs({PathNode{"base", {PathNode{"payload", {PathNode{"8", {}, 0}}}}}}, {{s_pay8}});
	Span s_nested = add(nested, blte_single_n(nested));

	std::vector<std::vector<Span>> vfs = {{s_toc}, {s_shared}, {s_meta7}, {s_meta8}, {s_p1, s_p2}, {s_secret}, {s_nested}};
	Bytes root = tvfs({PathNode{"base", {PathNode{"CoreTOC.dat", {}, 0}, PathNode{"CoreTOCSharedPayloadsMapping.dat", {}, 1},
									  PathNode{"meta", {PathNode{"7", {}, 2}, PathNode{"8", {}, 3}}}, PathNode{"split.bin", {}, 4},
									  PathNode{"secret.bin", {}, 5}}},
						  PathNode{"vfs1", {}, 6}},
		vfs);
	Bytes root_ek = key16(100);
	g.add_blob(root_ek, blte_single_n(root));

	Bytes enc_ek = key16(101), root_ck = key16(200), enc_ck = key16(201), meta7_ck = key16(202);
	Bytes enc = GameFolder::encoding({{root_ck, root_ek, root.size()}, {meta7_ck, s_meta7.ekey, meta7.size()}});
	g.add_blob(enc_ek, blte_chunks({chunk_z(enc)}));
	g.set_config("encoding", to_hex(enc_ck.data(), 16) + " " + to_hex(enc_ek.data(), 16));
	g.set_config("vfs-root", to_hex(root_ck.data(), 16) + " " + to_hex(root_ek.data(), 16));
	g.set_config("vfs-1", to_hex(key16(203).data(), 16) + " " + to_hex(s_nested.ekey.data(), 16));
	g.set_config("root", std::string(32, '0'));
	g.write(dir.string());

	{
	Storage st(dir.string());
	CHECK(st.build_row().at("Version") == "1.2.3.45678");
	CHECK(st.nested_manifests() == 1);
	CHECK(st.exists("base/meta/7"));
	CHECK(st.exists("BASE\\Meta\\7"));
	CHECK(st.exists("vfs1/base/payload/8"));
	CHECK(st.read("base/meta/7") == meta7);
	CHECK(st.read("vfs1/base/payload/8") == payload8);
	Bytes joined = part1;
	joined.insert(joined.end(), part2.begin(), part2.end());
	CHECK(st.read("base/split.bin") == joined);
	CHECK(throws<EncryptedError>([&] { st.read("base/secret.bin"); }));
	CHECK(throws<NotFoundError>([&] { st.read("base/meta/999"); }));
	CHECK(st.read_ckey(meta7_ck.data()) == meta7);
	CHECK(st.encoding().entry_count() == 2);
	CHECK(st.local().header_key_reversed_matches > 0);

	game::SnoStore sno(st);
	CHECK(sno.toc().entries().size() == 3);
	CHECK(sno.has(game::Part::Meta, 7));
	CHECK(sno.read(game::Part::Meta, 8) == meta7);

	// two folders laid over the game: the last wins, the rest stays the game's
	{
		const Bytes one = str("mod one"), two = str("mod two");
		auto put = [&](const char *mod, const char *path, const Bytes &b) {
			fs::path p = fs::path(dir) / mod / path;
			fs::create_directories(p.parent_path());
			std::ofstream(p, std::ios::binary).write(reinterpret_cast<const char *>(b.data()), std::streamsize(b.size()));
		};
		put("mod1", "Base/Meta/7", one);
		put("mod1", "base/payload/9", one);
		put("mod2", "base/meta/7", two);
		put("mod2", "base/empty.bin", Bytes());
		CHECK(!st.exists("base/payload/9"));
		const size_t own = st.file_count();
		OverlayReport a = st.add_overlay((fs::path(dir) / "mod1").u8string());
		CHECK(a.files == 2 && a.replaced.empty());
		CHECK(a.unknown == std::vector<std::string>{"base/payload/9"});
		CHECK(st.read("base/meta/7") == one);
		OverlayReport b = st.add_overlay((fs::path(dir) / "mod2").u8string());
		CHECK(b.files == 2 && b.replaced == std::vector<std::string>{"base/meta/7"});
		CHECK(st.read("BASE\\Meta\\7") == two);
		CHECK(st.read("base/payload/9") == one);
		CHECK(st.exists("base/empty.bin") && st.read("base/empty.bin").empty());
		CHECK(st.read("base/split.bin") == joined);
		CHECK(sno.read(game::Part::Meta, 7) == two);
		size_t seen = 0, sevens = 0;
		st.for_each_path([&](const std::string &p, const TvfsFile &) { ++seen; sevens += p == "base/meta/7"; });
		CHECK(seen == own + 2 && sevens == 1 && st.file_count() == own);
		CHECK(throws<NotFoundError>([&] { st.add_overlay((fs::path(dir) / "no such mod").u8string()); }));
	}
	}  // closes the archives before the folder is removed

	game::CoreToc t = game::CoreToc::parse(toc);
	CHECK(t.group_count() == 3);
	CHECK(t.entries().size() == 3);
	CHECK(t.by_id(8) && t.by_id(8)->name == "Hero_B");
	CHECK(t.by_name(2, "Tex_C") && t.by_name(2, "Tex_C")->id == 9);
	CHECK(t.format_hashes().size() == 3 && t.format_hash(2) == 0xA0000002u && t.format_hash(7) == 0);
	{
		Bytes wrong = toc;  // a record whose group differs from its block's group
		size_t first_record = 8 + 16 * 3 + 4;
		wrong[first_record] = 2;  // low byte of the first record's group (1 -> 2)
		CHECK(throws<FormatError>([&] { game::CoreToc::parse(wrong); }));
	}

	auto h = game::SnoHeader::parse(meta7);
	CHECK(h.format_hash == 0x11223344 && h.xml_hash == 0x55667788);
	CHECK(throws<FormatError>([&] { game::SnoHeader::parse(payload8); }));

	auto sp = game::SharedPayloads::parse(shared);
	CHECK(sp.map.at(7) == 8);

	fs::remove_all(dir);
}


// A combined meta file (03 S6) of the records given: each starts with its id, at a multiple of 8.
static Bytes combined_file(const std::vector<std::pair<int32_t, Bytes>> &records) {
	Bytes b;
	put_u32le(b, game::COMBINED_META_SIGNATURE);
	put_u32le(b, uint32_t(records.size()));
	for (auto &r : records) put_u32le(b, uint32_t(r.first)), put_u32le(b, uint32_t(r.second.size()));
	for (auto &r : records) {
		b.resize((b.size() + 7) & ~size_t(7), 0);
		b.insert(b.end(), r.second.begin(), r.second.end());
	}
	return b;
}

// Two threads ask one SnoStore for records of two combined files (it keeps both: they are small):
// every record must be its own bytes, also when the first questions make the index.
static void test_sno_store_threads() {
	fs::path dir = fs::temp_directory_path() / "swcore_test_threads";
	fs::remove_all(dir);
	std::vector<std::pair<int32_t, Bytes>> records[2];
	for (int f = 0; f < 2; ++f)
		for (int i = 0; i < 4; ++i) {
			Bytes r;
			int32_t id = 1000 * (f + 1) + i;
			put_u32le(r, uint32_t(id));
			// the second file is much the longer: its places lie past the first one's end
			Bytes body = pattern(size_t(f ? 40000 : 500) + size_t(i) * 11, 20 + f * 10 + i);
			r.insert(r.end(), body.begin(), body.end());
			records[f].push_back({id, r});
		}
	GameFolder g;
	int next = 1;
	auto add = [&](const Bytes &content) {
		Bytes ek = key16(next++);
		g.add_blob(ek, blte_single_n(content));
		return Span{ek, 0, uint32_t(content.size())};
	};
	Span s_toc = add(coretoc()), s_a = add(combined_file(records[0])), s_b = add(combined_file(records[1]));
	Bytes root = tvfs({PathNode{"base", {PathNode{"CoreTOC.dat", {}, 0}, PathNode{"StringList-Text-enUS.dat", {}, 1},
											PathNode{"Texture2D-Base-Global.dat", {}, 2}}}},
		{{s_toc}, {s_a}, {s_b}});
	Bytes root_ek = key16(100), enc_ek = key16(101), root_ck = key16(200), enc_ck = key16(201);
	g.add_blob(root_ek, blte_single_n(root));
	g.add_blob(enc_ek, blte_single_n(GameFolder::encoding({{root_ck, root_ek, root.size()}})));
	g.set_config("encoding", to_hex(enc_ck.data(), 16) + " " + to_hex(enc_ek.data(), 16));
	g.set_config("vfs-root", to_hex(root_ck.data(), 16) + " " + to_hex(root_ek.data(), 16));
	g.set_config("root", std::string(32, '0'));
	g.write(dir.string());
	{
		Storage st(dir.string());
		std::atomic<int> wrong{0}, right{0};
		const int ROUNDS = 20, READS = 40;
		for (int round = 0; round < ROUNDS; ++round) {
			game::SnoStore sno(st);   // a new one each round: its index is made by the two together
			std::atomic<int> ready{0};
			auto work = [&](int f) {
				++ready;
				while (ready < 2) std::this_thread::yield();
				for (int i = 0; i < READS; ++i) {
					auto &want = records[f][size_t(i) % records[f].size()];
					try {
						auto got = sno.record(want.first);
						if (got && *got == want.second) ++right;
						else ++wrong;
					} catch (const std::exception &) {
						++wrong;
					}
				}
			};
			std::thread a(work, 0), b(work, 1);
			a.join(), b.join();
			CHECK(sno.combined_files_read() == 2);
		}
		CHECK(wrong == 0);
		CHECK(right == 2 * ROUNDS * READS);
	}
	fs::remove_all(dir);
}

static void test_tvfs_fragments() {
	// T3: an entry without a node value continues the path ("foo" + implied separator + "bar");
	// the next sibling starts again from the folder ("baz").
	Bytes path;
	path.push_back(3), path.insert(path.end(), {'f', 'o', 'o'});
	path.push_back(3), path.insert(path.end(), {'b', 'a', 'r'});
	path.push_back(0xFF), put_u32be(path, 0);
	path.push_back(0), path.push_back(3), path.insert(path.end(), {'b', 'a', 'z'});
	path.push_back(0xFF), put_u32be(path, 10);
	Bytes vfs;
	for (int i = 0; i < 2; ++i) {
		vfs.push_back(1), put_u32be(vfs, 0), put_u32be(vfs, 5), vfs.push_back(uint8_t(i * 17));
	}
	Bytes cft;
	for (int i = 0; i < 2; ++i) {
		Bytes k = key16(i + 1);
		cft.insert(cft.end(), k.begin(), k.begin() + 9);
		put_u32be(cft, 35), put_u32be(cft, 5);
	}
	Bytes b = str("TVFS");
	b.push_back(1), b.push_back(0x26), b.push_back(9), b.push_back(9);
	put_u32be(b, 0);
	uint32_t po = 0x26, vo = po + uint32_t(path.size()), co = vo + uint32_t(vfs.size());
	put_u32be(b, po), put_u32be(b, uint32_t(path.size()));
	put_u32be(b, vo), put_u32be(b, uint32_t(vfs.size()));
	put_u32be(b, co), put_u32be(b, uint32_t(cft.size()));
	put_u16be(b, 4);
	b.insert(b.end(), path.begin(), path.end());
	b.insert(b.end(), vfs.begin(), vfs.end());
	b.insert(b.end(), cft.begin(), cft.end());
	std::vector<std::string> got;
	std::vector<Key9> keys;
	tvfs_parse(b, [&](TvfsFile &&f) { got.push_back(f.path), keys.push_back(f.spans[0].ekey); });
	CHECK(got.size() == 2);
	CHECK(got.size() == 2 && got[0] == "foo/bar" && got[1] == "baz");
	CHECK(keys.size() == 2 && keys[1] == key9(key16(2).data()));
	Bytes cut = b;
	cut[0x10 + 3] = 0xFF;  // path table size past the end
	CHECK(throws<FormatError>([&] { tvfs_parse(cut, [](TvfsFile &&) {}); }));
}

static void test_json() {
	std::string text = R"({"a": [1, -2, 3.5, "xé\n"], "b": {"c": true, "d": null}})";
	json::Value v = json::parse(text.data(), text.size());
	CHECK(v.is_object() && v.find("a") && v.find("a")->items.size() == 4);
	CHECK(v.find("a")->items[1].as_int() == -2 && v.find("a")->items[2].num == 3.5);
	CHECK(v.find("a")->items[3].str == "x\xc3\xa9\n");
	CHECK(v.find("b")->find("c")->b && v.find("b")->find("d")->is_null());
	std::string out;
	json::write(out, v, -1);
	CHECK(out == "{\"a\":[1,-2,3.5,\"x\xc3\xa9\\n\"],\"b\":{\"c\":true,\"d\":null}}");
	CHECK(throws<FormatError>([] { json::parse("{\"a\": }", 7); }));
	CHECK(throws<FormatError>([] { json::parse("[1, 2", 5); }));
}

static void put_f32(Bytes &b, float f) {
	uint32_t u;
	std::memcpy(&u, &f, 4);
	put_u32le(b, u);
}

static void test_records() {
	// Basic types by name (hashes are arbitrary here), one element type, one root type.
	const char *defs_text = R"({
 "1": {"type": "basic", "hash": 1, "name": "DT_INT", "flags": 0, "fields": [], "size": 4},
 "2": {"type": "basic", "hash": 2, "name": "DT_FLOAT", "flags": 0, "fields": [], "size": 4},
 "3": {"type": "basic", "hash": 3, "name": "DT_CSTRING", "flags": 32768, "fields": [], "size": 16},
 "4": {"type": "basic", "hash": 4, "name": "DT_VARIABLEARRAY", "flags": 32768, "fields": [], "size": 16},
 "5": {"type": "basic", "hash": 5, "name": "DT_SNO", "flags": 0, "fields": [], "size": 4},
 "6": {"type": "basic", "hash": 6, "name": "DT_NULL", "flags": 0, "fields": [], "size": 0},
 "7": {"type": "basic", "hash": 7, "name": "DT_TIME", "flags": 0, "fields": [], "size": 4},
 "100": {"type": "complex", "hash": 100, "name": "Inner", "flags": 0, "size": 8, "fields": [
   {"type": [1, 6, 6], "hash": 11, "name": "a", "flags": 1, "offset": 0, "arrayLength": -1, "group": -1, "serializedBitCount": 0},
   {"type": [2, 6, 6], "hash": 12, "name": "b", "flags": 1, "offset": 4, "arrayLength": -1, "group": -1, "serializedBitCount": 0}]},
 "200": {"type": "complex", "hash": 200, "name": "RootDefinition", "flags": 0, "size": 48, "dwFormatHash": 4660, "snoGroup": 9, "fields": [
   {"type": [1, 6, 6], "hash": 21, "name": "id", "flags": 1, "offset": 0, "arrayLength": -1, "group": -1, "serializedBitCount": 0},
   {"type": [7, 6, 6], "hash": 22, "name": "when", "flags": 1, "offset": 4, "arrayLength": -1, "group": -1, "serializedBitCount": 0},
   {"type": [3, 6, 6], "hash": 23, "name": "name", "flags": 1, "offset": 8, "arrayLength": -1, "group": -1, "serializedBitCount": 0},
   {"type": [4, 100, 6], "hash": 24, "name": "items", "flags": 1, "offset": 24, "arrayLength": -1, "group": -1, "serializedBitCount": 0},
   {"type": [5, 6, 6], "hash": 25, "name": "ref", "flags": 1, "offset": 40, "arrayLength": -1, "group": 9, "serializedBitCount": 0}]}
})";
	std::string dt(defs_text);
	game::TypeDefs defs = game::TypeDefs::load(Bytes(dt.begin(), dt.end()));
	CHECK(defs.size() == 9);
	CHECK(defs.by_format_hash(4660) && defs.by_format_hash(4660)->name == "RootDefinition");
	CHECK(defs.field_name(24) && *defs.field_name(24) == "items");

	Bytes meta;
	put_u32le(meta, 0xDEADBEEF);
	for (int i = 0; i < 3; ++i) put_u32le(meta, 0);  // format hash 0: the caller gives the group's
	Bytes d;
	put_u32le(d, 5);                                   // id
	put_u32le(d, 0xAABBCCDD);                          // when (DT_TIME: read as raw bytes)
	put_u32le(d, 0), put_u32le(d, 0), put_u32le(d, 48), put_u32le(d, 6);   // name -> "hello"
	put_u32le(d, 0), put_u32le(d, 0), put_u32le(d, 56), put_u32le(d, 16);  // items -> 2 x Inner
	put_u32le(d, 7);                                   // ref
	put_u32le(d, 0);                                   // padding to 48
	for (char ch : std::string("hello")) d.push_back(uint8_t(ch));
	d.push_back(0), d.push_back(0), d.push_back(0);    // to 56
	put_u32le(d, 1), put_f32(d, 1.5f), put_u32le(d, 2), put_f32(d, 2.5f);
	meta.insert(meta.end(), d.begin(), d.end());

	game::RecordReader rr(defs);
	rr.sno_name = [](int32_t id) { return id == 7 ? std::string("Target") : std::string(); };
	game::RecordStats st;
	json::Value v = rr.read_meta(meta, 4660, &st);
	std::string out;
	json::write(out, v, -1);
	CHECK(out == "{\"__type\":\"RootDefinition\",\"id\":5,\"when\":\"ddccbbaa\",\"name\":\"hello\",\"items\":[{\"a\":1,\"b\":1.5},{\"a\":2,\"b\":2.5}],"
				 "\"ref\":{\"sno\":7,\"name\":\"Target\"}}");
	CHECK(st.other_kinds["DT_TIME"] == 1);

	// Changes of single fields (docs/13): the record's bytes are changed, what is not named stays.
	{
		auto set = [](const char *path, const char *value) { return game::FieldPatch{path, json::parse(value, std::strlen(value)), "test"}; };
		std::vector<std::string> wrong;
		Bytes p = game::patch_record(d, 4660, defs, {set("id", "-6"), set("name", "\"a longer name\""), set("items[1].a", "9"),
			set("items[a=1].b", "0.25"), set("ref", "8")}, wrong);
		std::string now;
		json::write(now, rr.read_record(p, 4660), -1);
		CHECK(wrong.empty());
		CHECK(now == "{\"__type\":\"RootDefinition\",\"id\":-6,\"when\":\"ddccbbaa\",\"name\":\"a longer name\",\"items\":[{\"a\":1,\"b\":0.25},{\"a\":9,\"b\":2.5}],"
					 "\"ref\":8}");
		// the wrong ones are left out and told, the right one between them is made
		p = game::patch_record(d, 4660, defs, {set("nothing", "1"), set("id", "\"x\""), set("id", "1.5"), set("items[2].a", "1"), set("items[a=5].a", "1"),
			set("items", "[]"), set("items[0]", "1"), set("when", "1"), set("id", "77"), set("items[0", "1"), set("name.x", "1")}, wrong);
		CHECK(wrong.size() == 10);
		CHECK(rr.read_record(p, 4660).find("id")->as_int() == 77 && p.size() == d.size());
		// elements of a list: added as a copy of another with changes, taken out, named as they then stand
		using What = game::FieldPatch::What;
		auto add = [&](const char *like, const char *with) { auto x = set(like, with); x.what = What::Add; return x; };
		auto take = [&](const char *path) { auto x = set(path, "null"); x.what = What::Remove; return x; };
		wrong.clear();
		p = game::patch_record(d, 4660, defs, {add("items[a=1]", "{\"a\": 3}"), set("items[a=3].b", "8"), take("items[1]"), add("items[a=3]", "{}")}, wrong);
		now.clear();
		json::write(now, rr.read_record(p, 4660).find("items")[0], -1);
		CHECK(wrong.empty() && now == "[{\"a\":1,\"b\":1.5},{\"a\":3,\"b\":8},{\"a\":3,\"b\":8}]");
		p = game::patch_record(d, 4660, defs, {add("items[a=1]", "{\"c\": 3}"), add("items", "{}"), add("items[7]", "{}"), take("id"), take("items[0].a"), set("items[1].a", "4")}, wrong);
		now.clear();
		json::write(now, rr.read_record(p, 4660).find("items")[0], -1);
		CHECK(wrong.size() == 5 && now == "[{\"a\":1,\"b\":1.5},{\"a\":4,\"b\":2.5}]");
		p = game::patch_record(d, 4660, defs, {take("items[0]"), take("items[0]")}, wrong);
		CHECK(wrong.size() == 5 && rr.read_record(p, 4660).find("items")->items.empty());
	}

	// A combined meta file (03 S6): two records, the second 8 bytes after its aligned start.
	Bytes cm;
	put_u32le(cm, game::COMBINED_META_SIGNATURE);
	put_u32le(cm, 2);
	put_u32le(cm, 41), put_u32le(cm, 12);
	put_u32le(cm, 42), put_u32le(cm, 8);
	put_u32le(cm, 41), put_u32le(cm, 1), put_u32le(cm, 2);  // record 41 at 24
	put_u32le(cm, 0), put_u32le(cm, 0), put_u32le(cm, 0);   // to 40, then 8 prefix bytes
	put_u32le(cm, 42), put_u32le(cm, 3);                     // record 42 at 48
	auto m = game::CombinedMeta::parse(cm);
	CHECK(m.entries.size() == 2 && m.entries[0].offset == 24 && m.entries[1].offset == 48 && m.prefixed == 1);
	cm[48] = 9;  // id no longer matches
	CHECK(throws<FormatError>([&] { game::CombinedMeta::parse(cm); }));

	Bytes bad = meta;
	bad[16 + 24 + 12] = 0xFF;  // items size far past the end
	CHECK(throws<FormatError>([&] { rr.read_meta(bad, 4660); }));
	CHECK(throws<FormatError>([&] { rr.read_meta(meta, 999); }));  // no type for this format hash
}

static void test_bcn() {
	uint8_t px[64];
	// BC1: c0 red, c1 blue, all indices 0 -> red; index 1 -> blue.
	uint8_t bc1[8] = {0x00, 0xF8, 0x1F, 0x00, 0x00, 0x00, 0x00, 0x40};
	bcn::decode_block(bcn::Kind::BC1, bc1, px);
	CHECK(px[0] == 255 && px[1] == 0 && px[2] == 0 && px[3] == 255);
	CHECK(px[15 * 4] == 0 && px[15 * 4 + 2] == 255);  // pixel 15 has index 1

	// BC7 mode 6: R0 = 127, G0 = B0 = 0, A0 = 127, end point p-bit 1, all indices 0.
	uint8_t bc7[16] = {};
	unsigned pos = 0;
	auto put = [&](unsigned v, unsigned n) {
		for (unsigned i = 0; i < n; ++i, ++pos)
			if (v >> i & 1) bc7[pos >> 3] |= uint8_t(1u << (pos & 7));
	};
	put(1u << 6, 7);                                   // mode 6
	put(127, 7), put(0, 7), put(0, 7), put(0, 7), put(0, 7), put(0, 7), put(127, 7), put(0, 7);
	put(1, 1), put(0, 1);                              // p-bits
	CHECK(pos == 65);  // 7 mode bits, 8 x 7 end point bits, 2 p-bits
	bcn::decode_block(bcn::Kind::BC7, bc7, px);
	CHECK(px[0] == 255 && px[1] == 1 && px[2] == 1 && px[3] == 255);
	CHECK(px[60] == 255 && px[63] == 255);
	uint8_t zero[16] = {};
	bcn::decode_block(bcn::Kind::BC7, zero, px);  // reserved mode: transparent black
	CHECK(px[0] == 0 && px[3] == 0);

	// Halves.
	CHECK(bcn::half_to_float(0x3C00) == 1.0f && bcn::half_to_float(0xC000) == -2.0f);
	CHECK(bcn::half_to_float(0x0001) == 1.0f / 16777216.0f && bcn::half_to_float(0x7BFF) == 65504.0f);

	// BC6H mode 0x03 (one region, 10-bit end points, not transformed): R of end point A = 495,
	// which unquantizes to the half 0x3C00 = 1.0; all indices 0.
	{
		uint8_t blk[16] = {};
		unsigned at = 0;
		auto set = [&](unsigned bitpos) { blk[bitpos >> 3] |= uint8_t(1u << (bitpos & 7)); };
		set(0), set(1);  // mode bits 0b00011
		for (unsigned k = 0; k < 10; ++k)
			if (495 >> k & 1)
				for (at = 0; at < 65; ++at)
					if (bc6h::LAYOUT[10][at].field == bc6h::RW && bc6h::LAYOUT[10][at].bit == k) set(at);
		float f[64];
		bcn::decode_bc6h_block(blk, false, f);
		CHECK(f[0] == 1.0f && f[1] == 0.0f && f[2] == 0.0f && f[3] == 1.0f);
		CHECK(f[60] == 1.0f);
		uint8_t bad[16] = {0x13};  // reserved mode 0x13: black
		bcn::decode_bc6h_block(bad, false, f);
		CHECK(f[0] == 0.0f && f[3] == 1.0f);
	}

	// PNG: signature, IHDR size, IEND at the end.
	uint8_t img[2 * 2 * 4] = {255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255};
	Bytes p = png::encode_rgba(img, 2, 2);
	CHECK(p.size() > 50 && p[1] == 'P' && p[15] == 'R' && rd_u32be(p.data() + 16) == 2);
	CHECK(std::string(p.end() - 8, p.end() - 4) == "IEND");

	// Formats and stored mip counts.
	CHECK(game::tex_format(48) && game::tex_format(48)->kind == game::TexFormat::Kind::BC2 && game::tex_format(48)->srgb);
	CHECK(!game::tex_format(99));
	CHECK(game::stored_mip_count(*game::tex_format(44), 16, 16, 0, 10) == 3);  // 16, 8, 4
}

static void test_texts() {
	// T1: hLabel values seen in the game.
	CHECK(game::label_hash("AreaTracker") == 3242365733u);
	CHECK(game::label_hash("phtitle") == 2827075546u);
	CHECK(game::label_hash("Name") == 4062401u);

	std::string src = R"({"__type":"StringListDefinition","arStrings":[{"szLabel":"Name","szText":"Topór","hLabel":4062401},)"
					  R"({"szLabel":"name","szText":"second","hLabel":4062401}],"ptMapStringTable":0})";
	auto v = json::parse(src.c_str(), src.size());
	auto t = game::string_table_from_record(7, "Item_Axe", v);
	CHECK(t.entries.size() == 2);
	CHECK(t.find("NAME") && *t.find("NAME") == "Topór");  // case does not matter, first entry wins
	CHECK(!t.find("Description"));
	bool threw = false;
	try {
		game::string_table_from_record(7, "x", json::parse(std::string(R"({"__type":"ActorDefinition"})").c_str(), 27));
	} catch (const FormatError &) {
		threw = true;
	}
	CHECK(threw);

	game::LinkGraph g;
	game::RecordLinks l;
	l.snos = {{1, 10}, {1, 10}, {-1, 11}};
	g.add(5, l);
	g.add(6, l);
	CHECK(g.edge_count() == 4 && g.out(5).size() == 2 && g.in(10).size() == 2 && g.in(99).empty());
}

static void test_appearance() {
	float f[4];
	uint8_t sn[4] = {127, 0x81, 0, 0x80};  // R8G8B8A8_SNORM: 1, -1, 0, -1 (clamped)
	CHECK(game::decode_vertex_element(sn, 8, f) && f[0] == 1 && f[1] == -1 && f[2] == 0 && f[3] == -1);
	uint8_t h[4] = {0x00, 0x3C, 0x00, 0xC0};  // R16G16_FLOAT: 1, -2
	CHECK(game::decode_vertex_element(h, 7, f) && f[0] == 1 && f[1] == -2 && f[2] == 0 && f[3] == 1);
	CHECK(!game::decode_vertex_element(h, 99, f) && game::vertex_format_size(99) == 0 && game::vertex_format_size(1) == 12);

	// A synthetic appearance: one chunk, one triangle in a 2-vertex-offset segment, one bone.
	Bytes payload(64 + 3 * 12 + 16, 0);
	auto putf = [&](size_t at, float v) { std::memcpy(&payload[at], &v, 4); };
	for (int v = 0; v < 3; ++v) putf(64 + v * 12, float(v)), putf(64 + v * 12 + 4, v == 2 ? 1.f : 0.f), putf(64 + v * 12 + 8, 0.5f);
	uint16_t idx[3] = {0, 1, 2};
	std::memcpy(&payload[64 + 36], idx, 6);
	std::string src = R"({"__type":"AppearanceDefinition","tStructure":{"aabbBounds":{"wp":[1,0,0],"wvExt":[1,1,1]},"ptChunks":[{)"
					  R"("ptChunkVertexBuffers":[{"eVBFormat":4,"dwVertStride":12,"fOptional":0,"ptVertexElems":[{"eSemantic":0,"eFormat":1,"nOffset":0}],)"
					  R"("ptChunkVertices":{"external_offset":64,"external_size":36}}],)"
					  R"("ptChunkIndexBuffers":[{"fOptional":0,"pdwChunkIndices":{"external_offset":100,"external_size":6}}],)"
					  R"("ptLODs":[{"flLODDistance":10,"ptSubObjects":[{"dwFlags":0,"dwSubObjectHash":1,"nMaterialIndex":0,"nVertBufferIndex":0,)"
					  R"("nIndexBufferIndex":0,"nSubObjectBoneParentIndex":-1,"ptSegments":[{"pBoneIDs":[],"nVertCount":3,"nVertOffset":0,)"
					  R"("nIndexCount":3,"nIndexOffset":0}]}]}]}],"ptBoneData":[{"ptBoneStructure":[{"dwHash":7,"nParentIndex":65535,)"
					  R"("transformParentRel":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[1,2,3],"vScale":[1,1,1]}}]}]},)"
					  R"("ptAppearanceLooks":[{"szLookName":5}],"ptAppearanceMaterials":[{"dwMaterialHash":9,"ptSOAs":[{"dwFlags":1,"snoMaterial":{"sno":77,"name":"m"}}]}]})";
	auto a = game::Appearance::from_record(3, "t", json::parse(src.c_str(), src.size()));
	CHECK(a.chunks.size() == 1 && a.bones.size() == 1 && a.bones[0].parent == -1 && a.bones[0].parent_relative.p[2] == 3);
	CHECK(a.materials.size() == 1 && a.materials[0].looks[0].material == 77 && a.lod_count() == 1);
	game::MeshStats ms;
	auto meshes = game::build_meshes(a, payload, 0, 0, &ms);
	CHECK(meshes.size() == 1 && meshes[0].positions.size() == 9 && meshes[0].indices.size() == 3 && meshes[0].material == 77);
	CHECK(meshes[0].positions[3] == 1 && meshes[0].positions[7] == 1 && ms.bad_indices == 0 && ms.bad_ranges == 0);
	Bytes glb = game::export_glb(a, meshes, {});
	{
		// A7a: no meshes, one bone: still a skin, and a buffer of at least 4 bytes.
		Bytes bare = game::export_glb(a, {}, {});
		std::string js(reinterpret_cast<const char *>(bare.data()) + 20, rd_u32le(bare.data() + 12));
		CHECK(js.find("\"skins\"") != std::string::npos && js.find("\"byteLength\":0") == std::string::npos);
	}
	CHECK(glb.size() > 20 && rd_u32le(glb.data()) == 0x46546C67 && rd_u32le(glb.data() + 8) == glb.size());

	// A9a: draw modes from shader names; A6a: a mesh without material is not exported.
	game::DrawMaterial dm;
	game::shader_draw_mode("hero_opaque_alphatest", dm);
	CHECK(dm.alpha == game::AlphaMode::Mask && dm.double_sided && !dm.unlit);
	game::DrawMaterial db;
	game::shader_draw_mode("vfx_actor_blend_uber_unlit_twoSided", db);
	CHECK(db.alpha == game::AlphaMode::Blend && db.double_sided && db.unlit);
	game::DrawMaterial shell;
	shell.shader = "vfx_actor_weaponShell";
	CHECK(game::is_effect_overlay(shell));
	shell.color.width = shell.color.height = 1, shell.color.rgba = {1, 2, 3, 4};
	CHECK(game::is_effect_overlay(shell));  // A9e: slot 11 standing in for the colour does not count
	for (const char *over : {"vfx_actor_blend_uber_unlit_skinEnabled", "vfx_actor_blend_uber_lit_pbr_skinEnabled"}) {
		shell.shader = over;
		CHECK(game::is_effect_overlay(shell));  // blended over the picture
	}
	shell.shader = "vfx_actor_gBuffer_uber_lit_pbr";
	CHECK(!game::is_effect_overlay(shell));  // drawn opaque: a part of the thing
	shell.shaped = true;
	CHECK(game::is_effect_overlay(shell));  // its shape mask did not read
	shell.painted = true, shell.shader = "vfx_actor_blend_uber_unlit";
	CHECK(!game::is_effect_overlay(shell));  // drawn with its mask and gradient
	// A9e: an effect by its record's values, whatever its shader is called (a boss's skirt)
	shell.shader = "worldboss_x_skirt", shell.painted = false;
	CHECK(!game::is_effect_overlay(shell));
	shell.effect = true;
	CHECK(game::is_effect_overlay(shell));
	shell.painted = true;
	CHECK(!game::is_effect_overlay(shell));
	shell.effect = false, shell.shader = "vfx_actor_blend_uber_unlit";
	shell.painted = shell.shaped = false;
	{
		game::RgbaImage mask, ramp, noise;
		mask.width = 4, mask.height = 4;
		for (int i = 0; i < 16; ++i) {
			uint8_t v = i % 4 < 2 ? 0 : 255;
			mask.rgba.insert(mask.rgba.end(), {v, v, v, 255});
		}
		ramp.width = 2, ramp.height = 1, ramp.rgba = {0, 0, 0, 255, 255, 120, 0, 255};
		noise.width = noise.height = 1, noise.rgba = {0, 0, 0, 255};
		game::EffectPaint e;
		CHECK(game::effect_picture(e).rgba.empty());
		e.mask = &mask, e.color = &ramp, e.along = true;
		auto p = game::effect_picture(e);
		CHECK(p.width == 4 && p.height == 4);
		CHECK(p.rgba[1 * 4 + 3] == 0 && p.rgba[2 * 4 + 3] == 255);  // the mask cuts the shape
		CHECK(p.rgba[2 * 4] == 255 && p.rgba[2 * 4 + 1] == 120 && p.rgba[1 * 4] == 0);  // the gradient's two ends
		e.intensity = 4;
		p = game::effect_picture(e);
		CHECK(p.rgba[2 * 4] == 255 && p.rgba[2 * 4 + 1] == 120);  // too strong a colour keeps its hue
		mask.rgba[2 * 4] = 64, e.intensity = 1;
		int before = game::effect_picture(e).rgba[2 * 4];
		e.gain = 2;  // the noise multipliers: further along the gradient, and more opaque
		p = game::effect_picture(e);
		CHECK(p.rgba[2 * 4] > before && std::abs(int(p.rgba[2 * 4 + 3]) - 128) <= 1);
		e.gain = 1, mask.rgba[2 * 4] = 255;
		{
			game::RgbaImage zones;  // A9o: none, red, green, alpha over blue
			zones.width = 4, zones.height = 1, zones.rgba = {0, 0, 0, 0, 255, 0, 0, 0, 0, 255, 0, 0, 0, 0, 255, 255};
			auto c = game::zone_colors(zones, {{{0, 0, 0}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}, {1, 1, 1}}});
			CHECK(c.rgba[0] == 0 && c.rgba[4] == 255 && c.rgba[5] == 0 && c.rgba[9] == 255 && c.rgba[12] == 255 && c.rgba[13] == 255 && c.rgba[3] == 255);
			CHECK(game::zone_values(zones, {0.f, 0.2f, 0.4f, 0.6f, 0.8f}).rgba[12] == 204);
		}
		{
			auto read = [](const std::string &t) { return json::parse(t.data(), t.size()); };
			auto r = read(R"({"ptPasses":[{"tUsedScalarMaterialValues":[{"snoMaterialValue":{"sno":1,"name":"Alpha Noise Multiplier"},"flDefaultValue":2}],
				"tUsedVectorMaterialValues":[{"snoMaterialValue":{"sno":2,"name":"Color Global Tint"},"vDefaultValue":[1,1,1,1]}]},
				{"tUsedScalarMaterialValues":[{"snoMaterialValue":{"sno":1,"name":"Alpha Noise Multiplier"},"flDefaultValue":5}]}]})");
			auto k = game::shader_defaults(r);
			CHECK(k.size() == 2 && k["Alpha Noise Multiplier"] == std::vector<float>{2} && k["Color Global Tint"].size() == 4);
			CHECK(game::shader_of_map(read(R"({"hOptionalShaderMapFields":{"snoHighDefault":-1,"snoMedDefault":{"sno":7,"name":"x"}}})")) == 7);
		}
		e.noise[0].image = &noise;
		CHECK(game::effect_picture(e).rgba[2 * 4 + 3] == 0);  // a black noise hides
		e.noise[0].to_white = 0.5f;
		CHECK(std::abs(int(game::effect_picture(e).rgba[2 * 4 + 3]) - 128) <= 1);
	}
	auto color = shell.color;
	shell.color.rgba.clear();
	CHECK(game::is_effect_overlay(shell));  // the same with nothing to colour it by
	shell.color = color, shell.shader = "vfx_actor_weaponShell";
	shell.own_color = true;
	CHECK(!game::is_effect_overlay(shell));
	{
		// A9w: a window's light by the time of day; a curve that ends at noon goes back in the afternoon.
		game::MaterialParams mp;
		mp.value_names[5] = "emissive multiplier", mp.scalars[5] = 6.4f;
		mp.by_day[5] = {{0.f, {0.4f, 0, 0, 1}}, {0.2f, {0.4f, 0, 0, 1}}, {0.3f, {0, 0, 0, 1}}, {0.7f, {0, 0, 0, 1}}, {0.8f, {0.4f, 0, 0, 1}}, {1.f, {0.4f, 0, 0, 1}}};
		CHECK(std::abs(game::emissive_factor(mp.at(0))[0] - 0.4f) < 1e-5f && std::abs(game::emissive_factor(mp.at(0.25f))[0] - 0.2f) < 1e-5f);
		CHECK(game::emissive_factor(mp.at(0.5f))[0] == 0 && std::abs(game::emissive_factor(mp.at(0.95f))[0] - 0.4f) < 1e-5f);
		mp.by_day[5] = {{0.f, {0, 0, 0, 1}}, {0.5f, {1, 0, 0, 1}}};
		CHECK(std::abs(game::emissive_factor(mp.at(0.75f))[0] - 0.5f) < 1e-5f && mp.at(1).scalars[5] == 0);
	}
	{
		// A9i, A9j: a crystal's grey mask and an empty shell.
		game::MaterialParams mp;
		mp.shader_name = "hero_opaque_alphatest_cloth";
		CHECK(!game::is_crystal_material(mp));
		CHECK(game::emissive_factor(mp)[0] == 1);
		{
			// RogM_stor214_TRS_mat's values.
			game::MaterialParams rm;
			rm.value_names = {{1, "emissive multiplier"}, {2, "emissive color lerp"}, {3, "emissive color"}};
			rm.scalars = {{1, 0.13f}, {2, 0.05f}};
			rm.vectors[3] = {0.f, 0.315762758f, 0.459079921f, 1.f};
			auto ef = game::emissive_factor(rm);
			CHECK(ef[0] == 0 && std::abs(ef[2] - 0.05968f) < 1e-4f);
			rm.scalars[1] = 3.5f;
			CHECK(game::emissive_factor(rm)[2] == 1);
			// Hell_Prop_FleshContainers_01_GlowPulse_VertAnim: the scenery's own name for it.
			game::MaterialParams flesh;
			flesh.value_names = {{1, "Env Emissive Multiplier"}, {2, "Env Flicker Speed"}};
			flesh.scalars = {{1, 0.01f}, {2, 1.f}};
			CHECK(std::abs(game::emissive_factor(flesh)[0] - 0.01f) < 1e-6f);
			// A9l. MageHalls_Base_LampGlass_A_01: no slot 1, "color" is the glass's; over 1 the hue stays.
			game::MaterialParams lamp;
			lamp.value_names = {{1, "emissive multiplier"}, {2, "color"}};
			lamp.scalars = {{1, 7.f}};
			lamp.vectors[2] = {0.0738277659f, 0.223310426f, 0.431340218f, 1.f};
			auto lf = game::emissive_factor(lamp);
			CHECK(lf[2] == 1 && std::abs(lf[0] - 0.17116f) < 1e-3f && std::abs(lf[1] - 0.51771f) < 1e-3f);
			game::MaterialTexture own;
			own.slot = game::SLOT_COLOR, own.texture = 5;
			lamp.textures.push_back(own);
			CHECK(game::emissive_factor(lamp)[0] == 1);
			// Raider_acolyte_mat's values: the colour from slot 11, a tenth of the light.
			game::MaterialParams dr;
			dr.value_names = {{1, "Emissive Color Source"}, {2, "Emissive Texture Multiplier"}, {3, "emissive color"}, {4, "emissive color lerp"}};
			dr.scalars = {{1, 1.f}, {2, 0.1f}, {4, 1.f}};
			dr.vectors[3] = {0.f, 1.f, 1.f, 1.f};
			CHECK(!game::has_emissive_source(dr) && game::emissive_factor(dr)[0] == 0);
			CHECK(std::abs(game::emissive_factor(dr)[1] - 0.1f) < 1e-6f);
			dr.scalars[2] = 0;  // spider_hostM_A_mat: its slot 86 gives no light
			CHECK(game::emissive_factor(dr)[1] == 0);
			dr.scalars[2] = 0.1f;
			own.slot = game::SLOT_LAYER1_COLOR;
			dr.textures.push_back(own);
			CHECK(game::has_emissive_source(dr) && std::abs(game::emissive_factor(dr)[0] - 0.1f) < 1e-6f);
			game::RgbaImage mk, cl;
			mk.width = 2, mk.height = 1, mk.rgba = {255, 255, 255, 255, 0, 0, 0, 255}, mk.block_kind = 4;
			cl.width = cl.height = 1, cl.rgba = {200, 100, 0, 255};
			game::color_emissive(mk, cl, 2, 2);
			CHECK(mk.rgba[0] == 200 && mk.rgba[1] == 100 && mk.rgba[2] == 0 && mk.rgba[4] == 0 && mk.block_kind == 0);
			// A9m. The gradient's column by the mask, its row by "Color Gradient V".
			game::RgbaImage gm, gg;
			gm.width = 2, gm.height = 1, gm.rgba = {255, 255, 255, 255, 0, 0, 0, 255}, gm.block_kind = 4;
			gg.width = 2, gg.height = 2, gg.rgba = {9, 9, 9, 255, 9, 9, 9, 255, 255, 255, 255, 255, 240, 120, 0, 255};
			game::gradient_emissive(gm, gg, 1);
			CHECK(gm.rgba[0] == 240 && gm.rgba[1] == 120 && gm.rgba[2] == 0 && gm.rgba[4] == 0 && gm.block_kind == 0);
			CHECK(!game::rows_alike(gg));
			gg.rgba = {240, 120, 0, 255, 9, 9, 9, 255, 236, 122, 0, 255, 9, 9, 9, 255};
			CHECK(game::rows_alike(gg) && !game::rows_alike(game::RgbaImage()));
			CHECK(game::is_gradient_light("scene_def_global_emissive_pulsing") && game::is_gradient_light("normalColorRoughAOEmis_decal_pbr"));
			CHECK(!game::is_gradient_light("prop_def_gbuff_emissive_dissolve") && !game::is_gradient_light("hero_gsoft_colorNoise_emissive"));
			CHECK(game::named_scalar(dr, "Emissive Texture Multiplier", 1) == 0.1f && game::named_scalar(dr, "none", 3) == 3);
			CHECK(game::named_vector(lamp, "color") && !game::named_vector(lamp, "emissive color"));
		}
		mp.value_names[1] = "Crystal Mask Bias";
		CHECK(game::is_crystal_material(mp));
		mp.shader_name = "hero_opaque_alphatest_emissiveFlow";
		CHECK(!game::is_crystal_material(mp));
		mp.value_names.clear(), mp.shader_name = "mount_opaque_crystal";
		CHECK(game::is_crystal_material(mp));
		game::RgbaImage im;
		im.width = 2, im.height = 1, im.rgba = {255, 255, 255, 255, 90, 92, 88, 255};
		CHECK(game::is_grey(im));
		im.rgba[4] = 140;
		CHECK(!game::is_grey(im));
		game::DrawMaterial hollow;
		hollow.shader = "hero_opaque_hollow";
		CHECK(!game::is_empty_shell(hollow));
		hollow.bare = true;
		CHECK(game::is_empty_shell(hollow));
		hollow.shader = "hero_opaque";
		CHECK(!game::is_empty_shell(hollow));
		CHECK(!game::is_invisible(hollow));
		hollow.shader = "prop_highlight_only";
		CHECK(game::is_invisible(hollow));
		hollow.shader = "scene_def_global_vtex_defaultGBuff";
		CHECK(game::is_invisible(hollow));
		hollow.bare = false;   // one with pictures of its own is drawn
		CHECK(!game::is_invisible(hollow));
	}
	game::DrawMaterial dop;
	game::shader_draw_mode("prop_def_gbuff_basic", dop);
	CHECK(dop.alpha == game::AlphaMode::Opaque && !dop.double_sided);
	auto hidden = meshes;
	hidden[0].visible = false;
	Bytes empty_glb = game::export_glb(a, hidden, {});
	CHECK(empty_glb.size() < glb.size() && std::string(empty_glb.begin(), empty_glb.end()).find("chunk0_sub0") == std::string::npos);

	{
		// A picture with the file's own blocks is written as blocks while its pixels are as read,
		// and as a PNG once something was baked into them.
		game::DrawMaterial bm;
		bm.color.width = bm.color.height = 4;
		bm.color.rgba.assign(64, 200);
		bm.color.blocks.assign(8, 0x55);
		bm.color.block_kind = 1;
		bm.color.rgba_sum = game::pixel_sum(bm.color.rgba);
		CHECK(game::blocks_stand(bm.color));
		Bytes with = game::export_glb(a, meshes, {{77, bm}});
		std::string wj(with.begin(), with.end());
		CHECK(wj.find(game::BLOCKS_MIME) != std::string::npos && wj.find("image/png") == std::string::npos && wj.find("SWBC") != std::string::npos);
		bm.color.rgba[5] = 1;
		CHECK(!game::blocks_stand(bm.color));
		Bytes baked = game::export_glb(a, meshes, {{77, bm}});
		std::string bj(baked.begin(), baked.end());
		CHECK(bj.find(game::BLOCKS_MIME) == std::string::npos && bj.find("image/png") != std::string::npos);
	}

	{
		// A map of one channel stays blocks of its own, with its smaller levels; the same blocks as a colour do not.
		game::DrawMaterial mm;
		mm.apart = true, mm.metal_even = 0.25f;
		mm.rough.width = mm.rough.height = 8;
		mm.rough.rgba.assign(8 * 8 * 4, 90);
		mm.rough.blocks.assign(4 * 8, 0x11);
		mm.rough.block_kind = 4, mm.rough.rgba_sum = game::pixel_sum(mm.rough.rgba);
		// 8 x 8 of blocks of 8 bytes: the file has 4 x 4; 2 x 2 and 1 x 1 are its block again
		mm.rough.smaller = game::smaller_levels(8, 8, 8, mm.rough.blocks, [](uint32_t w, uint32_t) { return std::vector<uint8_t>(w == 4 ? 8 : 0, 0x22); });
		CHECK(mm.rough.smaller == std::vector<uint8_t>(24, 0x22));
		// a level missing before 4 x 4: none at all
		CHECK(game::smaller_levels(16, 16, 8, std::vector<uint8_t>(128), [](uint32_t, uint32_t) { return std::vector<uint8_t>(); }).empty());
		// 4 x 16: the file ends there; 2 x 8 is two blocks of its four
		std::vector<uint8_t> tall(32);
		for (int i = 0; i < 32; ++i) tall[i] = uint8_t(i / 8);
		auto after = game::smaller_levels(4, 16, 8, tall, [](uint32_t, uint32_t) { return std::vector<uint8_t>(); });
		CHECK(after.size() == 8 * 5 && after[0] == 0 && after[8] == 2);
		Bytes mg = game::export_glb(a, meshes, {{77, mm}});
		std::string mj(mg.begin(), mg.end());
		CHECK(mj.find("sw_maps") != std::string::npos && mj.find("image/png") == std::string::npos && mj.find("occlusionTexture") == std::string::npos);
		game::DrawMaterial grey;
		grey.color = mm.rough;
		Bytes gg = game::export_glb(a, meshes, {{77, grey}});
		CHECK(std::string(gg.begin(), gg.end()).find("image/png") != std::string::npos);
	}

	// Matrices: a transform times its inverse is the identity.
	game::Transform t;
	t.q = {0, 0, 0.70710678f, 0.70710678f}, t.p = {1, 2, 3}, t.s = {2, 2, 2};
	auto m = game::transform_matrix(t);
	auto id = game::mat_mul(m, game::mat_inverse(m));
	float err = 0;
	for (int i = 0; i < 16; ++i) err = std::max(err, std::fabs(id[i] - ((i % 5) == 0 ? 1.f : 0.f)));
	CHECK(err < 1e-5f);
	CHECK(std::fabs(m[4] + 2) < 1e-5f);  // 90 degrees about Z: the Y axis turns to -X, scaled by 2
}

static void test_attachments() {
	// A10, A11: a hardpoint and a cloth piece of 3 vertices (1 kinematic) on a 2-bone skeleton.
	std::string src = R"({"__type":"AppearanceDefinition","tStructure":{"ptChunks":[{"ptChunkVertexBuffers":[],"ptChunkIndexBuffers":[],)"
					  R"("ptLODs":[{"ptSubObjects":[{"dwFlags":0,"nMaterialIndex":0,"ptSegments":[],"ptClothData":[{)"
					  R"("clothDataMirror":{"name":[108,111,105,110,0],"vertexCount":3,"kinematicCount":1},)"
					  R"("ptBindVertices":[[0,0,2,0],[0,0,1.5,0],[0,0,1,0],[9,9,9,0]],"ptInvMasses":[0,1,1,0],)"
					  R"("ptWeights":[[1,0,0,0],[1,0,0,0],[1,0,0,0]],"ptDriverInfluences":[0,0,0,0,0,0,0,0,0,0,0,0],)"
					  R"("ptDriverMap":[0,65535],"ptFollowerIndices":[65535,1,65535],"ptParentIndices":[65535,0,1],"ptKinematicRoots":[65535,0,0],"ptAttachmentLengths":[0,0.5,1],"ptTangentIndices":[1,0,1],)"
					  R"("ptConstraintIndices":[0,1,1,2,3,3],"ptConstraintLengths":[0.5,0.5,0],"ptTriangles":[],)"
					  R"("ptCapsuleDefs":[{"localTransform":{"q":[0,0.5,0,0],"p":[0,0,0,1]},"scale":[1,1,1,0],"radius1":0.2,"radius2":0.1,"height":0.4,"boneIndex":0}]}]}]}]}],)"
					  R"("ptBoneData":[{"ptBoneStructure":[{"dwHash":7,"nParentIndex":65535},{"dwHash":8,"nParentIndex":0}],)"
					  R"("ptHardpoints":[{"tInfo":{"dwHash":1373392553,"dwHashFlag":0},"nBoneIndex":1,"transform":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[0,0,1.5]},"bIgnoreParentOrientation":1},)"
					  R"({"tInfo":{"dwHash":5},"nBoneIndex":40}]}]},)"
					  R"("ptAppearanceLooks":[],"ptAppearanceMaterials":[{"dwMaterialHash":9,"ptSOAs":[{"dwFlags":1,"snoMaterial":null,"snoCloth":{"sno":128164,"name":"c"}}]}]})";
	auto a = game::Appearance::from_record(3, "t", json::parse(src.c_str(), src.size()));
	CHECK(a.hardpoints.size() == 2 && a.hardpoints[0].bone == 1 && a.hardpoints[0].ignore_parent_orientation && a.hardpoints[0].transform.p[2] == 1.5f);
	CHECK(a.hardpoints[1].bone == -1 && std::string(game::hardpoint_name(a.hardpoints[0].hash)) == "hp_head" && *game::hardpoint_name(5) == 0);
	CHECK(game::gbid_hash("hp_head") == 1373392553u);
	CHECK(a.cloth.size() == 1 && a.chunks[0].lods[0].sub_objects[0].cloth == 0 && a.materials[0].looks[0].cloth == 128164);
	auto &c = a.cloth[0];
	CHECK(c.name == "loin" && c.vertex_count == 3 && c.kinematic_count == 1 && c.bind.size() == 9 && c.bind[5] == 1.5f);
	CHECK(c.inv_mass[0] == 0 && c.inv_mass[1] == 1 && c.drivers[0] == 0 && c.drivers[1] == 0 && c.weights[0] == 1);
	CHECK(c.follower[1] == 1 && c.parent[0] == -1 && c.parent[2] == 1 && c.root[2] == 0 && c.tether[2] == 1 && c.follower[0] == -1 && c.tangent[1] == 0 && c.constraints.size() == 4 && c.lengths[1] == 0.5f);
	CHECK(c.capsules.size() == 1 && c.capsules[0].bone == 0 && c.capsules[0].local.p[1] == 0.5f && c.capsules[0].local.q[3] == 1 && c.capsules[0].radius1 == 0.2f);
	std::string bad = src;
	bad.replace(bad.find("[0,1,1,2,3,3]"), 13, "[0,1,1,7,3,3]");
	CHECK(throws<FormatError>([&] { game::Appearance::from_record(3, "t", json::parse(bad.c_str(), bad.size())); }));

	// A12: an actor's appearance and add-ons.
	std::string act = R"({"__type":"ActorDefinition","snoAppearance":{"sno":111885,"name":"g"},"arActorAppearanceAddOnEntries":[)"
					  R"({"gbidAddOnType":"0x97f06a3e","snoAppearance":{"sno":1469518,"name":"m"}},{"gbidAddOnType":"0x1","snoAppearance":null}]})";
	auto ac = game::actor_from_record(1, "a", json::parse(act.c_str(), act.size()));
	{
		// 10 M5: anim sets in order, and a set's power -> animation entries
		std::string a5 = R"({"snoAppearance": {"sno": 7}, "arAnimSets": [{"sno": 11}, null, {"sno": 12}]})";
		auto a = game::actor_from_record(3, "x", json::parse(a5.c_str(), a5.size()));
		CHECK(a.anim_sets == (std::vector<int32_t>{11, 12}));
		std::string set = R"({"ptPowerEntryList": [{"snoPower": {"sno": 42815}, "snoAnim": {"sno": 119429}},
			{"snoPower": {"sno": 1}, "snoAnim": null}, {"snoPower": {"sno": 42754}, "snoAnim": {"sno": 116412}}]})";
		auto en = game::anim_set_entries(json::parse(set.c_str(), set.size()));
		CHECK(en.size() == 2 && en[0].first == 42815 && en[0].second == 119429 && en[1].second == 116412);
		// a woman's clip where the entry has one, the common one where it has none
		std::string ws = R"({"ptPowerEntryList": [{"snoPower": {"sno": 1}, "snoAnim": {"sno": 5}, "snoFemaleOverrideAnim": {"sno": 6}},
			{"snoPower": {"sno": 2}, "snoAnim": {"sno": 7}, "snoFemaleOverrideAnim": null}]})";
		auto wv = json::parse(ws.c_str(), ws.size());
		CHECK(game::anim_set_entries(wv, true)[0].second == 6 && game::anim_set_entries(wv, true)[1].second == 7);
		CHECK(game::anim_set_entries(wv)[0].second == 5);
		std::string wo = R"({"snoAppearance": {"sno": 7}, "ptMonsterData": [{"eGender": 1}]})";
		CHECK(game::actor_from_record(3, "x", json::parse(wo.c_str(), wo.size())).woman && !a.woman);
	}

	// A14: an NPC body from a component set: style 4 picks _04_ for the torso; a look with 0 skips the helm.
	std::string set = R"({"arAppearances":[{"sno":10,"name":"npcM_x_01_HED"},{"sno":11,"name":"npcM_x_01_TRS"},{"sno":14,"name":"npcM_x_04_TRS"},)"
					  R"({"sno":12,"name":"npcM_x_01_LEG"},{"sno":13,"name":"npcM_x_01_HLM"}],)"
					  R"("arNPCComponentIdsPerType":[[100],[100,103],[100],[100]],"arNPCComponentStylesPerType":[[1],[1,4],[1],[1]]})";
	auto sv = json::parse(set.c_str(), set.size());
	auto body = game::npc_body_from_set(sv, 2, nullptr);
	CHECK(body.parts.size() == 4 && body.parts[0].appearance == 10 && body.parts[1].appearance == 11 && body.parts[3].appearance == 13);
	game::NpcLook look;
	look.components = {100, 103, 100, 0};
	auto body2 = game::npc_body_from_set(sv, 2, &look);
	CHECK(body2.parts.size() == 3 && body2.parts[1].appearance == 14 && body2.parts[1].style == 4 && body2.parts[1].by_style);
	CHECK(std::string(game::npc_part_suffix(2)) == "LEG" && *game::npc_part_suffix(7) == 0);
	std::string npc = R"({"snoAppearance":{"sno":471505,"name":"b"},"ptNPCData":[{"tGeneratedLooks":[{"sName":5,"arComponents":[1,2,3,0]}],)"
					  R"("snoNPCComponentSet":{"sno":557705,"name":"s"},"ptLoadOuts":[{"snoMainHand":{"sno":143276,"name":"w"},"snoOffHand":null}]}]})";
	auto na = game::actor_from_record(2, "n", json::parse(npc.c_str(), npc.size()));
	CHECK(na.npc_set == 557705 && na.npc_looks.size() == 1 && na.npc_looks[0].components.size() == 4 && na.loadouts.size() == 1 && na.loadouts[0].off_hand == -1);
	CHECK(ac.appearance == 111885 && ac.addons.size() == 1 && ac.addons[0].appearance == 1469518 && ac.addons[0].type == 0x97f06a3eu);
}

static void test_animation() {
	// N2 rotation: count 2 (w 1), frames 0 and 4, keys from (1*3+1)&~1 = 4: identity, then 90 deg about Z.
	uint8_t rot[4 + 16] = {2, 0, 4, 0};
	auto put16 = [](uint8_t *p, int16_t v) { std::memcpy(p, &v, 2); };
	put16(rot + 4 + 6, 32767);
	put16(rot + 12 + 4, 23170), put16(rot + 12 + 6, 23170);
	auto rc = game::decode_rotation_curve(rot, sizeof rot, 10);
	CHECK(rc.frames.size() == 2 && rc.frames[1] == 4 && std::fabs(rc.values[0][3] - 1) < 1e-4f && std::fabs(rc.values[1][2] - 0.70710678f) < 1e-4f);
	// N2 translation: count 2, elem 1, base at (1+4)&~3 = 4, frames at 16, values at 18 (aligned to 1).
	uint8_t tr[18 + 6] = {2, 1};
	float base[3] = {1, 2, 3};
	std::memcpy(tr + 4, base, 12);
	tr[16] = 0, tr[17] = 9;
	tr[18] = 127, tr[19] = 127, tr[20] = 127;  // 0, 0, 0
	tr[21] = 254, tr[22] = 0, tr[23] = 127;    // 1, -1, 0
	auto tc = game::decode_vector_curve(tr, sizeof tr, 10, true);
	CHECK(tc.frames.size() == 2 && tc.values[0][0] == 1 && tc.values[0][2] == 3 && tc.values[1][0] == 2 && tc.values[1][1] == 1);
	bool threw = false;
	try {
		uint8_t bad[3] = {1, 3, 0};
		game::decode_vector_curve(bad, sizeof bad, 10, false);
	} catch (const FormatError &) {
		threw = true;
	}
	CHECK(threw);
	// N3 sampling halfway: rotation 45 deg about Z, translation halfway between the keys.
	game::Permutation p;
	p.keyframes = 10, p.bone_hashes = {5};
	p.rotation = {rc}, p.translation = {tc};
	auto pose = p.sample(2);
	CHECK(std::fabs(pose[0].q[2] - 0.38268343f) < 1e-3f && std::fabs(pose[0].t[0] - (1 + 2.f / 9)) < 1e-4f && pose[0].has_rotation && !pose[0].has_scale);
	// N4 binding by hash.
	game::Appearance a;
	a.bones.resize(2);
	a.bones[1].hash = 5;
	CHECK(game::bind_bones(p, a) == std::vector<int32_t>{1});
	auto clipped = p.sample(100);  // past the end: the last key
	CHECK(std::fabs(clipped[0].t[1] - 1) < 1e-5f);
	// M4 root motion: linear interpolation of offset / yaw / scale.
	game::Permutation rm;
	rm.keyframes = 2;
	rm.root_offset = {{0, 0, 0}, {4, 0, 0}};
	rm.facing_yaw = {0, 4.71238898f};
	rm.root_scale = {1, 2};
	auto m0 = rm.sample_root_motion(0.f), m1 = rm.sample_root_motion(1.f), mh = rm.sample_root_motion(0.5f);
	CHECK(m0.offset[0] == 0 && m0.yaw == 0 && m0.scale == 1);
	CHECK(m1.offset[0] == 4 && std::fabs(m1.yaw - 4.71238898f) < 1e-5f && m1.scale == 2);
	CHECK(std::fabs(mh.offset[0] - 2) < 1e-5f && std::fabs(mh.yaw - 2.35619449f) < 1e-5f && std::fabs(mh.scale - 1.5f) < 1e-5f);
	// Clip::sample_root_motion by time (seconds).
	game::Clip clip;
	clip.times = {0.f, 0.5f};
	clip.root_offset = {{0, 0, 0}, {4, 0, 0}};
	clip.facing_yaw = {0, 4.71238898f};
	clip.root_scale = {1, 2};
	auto cq = clip.sample_root_motion(0.25f);
	CHECK(std::fabs(cq.offset[0] - 2) < 1e-5f && std::fabs(cq.yaw - 2.35619449f) < 1e-5f && std::fabs(cq.scale - 1.5f) < 1e-5f);
}

// S7 (docs/09 W1-W4): scene layouts from synthetic records.
static void test_scenes() {
	std::string sc = R"({"snoAppearance":{"sno":7,"name":"s"},"flTileX":32,"flTileY":32,"flGridSize":96,)"
					 R"("aabbBounds":{"wp":[16,16,0],"wvExt":[16,16,5]}})";
	std::string ms = R"({"tMarkerSet":[{"eType":0,"snoname":{"sno":42,"group":1},"transform":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[1,2,3]},)"
					 R"("vecScale":[2,2,2]},{"eType":50,"snoname":null}],)"
					 R"("ptChunks":[{"ptInstanceGroups":[{"snoAppearance":{"sno":9,"name":"rock"},"szLookName":777,"ptInstances":[)"
					 R"({"transform":{"q":{"x":0,"y":0,"z":0.70710678,"w":0.70710678},"wp":[4,5,6],"vScale":[1,1,3]}},)"
					 R"({"transform":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[7,8,9],"vScale":[1,1,1]}}]}]}]})";
	auto layout = game::scene_from_records(5, "s", json::parse(sc.c_str(), sc.size()), {{11, json::parse(ms.c_str(), ms.size())}});
	// W3l: a layer with baked models and a way into another world, or a level area
	std::string way = R"({"tMarkerSet":[{"ptBase":[{"__type":"MarkerActorData","ptActorGizmoData":[{"ptPortalGizmoData":[{"snoSpecifiedWorld":{"sno":551995}}]}]}]},)"
					  R"({"ptBase":[{"__type":"MarkerActorData","ptActorGizmoData":[{"ptPortalGizmoData":[{"snoSpecifiedWorld":{"sno":-1}}]}]}]},)"
					  R"({"ptBase":[{"__type":"MarkerLevelAreaVolumeData"}]}]})";
	auto ways = game::scene_from_records(5, "s", json::parse(sc.c_str(), sc.size()), {{12, json::parse(way.c_str(), way.size())}});
	CHECK(ways.layers.size() == 1 && ways.layers[0].ways == 2 && layout.layers[0].ways == 0);
	CHECK(layout.appearance == 7 && layout.tile_x == 32 && layout.instances.size() == 2 && layout.markers.size() == 1);
	CHECK(layout.instances[0].appearance == 9 && layout.instances[0].look == 777 && layout.instances[0].position[2] == 6 &&
		  layout.instances[0].scale[2] == 3 && std::abs(layout.instances[0].rotation[3] - 0.70710678f) < 1e-6f);
	CHECK(layout.markers[0].group == 1 && layout.markers[0].sno == 42 && layout.markers[0].scale[0] == 2 && layout.layers[0].instances == 2);
	// W11: what a decal's marker says of its order and of the ground's slope
	std::string de = R"({"tMarkerSet":[{"snoname":{"sno":60,"group":57},"ptBase":[{"__type":"MarkerDecalData","flAngleThreshold":0.5,"nSortPriOffset":-3}]},)"
					 R"({"snoname":{"sno":61,"group":57},"ptBase":[{"__type":"MarkerActorData","nSortPriOffset":9}]}]})";
	auto decals = game::scene_from_records(5, "s", json::parse(sc.c_str(), sc.size()), {{13, json::parse(de.c_str(), de.size())}});
	CHECK(decals.markers.size() == 2 && decals.markers[0].decal && decals.markers[0].sort == -3 && decals.markers[0].angle == 0.5f);
	CHECK(!decals.markers[1].decal && decals.markers[1].sort == 0);
	// W3x: the values a marker lays over the materials, of its data and of its prefab's; a curve by the hour, a group of lights
	std::string la = R"({"tMarkerSet":[{"snoname":{"sno":60,"group":57},"ptBase":[{"__type":"MarkerDecalData","ptRunTimeMaterialValues":[{"arMaterialScalarValues":[)"
					 R"({"tValue":{"snoMaterialValue":{"sno":5,"name":"a"},"value":0.5,"nPathValGraphIndex":0,"eLightGroup":0}}],"arMaterialScalarGraphs":[{"pathValGraph":{)"
					 R"("tHeader":{"arInterpScalar":[{"nScalarFunction":8}]},"ptArrayNodes":[{"tValueMin":1,"tTime":0},{"tValueMin":3,"tTime":0.5}]}}],)"
					 R"("arMaterialVectorValues":[{"tValue":{"snoMaterialValue":{"sno":6,"name":"b"},"value":[1,0.5,0.25,1],"nPathValGraphIndex":-1,"eLightGroup":2}}],"arMaterialVectorGraphs":[]}]}],)"
					 R"("tPrefabData":{"ptRunTimeMaterialValues":[{"arMaterialScalarValues":[{"tValue":{"snoMaterialValue":{"sno":5,"name":"a"},"value":9,"nPathValGraphIndex":-1}},)"
					 R"({"tValue":{"snoMaterialValue":{"sno":7,"name":"c"},"value":4,"nPathValGraphIndex":-1}}]}]}},{"snoname":{"sno":61,"group":57},"ptBase":[{"__type":"MarkerDecalData"}]}]})";
	auto laid = game::scene_from_records(5, "s", json::parse(sc.c_str(), sc.size()), {{13, json::parse(la.c_str(), la.size())}});
	CHECK(laid.markers.size() == 2 && laid.markers[0].laid && !laid.markers[1].laid && laid.markers[0].laid->size() == 3);
	if (laid.markers.size() == 2 && laid.markers[0].laid && laid.markers[0].laid->size() == 3) {
		auto &a = laid.markers[0].laid->at(5), &b = laid.markers[0].laid->at(6), &c = laid.markers[0].laid->at(7);
		CHECK(a.value[0] == 0.5f && a.by_day && a.keys.size() == 2 && a.keys[1].first == 0.5f && a.keys[1].second[0] == 3);
		CHECK(b.vector && b.value[2] == 0.25f && b.group == 2 && b.keys.empty() && !c.vector && c.value[0] == 4);
	}
	std::string app = R"({"ptAppearanceLooks":[{"szLookName":1},{"szLookName":777}]})";
	CHECK(game::look_index_of(json::parse(app.c_str(), app.size()), 777) == 1 && game::look_index_of(json::parse(app.c_str(), app.size()), 5) == -1);

	// W9: a collision mesh (one up-facing triangle, one wall, one bad index) and a 2x2 height field
	// with one hole sample.
	std::string cr = R"({"tStructure":{"ptCollisionMeshes":[{"uFlags":320,"ptDominoVertices":[{"x":0,"y":0,"z":0,"w":0},)"
					 R"({"x":1,"y":0,"z":0,"w":0},{"x":0,"y":1,"z":0,"w":0},{"x":0,"y":0,"z":1,"w":0}],"ptDominoTriangles":[)"
					 R"({"i1":0,"i2":1,"i3":2,"dwGameFlags":72,"dwMaterialId":0,"dwIncludeMask":65519},)"
					 R"({"i1":0,"i2":1,"i3":3,"dwGameFlags":8,"dwMaterialId":1,"dwIncludeMask":65535},)"
					 R"({"i1":0,"i2":1,"i3":9,"dwGameFlags":8,"dwMaterialId":1,"dwIncludeMask":65535}]}],)"
					 R"("ptSceneData":[{"ptCollisionHeightFields":[{"transform":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[1,2,3]},"fWater":1,"fLandscape":0,)"
					 R"("heightDataMirror":{"countX":2,"countY":2,"cellWidth":0.5,"scale":0.01},"ptDominoHeightSamples":[)"
					 R"({"height":77,"gameFlags":16,"unk_38adf8e":4},{"height":-100,"gameFlags":0,"unk_38adf8e":4},)"
					 R"({"height":0,"gameFlags":0,"unk_38adf8e":196},{"height":5,"gameFlags":4,"unk_38adf8e":4}]}]}]}})";
	auto crv = json::parse(cr.c_str(), cr.size());
	auto cms = game::collision_from_record(crv);
	CHECK(cms.size() == 1 && cms[0].flags == 320 && cms[0].vertices.size() == 4 && cms[0].triangles.size() == 2);
	if (cms.size() == 1 && cms[0].triangles.size() == 2) {
		CHECK(game::collision_normal_z(cms[0], 0) == 1.0f && std::abs(game::collision_normal_z(cms[0], 1)) < 1e-6f);
		CHECK(cms[0].game_flags[0] == 72 && cms[0].game_flags[1] == game::COLLISION_BLOCK && cms[0].include_mask[0] == 65519);
	}
	auto hfs = game::heightfields_from_record(crv);
	CHECK(hfs.size() == 1);
	if (hfs.size() == 1) {
		auto &f = hfs[0];
		CHECK(f.water && f.count_x == 2 && f.count_y == 2 && f.position[2] == 3 && std::abs(f.heights[0] - 0.77f) < 1e-6f &&
			  std::abs(f.heights[2] + 1.0f) < 1e-6f);  // stored column by column, kept row by row
		CHECK(!f.hole(0) && f.hole(1) && !f.hole(2) && f.game_flags[0] == 16);
	}

	// W7: a light marker: the first key of each tStateA curve; pathColor 0-255 becomes 0-1.
	std::string lm = R"({"tMarkerSet":[{"eType":0,"snoname":{"sno":44410,"group":23},"transform":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[3,4,5]},)"
					 R"("vecScale":[1,1,1],"ptBase":[{"__type":"MarkerLightData","tInstanceData":{"eType":2,"tStateA":{)"
					 R"("pathRadius":{"ptArrayNodes":[{"tValueMin":13,"tValueMax":13}]},"pathIntensity":{"ptArrayNodes":[{"tValueMin":150,"tValueMax":150}]},)"
					 R"("pathFalloff":{"ptArrayNodes":[{"tValueMin":0.4,"tValueMax":0.4}]},)"
					 R"("pathColor":{"ptArrayNodes":[{"tValueMin":[255,51,0,255],"tValueMax":[255,51,0,255]}]}}}}]}],"ptChunks":[]})";
	game::SceneLayout ll;
	game::add_marker_set(ll, 13, json::parse(lm.c_str(), lm.size()), nullptr);
	CHECK(ll.lights.size() == 1);
	if (!ll.lights.empty()) {
		auto &l = ll.lights[0];
		CHECK(l.type == 2 && l.radius == 13 && l.intensity == 150 && std::abs(l.falloff - 0.4f) < 1e-6f && l.position[2] == 5);
		CHECK(l.color[0] == 1 && std::abs(l.color[1] - 0.2f) < 1e-6f && l.color[2] == 0 && l.sno == 44410);
		CHECK(!l.by_day && l.intensities.empty() && l.colors.empty());   // one key each: nothing changes
	}

	// W7b: the curves that change, their time and what it is the time of.
	std::string lc = R"({"tMarkerSet":[{"eType":0,"snoname":{"sno":1,"group":23},"transform":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[0,0,0]},"vecScale":[1,1,1],)"
					 R"("ptBase":[{"__type":"MarkerLightData","tInstanceData":{"eType":1,"dwFlags":6145,"nSystemDuration":3,"tStateA":{"pathIntensity":{)"
					 R"("tHeader":{"tLoopPointStart":0,"tLoopPointEnd":0.9},"ptArrayNodes":[{"tValueMin":40,"tTime":0.25},{"tValueMin":130,"tTime":0.75}]},)"
					 R"("pathColor":{"ptArrayNodes":[{"tValueMin":[255,0,0,255],"tTime":0},{"tValueMin":[0,0,255,255],"tTime":1}]}}}}]}],"ptChunks":[]})";
	auto lit_of = [&] {
		game::SceneLayout x;
		game::add_marker_set(x, 14, json::parse(lc.c_str(), lc.size()), nullptr);
		return x.lights.empty() ? game::SceneLight() : x.lights[0];
	};
	auto lit = lit_of();
	CHECK(lit.by_day && lit.period == 3 && std::abs(lit.loop[1] - 0.9f) < 1e-6f && lit.intensity == 40);
	CHECK(lit.intensities.size() == 2 && lit.intensities[1][0] == 0.75f && lit.intensities[1][1] == 130);
	CHECK(lit.colors.size() == 2 && lit.colors[0][1] == 1 && lit.colors[1][3] == 1);
	lc.replace(lc.find("130"), 3, "40"), lc.replace(lc.find("6145"), 4, "2049");
	lit = lit_of();
	CHECK(!lit.by_day && lit.period == 3 && lit.intensities.empty());   // two keys of one value change nothing

	// W4: one line, one section of 2x2 cells, atlas 8x8 texels at payload 0, border 4: raw = 100 (x + y).
	Bytes payload(8 * 8 * 4, 0);
	for (int y = 0; y < 8; ++y)
		for (int x = 0; x < 8; ++x) {
			uint32_t v = 0x800000u + uint32_t(256 * 100 * ((x - 4) + (y - 4)) & 0xffffffff);
			if (x < 4 || y < 4) v = 0x800000u;
			for (int k = 0; k < 4; ++k) payload[size_t((y * 8 + x) * 4 + k)] = uint8_t(v >> (8 * k));
		}
	std::string hf = R"({"tMarkerSet":[{"eType":8,"snoname":null,"transform":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[10,20,1]},"vecScale":[1,1,1],)"
					 R"("ptBase":[{"__type":"MarkerHeightFieldData","nHeightSampleDensity":2,"snoBaseMaterial":{"sno":3,"name":"m"},)"
					 R"("arAtlasTextures":[{"nWidth":8,"nHeight":8,"arTexels":{"external_offset":0,"external_size":256}}],)"
					 R"("arLines":[{"arSections":[{"nWidth":2,"nHeight":2,"arBakedLayers":[{"sno":4,"name":"l"}],)"
					 R"("tBakedHeightTextureInfo":{"nTextureIndex":0,"nXOffset":0,"nWidth":8}}]}]}]}]})";
	std::string wd = R"({"ptServerData":[{"ptSceneChunks":[{"snoname":{"sno":33,"name":"a"},"transform":{"q":{"x":0,"y":0,"z":0,"w":1},"wp":[96,-96,0]},)"
					 R"("tSceneSpec":{"snoLevelArea":{"sno":22,"name":"t"}}},{"snoname":null}]}]})";
	auto wl = game::world_from_record(48, "w", json::parse(wd.c_str(), wd.size()));
	CHECK(wl.chunks.size() == 1 && wl.chunks[0].scene == 33 && wl.chunks[0].position[0] == 96 && wl.chunks[0].level_area == 22);
	game::SceneLayout tl;
	game::add_marker_set(tl, 12, json::parse(hf.c_str(), hf.size()), &payload);
	CHECK(tl.terrains.size() == 1);
	if (!tl.terrains.empty()) {
		auto &t = tl.terrains[0];
		CHECK(t.samples_x == 3 && t.samples_y == 3 && t.raw[8] == 400 && t.raw[1] == 100 && t.layers.size() == 1);
		CHECK(std::abs(t.raw_at(10.5f, 20.25f) - 150) < 1e-3f && std::abs(t.raw_at(9, 19) - 0) < 1e-3f);
	}

	// W3n: a prefab's markers changed for one place it is put down in
	auto marker = [](int id, int sno, int group, float x, int flags, const std::string &base) {
		return "{\"nID\":" + std::to_string(id) + ",\"eType\":0,\"dwMarkerFlags\":" + std::to_string(flags) + ",\"snoname\":{\"sno\":" + std::to_string(sno) + ",\"group\":" +
			   std::to_string(group) + "},\"transform\":{\"q\":{\"x\":0,\"y\":0,\"z\":0,\"w\":1},\"wp\":[" + std::to_string(x) + ",0,0]},\"vecScale\":[1,1,1],\"ptBase\":[" + base + "]}";
	};
	auto change = [](int prefab, const std::string &m) {
		return "{\"snoPrefab\":{\"sno\":" + std::to_string(prefab) + "},\"arCustomizedMarkers\":[{\"tMarker\":" + m + "}]}";
	};
	auto holds = [](const std::string &c) { return "{\"__type\":\"MarkerPrefabData\",\"arPrefabCustomizations\":[" + c + "]}"; };
	auto value = [](const std::string &t) { return json::parse(t.c_str(), t.size()); };
	const auto prefab = value("{\"tMarkerSet\":[" + marker(1, 42, 1, 1, 0, "") + "," + marker(2, 43, 1, 2, 0, "") + "," + marker(3, 51, 24, 3, 0, holds(change(51, marker(1, 44, 1, 7, 0, "")))) + "]}");
	const auto outer = value(marker(9, 50, 24, 0, 0, holds(change(50, marker(1, 42, 1, 5, 0, "")) + "," + change(50, marker(2, 45, 1, 2, 256, "")) + "," + change(50, marker(8, 46, 1, 6, 0, "")) + "," +
																 change(51, marker(1, 44, 1, 9, 0, "")))));
	auto changes = game::prefab_changes(outer);
	CHECK(changes && changes->size() == 2 && changes->at(50).size() == 3 && !game::prefab_changes(value(marker(9, 50, 24, 0, 0, ""))));
	game::SceneLayout plain, changed, other;
	game::add_marker_set(plain, 50, prefab);
	game::add_marker_set(changed, 50, prefab, nullptr, nullptr, changes.get());
	game::add_marker_set(other, 49, prefab, nullptr, nullptr, changes.get());   // (the changes name other prefabs)
	CHECK(plain.customized == 0 && other.customized == 0 && other.markers.size() == 3 && other.markers[0].position[0] == 1);
	CHECK(changed.customized == 2 && changed.customized_things == 2 && changed.markers.size() == 3);   // nID 8 is not the prefab's
	CHECK(plain.markers[0].position[0] == 1 && changed.markers[0].position[0] == 5 && changed.markers[0].changed);
	CHECK(changed.markers[1].sno == 45 && changed.markers[1].changed && !plain.markers[1].changed && !changed.markers[2].changed);
	// the outer prefab's change goes before the inner one's own
	CHECK(changed.markers[2].changes && changed.markers[2].changes->at(51).at(1).find("transform")->find("wp")->items[0].num == 7);
	auto both = game::join_changes(*changed.markers[2].changes, *changes);
	CHECK(both->at(51).at(1).find("transform")->find("wp")->items[0].num == 9 && both->at(50).size() == 3);
}

// W6h: a navigation blob with one 8 m block. Block 4 (x 1, y 0, layer 0) points at a section 11
// group whose children are all node 0; node 0 has entries 0 and 2 (mask 0x05), which point at
// pattern 1 (its first column solid at the bottom) and pattern 0 (all f).
void test_navigation() {
	std::vector<uint8_t> b(168, 0);
	auto put = [&](size_t at, uint64_t v, int n) {
		if (b.size() < at + size_t(n)) b.resize(at + size_t(n), 0);
		for (int k = 0; k < n; ++k) b[at + size_t(k)] = uint8_t(v >> (8 * k));
	};
	size_t s10 = 168, s11 = s10 + 64 * 8, s12 = s11 + 9 * 2, s13 = s12 + 8, s14 = s13 + 8, s15 = s14 + 16, s16 = s15 + 16, end = s16 + 48;
	// block 4 also points (bits 20-27) at a section 14 record at word 0: one region
	for (size_t b10 = 0; b10 < 64; ++b10) put(s10 + b10 * 8, b10 == 4 ? uint64_t(1) << 45 : (uint64_t(0x1ff) << 36 | uint64_t(0xff) << 20), 8);
	put(s14, 0x00400801, 4), put(s14 + 4, 0x000000f7, 4), put(s14 + 8, 0x07ffff08, 4), put(s14 + 12, 0x03ffff08, 4);
	put(s11, 0x00ff, 2);
	for (int c = 0; c < 8; ++c) put(s11 + 2 + size_t(c) * 2, 0, 2);
	put(s12, 0, 2), put(s12 + 2, 0x05, 2), put(s12 + 4, 0, 4);
	put(s13, 0x80000001u, 4), put(s13 + 4, 0x80000000u, 4);
	put(s15, ~uint64_t(0), 8), put(s15 + 8, ~uint64_t(1), 8);  // first column 0xe: voxel 0 solid
	put(s16, 0, 48);
	size_t offs[17] = {168, 168, 168, 168, 168, 168, 168, 168, 168, 168, s10, s11, s12, s13, s14, s15, s16};
	for (size_t k = 0; k < 17; ++k) put(k * 8, offs[k], 8);
	b.resize(end, 0);
	game::NavCell c;
	CHECK(game::decode_nav_cell(b, 0x80801802u, c));
	CHECK(c.x == 1 && c.y == 2 && c.level == 0x80 && c.origin[0] == 32.0f && c.origin[1] == 64.0f && c.origin[2] == 0.0f);
	CHECK(c.blocks == 1 && c.blocks_skipped == 63);
	{
		// W6q: a record with nothing above bit 35 has no tree: the block stays unknown
		auto plain = b;
		for (int k = 0; k < 8; ++k) plain[s10 + 4 * 8 + size_t(k)] = k == 0 ? 0x40 : k == 4 ? 2 : 0;
		game::NavCell q;
		CHECK(game::decode_nav_cell(plain, 0x80000000u, q) && q.blocks == 0 && q.blocks_plain == 1 && q.known[16] == 0);
	}
	// block x 1 starts at column 16; entry 0 is (x 0, y 0), entry 2 is (x 1, y 0) of each child.
	// Children 0-3 are the lower 4 m (voxels 0-7), children 4-7 the upper (voxels 8-15); entries
	// 0 and 2 are the lower 2 m of each child.
	CHECK(c.known[16] == 0x0f0f && c.free[16] == 0x0e0e);  // voxels 0 and 8 solid
	CHECK(c.surfaces(16) == (std::vector<float>{0.5f, 4.5f}));
	CHECK(c.free[17] == 0x0f0f && c.surfaces(17).empty());
	CHECK(c.free[20] == 0x0f0f);
	CHECK(c.known[16 + 4 * 64] == 0 && c.known[0] == 0);  // entry 1 (y) and block 0 are absent
	CHECK(c.links_parsed && c.regions.size() == 1 && c.regions[0].block == 4 && c.regions[0].index == 0 && c.regions[0].header);
	CHECK(c.regions[0].links == std::vector<uint32_t>{0xf7} && c.regions[0].exits == std::vector<uint32_t>{0x07ffff08} &&
		  c.regions[0].exits2 == std::vector<uint32_t>{0x03ffff08});
	CHECK(game::NAV_DIRECTIONS[0][0] == 1 && game::NAV_DIRECTIONS[21][2] == -1 && game::NAV_DIRECTIONS[16][0] == -1);
	std::vector<uint8_t> bad(b);
	bad[0] = 0;
	CHECK(!game::decode_nav_cell(bad, 0, c));
}

// W6n: paths on a synthetic cell. Floor: voxel 0 solid, the rest free. A wall (solid up to voxel
// 10) along x = 20 for y 0-49 forces a detour; a 1-voxel step is climbable, a 3-voxel one is not.
void test_pathfind() {
	game::NavCell c;
	c.id = 0x80800800u, c.level = 0x80;
	c.free.assign(64 * 64, ~uint64_t(1));
	c.known.assign(64 * 64, ~uint64_t(0));
	for (int y = 0; y < 50; ++y) c.free[size_t(y * 64 + 20)] = ~uint64_t(0x7ff);
	game::NavGrid g({c});
	CHECK(g.standable(5, 5, 1) && !g.standable(5, 5, 2) && !g.standable(20, 5, 1) && g.standable(20, 5, 11));
	auto p = g.find_path({2.5f, 2.5f, 0.5f}, {15.0f, 2.5f, 0.5f});
	CHECK(!p.empty());
	if (!p.empty()) {
		bool around = false, on_wall = false;
		for (auto &q : p) around |= q[1] >= 25.0f, on_wall |= int(q[0] / 0.5f) == 20 && int(q[1] / 0.5f) < 50;
		CHECK(around && !on_wall && std::abs(p.back()[0] - 15.25f) < 0.01f && p.front()[2] == 0.5f);
	}
	// a 1-voxel step at x >= 40, y >= 55: still reachable; a 3-voxel step everywhere at y >= 60: not
	game::NavCell d = c;
	for (int y = 55; y < 64; ++y)
		for (int x = 40; x < 64; ++x) d.free[size_t(y * 64 + x)] = ~uint64_t(3);
	game::NavGrid g2({d});
	CHECK(!g2.find_path({2.5f, 2.5f, 0.5f}, {25.0f, 30.0f, 1.0f}).empty());
	// W6s6: a strip 4 m wide over the whole width that the map leaves dark
	{
		game::NavCell e = c;
		e.free.assign(64 * 64, ~uint64_t(1));
		game::NavGrid w({e});
		const std::vector<uint8_t> dark(16, 0);
		CHECK(w.close_by_mask({10, 0}, {4, 32}, 4, 4, dark.data(), 77) == 8u * 64);
		w.stand_all();
		const std::array<float, 3> from{2.5f, 16.25f, 0.5f}, to{25.25f, 16.25f, 0.5f};
		CHECK(w.find_path(from, to).empty());
		const auto over = w.find_path(from, to, 2000000, 0, nullptr, nullptr, 40.0f);
		const auto crossed = w.dark_of(over);
		CHECK(!over.empty() && crossed.size() == 8);
		CHECK(w.find_path(from, to).empty());   // (that search alone went over it)
		std::vector<std::array<float, 2>> at;
		for (auto &q : crossed) at.push_back({(float(q[0]) + 0.5f) * 0.5f, (float(q[1]) + 0.5f) * 0.5f});
		const size_t opened = w.open_round(at, 1.0f);
		CHECK(opened >= 8 * 3 && opened <= 8 * 5 && w.open_round(at, 1.0f) == 0);
		w.stand_all();
		CHECK(!w.find_path(from, to).empty() && w.dark_of(w.find_path(from, to)).empty());
		// W6s7: two columns of the mask, open to y = 5.5 m and from there on: the two ways meet at a corner
		game::NavGrid v({e});
		std::vector<uint8_t> step(2 * 64, 0);
		for (size_t k = 0; k < 64; ++k) step[k] = k <= 10 ? 255 : 0, step[64 + k] = k >= 11 ? 255 : 0;
		CHECK(v.close_by_mask({10, 0}, {1, 32}, 64, 2, step.data(), 77) == 64);
		v.stand_all();
		CHECK(!v.find_path(from, to).empty());
		for (size_t k = 0; k < 64; ++k) step[64 + k] = k >= 12 ? 255 : 0;      // (a step apart: shut)
		game::NavGrid u({e});
		u.close_by_mask({10, 0}, {1, 32}, 64, 2, step.data(), 77);
		u.stand_all();
		CHECK(u.find_path(from, to).empty());
	}
	// W6o: two copies side by side (the second turned a quarter about its origin at x = 64 m and
	// raised 0.5 m): a path from one to the other crosses the seam with a 1-voxel step.
	{
		game::NavGrid w;
		CHECK(w.add({c}, {0, 0, 0}, {0, 0, 0, 1}));
		CHECK(w.add({c}, {64.0f, 0, 0.5f}, {0, 0, 0.70710678f, 0.70710678f}));
		CHECK(!w.add({c}, {0, 0, 0}, {0, 0, 0.38268343f, 0.92387953f}));  // 45 degrees refused
		CHECK(w.standable(127, 10, 2) && w.standable(100, 10, 2));         // turned copy, floor 1 m
		auto p2 = w.find_path({30.0f, 5.0f, 0.5f}, {50.0f, 5.0f, 1.0f});
		CHECK(!p2.empty() && p2.back()[2] == 1.0f);
	}
	CHECK(game::prefab_beside_tile({-15.8f, 4.2f, 0}, 32, 32) && !game::prefab_beside_tile({31, 33, 0}, 32, 32) && game::prefab_beside_tile({8, 35, 0}, 32, 32));
	// W6p: a flat terrain, 4 m x 4 m at 1 m height, and no cells: the floor is at 1 m (voxel 2).
	{
		game::SceneTerrain t;
		t.size_x = t.size_y = 4, t.density = 2, t.samples_x = t.samples_y = 9;
		t.raw.assign(81, 100.0f / game::terrain_unit / 100.0f);  // 1 m
		game::NavGrid w;
		CHECK(w.add_terrain(t, {0, 0, 0}, {0, 0, 0, 1}));
		CHECK(w.standable(3, 3, 2) && !w.standable(3, 3, 3) && !w.standable(3, 3, 1));
		auto p3 = w.find_path({0.3f, 0.3f, 1.0f}, {3.7f, 3.7f, 1.0f});
		CHECK(!p3.empty() && p3.back()[2] == 1.0f);
		// a plate 1 m over the ground, one cell of it not drawn: its floor, not the ground's, wherever it lies
		{
			game::SceneTerrain plate = t;
			plate.position = {1, 1, 1}, plate.size_x = plate.size_y = 2, plate.samples_x = plate.samples_y = 5;
			plate.raw.assign(25, 1.0f / game::terrain_unit), plate.has_triangles = true;
			for (uint32_t j = 0; j < 4; ++j)
				for (uint32_t i = 0; i < 4; ++i)
					if (i || j) plate.triangles.insert(plate.triangles.end(), {j * 5 + i, j * 5 + i + 5, j * 5 + i + 1, j * 5 + i + 1, j * 5 + i + 5, j * 5 + i + 6});
			game::NavGrid two;
			for (auto *f : {&t, &plate}) CHECK(two.add_surface(*f, {0, 0, 0}, {0, 0, 0, 1}));
			for (auto *f : {&t, &plate}) CHECK(two.add_terrain(*f, {0, 0, 0}, {0, 0, 0, 1}));
			CHECK(two.standable(0, 0, 2) && two.standable(4, 4, 4) && !two.standable(4, 4, 2) && two.standable(2, 2, 2));
			// ground the game draws nothing of is none, alone in its scene too
			game::NavGrid hole;
			CHECK(hole.add_terrain(plate, {0, 0, 0}, {0, 0, 0, 1}) && !hole.standable(2, 2, 4) && hole.standable(3, 3, 4));
		}
		// W6u3: a neighbour's foundation ends 1 m under the ground (at its height 0): in whichever order the two are laid, as
		// one grid or of parts, one stands on the ground; a plate half a metre over the ground stays what one stands on
		for (float top : {0.0f, 1.5f}) {
			std::vector<game::CollisionMesh> plate(1);
			plate[0].vertices = {{0, 0, top}, {4, 0, top}, {4, 4, top}, {0, 4, top}};
			plate[0].triangles = {{0, 1, 2}, {0, 2, 3}};
			plate[0].game_flags.assign(2, game::COLLISION_SOLID);
			const std::array<float, 4> none{0, 0, 0, 1};
			game::NavGrid thing, ground, one, other, parts, turned;
			thing.add_obstacles_placed(plate, {0, 0, 0}, none, {1, 1, 1}, {0, 0, 0}, none);
			ground.add_terrain(t, {0, 0, 0}, none);
			one.add_obstacles_placed(plate, {0, 0, 0}, none, {1, 1, 1}, {0, 0, 0}, none), one.add_terrain(t, {0, 0, 0}, none);
			other.add_terrain(t, {0, 0, 0}, none), other.add_obstacles_placed(plate, {0, 0, 0}, none, {1, 1, 1}, {0, 0, 0}, none);
			size_t a = 0, b = 0, shut = 0;
			parts.add_piece(thing.piece(), a, shut), parts.add_piece(ground.piece(), b, shut);
			a = b = 0;
			turned.add_piece(ground.piece(), a, shut), turned.add_piece(thing.piece(), b, shut);
			const int floor = top > 1 ? 3 : 2;
			for (auto *g : {&one, &other, &parts, &turned}) CHECK(g->standable(3, 3, floor) && !g->standable(3, 3, 0));
			CHECK(one.fingerprint() == parts.fingerprint() && other.fingerprint() == turned.fingerprint());
		}
		// S8 M3: on open ground a smoothed path is about as long as the straight line
		{
			auto raw = w.find_path({0.3f, 0.3f, 1.0f}, {3.7f, 1.3f, 1.0f});
			auto sm = w.smooth(raw);
			auto length = [](const std::vector<std::array<float, 3>> &p) {
				float l = 0;
				for (size_t i = 1; i < p.size(); ++i) l += std::hypot(p[i][0] - p[i - 1][0], p[i][1] - p[i - 1][1]);
				return l;
			};
			float straight = std::hypot(3.5f, 1.0f);  // floor centres of the two ends
			CHECK(!sm.empty() && length(sm) < length(raw) && std::abs(length(sm) - straight) < 0.2f);
			CHECK(sm.front() == raw.front() && sm.back() == raw.back());
		}
		// W6w: a prefab's field, turned by a quarter, 2 m up, one corner of it not drawn: a floor over the ground
		game::SceneTerrain f = t;
		f.nested = true, f.position = {4, 0, 1}, f.rotation = {0, 0, 0.70710678f, 0.70710678f};
		f.has_triangles = true;
		for (uint32_t j = 0; j < 8; ++j)
			for (uint32_t i = 0; i < 8; ++i)
				if (i >= 4 || j >= 4) f.triangles.insert(f.triangles.end(), {j * 9 + i, j * 9 + i + 9, j * 9 + i + 1, j * 9 + i + 1, j * 9 + i + 9, j * 9 + i + 10});
		CHECK(!w.add_terrain(f, {0, 0, 0}, {0, 0, 0, 1}) && w.add_field(f, {0, 0, 0}, {0, 0, 0, 1}));
		CHECK(w.standable(2, 6, 4) && w.standable(2, 2, 4) && !w.standable(2, 6, 2));   // (its x runs along y, its y against x)
		CHECK(!w.standable(6, 1, 4) && w.standable(6, 1, 2));                           // the corner left out
		// a scene's own field turned without a prefab lies the same, and not as if it were not turned
		{
			game::SceneTerrain own = f;
			own.nested = false;
			game::NavGrid g;
			CHECK(!g.add_terrain(own, {0, 0, 0}, {0, 0, 0, 1}) && g.add_field(own, {0, 0, 0}, {0, 0, 0, 1}));
			CHECK(g.columns() > 0 && !own.nested && own.turned() && !t.turned());
		}
		// Ours: the ground's own height beside the voxels'; a part laid in another grid says the same
		{
			game::SceneTerrain s = f;
			s.position = {4, 0, 1.15f};
			game::NavGrid g1, g2;
			size_t at = 0, closed = 0;
			float z1 = 0, z2 = 0, z3 = 0;
			CHECK(g1.add_field(f, {0, 0, 0}, {0, 0, 0, 1}) && g2.add_field(s, {0, 0, 0}, {0, 0, 0, 1}));
			CHECK(g1.ground_at({1.25f, 3.25f, 2}, z1) && g2.ground_at({1.25f, 3.25f, 2}, z2) && std::abs(z2 - z1 - 0.15f) < 0.01f);
			game::NavGrid g3;
			CHECK(g3.add_piece(g2.piece(), at, closed) && g3.ground_at({1.25f, 3.25f, 2}, z3) && z3 == z2);
			CHECK(!g1.ground_at({50, 50, 2}, z3));
			// the game's own floor half a metre under the ground: the ground is found; one 2.5 m over it is not this floor's
			game::NavCell low;
			low.level = 0x80;
			low.free.assign(64 * 64, ~uint64_t(1)), low.known.assign(64 * 64, ~uint64_t(0));
			game::SceneTerrain high = t;
			high.position[2] = 2;
			game::NavGrid g4({low}), g5({low});
			CHECK(g4.add_terrain(t, {0, 0, 0}, {0, 0, 0, 1}) && g4.standable(3, 3, 1) && g4.ground_at({1.75f, 1.75f, 0.75f}, z3) && std::abs(z3 - 1) < 0.01f);
			CHECK(g5.add_terrain(high, {0, 0, 0}, {0, 0, 0, 1}) && g5.ground_at({1.75f, 1.75f, 0.75f}, z3) && z3 == 0.5f);
			// W6t: a door that stands under an open floor opens nothing
			game::NavGrid g6({low});
			CHECK(g6.open_passage({0, 0, 1}, {0.25f, 1, 1}, {4, 4, -0.5f}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}, 1, 0.25f) == 0 && g6.standable(8, 8, 1));
			// one in a wall a single column thick does
			game::NavCell wall = low;
			for (int y = 0; y < 64; ++y) wall.free[size_t(y * 64 + 8)] = 0;
			game::NavGrid g7({wall});
			CHECK(!g7.standable(8, 8, 1) && g7.open_passage({0, 0, 1}, {0.25f, 1, 1}, {4.25f, 4, 0.5f}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}, 1, 0.25f) > 0 && g7.standable(8, 8, 1));
		}
		// W6t2: a box 3 m thick on a slope leaves the slope as it is, and lays a floor where there is none
		{
			game::SceneTerrain slope = t;
			for (int j = 0; j < 9; ++j)
				for (int i = 0; i < 9; ++i) slope.raw[size_t(j * 9 + i)] = (1.0f + 0.5f * float(i)) / game::terrain_unit;   // 1 to 5 m
			game::NavGrid g8, g9;
			CHECK(g8.add_terrain(slope, {0, 0, 0}, {0, 0, 0, 1}) && g9.add_terrain(slope, {0, 0, 0}, {0, 0, 0, 1}));
			const bool bank = g8.standable(3, 4, 5) || g8.standable(3, 4, 6);
			CHECK(bank && g8.open_passage({0, 0, 3}, {1.5f, 1.5f, 3}, {2, 2, 1.5f}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}, 1, 0.25f) == 0);
			CHECK(g8.fingerprint() == g9.fingerprint());
			CHECK(g8.open_passage({0, 0, 3}, {1.5f, 1.5f, 3}, {20, 20, 1.5f}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}, 1, 0.25f) > 0 && g8.standable(40, 40, 3));
		}
		// W6t: a door whose box reaches 4 m under it (a town's gate) stands on its own place, 3 m up here
		CHECK(w.open_passage({0, 0, 0}, {0.25f, 1, 4}, {2, 6, 3}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}, 1, 0.25f) > 0);
		CHECK(w.standable(4, 12, 6) && !w.standable(4, 12, -2));
		t.water = f.water = true;
		CHECK(!w.add_terrain(t, {0, 0, 0}, {0, 0, 0, 1}) && !w.add_field(f, {0, 0, 0}, {0, 0, 0, 1}));
	}
	game::NavCell e = c;
	for (int y = 58; y < 64; ++y)
		for (int x = 0; x < 64; ++x) e.free[size_t(y * 64 + x)] = ~uint64_t(15);
	game::NavGrid g3({e});
	{
		// a goal on ground 1.5 m up that nothing leads to: no way, or the way to the nearest place below it
		auto none = g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 31.25f, 2.0f});
		CHECK(none.empty() && !g3.last_reached && g3.last_expanded > 100);
		auto by = g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 31.25f, 2.0f}, 2000000, 3.0f);
		CHECK(!by.empty() && !g3.last_reached && std::abs(by.back()[0] - 5.25f) <= 1.5f && by.back()[1] == 28.75f && by.back()[2] == 0.5f);
		CHECK(g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 31.25f, 2.0f}, 2000000, 1.0f).empty());
		CHECK(!g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 20.25f, 0.5f}, 2000000, 3.0f).empty() && g3.last_reached);
		// the same search told aside leaves the grid's own words alone, and finds the same
		game::NavGrid::Found f;
		CHECK(!g3.stands_all());
		g3.stand_all();
		CHECK(g3.stands_all());
		CHECK(g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 31.25f, 2.0f}, 2000000, 3.0f, &f) == by && !f.reached && f.expanded > 100 && g3.last_reached);
		// held to so many places: cut short, with the way to the nearest place come to; a goal known to be closed is not cut
		game::NavGrid::Found held;
		CHECK(g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 20.25f, 0.5f}, 5, 0, &held).empty() && held.cut && !held.reached && held.expanded == 5);
		CHECK(!g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 20.25f, 0.5f}, 5, 30.0f, &held).empty() && held.cut);
		CHECK(g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 31.25f, 2.0f}, 2000000, 0, &held).empty() && !held.cut);
		CHECK(!g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 20.25f, 0.5f}, 2000000, 0, &held).empty() && !held.cut && held.reached);
		// several threads at once
		std::vector<std::thread> many;
		std::vector<int> same(4, 0);
		for (int t = 0; t < 4; ++t)
			many.emplace_back([&, t] {
				for (int i = 0; i < 20; ++i) {
					game::NavGrid::Found g;
					same[t] += g3.find_path({2.5f, 2.5f, 0.5f}, {5.25f, 31.25f, 2.0f}, 2000000, 3.0f, &g) == by && !g.reached;
				}
			});
		for (auto &t : many) t.join();
		CHECK(same == std::vector<int>(4, 20));
		// a straight walk: to the place itself over open ground, up to the wall where one stands
		auto open_way = g3.straight({2.25f, 2.25f, 0.5f}, {5.25f, 2.25f, 0.5f});
		CHECK(open_way.size() > 5 && std::abs(open_way.back()[0] - 5.25f) < 1e-3f);
		auto shut_way = g3.straight({5.25f, 20.25f, 0.5f}, {5.25f, 31.25f, 0.5f});
		CHECK(shut_way.size() > 1 && shut_way.back()[1] < 31.0f);
	}
	CHECK(g3.find_path({2.5f, 2.5f, 0.5f}, {5.0f, 30.5f, 2.0f}).empty() || g3.find_path({2.5f, 2.5f, 0.5f}, {5.0f, 30.5f, 2.0f}).back()[1] < 29.0f);
}

// A grid built in the shortest steps is the one built at once: two chunks (one turned), a collision
// with floors and walls, props, blockers (one whose condition does not hold), a door, world layers.
// W4b2: a field of sections 32, 3 and 2 cells wide: masks in two textures, the last section of one layer.
static void test_terrain_masks() {
	const int aw = 160, ah = 24;   // rows: 2 cells * 4 texels, made up to 16, and the borders
	Bytes payload(size_t(aw * ah * 4) * 2, 0);
	auto put = [&](int atlas, int x, int y, uint8_t v) { payload[size_t(atlas * aw * ah + y * aw + x) * 4 + 2] = v; };
	for (int y = 0; y < ah; ++y) {
		for (int x = 0; x < 136; ++x) put(0, x, y, x < 4 + 64 ? 255 : 0);     // the wide section: its left half is layer 11
		for (int x = 0; x < 24; ++x) put(1, 8 + x, y, x < 4 + 4 ? 255 : 0);   // the narrow one: its first cell is layer 13
	}
	const std::string atlas = R"({"nWidth": 160, "nHeight": 24, "eFormat": 0, "arTexels": {"external_offset": )";
	const std::string size = std::to_string(aw * ah * 4);
	const std::string hf = R"({"nHeightSampleDensity": 2, "arAtlasTextures": [)" + atlas + "0}}, " + atlas + size + R"(}}], "arLines": [{"arSections": [
		{"nWidth": 32, "nHeight": 2, "arBakedLayers": [10, 11], "arBakedMaskTexturesInfo": [{"nTextureIndex": 0, "nXOffset": 0, "nWidth": 136}]},
		{"nWidth": 3, "nHeight": 2, "arBakedLayers": [12, 13], "arBakedMaskTexturesInfo": [{"nTextureIndex": 1, "nXOffset": 8, "nWidth": 24}]},
		{"nWidth": 2, "nHeight": 2, "arBakedLayers": [14], "arBakedMaskTexturesInfo": []}]}]})";
	const std::string marker = R"({"vecScale": [18.5, 1, 1]})";
	auto t = game::terrain_of(json::parse(hf.data(), hf.size()), json::parse(marker.data(), marker.size()), payload);
	CHECK(t.mask_w == 37 * 4 && t.mask_h == 2 * 4 && t.layers == (std::vector<int32_t>{10, 11, 12, 13, 14}));
	auto at = [&](int x, int y) { return t.layers[t.mask_ids[size_t(y * t.mask_w + x) * 4]]; };
	for (int y : {0, 7}) {
		CHECK(at(0, y) == 11 && at(63, y) == 11 && at(64, y) == 10 && at(127, y) == 10);
		CHECK(at(128, y) == 13 && at(131, y) == 13 && at(132, y) == 12 && at(139, y) == 12);
		CHECK(at(140, y) == 14 && at(147, y) == 14);
	}
	// a field of one layer and no mask at all is that layer
	const std::string one = R"({"nHeightSampleDensity": 2, "arAtlasTextures": [], "arLines": [{"arSections": [{"nWidth": 4, "nHeight": 3, "arBakedLayers": [15], "arBakedMaskTexturesInfo": []}]}]})";
	auto o = game::terrain_of(json::parse(one.data(), one.size()), json::parse(marker.data(), marker.size()), payload);
	CHECK(o.mask_w == 4 && o.mask_h == 3 && o.mask[0] == 255 && o.layers[o.mask_ids[0]] == 15);
	CHECK(o.clutter.empty());
	// W4g: what is strewn: two sections of 2 x 1 cells, their layers known to the field by other numbers
	Bytes strewn(6 * 14 * 2, 0);
	for (int k = 0; k < 6; ++k) {
		strewn[size_t(k * 14)] = 1 << 2 | 3, strewn[size_t(k * 14 + 4)] = uint8_t(200 + k);      // the first's second layer, biome 3
		strewn[size_t((6 + k) * 14 + 1)] = 0 << 2 | 1, strewn[size_t((6 + k) * 14 + 5)] = 90;     // the second's first layer, biome 1
		strewn[size_t((6 + k) * 14 + 2)] = 9 << 2, strewn[size_t((6 + k) * 14 + 6)] = 50;         // a layer it has not
	}
	const std::string two = R"({"nHeightSampleDensity": 2, "arAtlasTextures": [], "arLines": [{"arSections": [
		{"nWidth": 2, "nHeight": 1, "arBakedLayers": [15, 16], "arClutter": {"external_offset": 0, "external_size": 84}},
		{"nWidth": 2, "nHeight": 1, "arBakedLayers": [17], "arClutter": {"external_offset": 84, "external_size": 84}}]}]})";
	auto g = game::terrain_of(json::parse(two.data(), two.size()), json::parse(marker.data(), marker.size()), strewn);
	CHECK(g.samples_x == 5 && g.samples_y == 2 && g.clutter.size() == 5 * 2 * 8);
	CHECK(g.clutter[0] == (1 << 2 | 3) && g.clutter[4] == 200 && g.clutter[5 * 8 + 4] == 203);
	CHECK(g.clutter[4 * 8 + 1] == (2 << 2 | 1) && g.clutter[4 * 8 + 5] == 90 && g.clutter[4 * 8 + 6] == 0);
}

// W3k: the cube over the door of quest 496206's hideout holds the door, and not the ground a step before it.
static void test_box_holds() {
	game::SceneBlocker b;
	b.shape = 2, b.center = {2, 2, 2}, b.extent = {2, 2, 2};
	b.position = {-71.918f, 94.319f, 13.726f}, b.rotation = {0, 0, 0.167274f, 0.98591f}, b.scale = {0.8f, 0.8f, 0.8f};
	CHECK(b.box_holds({-71.31f, 96.956f, 14.226f}) && b.box_holds({-69.5f, 95.7f, 14}));
	CHECK(!b.box_holds({-71.918f, 98.6f, 14}) && !b.box_holds({-68.5f, 95.2f, 14}) && !b.box_holds({-71.31f, 96.956f, 18}));
	b.shape = 1;
	CHECK(!b.box_holds({-71.31f, 96.956f, 14.226f}));
}

static void test_nav_build() {
	std::vector<game::NavCell> cells(1);
	cells[0].id = 0x80800800u, cells[0].level = 0x80;
	cells[0].free.assign(64 * 64, ~uint64_t(1));
	cells[0].known.assign(64 * 64, ~uint64_t(0));
	auto box = [](float x, float y, float z, uint16_t flags) {
		game::CollisionMesh m;
		m.flags = 64;
		for (int i = 0; i < 8; ++i) m.vertices.push_back({i & 1 ? x : -x, i & 2 ? y : -y, i & 4 ? z : 0.0f});
		m.triangles = {{4, 5, 7}, {4, 7, 6}, {0, 1, 5}, {0, 5, 4}, {2, 7, 3}, {2, 6, 7}, {0, 6, 2}, {0, 4, 6}, {1, 3, 7}, {1, 7, 5}};
		m.game_flags.assign(m.triangles.size(), flags);
		return m;
	};
	std::map<int32_t, std::vector<game::CollisionMesh>> solids;
	solids[1] = {box(9, 0.6f, 4, 64), box(0.7f, 8, 3, 72)};
	solids[2] = {box(1.5f, 1.2f, 1.1f, 0), box(2, 2, 0.2f, 0)};
	solids[3] = {};
	auto scene = std::make_shared<game::SceneLayout>();
	scene->appearance = 1;
	game::SceneTerrain t;
	t.size_x = t.size_y = 40, t.density = 2, t.samples_x = t.samples_y = 81;
	t.raw.assign(81 * 81, 1.0f / game::terrain_unit);
	scene->terrains.push_back(t);
	for (int i = 0; i < 12; ++i) {
		game::SceneInstance in;
		in.appearance = i % 4 == 3 ? 3 : 2, in.actor = i == 5 ? 77 : -1, in.condition = i == 6 ? 9 : -1;
		in.position = {3.0f + float(i) * 2.3f, 20.0f - float(i), 0.4f * float(i % 3)};
		in.rotation = {0, 0, std::sin(float(i) * 0.3f), std::cos(float(i) * 0.3f)};
		scene->instances.push_back(in);
	}
	for (int i = 0; i < 3; ++i) {
		game::SceneBlocker b;
		b.shape = 1 + i % 2, b.condition = i == 2 ? 9 : 8;
		b.position = {6.0f + 5.0f * float(i), 6, 0.5f}, b.extent = {1, 1.5f, 2};
		if (i == 0) b.position[2] = 5;   // (a door over the open floor would have nothing to open)
		(i == 0 ? scene->passages : scene->blockers).push_back(b);
	}
	auto build = [&] {
		std::vector<game::NavChunk> chunks(3);
		chunks[0].scene = chunks[1].scene = 5, chunks[2].scene = 6;   // 6 cannot be read
		chunks[0].mask = {255, 0, 255, 255}, chunks[0].mask_w = chunks[0].mask_h = 2, chunks[0].mask_size = 32, chunks[0].mask_open = 77;
		chunks[1].position = {60, 3, 1}, chunks[1].rotation = {0, 0, 0.70710678f, 0.70710678f};
		game::NavSources src;
		src.cells = [&](int32_t s) { return s == 5 ? &cells : nullptr; };
		src.scene = [&](int32_t) { return scene; };
		src.collision = [&](int32_t a) -> const std::vector<game::CollisionMesh> & { return solids[a]; };
		src.condition = [](int32_t c) { return c != 9; };
		src.layers = [&](size_t) { return scene; };
		return game::NavBuild(std::move(chunks), std::move(src));
	};
	auto whole = build(), parts = build();
	CHECK(whole.step());
	int n = 0;
	while (!parts.step(1e-6) && n < 1000000) ++n;
	if (n <= 20) std::printf("nav build: %d stretches\n", n);
	CHECK(parts.done() && n > 20 && n < 1000);   // every stretch does some of the work
	CHECK(whole.failed == 1 && whole.closed == 32 * 32 && whole.blockers == 3 && whole.passages > 0 && whole.layer_obstacles > 0);
	{   // a placed body is solid within, turned and in a turned scene too, and nowhere else
		game::NavGrid g;
		const float q = 0.70710678f;
		CHECK(g.fill_placed(2, {0, 0, 1}, {3, 1, 1}, {10, 20, 0}, {0, 0, q, q}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}) == 12u * 4 * 4);
		CHECK(g.fill_placed(2, {0, 0, 1}, {3, 1, 1}, {10, 20, 0}, {0, 0, 0, 1}, {1, 1, 1}, {5, 5, 0}, {0, 0, q, q}) == 12u * 4 * 4);
		const size_t round = g.fill_placed(1, {0, 0, 0}, {5, 5, 5}, {0, 0, 0}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1});
		CHECK(round > 3000 && round < 3300);   // pi * 25 * 5 m3 at 8 a cubic metre
	}
	CHECK(whole.obstacles == parts.obstacles && whole.layer_obstacles == parts.layer_obstacles && whole.passages == parts.passages);
	auto a = whole.take(), b = parts.take();
	CHECK(a->columns() == b->columns() && a->floor_voxels == b->floor_voxels && a->obstacle_flags == b->obstacle_flags);
	CHECK(a->fingerprint() == b->fingerprint());
	CHECK(a->fingerprint() != game::NavGrid(cells).fingerprint());
	// A9h: what is there only to keep light out is neither drawn nor in the way
	CHECK(game::is_shadow_blocker("ShadowBlocker_Cube_4m") && game::is_shadow_blocker("Ambient_Light_Blocker_Directional"));
	CHECK(!game::is_shadow_blocker("UberKit_Cube_4m"));
	// A9p: a road's sheet fades by its mask, sampled to the colour's size
	CHECK(game::lies_softly("scene_def_gsoft_basic_vtex") && !game::lies_softly("scene_def_gbuff_basic") && !game::lies_softly("prop_gsoft_basic_dissolve"));
	CHECK(std::fabs(game::soft_distance(0.25f, 1) - 0.25f) < 1e-5f && std::fabs(game::soft_distance(0.25f, 0.5f) - 0.125f) < 1e-5f && game::soft_distance(0, 1) == 0);
	game::DrawMaterial road;
	game::RgbaImage fade;
	road.color.width = 2, road.color.height = 1, road.color.rgba = {9, 8, 7, 255, 6, 5, 4, 255};
	fade.width = 4, fade.height = 2, fade.rgba.assign(32, 200), fade.rgba[0] = 0;
	game::soft_sheet(road, fade);
	CHECK(road.alpha == game::AlphaMode::Blend && road.color.rgba == std::vector<uint8_t>({9, 8, 7, 0, 6, 5, 4, 200}));
	// A9q: a fog's sheet is written with the alpha of its vertices; a solid one and a road's sheet are not
	{
		game::Mesh sheet;
		sheet.material = 5, sheet.positions = {0, 0, 0, 1, 0, 0, 0, 1, 0}, sheet.indices = {0, 1, 2};
		auto text = [&](bool by_vertex, game::AlphaMode mode, float shown) {
			game::DrawMaterial d;
			d.alpha = mode, d.by_vertex = by_vertex, d.shown = shown;
			Bytes b = game::export_glb(game::Appearance(), {sheet}, {{5, d}});
			return std::string(b.begin(), b.end());
		};
		sheet.colors = {0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255};
		CHECK(!game::fades_by_vertex(sheet) && text(true, game::AlphaMode::Blend, -1).find("COLOR_0") == std::string::npos);
		sheet.colors[3] = 0;
		CHECK(game::fades_by_vertex(sheet));
		std::string fog = text(true, game::AlphaMode::Blend, 0.65f);
		CHECK(fog.find("COLOR_0") != std::string::npos && fog.find("sw_alpha") != std::string::npos);
		CHECK(fog.find(std::string("\xff\xff\xff\x00\xff\xff\xff\xff", 8)) != std::string::npos);   // white, only the alpha is the file's
		CHECK(text(false, game::AlphaMode::Blend, -1).find("COLOR_0") == std::string::npos && text(true, game::AlphaMode::Opaque, -1).find("COLOR_0") == std::string::npos);
		game::MaterialParams mp;
		mp.shader_name = "actor_transparent_pbr";
		CHECK(game::shown_of(mp) == -1);
	}
	// W6z: a wall across the ground shuts the way, unless its instance has no say in the ways
	solids[4] = {box(20, 0.6f, 4, 64)};
	for (bool no_ways : {false, true}) {
		auto one = std::make_shared<game::SceneLayout>();
		game::SceneInstance in;
		in.appearance = 4, in.no_ways = no_ways, in.position = {16, 16, 0};
		one->instances.push_back(in);
		std::vector<game::NavChunk> chunks(1);
		chunks[0].scene = 5;
		game::NavSources src;
		src.cells = [&](int32_t) { return &cells; };
		src.scene = [&](int32_t) { return one; };
		src.collision = [&](int32_t k) -> const std::vector<game::CollisionMesh> & { return solids[k]; };
		src.condition = [](int32_t) { return true; };
		game::NavBuild alone(std::move(chunks), std::move(src));
		alone.step();
		const bool way = !alone.take()->find_path({16, 5, 0.5f}, {16, 27, 0.5f}).empty();
		CHECK(way == no_ways);
	}
}

// A grid put together from its parts is the one laid whole: neighbouring chunks that overlap, whose walls and doors
// reach over the seams, with the world's layers over them; a chunk added, taken away, come back, a condition changed.
// W6v: a wall across the ground from edge to edge, and a traversal over it, one way.
static void test_nav_low_beam() {   // W6u2: a floor beam (eNavBehavior 0) that ends below the middle of a voxel does not fill it
	using namespace game;
	auto top = [](float z1, bool walked) {
		CollisionMesh m;
		for (float y : {0.1f, 3.9f})
			for (float z : {-0.24f, z1}) m.vertices.push_back({1.2f, y, z});
		m.triangles = {{0, 1, 2}, {1, 3, 2}};
		m.game_flags = {0, 0};
		const std::vector<CollisionMesh> one{m};
		NavGrid g;
		NavGrid::Laying l;
		CHECK(g.begin_obstacles_placed(l, one, {0, 0, 0}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}));
		l.walked = walked;
		g.lay(l);
		int z = -1;
		while (g.solid(2, 3, z + 1)) ++z;
		return z;   // the uppermost voxel it fills
	};
	CHECK(top(1.16f, false) == 2 && top(1.16f, true) == 1);
	CHECK(top(1.4f, false) == 2 && top(1.4f, true) == 2);
}

static void test_nav_yielding_plate() {   // W6z: a level plate nothing is drawn of, told to leave the ways alone, over stairs
	using namespace game;
	auto plate = [](float z) {
		CollisionMesh m;
		m.vertices = {{0, 0, z}, {4, 0, z}, {0, 4, z}, {4, 4, z}};
		m.triangles = {{0, 1, 2}, {1, 3, 2}};
		m.game_flags = {0, 0};
		return std::vector<CollisionMesh>{m};
	};
	auto stands = [&](float ground, bool yields, int z) {
		const auto low = plate(ground), high = plate(1.5f);
		NavGrid g;
		NavGrid::Laying under, l;
		CHECK(g.begin_obstacles_placed(under, low, {0, 0, 0}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}));
		g.lay(under);
		CHECK(g.begin_obstacles_placed(l, high, {0, 0, 0}, {0, 0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0, 0, 0, 1}));
		l.helper = true, l.yields = yields;
		g.lay(l);
		return g.standable(3, 3, z);
	};
	CHECK(stands(1.0f, false, 3) && !stands(1.0f, true, 3) && stands(1.0f, true, 2));   // a step under it: the step is the floor
	CHECK(!stands(0.5f, false, 3) && !stands(0.5f, true, 3));                              // more than a step: as before
	CHECK(stands(-9.0f, true, 3));                                                         // over nothing it is the floor
}

static void test_nav_links() {
	game::NavCell c;
	c.id = 0x80800800u, c.level = 0x80;
	for (int i = 0; i < 64 * 64; ++i) {
		const int d = i % 64 + i / 64;
		c.known.push_back(~uint64_t(0));
		c.free.push_back(d >= 60 && d < 68 ? 0 : ~uint64_t(0) << 4);   // the floor at 2 m
	}
	const std::vector<game::NavCell> cells{c};
	game::NavGrid g(cells);
	const std::array<float, 3> a{5.25f, 5.25f, 2}, b{25.25f, 25.25f, 2}, near_a{12.25f, 6.25f, 2};
	std::vector<game::NavGrid::Crossing> over;
	CHECK(g.find_path(a, b).empty());
	CHECK(g.find_path(a, b, 2000000, 0, nullptr, &over).empty());
	game::NavLink l;
	l.kind = 1, l.radius = 1, l.way = {{12.3f, 12.3f, 2.2f}, {15, 15, 2}, {19.3f, 19.3f, 1.8f}};
	g.add_link(l);
	CHECK(g.find_path(a, b).empty());   // only for one who asks for it
	for (int all = 0; all < 2; ++all) {
		if (all) g.stand_all();
		game::NavGrid::Found found;
		auto p = g.find_path(a, b, 2000000, 0, &found, &over);
		CHECK(found.reached && over.size() == 1);
		if (over.size() != 1) return;
		auto s = g.smooth(p, &over);
		const size_t at = over[0].at;
		CHECK(over.size() == 1 && over[0].link == 0 && at > 0 && at + 2 < s.size());
		CHECK(std::hypot(s[at][0] - 12.25f, s[at][1] - 12.25f) < 0.01f && std::hypot(s[at + 1][0] - 19.25f, s[at + 1][1] - 19.25f) < 0.01f);
		CHECK(std::hypot(s.back()[0] - b[0], s.back()[1] - b[1]) < 0.01f);
		CHECK(g.find_path(b, a, 2000000, 0, nullptr, &over).empty() && over.empty());   // no way back
		CHECK(!g.find_path(a, near_a, 2000000, 0, nullptr, &over).empty() && over.empty());
	}
	l.way = {{12.3f, 12.3f, 40}, {19.3f, 19.3f, 2}};   // no ground where it begins
	std::array<int, 3> from{}, to{};
	CHECK(!g.link_ends(l, from, to));
	// a shelf of nine places 1 m over the ground, right where it begins: the ground beside it is its beginning
	for (int y = 23; y <= 25; ++y)
		for (int x = 23; x <= 25; ++x) c.free[size_t(y) * 64 + x] = ~uint64_t(0) << 6;
	const std::vector<game::NavCell> shelf{c};
	game::NavGrid h(shelf);
	l.way = {{12.3f, 12.3f, 3}, {19.3f, 19.3f, 2}};
	h.add_link(l);
	CHECK(h.standable(24, 24, 6) && h.link_ends(l, from, to) && from[2] == 4 && to[2] == 4);
	CHECK(!h.find_path(a, b, 2000000, 0, nullptr, &over).empty() && over.size() == 1);
	// someone set down on the shelf stands beside it; where the shelf is all there is, nowhere
	CHECK(h.snap({12.25f, 12.25f, 3}, to, 6) && to[2] == 6 && h.settle({12.25f, 12.25f, 3}, to, 6) && to[2] == 4);
	CHECK(!h.settle({12.25f, 12.25f, 3}, to, 1));
	// a boss's door that stands in his hall, 4 m behind what shuts it: its way begins on the near side, not in the hall
	game::NavGrid door(cells);
	l.kind = game::TRAVERSAL_BOSS_DOOR, l.way = {{18.3f, 18.3f, 2}, {21.3f, 21.3f, 2}};
	CHECK(door.link_ends(l, from, to) && from[0] + from[1] < 60 && to[0] == 42 && to[1] == 42);
	door.add_link(l);
	CHECK(!door.find_path(a, b, 2000000, 0, nullptr, &over).empty() && over.size() == 1);
	CHECK(door.find_path(b, a, 2000000, 0, nullptr, &over).empty());
	// out of the hall by the same door: the same two places, the other way about
	{
		std::array<int, 3> in_from = from, in_to = to;
		auto out = l;
		out.kind = game::TRAVERSAL_BOSS_DOOR_OUT, std::reverse(out.way.begin(), out.way.end());
		CHECK(door.link_ends(out, from, to) && from == in_to && to == in_from);
		door.add_link(out);
		CHECK(!door.find_path(b, a, 2000000, 0, nullptr, &over).empty() && over.size() == 1);
	}
	l.way = {{27.3f, 27.3f, 2}, {25.3f, 25.3f, 2}};   // the near side is too far off
	CHECK(!door.link_ends(l, from, to));
}

// M18c: a piece's turn from its texel. The leaves of the gate 1247414 in the last frame, and the identity.
static void test_vat_turn() {
	auto near = [](const std::array<float, 4> &q, float x, float y, float z, float w) {
		return std::abs(std::abs(q[0] * x + q[1] * y + q[2] * z + q[3] * w) - 1.f) < 1e-3f;
	};
	const float none[3] = {0, 0, 0}, left[3] = {0, 0, 0.63134766f}, right[3] = {0, 0, -0.58105469f}, tilt[3] = {0.6f, 0, 0};
	CHECK(near(game::vat_turn(none, 0), 0, 0, 0, 1));
	CHECK(near(game::vat_turn(left, 0.5f), 0, 0, -0.7755f, 0.63135f));
	CHECK(near(game::vat_turn(right, 0.5f), 0, 0, 0.81386f, 0.58105f));
	CHECK(near(game::vat_turn(tilt, 0), 0, -0.6f, 0, 0.8f));  // about the texture's x: the model's y, the other way round
	CHECK(game::is_vat_rigid("prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_noAnim") && !game::is_vat_rigid("prop_def_gbuff_basic"));
}

// M18d: a soft body's rows a frame, from the run of zeros its first frame is, and the normal of its quaternion.
static void test_vat_soft() {
	std::vector<float> t(4 * 12 * 4, 0.f);  // 4 a row, 12 rows; 6 vertices: 2 rows a frame
	for (size_t i = 6; i < 48; ++i) t[i * 4] = 1.f;
	CHECK(game::vat_soft_rows(t.data(), 4, 12) == 2);
	CHECK(game::vat_soft_rows(t.data(), 4, 11) == 0);
	CHECK(game::vat_soft_rows(std::vector<float>(4 * 12 * 4, 0.f).data(), 4, 12) == 0);  // nothing moves
	const float half = std::sqrt(0.5f), none[4] = {0, 0, 0, 1}, x90[4] = {half, 0, 0, half}, y90[4] = {0, half, 0, half};
	auto near = [](std::array<float, 3> n, float x, float y, float z) { return std::abs(n[0] - x) + std::abs(n[1] - y) + std::abs(n[2] - z) < 1e-5f; };
	CHECK(near(game::vat_normal(none), 0, 0, 1));
	CHECK(near(game::vat_normal(x90), -1, 0, 0));  // (0, 0, 1) about x is (0, -1, 0): the model's -x
	CHECK(near(game::vat_normal(y90), 0, 1, 0));
	CHECK(game::is_vat_soft("prop_def_gbuff_basic_vertAnim_vat_soft_body_deformation_noAnim") && !game::is_vat_soft("prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic"));
}

static void test_nav_pieces() {
	unsigned seed = 7;
	auto rnd = [&](float a, float b) {
		seed = seed * 1103515245u + 12345u;
		return a + (b - a) * float((seed >> 16) & 0x7fff) / 32767.0f;
	};
	const int CHUNKS = 6;   // three by two, 32 m apart, of 40 m: 8 m lie over each other
	std::map<int32_t, std::vector<game::NavCell>> cells;
	std::map<int32_t, std::shared_ptr<const game::SceneLayout>> scenes;
	std::map<int32_t, std::vector<game::CollisionMesh>> solids;
	auto box = [](float x, float y, float z, uint16_t flags) {
		game::CollisionMesh m;
		m.flags = 64;
		for (int i = 0; i < 8; ++i) m.vertices.push_back({i & 1 ? x : -x, i & 2 ? y : -y, i & 4 ? z : 0.0f});
		m.triangles = {{4, 5, 7}, {4, 7, 6}, {0, 1, 5}, {0, 5, 4}, {2, 7, 3}, {2, 6, 7}, {0, 6, 2}, {0, 4, 6}, {1, 3, 7}, {1, 7, 5}};
		m.game_flags.assign(m.triangles.size(), flags);
		return m;
	};
	solids[1] = {box(6, 0.6f, 4, 64), box(0.7f, 5, 34, 72)};   // (the last over a level's edge at 32 m)
	solids[2] = {box(2.5f, 1.2f, 1.1f, 0), box(2, 2, 0.2f, 0)};
	auto things = [&](game::SceneLayout &s, float size, int n) {
		for (int i = 0; i < n; ++i) {
			game::SceneInstance in;
			float a = rnd(0, 3);
			in.appearance = 2, in.condition = i % 3 == 0 ? 9 : i % 3 == 1 ? 8 : -1;
			in.position = {rnd(-3, size + 3), rnd(-3, size + 3), rnd(-1, 3)}, in.rotation = {0, 0, std::sin(a), std::cos(a)};
			s.instances.push_back(in);
		}
		for (int i = 0; i < n; ++i) {
			game::SceneBlocker b;
			b.shape = 1 + i % 2, b.condition = i % 3 == 0 ? 9 : 8;
			b.position = {rnd(-2, size + 2), rnd(-2, size + 2), rnd(-1, 2)}, b.extent = {1, 1.5f, 2};
			(i % 2 ? s.passages : s.blockers).push_back(b);
			game::SceneTraversal t;
			t.kind = i % 8, t.condition = i % 3 == 0 ? 9 : 8, t.radius = 1;
			t.way = {b.position, {rnd(0, size), rnd(0, size), rnd(-1, 2)}};
			s.traversals.push_back(t);
		}
	};
	for (int s = 0; s < CHUNKS; ++s) {
		game::NavCell c;
		c.id = 0x80800800u, c.level = 0x80;
		for (int i = 0; i < 64 * 64; ++i) {
			int floor = 1 + int(rnd(0, 6));
			c.known.push_back(i % 7 == s ? 0 : ~uint64_t(0) >> (i % 5));
			c.free.push_back(~uint64_t(0) << floor);
		}
		cells[s] = {c};
		auto l = std::make_shared<game::SceneLayout>();
		l->appearance = 1;
		game::SceneTerrain t;
		t.size_x = t.size_y = 40, t.density = 2, t.samples_x = t.samples_y = 81;
		for (int i = 0; i < 81 * 81; ++i) t.raw.push_back(rnd(0.5f, 2.5f) / game::terrain_unit);
		l->terrains.push_back(t);
		things(*l, 40, 14);
		scenes[s] = l;
	}
	auto over = std::make_shared<game::SceneLayout>();
	things(*over, 100, 30);
	std::vector<std::shared_ptr<const game::SceneLayout>> layers{over};
	bool pauses = false, paused = false;   // a group's read gives up once before it is there
	bool nine = false;
	game::NavPieces pieces;
	auto build = [&](const std::vector<int> &which, bool whole) {
		std::vector<game::NavChunk> chunks;
		for (int s : which) {
			game::NavChunk c;
			c.scene = s, c.position = {float(s % 3) * 32, float(s / 3) * 32, float(s % 2)};
			if (s == 4) c.position = {72, 32, 0}, c.rotation = {0, 0, 0.70710678f, 0.70710678f};
			c.mask = {255, uint8_t(s % 2 ? 0 : 255), 255, 0}, c.mask_w = c.mask_h = 2, c.mask_size = 40, c.mask_open = 77;
			chunks.push_back(c);
		}
		game::NavSources src;
		src.cells = [&](int32_t s) { return s == 9 ? nullptr : &cells[s]; };
		src.scene = [&](int32_t s) { return scenes[s]; };
		src.collision = [&](int32_t a) -> const std::vector<game::CollisionMesh> & { return solids[a]; };
		src.condition = [&](int32_t c) { return c != 9 || nine; };
		src.layer_groups = layers.size();
		if (!layers.empty())
			src.layers = [&](size_t g) {
				if (pauses && (paused = !paused)) throw game::LayoutPause();
				return layers[g];
			};
		return game::NavBuild(std::move(chunks), std::move(src), whole ? nullptr : &pieces);
	};
	// builds both; the parts laid anew must be as many as `laid`
	auto alike = [&](const std::vector<int> &which, size_t laid, double ms = 0) {
		auto a = build(which, true), b = build(which, false);
		a.step();
		int n = 0;
		while (!b.step(ms) && n < 1000000) ++n;
		bool counts = a.obstacles == b.obstacles && a.layer_obstacles == b.layer_obstacles && a.closed == b.closed && a.blockers == b.blockers &&
					  a.passages == b.passages && a.failed == b.failed && a.skipped == b.skipped;
		auto x = a.take(), y = b.take();
		if (b.pieces_laid != laid) std::printf("nav pieces: %zu laid, %zu awaited\n", b.pieces_laid, laid);
		return counts && b.pieces_laid == laid && x->columns() > 0 && x->same(*y) && y->same(*x) && x->fingerprint() == y->fingerprint() &&
			   x->floor_voxels == y->floor_voxels && x->obstacle_flags == y->obstacle_flags;
	};
	CHECK(alike({0, 1, 3}, 4));              // three and the layers
	CHECK(alike({0, 1, 3}, 0));
	CHECK(alike({0, 1, 3, 4}, 1));           // one comes
	CHECK(alike({0, 1, 3, 4, 2}, 1, 1e-6));  // another, a stretch at a time
	CHECK(alike({1, 3, 4, 2}, 0));           // one goes: what it lay over shows again
	CHECK(alike({3, 4, 2, 5}, 1));           // one goes, one comes
	CHECK(alike({2, 5, 4, 3}, 0));           // in another order
	CHECK(alike({3, 4, 2, 5, 0}, 1));        // one that was there comes back
	CHECK(alike({3, 4, 9, 5}, 1));           // one that cannot be read
	CHECK(alike({3, 4, 9, 5}, 1));           // is tried again
	nine = true;
	CHECK(alike({3, 4, 5}, 4));              // a condition holds now: whatever asked for it is laid again
	CHECK(alike({3, 4, 5}, 0));
	{
		auto more = std::make_shared<game::SceneLayout>(), last = std::make_shared<game::SceneLayout>();
		things(*more, 100, 20), things(*last, 100, 20);
		layers.push_back(more);
		CHECK(alike({3, 4, 5}, 1));          // more layers: those there stay
		CHECK(alike({3, 4, 5}, 0));
		layers.push_back(last);
		CHECK(alike({3, 4, 5, 2}, 2, 1e-6));  // more and a chunk, a stretch at a time
		layers.pop_back(), layers.pop_back();
	}
	layers = {std::make_shared<game::SceneLayout>(*over)};
	CHECK(alike({3, 4, 5}, 1));              // other layers
	{
		layers = {over, layers[0]};
		auto whole = build({3, 4, 5}, true);
		whole.step();
		pauses = true;
		auto parts = build({3, 4, 5}, false);
		int n = 0;
		while (!parts.step(1000) && n < 100) ++n;
		pauses = false;
		CHECK(n == 2 && whole.take()->same(*parts.take()));   // each group's read gave up once
	}
	layers.clear();
	CHECK(alike({3, 4, 5}, 0));              // none
	CHECK(pieces.kept.size() == 3 && pieces.bytes() > 0);
	{
		auto b = build({3, 4, 0, 1}, false);   // dropped on its way
		for (int i = 0; i < 40; ++i) b.step(1e-6);
	}
	CHECK(alike({3, 4, 5}, 0));
	auto x = build({3, 4}, true), y = build({4, 3}, true);
	x.step(), y.step();
	CHECK(!x.take()->same(*y.take()));       // (the seams do tell the order)
	{   // a dungeon's tile: nothing of it further than 2 m outside its own rectangle
		game::NavGrid g;
		g.add(cells[0], {0, 0, 0}, {0, 0, 0, 1});
		const size_t all = g.columns();
		const size_t gone = g.keep_within({-2, -2}, {6, 4});
		CHECK(gone > 0 && gone < all && g.columns() == all - gone);
		CHECK(g.keep_within({-2, -2}, {6, 4}) == 0);
	}

	// the parts stored on the disk and read by another run
	namespace fs = std::filesystem;
	const fs::path top = fs::temp_directory_path() / "sw_nav_store_test";
	fs::remove_all(top);
	game::NavStore store;
	store.folder = (top / "one").u8string();
	game::NavPieces first, second;
	first.store = second.store = true;
	auto with = [&](const std::vector<int> &which, game::NavPieces *p) {
		std::vector<game::NavChunk> chunks;
		for (int s : which) {
			game::NavChunk c;
			c.scene = s, c.position = {float(s % 3) * 32, float(s / 3) * 32, float(s % 2)};
			c.mask = {255, uint8_t(s % 2 ? 0 : 255), 255, 0}, c.mask_w = c.mask_h = 2, c.mask_size = 40, c.mask_open = 77;
			chunks.push_back(c);
		}
		game::NavSources src;
		src.cells = [&](int32_t s) { return &cells[s]; };
		src.scene = [&](int32_t s) { return scenes[s]; };
		src.collision = [&](int32_t a) -> const std::vector<game::CollisionMesh> & { return solids[a]; };
		src.condition = [&](int32_t c) { return c != 9 || nine; };
		if (p) src.stored = [&](const game::NavChunk &c) { return store.read(c); };
		return game::NavBuild(std::move(chunks), std::move(src), p);
	};
	auto as_laid = [&](const std::vector<int> &which, size_t read, game::NavPieces &p) {
		auto a = with(which, nullptr), b = with(which, &p);
		a.step(), b.step();
		auto g = a.take(), h = b.take();
		return b.pieces_read == read && b.pieces_laid == which.size() - read && g->same(*h) && h->same(*g) && g->fingerprint() == h->fingerprint() && a.obstacles == b.obstacles &&
			   a.closed == b.closed && g->obstacle_flags == h->obstacle_flags && g->links() == h->links();
	};
	scenes[3] = std::make_shared<game::SceneLayout>();   // no condition is asked for this one
	CHECK(as_laid({0, 1, 3}, 0, first) && first.made.size() == 3);
	bool written = true, bytes_alike = true;
	for (auto &k : first.made) {
		written = store.write(*k) && written;
		auto r = store.read(k->chunk);
		bytes_alike = bytes_alike && r && game::nav_part_bytes(*r) == game::nav_part_bytes(*k) && !r->piece.keys.empty();
	}
	CHECK(written && bytes_alike);
	CHECK(as_laid({0, 1, 3}, 3, second) && second.made.empty());
	nine = !nine;                                        // a condition answers otherwise: those that asked it are laid
	second.clear();
	CHECK(as_laid({0, 1, 3}, 1, second) && second.made.size() == 2);
	nine = !nine;
	auto one = first.made[0]->chunk;
	one.mask[1] ^= 255;
	std::string why;
	CHECK(store.read(first.made[0]->chunk, &why) && why.empty() && !store.read(one, &why) && why == "another place, mask or layers");
	store.scenes_as = 5;
	CHECK(!store.read(first.made[0]->chunk));
	store.scenes_as = 0;
	if (game::NAV_STORE_BEFORE > 0) {   // W3n: a part of the revision before stands where the scene is as before, and is then marked anew; no other does
		const auto c = first.made[0]->chunk;
		const fs::path of = fs::u8path(store.folder) / store.file(c);
		auto as_former = [&]() {
			std::fstream f(of, std::ios::binary | std::ios::in | std::ios::out);
			f.seekp(4);
			f.write(reinterpret_cast<const char *>(&game::NAV_STORE_BEFORE), 4);
		};
		int asked = 0;
		bool as_before = false;
		as_former();
		CHECK(!store.read(c, &why) && why == "another revision");
		store.stands_as_before = [&](int32_t s) { return ++asked, s == c.scene && as_before; };
		CHECK(!store.read(c) && asked == 1);
		as_before = true;
		CHECK(store.read(c) && asked == 2 && store.read(c) && asked == 2);
		store.stands_as_before = nullptr;
		CHECK(store.read(c));
	} else {   // the last change touches every scene: no part of an older revision counts, whatever is said of its scene
		const auto c = first.made[0]->chunk;
		const fs::path of = fs::u8path(store.folder) / store.file(c);
		auto mark = [&](uint32_t revision) {
			std::fstream f(of, std::ios::binary | std::ios::in | std::ios::out);
			f.seekp(4);
			f.write(reinterpret_cast<const char *>(&revision), 4);
		};
		mark(game::NAV_STORE_REVISION - 1);
		store.stands_as_before = [](int32_t) { return true; };
		CHECK(!store.read(c, &why) && why == "another revision");
		store.stands_as_before = nullptr;
		mark(game::NAV_STORE_REVISION);
		CHECK(store.read(c));
	}
	// cut anywhere, or one byte otherwise: as if it were not there; written again, it is
	const fs::path at = fs::u8path(store.folder) / store.file(first.made[0]->chunk);
	std::vector<char> whole;
	{
		std::ifstream f(at, std::ios::binary);
		whole.assign(std::istreambuf_iterator<char>(f), {});
	}
	auto put = [&](const std::vector<char> &b) { std::ofstream(at, std::ios::binary | std::ios::trunc).write(b.data(), std::streamsize(b.size())); };
	bool refused = true;
	put({whole.begin(), whole.end() - 1});
	why.clear();
	CHECK(!store.read(first.made[0]->chunk, &why) && why == "cut or damaged");
	for (size_t n : {size_t(0), size_t(3), size_t(39), size_t(60), whole.size() / 2, whole.size() - 1}) {
		put({whole.begin(), whole.begin() + std::ptrdiff_t(n)});
		refused = refused && !store.read(first.made[0]->chunk);
	}
	for (size_t n : {size_t(0), size_t(5), size_t(10), size_t(20), size_t(30), size_t(50), whole.size() - 1}) {
		auto b = whole;
		b[n] = char(b[n] ^ 1);
		put(b);
		refused = refused && !store.read(first.made[0]->chunk);
	}
	CHECK(refused);
	auto body = game::nav_part_bytes(*first.made[0]);
	bool none = true;
	for (size_t n = 0; n < body.size(); n += 1 + body.size() / 300) none = none && !game::nav_part_of(body.data(), n);
	CHECK(none && store.write(*first.made[0]) && store.read(first.made[0]->chunk));
	// a condition made of others is told in full: its number is another in the next run
	{
		const int32_t stands = game::condition_stands(787432, 13), two = game::condition_and(game::condition_and(486212, stands), 5);
		CHECK((game::condition_told(stands) == std::vector<int32_t>{game::CONDITION_BOTH, -787432, 13}));
		CHECK(game::condition_told(two).size() == 7 && game::condition_from(game::condition_told(two)) == two);
		CHECK(game::condition_from({486212}) == 486212 && game::condition_from({game::CONDITION_BOTH, 5}) == 0 && game::condition_from({}) == 0);
		CHECK(game::foe_watched(787432, 13) && !game::foe_watched(787432, 14));
		// "counted" is the other way about
		const int32_t counted = game::condition_counted(787432, 13);
		CHECK(counted != stands);
		CHECK(game::condition_from(game::condition_told(counted)) == counted);
		auto k = *first.made[0];
		k.conditions[two] = false;
		auto b = game::nav_part_bytes(k);
		auto back = game::nav_part_of(b.data(), b.size());
		CHECK(back && back->conditions == k.conditions);
	}
	// the longest unused goes first, and nothing that is not ours
	std::ofstream(top / "one" / "a.txt") << "mine";
	fs::create_directories(top / "other");
	fs::copy_file(at, top / "other" / "7_0.navz");
	fs::last_write_time(top / "other" / "7_0.navz", fs::file_time_type::clock::now() - std::chrono::hours(48));
	std::ofstream(top / "one" / "9_0.navz.tmp") << "cut";
	const uint64_t sum = store.trim(~uint64_t(0));
	CHECK(!fs::exists(top / "one" / "9_0.navz.tmp") && fs::exists(top / "other" / "7_0.navz"));
	CHECK(store.trim(sum - 1) == sum - whole.size() && !fs::exists(top / "other" / "7_0.navz") && fs::exists(at));
	CHECK(store.trim(0) == 0 && !fs::exists(at) && fs::exists(top / "one" / "a.txt"));
	fs::remove_all(top);
}

// 10 M12: a UI style's optional fields flattened, bindable values taken as their value.
static void test_ui_style() {
	std::string t = R"({"__type":"UIStackPanelStyle","hParentStyle":{"snoUI":{"sno":3944},"szControlName":1706977219},
		"hOptionalUIControlFields":{"nLeft":{"value":40},"eHorizontalAnchoring":1,"bHorizontal":true,
		"hImageFrame":{"value":{"hImageHandle":2507514401}},"snoTiledStyle":{"value":{"sno":478976}},
		"rgbaTint":[255,0,0,255],"tMargins":{"flTop":12},"hTemplate":{"snoUI":1698080,"szControlName":3871624396}},
		"tFont":{"hOptionalUIControlFontFields":{"dwFontSize":{"value":24},"snoFont":1302}}})";
	auto v = sw::json::parse(t.data(), t.size());
	auto s = sw::game::ui_style_from(v);
	CHECK(s.type == "StackPanel");
	CHECK(s.num["nLeft"] == 40 && s.num["eHorizontalAnchoring"] == 1 && s.num["bHorizontal"] == 1);
	CHECK(s.num["dwFontSize"] == 24 && s.num["tMargins.flTop"] == 12);
	CHECK(s.images["hImageFrame"] == 2507514401u);
	CHECK(s.snos["snoTiledStyle"] == 478976 && s.snos["snoFont"] == 1302);
	CHECK(s.colors["rgbaTint"][0] == 1.0f && s.colors["rgbaTint"][1] == 0.0f);
	CHECK(s.parent_ui == 3944 && s.parent_hash == 1706977219u);
	CHECK(s.template_ui == 1698080 && s.template_hash == 3871624396u);
}

int ui_icons_test_run();

// A dungeon's rooms in the quest's order: one tile twice, each left by its own side, and a room alone in its pool
// that is called an entrance but is not the way in.
static void test_dungeon_rooms() {
	using namespace sw::dungeon;
	{
		sw::tables::DependencyTable dt;      // area 7 -> table 70 -> sets 1, 2 and table 71 (-> set 3); area 8 -> no set
		dt.refs = {{84, 70}, {84, 70}, {24, 1}, {24, 2}, {84, 71}, {24, 3}, {24, 9}};
		dt.entries = {{{22, 7}, 2, 0}, {{84, 70}, 3, 2}, {{84, 71}, 1, 5}, {{22, 8}, 1, 6}};
		auto sets = area_sets(dt);
		CHECK(sets.size() == 1 && sets[7] == (std::vector<int32_t>{1, 2}));
	}
	std::vector<Tile> tiles;
	auto add = [&](int32_t id, int mask, Role role, int32_t pool, bool must = false) {
		Tile t;
		t.id = id, t.name = "t" + std::to_string(id), t.mask = mask, t.role = role, t.pool = pool, t.must = must;
		tiles.push_back(t);
	};
	for (int m = 1; m < 16; ++m) add(100 + m, m, Role::Filler, 1);
	for (int m : {1, 2, 4, 8}) add(200 + m, m, Role::Entrance, 2);
	add(300, 3, Role::Poi, 3), add(301, 12, Role::Poi, 3);
	add(400, 4, Role::Entrance, 4, true);
	need_tiles(tiles, {300, 301});
	{   // a world that is a plan alone: its one room, and fillers round it; two rooms that meet; two that do not

		auto lay = [&](std::vector<int> masks, Role role = Role::Poi) {
			std::vector<Tile> w = tiles;
			for (size_t k = 0; k < masks.size(); ++k) {
				Tile t;
				t.id = 900 + int32_t(k), t.name = "deck", t.mask = masks[k], t.role = role, t.pool = 9, t.plan = true;
				w.push_back(t);
			}
			Tile f;
			f.id = 950, f.name = "sea_FILLER", f.role = Role::Perimeter, f.pool = 10;
			w.push_back(f);
			Layout l = Generator(w, Params()).run(1);
			size_t rooms = 0;
			for (auto &q : l.placed) rooms += w[q.tile].role != Role::Perimeter;
			return std::pair(l.ok && !l.notes.empty() && l.notes.back() == "the plan alone", rooms);
		};
		CHECK(lay({5}) == std::pair(true, size_t(1)));
		CHECK(lay({1, 2}) == std::pair(true, size_t(2)));
		CHECK(!lay({1, 4}).first);
		CHECK(!lay({1}, Role::Entrance).first);
	}
	{   // a plan told by who stands on it: a room with an opening to y-, two cells under it
		std::vector<Tile> w;
		auto one = [&](int32_t id, int mask, bool plan, int32_t set) {
			Tile t;
			t.id = id, t.name = "city", t.mask = mask, t.pool = plan ? 1 : 2, t.plan = plan, t.set = set;
			w.push_back(t);
		};
		one(1, 8, true, 7), one(2, 6, true, 7), one(3, 1, false, 7), one(4, 6, false, 7), one(5, 2, false, 7), one(6, 9, false, 7), one(7, 1, false, 8);
		std::vector<Stands> all = {{0, -1, 1, 0, 0.8f}, {0, -1, 3, 0, 0.85f}, {0, -1, 4, 0, 0.95f}, {1, -1, 2, -0.5f, 0.7f}, {1, -1, 4, 0, 0.65f}, {3, -3, 1, 0, 0.3f}};
		auto told = Generator::told_by(all, w);
		CHECK(told.size() == 2 && told[0].tile == 1 && told[1].tile == 2);   // the plan's own before another as good; (1, -1) has no opening to a wall; few stand in (3, -3)
		Params q;
		int asked = 0;
		q.told = [&] { ++asked; return Told{0, told}; };
		Layout l = Generator(w, q).run(3);
		CHECK(l.ok && asked == 1 && l.placed.size() == 3 && l.bad_joints == 0 && l.open_exits == 0);
		CHECK(l.height.at(2) == -0.5f && !l.notes.empty() && l.notes.back() == "the plan by who stands on it: 2 tiles");
		q.told = [&] { return Told{0, {told[0]}}; };      // (what its second opening leads to is added, of the same set)
		l = Generator(w, q).run(3);
		CHECK(l.ok && l.placed.size() == 3 && w[l.placed[2].tile].id == 3 && l.open_exits == 0);
	}
	Params p;
	p.rooms = {{300, 0, 1, 1}, {300, 0, 1, 2}, {301, 0, 8, 3}, {400, 0, 0, 4}};
	for (uint64_t seed = 1; seed <= 8; ++seed) {
		Layout l = Generator(tiles, p).run(seed);
		CHECK(l.ok && l.bad_joints == 0 && l.open_exits == 0);
		CHECK(!l.notes.empty() && l.notes.back() == "mode: full");
		CHECK(tiles[l.placed[0].tile].pool == 2 && l.placed[0].variant == 0);
		std::map<int, int> count, scene;
		for (auto &pl : l.placed)
			if (pl.variant) ++count[pl.variant], scene[pl.variant] = tiles[pl.tile].id;
		CHECK(count.size() == 4 && count[1] == 1 && count[2] == 1 && count[3] == 1 && count[4] == 1);
		CHECK(scene[1] == 300 && scene[2] == 300 && scene[3] == 301 && scene[4] == 400);
	}
	// three rooms with ways to all sides on one path: ways are opened for them; a room that is all there is carries its number
	{
		std::vector<Tile> cairn;
		for (auto &t : tiles)
			if (t.pool <= 2) cairn.push_back(t);
		Params q;
		for (int k = 0; k < 3; ++k) {
			Tile t;
			t.id = 700 + k, t.name = "r", t.mask = 15, t.role = Role::Poi, t.pool = 10 + k, t.must = true;
			cairn.push_back(t);
			q.rooms.push_back({700 + k, 0, 0, k + 1});
		}
		for (uint64_t seed = 1; seed <= 8; ++seed) {
			Layout l = Generator(cairn, q).run(seed);
			std::set<int> stand;
			for (auto &pl : l.placed)
				if (pl.variant && cairn[pl.tile].id == 699 + pl.variant) stand.insert(pl.variant);
			CHECK(l.ok && l.bad_joints == 0 && l.open_exits == 0 && stand.size() == 3);
		}
		// floor under what a room's layer has beyond it
		q.rooms[1].beside = {{3, 0}, {3, 1}, {-2, 2}};
		for (uint64_t seed = 1; seed <= 8; ++seed) {
			Layout l = Generator(cairn, q).run(seed);
			CHECK(l.ok && l.bad_joints == 0 && l.open_exits == 0);
			for (auto &pl : l.placed)
				if (pl.variant == 2)
					for (auto &b : q.rooms[1].beside) CHECK(l.cell_owner.count({pl.i + b.first, pl.j + b.second}) == 1);
		}
		// a big room whose place beside it is known, and of several layouts the one liked most
		{
			std::vector<Tile> halls = cairn;
			Tile t;
			t.id = 710, t.name = "hall", t.w = 2, t.h = 2, t.mask = 2, t.role = Role::Poi, t.pool = 20;
			halls.push_back(t);
			Params h = q;
			h.halls = {{-5, 1, halls.size() - 1, 0, 1}}, h.halls_of = 2, h.looks = 6;
			int asked = 0;
			h.liked = [&](const Layout &) { return ++asked == 3 ? 0.8f : 0.5f; };
			Layout l = Generator(halls, h).run(5);
			std::map<int, Placed> by;
			for (auto &pl : l.placed)
				if (halls[pl.tile].id >= 700) by[halls[pl.tile].id] = pl;
			CHECK(l.ok && l.bad_joints == 0 && l.open_exits == 0 && asked == 6 && by.size() == 4);
			CHECK(by[701].i == 0 && by[701].j == 0 && by[701].variant == 2 && by[710].i == -5 && by[710].j == 1);
			CHECK(l.notes.back() == "80% of its rooms' things on a floor");
			for (auto &b : h.rooms[1].beside) CHECK(l.cell_owner.count({b.first, b.second}) == 1);
		}
		// a town's pool without a dead end or a straight way: laid all the same, its ways closed in rings
		std::vector<Tile> town;
		for (auto &t : cairn)
			if (t.id == 700 || t.id == 201 || (t.pool == 1 && t.exits() > 1 && t.mask != 3 && t.mask != 12)) town.push_back(t);
		Params open;
		open.rooms = {{700, 0, 0, 1}};
		for (uint64_t seed = 1; seed <= 4; ++seed) {
			Layout l = Generator(town, open).run(seed);
			CHECK(l.ok && l.notes.back() == "mode: ways led into one another" && l.bad_joints == 0 && l.open_exits == 0);
			CHECK(std::count_if(l.placed.begin(), l.placed.end(), [](const Placed &p) { return p.variant == 1; }) == 1);
		}
		Tile hall;
		hall.id = 800, hall.w = hall.h = 5, hall.mask = 6, hall.role = Role::Boss, hall.must = true;
		Params one;
		one.rooms = {{800, 0, 0, 1}};
		Layout l = Generator({hall}, one).run(1);
		CHECK(l.ok && l.placed.size() == 1 && l.placed[0].variant == 1);
	}
	// a named one of a pool of entrances: the way in, wherever the quest names it; the far end when he leaves by it
	{
		Params q;
		q.rooms = {{300, 0, 0, 1}, {204, 0, 0, 2}};
		for (bool far : {false, true}) {
			q.rooms[1].far = far;
			std::vector<Tile> its(tiles.begin(), tiles.begin() + 21);
			for (auto &t : its) t.must = false;
			need_tiles(its, {300, 204});
			for (uint64_t seed = 1; seed <= 8; ++seed) {
				Layout l = Generator(its, q).run(seed);
				size_t at = 0;
				for (size_t n = 0; n < l.placed.size(); ++n)
					if (l.placed[n].variant == 2) at = n;
				CHECK(l.ok && l.placed[at].variant == 2 && its[l.placed[at].tile].id == 204 && (at > 0) == far);
				CHECK(its[l.placed[0].tile].pool == 2);
				if (far) CHECK(std::abs(l.placed[at].i) + std::abs(l.placed[at].j) > 1);
			}
		}
	}
	// rooms that are parts of one place, with no tiles between them (522988): put together by the openings that meet; one that
	// fits none is left out, and where none fit one stands alone
	{
		auto room = [](int32_t id, int mask, int w, int h, std::array<int, 4> seg) {
			Tile t;
			t.id = id, t.name = "p" + std::to_string(id), t.mask = mask, t.w = w, t.h = h, t.exit_seg = seg, t.pool = id, t.must = true;
			return t;
		};
		std::vector<Tile> place{room(1, 5, 2, 1, {0, 0, 0, 1}), room(2, 8, 2, 2, {0, 0, 1, 0}), room(3, 2, 3, 3, {0, 2, 0, 0})};
		Params q;
		q.rooms = {{3, 0, 0, 1}};
		for (uint64_t seed = 1; seed <= 8; ++seed) {
			Layout l = Generator(place, q).run(seed);
			std::map<int32_t, std::pair<int, int>> at;
			for (auto &pl : l.placed) at[place[pl.tile].id] = {pl.i, pl.j};
			CHECK(l.ok && l.placed.size() == 3 && l.joints == 4 && l.open_exits == 0 && l.bad_joints == 0);
			CHECK(at[2].first == at[1].first && at[2].second == at[1].second + 1 && at[3].first == at[1].first - 3 && at[3].second == at[1].second - 2);
		}
		place.push_back(room(4, 8, 1, 1, {0, 0, 0, 0})), place.back().mask = 15;
		CHECK(Generator(place, q).run(1).placed.size() == 3);
		place.erase(place.begin());
		Layout l = Generator(place, q).run(1);
		CHECK(l.ok && l.placed.size() == 1 && place[l.placed[0].tile].id == 3 && l.placed[0].variant == 1);
	}
	// three rooms with an exit on every side: the ways the path has not at them are opened
	{
		std::vector<Tile> cross(tiles.begin(), tiles.begin() + 19);
		for (int32_t id : {700, 701, 702}) {
			Tile t;
			t.id = id, t.name = "x" + std::to_string(id), t.mask = 15, t.role = Role::Poi, t.pool = id, t.must = true;
			cross.push_back(t);
		}
		Params q;
		q.rooms = {{700, 0, 0, 1}, {701, 0, 0, 2}, {702, 0, 0, 3}};
		for (uint64_t seed = 1; seed <= 8; ++seed) {
			Layout l = Generator(cross, q).run(seed);
			std::set<int> stand;
			for (auto &pl : l.placed) stand.insert(pl.variant);
			CHECK(l.ok && l.bad_joints == 0 && l.open_exits == 0 && stand.size() == 4);
		}
	}
	// two sets of tiles, each in a part of its own: they meet in the tile made for it, on its right sides, or not at all;
	// a room one comes to by a portal alone stands by itself
	{
		std::vector<Tile> two;
		auto put = [&](int32_t id, int mask, Role role, int32_t set) {
			Tile t;
			t.id = id, t.name = "s" + std::to_string(id), t.mask = mask, t.role = role, t.pool = set, t.set = set;
			two.push_back(t);
		};
		for (int m = 1; m < 16; ++m) put(100 + m, m, Role::Filler, 1), put(200 + m, m, Role::Filler, 2);
		for (int m : {1, 2, 4, 8}) put(300 + m, m, Role::Entrance, 1), put(400 + m, m, Role::Arena, 2);
		put(500, 15, Role::Poi, 2);
		for (int m : {3, 12}) {
			put(600 + m, m, Role::Filler, 0);
			two.back().joins = true;
			two.back().exit_set = m == 3 ? std::array<int32_t, 4>{1, 2, 0, 0} : std::array<int32_t, 4>{0, 0, 1, 2};
		}
		for (uint64_t seed = 1; seed <= 8; ++seed) {
			Params q;
			q.rooms = {{500, 0, 0, 1, true}};
			Layout l = Generator(two, q).run(seed);
			int joins = 0, alone = 0;
			for (auto &pl : l.placed) joins += two[pl.tile].joins, alone += two[pl.tile].id == 500 && pl.variant == 1;
			CHECK(l.ok && l.seams == 0 && joins == 1 && alone == 1 && l.zone.size() > 0);
			CHECK(sw::dungeon::set_name("zzCUT_Tileset_ProtoDun_Sewer") == "ProtoDun_Sewer" && sw::dungeon::set_name("Tileset_DGN_Cave") == "Cave" &&
				  sw::dungeon::set_name("DEBUG_Tileset_UberDungeon").empty() && sw::dungeon::set_name("Ambient").empty());
			std::vector<Tile> bare(two.begin(), two.end() - 2);
			Layout b = Generator(bare, Params()).run(seed);
			CHECK(b.ok && b.seams == 2);   // (one meeting, counted from both sides)
		}
	}
	// a small pool with no corridor for some ways, one of its few the quest's room (600744, the Hungering Swamp): its rooms
	// stand all the same, the ways led into one another
	{
		std::vector<Tile> swamp;
		auto put = [&](int32_t id, int mask, Role role, int w = 1, int h = 1) {
			Tile t;
			t.id = id, t.name = "w" + std::to_string(id), t.mask = mask, t.role = role, t.w = w, t.h = h, t.pool = role == Role::Poi ? id : int(role) + 1;
			swamp.push_back(t);
		};
		for (int m : {1, 5, 6, 8, 9, 10, 13, 14, 15}) put(100 + m, m, Role::Filler);
		put(200, 8, Role::Entrance), put(301, 1, Role::Arena), put(304, 4, Role::Arena);
		put(400, 7, Role::Poi, 2, 2), put(401, 1, Role::Poi, 3, 2);
		Params q;
		q.rooms = {{301, 0, 0, 1}, {106, 0, 0, 2}, {400, 0, 0, 3}, {401, 1, 0, 4}};
		need_tiles(swamp, {301, 106, 400, 401});
		for (uint64_t seed = 1; seed <= 8; ++seed) {
			Layout l = Generator(swamp, q).run(seed);
			std::set<int> stand;
			for (auto &pl : l.placed) stand.insert(pl.variant);
			CHECK(l.ok && l.bad_joints == 0 && l.open_exits == 0 && stand.size() == 5);
		}
	}
	// three sets that the dungeon's own rooms ask for, two of them of one kind, and a tile that joins two along x alone, the
	// swamp short of corridors (587909): the sets meet once without a tile made for it at the least, twice at the most here,
	// and nowhere are they mixed
	{
		std::vector<Tile> three;
		auto put = [&](int32_t id, int mask, Role role, int32_t set, bool must = false) {
			Tile t;
			t.id = id, t.name = "z" + std::to_string(id), t.mask = mask, t.role = role, t.pool = must ? id : set, t.set = set, t.must = must;
			t.kind = set == 3 ? 9 : 7;   // (1 and 2: a crypt and a flooded crypt; 3: a swamp)
			three.push_back(t);
		};
		for (int m = 1; m < 16; ++m) put(100 + m, m, Role::Filler, 1), put(200 + m, m, Role::Filler, 2);
		for (int m : {1, 2, 5, 6, 8, 9, 10, 12, 13, 14, 15}) put(300 + m, m, Role::Filler, 3);
		for (int m : {1, 2, 4, 8}) put(400 + m, m, Role::Entrance, 1);
		put(500, 2, Role::Poi, 1, true), put(501, 10, Role::Poi, 2, true), put(502, 2, Role::Poi, 3, true);
		put(600, 3, Role::Filler, 0);
		three.back().joins = true, three.back().kind = 0;
		three.back().exit_set = {2, 3, 0, 0};
		Params q;
		q.rooms = {{500, 0, 0, 1}, {310, 0, 0, 2}, {502, 0, 0, 3}};
		need_tiles(three, {310});
		CHECK(Generator(three, q).least_seams() == 1);
		for (uint64_t seed = 1; seed <= 12; ++seed) {
			Layout l = Generator(three, q).run(seed);
			std::set<int> stand;
			for (auto &pl : l.placed) stand.insert(pl.variant);
			CHECK(l.ok && l.bad_joints == 0 && l.open_exits == 0 && stand.size() == 4);
			CHECK(l.seams <= 4 && l.strange <= l.seams);
			for (auto &n : l.notes) CHECK(n != "sets mixed");
			Params off = q;
			off.share_out = false;   // (the rule turned off: as it was, more meetings)
			CHECK(Generator(three, off).run(seed).seams >= l.seams);
		}
		// with tiles for the other two as well no such meeting has to be
		put(601, 12, Role::Filler, 0), three.back().joins = true, three.back().exit_set = {0, 0, 1, 2};
		put(602, 3, Role::Filler, 0), three.back().joins = true, three.back().exit_set = {1, 2, 0, 0};
		CHECK(Generator(three, q).least_seams() == 0);
		for (uint64_t seed = 1; seed <= 12; ++seed) {
			Layout l = Generator(three, q).run(seed);
			CHECK(l.ok && l.bad_joints == 0 && l.open_exits == 0 && l.seams <= 4);
		}
	}
	CHECK(sw::game::scene_sno(sw::game::scene_variant(613442, 2)) == 613442 && sw::game::variant_of(sw::game::scene_variant(613442, 2)) == 2);
	CHECK(sw::game::scene_sno(-1) == -1 && sw::game::variant_of(-1) == 0);
}

// A callback's count in a condition: in its own step alone, and by the comparison asked for.
static void test_condition_callbacks() {
	auto holds = [](const char *text, const game::QuestProgress &p) { return game::condition_tree_holds(json::parse(text, std::strlen(text)), p); };
	{	// a variable of the server's is not set, and one asked not to be holds
		const char *unset = R"({"__type":"AllLogicSubcondition","arConditions":[{"__type":"GameVariableIsSetSubcondition","bNegate":1},{"__type":"PrivateGameSubcondition"}]})";
		CHECK(holds(unset, {}));
		game::QuestProgress shared;
		shared.open_to_all = true;
		const char *ours = R"({"__type":"PrivateGameSubcondition"})", *all = R"({"__type":"PublicGameSubcondition"})";
		CHECK(!holds(unset, shared) && holds(ours, {}) && !holds(ours, shared) && !holds(all, {}) && holds(all, shared));
		CHECK(!holds(R"({"__type":"PublicGameSubcondition","bNegate":1})", shared));
		CHECK(!holds(R"({"__type":"GameVariableIsSetSubcondition","bNegate":0})", {}));
		CHECK(holds(R"({"__type":"PlayerVariableIsSetSubcondition","bNegate":1})", {}));
	}
	{	// what one who plays alone never has about him, and the season he is told to play in
		CHECK(holds(R"({"__type":"ActiveSubzoneModifierSubcondition","bNegate":1})", {}));
		CHECK(!holds(R"({"__type":"ActiveSubzoneModifierSubcondition","bNegate":0})", {}));
		const char *other = R"({"__type":"SeasonSubcondition","bNegate":1,"eComparisonOp":0,"snoSeason":{"sno":9}})";
		const char *that = R"({"__type":"SeasonSubcondition","bNegate":0,"eComparisonOp":0,"snoSeason":{"sno":4}})";
		game::QuestProgress in;
		CHECK(!holds(other, in) && !holds(that, in));   // not told: undecided
		in.season = 4;
		CHECK(holds(other, in) && holds(that, in));
		in.season = 9;
		CHECK(!holds(other, in) && !holds(that, in));
		size_t unknown = 0;   // what is not known stays so, negated or not
		const char *cache = R"({"__type":"PlayerHasFoundHiddenCacheSubcondition","bNegate":1})";
		CHECK(!game::condition_tree_holds(json::parse(cache, std::strlen(cache)), {}, &unknown) && unknown == 1);
	}
	const char *had = "{\"__type\": \"QuestCallbackSubcondition\", \"bNegate\": 0, \"snoQuest\": 7, \"nStepUID\": 3, \"nCallbackUID\": 9, \"eComp\": 0, \"nCount\": 1}";
	const char *none = "{\"__type\": \"QuestCallbackSubcondition\", \"bNegate\": 0, \"snoQuest\": 7, \"nStepUID\": 3, \"nCallbackUID\": 9, \"eComp\": 2, \"nCount\": 1}";
	const char *yet = "{\"__type\": \"QuestCallbackSubcondition\", \"bNegate\": 1, \"snoQuest\": 7, \"nStepUID\": 3, \"nCallbackUID\": 9, \"eComp\": 0, \"nCount\": 1}";
	game::QuestProgress p;
	CHECK(!holds(had, p) && !holds(none, p) && holds(yet, p));
	p.quests[7] = {2, 3};
	CHECK(!holds(had, p) && holds(none, p) && holds(yet, p));
	p.counts[7][9] = 1;
	CHECK(holds(had, p) && !holds(none, p) && !holds(yet, p));
	p.quests[7] = {2, 4};
	CHECK(!holds(had, p) && !holds(none, p) && holds(yet, p));
	std::string campaign = yet;   // the campaign's own kind (2402788) is read alike, not left unknown
	campaign.replace(campaign.find("Quest"), 5, "Campaign");
	CHECK(holds(campaign.c_str(), p));
	p.quests[7] = {2, 3};
	CHECK(!holds(campaign.c_str(), p));
	p.quests[7] = {2, 4};
	// at least so many of a list
	const std::string three = R"("arConditions": [{"__type": "QuestSubcondition", "snoQuest": 7, "eState": 2, "nStepUID": 3}, {"__type": "QuestSubcondition", "snoQuest": 7, "eState": 2, "nStepUID": 4}, {"__type": "QuestPartyWideSubcondition", "snoQuest": 7, "eState": 2, "nStepUID": -1}])";
	auto least = [&](const char *n) { return "{\"__type\": \"AtLeastLogicSubcondition\", \"nMinimum\": " + std::string(n) + ", " + three + "}"; };
	CHECK(holds(least("0").c_str(), p) && holds(least("1").c_str(), p) && holds(least("2").c_str(), p) && !holds(least("3").c_str(), p));
	// a step of a quest that is done says nothing
	const char *done = R"({"__type": "QuestSubcondition", "snoQuest": 7, "eState": 3, "nStepUID": 3, "eStepComparison": 0})";
	CHECK(!holds(done, p));
	p.quests[7] = {3, -1};
	CHECK(holds(done, p));
	// "may be begun" beside "not done" holds till the quest is done; alone, or beside "not under way", only before it begins
	const std::string may = R"({"__type": "QuestSubcondition", "snoQuest": 7, "eState": 1, "nStepUID": -1})";
	const std::string undone = R"({"__type": "QuestSubcondition", "bNegate": 1, "snoQuest": 7, "eState": 3, "nStepUID": -1})";
	const std::string idle = R"({"__type": "QuestSubcondition", "bNegate": 1, "snoQuest": 7, "eState": 2, "nStepUID": -1})";
	auto every = [&](const std::string &list) { return "{\"__type\": \"AllLogicSubcondition\", \"arConditions\": [" + list + "]}"; };
	const std::string pair = every(undone + ", " + may), lone = every(may), early = every(may + ", " + undone + ", " + idle);
	CHECK(!holds(pair.c_str(), p));
	p.quests[7] = {2, 4};
	CHECK(holds(pair.c_str(), p) && !holds(lone.c_str(), p) && !holds(early.c_str(), p));
	p.quests[7] = {1, -1};
	CHECK(holds(pair.c_str(), p) && holds(lone.c_str(), p) && holds(early.c_str(), p));
	p.quests.erase(7);
	CHECK(!holds(pair.c_str(), p));
	CHECK(game::callback_watched(7, 9) && !game::callback_watched(7, 8));
	CHECK(game::compares(3, 5, 3) && !game::compares(3, 3, 3) && game::compares(2, 1, 3) && game::compares(3, 4, 3));
}

// A map that does not reach a tile's exit: that end is left to the cells; one with nothing open closes nothing.
static void test_open_unmapped() {
	std::vector<uint8_t> m(8 * 32, 0), none = m;
	for (int r = 24; r < 32; ++r)
		for (int c = 2; c < 6; ++c) m[size_t(r * 8 + c)] = 200;
	auto a = m, b = m, c = m;
	game::NavGrid::open_unmapped(a, 8, 32, 96, 32, 15, 77);   // 72 m free at x-, 8 m at the sides
	CHECK(a[0] == 255 && a[23 * 8 + 7] == 255 && a[24 * 8] == 0 && a[24 * 8 + 3] == 200);
	game::NavGrid::open_unmapped(b, 8, 32, 96, 32, 14, 77);   // no exit there
	CHECK(b == m);
	game::NavGrid::open_unmapped(c, 8, 32, 32, 32, 2, 77);
	CHECK(c == m);
	game::NavGrid::open_unmapped(none, 8, 32, 96, 32, 0, 77);
	CHECK(none == std::vector<uint8_t>(8 * 32, 255));
}

int main() {
	test_open_unmapped();
	test_condition_callbacks();
	test_blte();
	test_config();
	test_hash();
	test_tvfs_fragments();
	try {
		test_json();
		test_records();
		test_bcn();
		test_texts();
		test_appearance();
		test_animation();
		test_attachments();
		test_scenes();
		test_navigation();
		test_pathfind();
		test_terrain_masks();
		test_box_holds();
		test_nav_build();
		test_nav_low_beam();
	test_nav_yielding_plate();
		test_nav_links();
		test_vat_turn();
		test_vat_soft();
		test_nav_pieces();
		test_ui_style();
		test_dungeon_rooms();
	} catch (const std::exception &e) {
		++failures;
		std::cerr << "record tests threw: " << e.what() << "\n";
	}
	try {
		test_storage();
		test_sno_store_threads();
	} catch (const std::exception &e) {
		++failures;
		std::cerr << "test_storage threw: " << e.what() << "\n";
	}
	failures += ui_icons_test_run();
	std::cout << checks << " checks, " << failures << " failed\n";
	return failures ? 1 : 0;
}
