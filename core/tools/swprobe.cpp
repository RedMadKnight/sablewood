// swprobe: checks the readers on a real game folder and dumps what they see.
//
//   swprobe <game_dir> info
//   swprobe <game_dir> roots [limit]          root manifest without nested manifests
//   swprobe <game_dir> ls [prefix] [limit]
//   swprobe <game_dir> cat <path> <out_file>
//   swprobe <game_dir> where <path>           index entries of the spans and their first raw bytes
//   swprobe <game_dir> verify [count]         decode files spread over the whole storage
//   swprobe <game_dir> toc [group]            CoreTOC: counts per group, or one group's entries
//   swprobe <game_dir> sno <id>               header and part sizes of one SNO
//   swprobe <game_dir> record <id> <defs.json>         one record as JSON
//   swprobe <game_dir> records <defs.json> [per_group] read records of every group, report failures
//   swprobe <game_dir> fields <group> <defs.json> [names not to read]   what the records of a group fill their fields with
//   swprobe <game_dir> texture <id> <defs.json> <out_prefix>   decode a texture's stored levels to PNG
//   swprobe <game_dir> textures <defs.json> [count] [out_dir]   decode a sample of textures, report by format
//                                                (SW_TEXFMT=<format name>: only that format)
//   swprobe <game_dir> text <id> <defs.json>       texts of a SNO (its string list) or of a string list
//   swprobe <game_dir> texts <defs.json> [count]   check label hashes and the string list naming rule
//   swprobe <game_dir> balance <defs.json> [gbid|name]   read all GameBalance tables; show a row
//   swprobe <game_dir> links <id> <defs.json>      the SNOs and balance rows a record points at
//   swprobe <game_dir> graph <defs.json> [per_group] [edges.tsv]   build the link graph, check targets
//   (SW_LOCALE=<locale> chooses the texts, e.g. plpl)
//   swprobe <game_dir> model <id> <defs.json> <out_prefix> [lod] [look]   appearance to .glb and preview .png
//   swprobe <game_dir> models <defs.json> [count] [out_dir]   read a sample of appearances, report, previews
//
// It only reads. Nothing in the game folder is written.
#include <fstream>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <chrono>
#include <functional>
#include <iostream>
#include <set>
#include <sstream>
#include <map>
#include <optional>

#include "blte.h"
#include "heap.h"
#include "../src/game/dungeon.h"
#include "game/appearance.h"
#include "game/balance.h"
#include "game/model_export.h"
#include "game/animation.h"
#include "game/actor.h"
#include "game/scene.h"
#include "game/collision.h"
#include "game/navigation.h"
#include "game/nav_build.h"
#include "game/pathfind.h"
#include "game/hash.h"
#include "game/links.h"
#include "game/record.h"
#include "game/text.h"
#include "game/sno_store.h"
#include "game/texture.h"
#include "game/ui_icons.h"
#include "game/wem_vorbis.h"
#include "png.h"
#include "storage.h"

using namespace sw;

static int usage() {
	std::cerr << "usage: swprobe <game_dir> info|roots|ls|cat|where|verify|toc|sno|record|records|fields|texture|textures|text|texts|balance|links|graph|refs|model|models|icons|store|powers|effects|items|affixes|skillkits|itemtypes|recipes|players|sets|conditions|emotes|monsteraffixes|dyes|monsterfamilies|aspects|worldstates|achievements|questchains|quests|quest|questevents|conversations|markersets|markerset|actorbody|appearancesets|actorservices|speakers|igcs|igc|hashfind|subzones|collectiblepowers|dungeonaffixes|playertitles|paragonnodes|paragonboards|paragonglyphs|paragonglyphaffixes|eyecolors|haircolors|makeup|markingcolors|hairstyles|facialhairs|markingshapes|reputation|crafters|vendors|mountprofiles|mercenaryclasses|seasons|anim|animroot ...\n";
	return 2;
}

static std::vector<std::string> sorted_paths(Storage &s, const std::string &prefix) {
	std::vector<std::string> v;
	std::string p = Storage::normalize(prefix);
	s.for_each_path([&](const std::string &k, const TvfsFile &) {
		if (k.compare(0, p.size(), p) == 0) v.push_back(k);
	});
	std::sort(v.begin(), v.end());
	return v;
}

int main(int argc, char **argv) {
	if (argc < 3) return usage();
	std::string dir = argv[1], cmd = argv[2];
	auto arg = [&](int i, const std::string &def = "") { return argc > i ? std::string(argv[i]) : def; };
	try {
		if (cmd == "roots") {
			StorageOptions o;
			o.expand_nested = false;
			Storage s(dir, o);
			auto v = sorted_paths(s, "");
			size_t limit = std::stoul(arg(3, "200"));
			for (size_t i = 0; i < v.size() && i < limit; ++i) {
				auto f = s.find(v[i]);
				std::cout << f->path << "  spans=" << f->spans.size() << " ekey=" << to_hex(f->spans[0].ekey.data(), 9) << "\n";
			}
			std::cout << v.size() << " paths in the root manifest\n";
			return 0;
		}
		if (cmd == "memory") {
			// What the library holds after each step of opening: memory <defs> [<scene>...]
			auto mb = [](int64_t n) { return std::to_string(n >> 20) + " MB"; };
			int64_t was = heap::held();
			auto told = [&](const std::string &what) {
				const int64_t now = heap::held();
				std::cout << what << ": +" << mb(now - was) << ", in all " << mb(now) << ", the most " << mb(heap::most()) << std::endl;
				was = now;
			};
			told("before");
			{
				LocalStorage l(dir + "/Data/data");
				told("the archives' index alone (" + std::to_string(l.entry_count()) + " entries)");
			}
			told("let go");
			Storage s(dir);
			told("the storage: that index and the path table");
			game::SnoStore st(s);
			told("CoreTOC and the shared payloads");
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			told("the definitions");
			st.record(4);
			for (auto &e : st.toc().entries())
				if (e.group == 42) {
					st.record(e.id);
					break;
				}
			told("the combined files' index, what is held of them");
			std::vector<game::SceneLayout> kept;
			for (int i = 4; i < argc; ++i) {
				kept.push_back(game::load_scene(st, defs, std::stoi(argv[i])));
				told("scene " + arg(i) + ", " + std::to_string(kept.back().instances.size()) + " instances");
			}
			for (auto &kv : heap::process()) std::cout << "process " << kv.first << ": " << mb(kv.second) << "\n";
			return 0;
		}
		Storage s(dir);
		if (cmd == "info") {
			for (auto &kv : s.build_row()) std::cout << ".build.info " << kv.first << " = " << kv.second << "\n";
			for (auto &kv : s.build_config().values) {
				std::cout << "config " << kv.first << " =";
				for (size_t i = 0; i < kv.second.size() && i < 4; ++i) std::cout << " " << kv.second[i];
				if (kv.second.size() > 4) std::cout << " ... (" << kv.second.size() << " values)";
				std::cout << "\n";
			}
			std::cout << "index files: " << s.local().index_files().size() << ", entries: " << s.local().entry_count() << "\n";
			std::cout << "encoding pages: " << s.encoding().page_count() << "\n";
			std::cout << "nested manifests read: " << s.nested_manifests() << "\n";
			std::cout << "files: " << s.file_count() << "\n";
		} else if (cmd == "ls") {
			auto v = sorted_paths(s, arg(3));
			size_t limit = std::stoul(arg(4, "100"));
			for (size_t i = 0; i < v.size() && i < limit; ++i) std::cout << v[i] << "\n";
			std::cout << v.size() << " paths\n";
		} else if (cmd == "cat") {
			Bytes b = s.read(arg(3));
			FILE *f = std::fopen(arg(4).c_str(), "wb");
			if (!f) throw NotFoundError("cannot write " + arg(4));
			std::fwrite(b.data(), 1, b.size(), f);
			std::fclose(f);
			std::cout << b.size() << " bytes\n";
		} else if (cmd == "payload") {
			// An SNO's payload part, as stored, to a file (for looking at external arrays).
			game::SnoStore st(s);
			auto b = st.try_read(game::Part::Payload, std::stoi(arg(3)));
			if (!b) throw NotFoundError("no payload for SNO " + arg(3));
			FILE *f = std::fopen(arg(4).c_str(), "wb");
			if (!f) throw NotFoundError("cannot write " + arg(4));
			std::fwrite(b->data(), 1, b->size(), f);
			std::fclose(f);
			std::cout << b->size() << " bytes\n";
		} else if (cmd == "wem2ogg") {
			// A Wwise .wem (Vorbis) to standard Ogg Vorbis, with the packed codebooks.
			Bytes wem = read_file(arg(3));
			Bytes cb = read_file(arg(4));
			std::string err;
			auto ogg = game::wem_to_ogg(wem.data(), wem.size(), cb.data(), cb.size(), err);
			if (ogg.empty()) throw NotFoundError("wem_to_ogg: " + err);
			FILE *f = std::fopen(arg(5).c_str(), "wb");
			if (!f) throw NotFoundError("cannot write " + arg(5));
			std::fwrite(ogg.data(), 1, ogg.size(), f);
			std::fclose(f);
			std::cout << wem.size() << " bytes -> " << ogg.size() << " bytes ogg\n";
		} else if (cmd == "where") {
			auto f = s.find(arg(3));
			if (!f) throw NotFoundError("no such path: " + arg(3));
			for (auto &sp : f->spans) {
				std::cout << "span ekey " << to_hex(sp.ekey.data(), 9) << " content size " << sp.content_size;
				const std::optional<IndexEntry> e = s.local().find(sp.ekey);
				if (!e) {
					std::cout << ": not in the local index\n";
					continue;
				}
				std::cout << ": data." << e->archive << " offset " << e->offset << " size " << e->size << "\n";
				Bytes raw = s.local().read_raw(*e, 0x40);
				for (size_t i = 0; i < raw.size(); i += 16)
					std::cout << "  " << to_hex(raw.data() + i, std::min<size_t>(16, raw.size() - i)) << "\n";
			}
		} else if (cmd == "verify") {
			auto v = sorted_paths(s, "");
			size_t want = std::stoul(arg(3, "2000")), step = std::max<size_t>(1, v.size() / std::max<size_t>(1, want));
			size_t ok = 0, enc = 0, bad = 0;
			std::map<std::string, size_t> errors;
			std::map<std::string, size_t> modes;
			for (size_t i = 0; i < v.size(); i += step) {
				try {
					auto f = s.find(v[i]);
					BlteInfo info;
					blte_decode(s.local().read_blob(f->spans[0].ekey), 0, &info);
					modes[info.modes.substr(0, 1)]++;
					s.read(v[i]);
					++ok;
				} catch (const EncryptedError &) {
					++enc;
				} catch (const std::exception &e) {
					++bad;
					std::string m = e.what();
					if (errors[m.substr(0, 60)]++ == 0) std::cout << "FAIL " << v[i] << ": " << m << "\n";
				}
			}
			std::cout << "ok " << ok << ", encrypted " << enc << ", failed " << bad << "\n";
			for (auto &kv : modes) std::cout << "first chunk mode " << kv.first << ": " << kv.second << "\n";
			std::cout << "archive header key: reversed matches " << s.local().header_key_reversed_matches << ", plain matches "
					  << s.local().header_key_plain_matches << ", zero headers " << s.local().header_zero << "\n";
			return bad ? 1 : 0;
		} else if (cmd == "attach") {
			// Hardpoints and cloth over a sample of group 9 (07 A10, A11).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			size_t want = std::stoul(arg(4, "600"));
			std::vector<int32_t> ids;
			for (auto &e : st.toc().entries())
				if (e.group == game::APPEARANCE_GROUP) ids.push_back(e.id);
			size_t step = std::max<size_t>(1, ids.size() / std::max<size_t>(want, 1));
			size_t apps = 0, failed = 0, hps = 0, hp_named = 0, hp_bone = 0, hp_near = 0, with_cloth = 0, pieces = 0, verts = 0, kin_ok = 0,
				   kin_pieces = 0, cons = 0, cons_ok = 0, fol = 0, fol_ok = 0, drv = 0, drv_ok = 0, caps = 0, caps_ok = 0, cloth_def = 0, cloth_proxies = 0, cap_axis = 0, cap_axis_ok = 0, teth = 0, teth_ok = 0, drawn = 0, vfx = 0, overlay = 0;
			std::map<std::string, size_t> overlay_shaders;
			std::map<uint32_t, size_t> unnamed;
			std::map<std::string, size_t> named;
			for (size_t i = 0; i < ids.size() && apps < want; i += step) {
				Bytes pl;
				game::Appearance a;
				try {
					a = game::load_appearance(st, defs, ids[i], pl);
				} catch (const std::exception &) {
					++failed;
					continue;
				}
				++apps;
				// A9e: drawn meshes at LOD 0, look 0 whose material is an effect overlay.
				try {
					game::RecordReader mrr(defs);
					mrr.sno_name = [&](int32_t id) {
						auto e = st.toc().by_id(id);
						return e ? e->name : std::string();
					};
					for (auto &m : game::build_meshes(a, pl, 0, 0, nullptr)) {
						if (!m.visible || m.material <= 0) continue;
						++drawn;
						auto rec = st.record(m.material);
						if (!rec) continue;
						auto mp = game::material_params(mrr.read_record(*rec, st.record_format_hash(m.material)));
						if (mp.shader_name.rfind("vfx_", 0) == 0) {
							++vfx;
							if (mp.texture(game::SLOT_COLOR) <= 0) ++overlay, ++overlay_shaders[mp.shader_name];
						}
					}
				} catch (const std::exception &) {
				}
				auto world = game::bone_world_matrices(a);
				for (auto &h : a.hardpoints) {
					++hps;
					const char *n = game::hardpoint_name(h.hash);
					if (*n) ++hp_named, ++named[n];
					else ++unnamed[h.hash];
					if (h.bone >= 0) {
						++hp_bone;
						auto &w = world[size_t(h.bone)];
						double d = std::sqrt(std::pow(h.transform.p[0] - w[12], 2) + std::pow(h.transform.p[1] - w[13], 2) + std::pow(h.transform.p[2] - w[14], 2));
						hp_near += d < 0.5;
					}
				}
				if (!a.cloth.empty()) ++with_cloth;
				for (auto &c : a.chunks)
					for (auto &l : c.lods)
						for (auto &so : l.sub_objects)
							if (so.cloth >= 0 && so.material >= 0 && size_t(so.material) < a.materials.size()) {
								++cloth_proxies;
								for (auto &lk : a.materials[size_t(so.material)].looks) cloth_def += lk.cloth > 0;
							}
				for (auto &cl : a.cloth) {
					++pieces, verts += cl.vertex_count;
					size_t zero = 0;
					bool first = true;
					for (uint32_t v = 0; v < cl.vertex_count; ++v) {
						bool z = cl.inv_mass[v] == 0;
						zero += z;
						if (z != (v < cl.kinematic_count)) first = false;
					}
					++kin_pieces, kin_ok += first && zero == cl.kinematic_count;
					for (size_t k = 0; k < cl.lengths.size(); ++k) {
						const float *p0 = &cl.bind[cl.constraints[k * 2] * 3], *p1 = &cl.bind[cl.constraints[k * 2 + 1] * 3];
						double d = std::sqrt(std::pow(p0[0] - p1[0], 2) + std::pow(p0[1] - p1[1], 2) + std::pow(p0[2] - p1[2], 2));
						++cons, cons_ok += std::fabs(d - cl.lengths[k]) < 1e-3 + 0.01 * d;
					}
					for (uint32_t v = 0; v < cl.vertex_count; ++v) {
						int32_t f = cl.follower[v];
						if (f < 0) continue;
						++fol;
						if (size_t(f) < a.bones.size()) {
							auto &p = a.bones[size_t(f)].transform.p;
							double d = std::sqrt(std::pow(p[0] - cl.bind[v * 3], 2) + std::pow(p[1] - cl.bind[v * 3 + 1], 2) + std::pow(p[2] - cl.bind[v * 3 + 2], 2));
							fol_ok += d < 1e-3;
						}
					}
					for (uint32_t v = 0; v < cl.vertex_count; ++v) {
						if (cl.root[v] < 0) continue;
						double path = 0;
						int32_t u = int32_t(v), guard = 0;
						while (cl.parent[size_t(u)] >= 0 && guard++ < 1000) {
							int32_t p = cl.parent[size_t(u)];
							path += std::sqrt(std::pow(cl.bind[u * 3] - cl.bind[p * 3], 2) + std::pow(cl.bind[u * 3 + 1] - cl.bind[p * 3 + 1], 2) + std::pow(cl.bind[u * 3 + 2] - cl.bind[p * 3 + 2], 2));
							u = p;
						}
						++teth, teth_ok += u == cl.root[v] && std::fabs(path - cl.tether[v]) < 1e-3 + 0.001 * path;
					}
					for (size_t k = 0; k < cl.drivers.size(); ++k)
						if (cl.weights[k] > 0) ++drv, drv_ok += cl.drivers[k] >= 0 && size_t(cl.drivers[k]) < a.bones.size();
					for (auto &cp : cl.capsules) {
						++caps, caps_ok += cp.bone >= 0 && size_t(cp.bone) < a.bones.size();
						if (cp.bone < 0 || size_t(cp.bone) >= a.bones.size()) continue;
						// A10b: is the capsule's X along the bone (towards its longest child)?
						auto qrot = [](const std::array<float, 4> &q, std::array<double, 3> v) {
							double x = q[0], y = q[1], z = q[2], w = q[3];
							double cx = y * v[2] - z * v[1] + w * v[0], cy = z * v[0] - x * v[2] + w * v[1], cz = x * v[1] - y * v[0] + w * v[2];
							return std::array<double, 3>{v[0] + 2 * (y * cz - z * cy), v[1] + 2 * (z * cx - x * cz), v[2] + 2 * (x * cy - y * cx)};
						};
						auto &bt = a.bones[size_t(cp.bone)].transform;
						double best = 0.05;
						std::array<double, 3> dir{0, 0, 0};
						for (auto &ch : a.bones)
							if (&ch != &a.bones[size_t(cp.bone)] && ch.parent == cp.bone) {
								std::array<double, 3> d{ch.transform.p[0] - bt.p[0], ch.transform.p[1] - bt.p[1], ch.transform.p[2] - bt.p[2]};
								double l = std::sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
								if (l > best) best = l, dir = {d[0] / l, d[1] / l, d[2] / l};
							}
						if (best <= 0.05) continue;
						auto ax = qrot(cp.local.q, {1, 0, 0});  // in bone space
						auto inv = bt.q;
						inv[0] = -inv[0], inv[1] = -inv[1], inv[2] = -inv[2];
						auto dl = qrot(inv, dir);
						++cap_axis, cap_axis_ok += std::fabs(ax[0] * dl[0] + ax[1] * dl[1] + ax[2] * dl[2]) > 0.9;
					}
				}
			}
			std::printf("appearances %zu (failed %zu)\n", apps, failed);
			std::printf("hardpoints %zu: named %zu, on a bone %zu, within 0.5 of the bone's bind position %zu\n", hps, hp_named, hp_bone, hp_near);
			std::printf("cloth: appearances with cloth %zu, pieces %zu, vertices %zu; kinematic = the first kinematicCount, inv mass 0: %zu of %zu; "
						"constraint lengths = bind distance %zu of %zu; follower bones at their vertex %zu of %zu; weighted drivers on skeleton bones %zu of %zu; "
						"capsules on skeleton bones %zu of %zu; cloth proxies %zu, with a ClothDefinition in some look %zu\n",
						with_cloth, pieces, verts, kin_ok, kin_pieces, cons_ok, cons, fol_ok, fol, drv_ok, drv, caps_ok, caps, cloth_proxies, cloth_def);
			std::printf("drawn meshes (LOD 0, look 0) %zu: vfx_ shaders %zu, of them without a colour texture %zu:", drawn, vfx, overlay);
			for (auto &kv : overlay_shaders) std::printf(" %s %zu", kv.first.c_str(), kv.second);
			std::printf("\n");
			std::printf("capsules on a bone with a child: X along the bone %zu of %zu\n", cap_axis_ok, cap_axis);
			std::printf("particles with a kinematic root: the parent chain reaches it and its length is the attachment length %zu of %zu\n", teth_ok, teth);
			std::vector<std::pair<size_t, std::string>> top;
			for (auto &kv : named) top.push_back({kv.second, kv.first});
			std::sort(top.rbegin(), top.rend());
			std::printf("named hardpoints used: %zu names;", top.size());
			for (size_t k = 0; k < top.size() && k < 25; ++k) std::printf(" %s %zu", top[k].second.c_str(), top[k].first);
			std::printf("\nunnamed hashes: %zu distinct\n", unnamed.size());
			if (arg(5, "") == "actors") {
				auto t0 = std::chrono::steady_clock::now();
				auto idx = game::actor_index(st, defs);
				size_t actors = 0, with_addons = 0, addons = 0, with_loadouts = 0, with_set = 0, with_looks = 0, looks_n = 0;
				std::map<size_t, size_t> look_sizes;
				std::set<int32_t> items;
				for (auto &kv : idx)
					for (auto &ac : kv.second) {
						++actors, with_addons += !ac.addons.empty(), addons += ac.addons.size(), with_loadouts += !ac.loadouts.empty();
						with_set += ac.npc_set > 0, with_looks += !ac.npc_looks.empty(), looks_n += ac.npc_looks.size();
						for (auto &l : ac.npc_looks) ++look_sizes[l.components.size()];
						for (auto &l : ac.loadouts) {
							if (l.main_hand > 0) items.insert(l.main_hand);
							if (l.off_hand > 0) items.insert(l.off_hand);
						}
					}
				size_t looked = 0, with_app = 0, failed_items = 0;
				for (int32_t it : items) {
					if (looked >= 300) break;
					++looked;
					try {
						auto l = game::item_look(st, defs, it);
						if (l.appearance <= 0) continue;
						++with_app;
					} catch (const std::exception &) {
						++failed_items;
					}
				}
				size_t shown = 0;
				for (auto &kv : idx)
					for (auto &ac : kv.second)
						if (!ac.loadouts.empty() && ac.loadouts[0].off_hand > 0 && shown < 12) {
							++shown;
							auto name_of = [&](int32_t id) {
								auto e = st.toc().by_id(id);
								return e ? e->name : std::string("?");
							};
							std::string types;
							for (int32_t h : {ac.loadouts[0].main_hand, ac.loadouts[0].off_hand})
								if (h > 0) try {
										auto l = game::item_look(st, defs, h);
										types += " " + name_of(h) + " [" + name_of(l.item_type) + " -> app " + std::to_string(l.appearance) + "]";
									} catch (...) {
									}
							std::printf("  actor %d %s (app %d %s):%s\n", ac.id, ac.name.c_str(), kv.first, name_of(kv.first).c_str(), types.c_str());
						}
				std::printf("NPC actors with a component set %zu, with generated looks %zu (%zu looks; components per look:", with_set, with_looks, looks_n);
				for (auto &kv : look_sizes) std::printf(" %zu x%zu", kv.first, kv.second);
				std::printf(")\n");
				size_t bodies = 0, body_fail = 0, parts = 0, styled = 0, in_set = 0, of_look = 0, look_in_set = 0;
				std::map<int, size_t> per_type;
				for (auto &kv : idx)
					for (auto &ac : kv.second) {
						if (ac.npc_set <= 0 || bodies + body_fail >= 600) continue;
						try {
							auto b = game::npc_body(st, defs, ac, 0);
							++bodies;
							for (auto &p : b.parts) {
								++parts, styled += p.by_style, in_set += p.style >= 0, ++per_type[p.type];
								if (!ac.npc_looks.empty()) ++of_look, look_in_set += p.style >= 0;
							}
						} catch (const std::exception &) {
							++body_fail;
						}
					}
				std::printf("NPC bodies %zu (unreadable sets %zu): parts %zu (head %zu, torso %zu, legs %zu, helm %zu); component id in the set %zu; "
							"appearance _NN_ = style %zu; parts from generated looks %zu, their id in the set %zu\n",
							bodies, body_fail, parts, per_type[0], per_type[1], per_type[2], per_type[3], in_set, styled, of_look, look_in_set);
				std::printf("NPC actors with loadouts %zu; distinct items %zu; of %zu looked up: with an appearance %zu, unreadable %zu\n", with_loadouts,
							items.size(), looked, with_app, failed_items);
				std::printf("actors: %zu over %zu appearances; with add-ons %zu, add-ons %zu; %.1f s\n", actors, idx.size(), with_addons, addons,
							std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count());
				if (auto g = idx.find(111885); g != idx.end())
					for (auto &ac : g->second) std::printf("  Goatman_melee actor %d %s: %zu add-ons\n", ac.id, ac.name.c_str(), ac.addons.size());
			}
			if (std::getenv("SW_NAMES_OUT")) {
				FILE *f = std::fopen(std::getenv("SW_NAMES_OUT"), "w");
				for (auto &kv : named) std::fprintf(f, "%s\n", kv.first.c_str());
				std::fclose(f);
			}
			return 0;
		} else if (cmd == "worlds") {
			// W5: worlds with a fixed layout, by number of scene chunks.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			size_t n = 0, failed = 0, fixed = 0, chunks = 0;
			std::vector<std::pair<size_t, std::string>> rows;
			for (auto &e : st.toc().entries()) {
				if (e.group != game::WORLD_GROUP) continue;
				try {
					auto w = game::load_world(st, defs, e.id);
					++n;
					if (w.chunks.empty()) continue;
					++fixed, chunks += w.chunks.size();
					rows.emplace_back(w.chunks.size(), std::to_string(e.id) + " " + e.name);
				} catch (const std::exception &) {
					++failed;
				}
			}
			std::sort(rows.begin(), rows.end());
			std::printf("worlds %zu, unreadable %zu, with scene chunks %zu (%zu chunks)\n", n, failed, fixed, chunks);
			for (auto &r : rows) std::printf("  %6zu  %s\n", r.first, r.second.c_str());
			return 0;
		} else if (cmd == "areas") {
			// W5a: where a world's level areas lie: each chunk's scene names its level areas in
			// tLevelAreaGrid.arSnos; prints the chunks of areas whose name holds <filter>.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(4)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			auto w = game::load_world(st, defs, std::stoi(arg(3)));
			std::string filter = arg(5, "");
			std::map<std::string, std::vector<std::array<float, 3>>> where;
			for (auto &c : w.chunks) {
				try {
					auto rec = st.record(c.scene);
					if (!rec) continue;
					auto r = rr.read_record(*rec, st.record_format_hash(c.scene));
					auto g = r.find("tLevelAreaGrid");
					auto a = g ? g->find("arSnos") : nullptr;
					if (!a || !a->is_array()) continue;
					for (auto &x : a->items)
						if (auto n = x.find("name")) where[n->as_string()].push_back(c.position);
				} catch (const std::exception &) {
				}
			}
			std::printf("world %d %s: %zu chunks, %zu level areas\n", w.id, w.name.c_str(), w.chunks.size(), where.size());
			for (auto &kv : where) {
				if (!filter.empty() && kv.first.find(filter) == std::string::npos) continue;
				float sx = 0, sy = 0;
				for (auto &p : kv.second) sx += p[0], sy += p[1];
				std::printf("  %-50s %4zu chunks, centre %.0f,%.0f\n", kv.first.c_str(), kv.second.size(), sx / float(kv.second.size()),
							sy / float(kv.second.size()));
			}
			return 0;
		} else if (cmd == "navcells") {
			// W6b: check the navigation blob layout over many scenes: 17 section offsets, cell ids,
			// and the pattern dictionary (section 15 = section 16's patterns, section 16 = 24-byte
			// records {pattern, 0, count}).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			size_t limit = std::stoul(arg(4, "300")), n = 0, failed = 0, with = 0, cells = 0, offsets_ok = 0, dict_ok = 0, ground = 0, upper = 0,
				   other_level = 0;
			game::RecordReader rr(defs);
			for (auto &e : st.toc().entries()) {
				if (e.group != game::SCENE_GROUP) continue;
				if (n + failed >= limit) break;
				json::Value r;
				try {
					auto rec = st.record(e.id);
					auto payload = st.try_read(game::Part::Payload, e.id);
					rr.external = payload ? &*payload : nullptr;
					r = rr.read_record(*rec, st.record_format_hash(e.id));
					rr.external = nullptr;
				} catch (const std::exception &) {
					rr.external = nullptr;
					++failed;
					continue;
				}
				++n;
				auto ap = r.find("ptAIPathData");
				if (!ap || !ap->is_array() || ap->items.empty()) continue;
				++with;
				for (auto &a : ap->items) {
					auto cd = a.find("m_cellData"), cb = a.find("m_cellBytes");
					if (!cd || !cb || !cd->is_array() || !cb->is_array()) continue;
					for (size_t i = 0; i < cd->items.size() && i < cb->items.size(); ++i) {
						++cells;
						uint32_t id = uint32_t(cd->items[i].find("m_cellId") ? cd->items[i].find("m_cellId")->num : 0);
						uint32_t level = id >> 24;
						ground += level == 0x80, upper += level == 0x7f, other_level += level != 0x80 && level != 0x7f;
						auto data = cb->items[i].find("m_data");
						if (!data || !data->is_array()) continue;
						std::vector<uint8_t> b;
						for (auto &x : data->items) b.push_back(uint8_t(x.num));
						if (b.size() < 17 * 8) continue;
						auto u64 = [&](size_t at) {
							uint64_t v = 0;
							for (int k = 7; k >= 0; --k) v = (v << 8) | b[at + size_t(k)];
							return v;
						};
						std::vector<uint64_t> off;
						for (size_t k = 0; k < 17; ++k) off.push_back(u64(k * 8));
						off.push_back(b.size());
						bool ok = off[0] == 168;
						for (size_t k = 0; k < 17; ++k) ok &= off[k] <= off[k + 1] && off[k + 1] <= b.size();
						offsets_ok += ok;
						if (!ok) continue;
						size_t p15 = off[15], n15 = (off[16] - off[15]) / 8, p16 = off[16], n16 = off[17] - off[16];
						bool d = n16 == n15 * 24 && (off[16] - off[15]) % 8 == 0;
						for (size_t k = 0; d && k < n15; ++k) d = u64(p15 + k * 8) == u64(p16 + k * 24) && u64(p16 + k * 24 + 8) == 0;
						dict_ok += d;
					}
				}
			}
			std::printf("scenes %zu, unreadable %zu, with navigation %zu; cells %zu: level byte 0x80 %zu, 0x7f %zu, other %zu\n", n, failed, with, cells, ground,
						upper, other_level);
			std::printf("17 offsets from 168, in order %zu; pattern dictionary (sec 15 = sec 16 patterns, 24-byte records) %zu\n", offsets_ok, dict_ok);
			return 0;
		} else if (cmd == "navgrid") {
			// W6j: decode every navigation cell as voxels and check it against the scene's collision:
			// (1) the lowest surface of each ground column against the ground height field; (2) a
			// column blocked (a solid voxel 1.5-2.5 m above the ground) against the collision walls
			// (side-facing triangles within 3 m of the ground, rasterised at 0.5 m in place): phi.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			size_t limit = std::stoul(arg(4, "300")), n = 0, failed = 0, cells = 0, blocks = 0, skipped = 0, plain = 0, columns = 0, compared = 0, positive = 0;
			std::map<int, size_t> diff;  // (surface - ground) in 0.5 m steps
			size_t parsed = 0, regions = 0, extra_regions = 0, tag_ok = 0, tag_bad = 0, link_ok = 0, link_bad = 0, link_out = 0;
			double phi_sum = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != game::SCENE_GROUP) continue;
				if (n + failed >= limit) break;
				std::vector<game::NavCell> nav;
				game::SceneLayout sc;
				game::Collision coll;
				try {
					nav = game::load_navigation(st, defs, e.id);
					sc = game::load_scene(st, defs, e.id);
					if (sc.appearance > 0) coll = game::load_collision_all(st, defs, sc.appearance);
				} catch (const std::exception &) {
					++failed;
					continue;
				}
				++n;
				const game::CollisionHeightField *ground = nullptr;
				for (auto &f : coll.heightfields)
					if (!f.water && f.position[0] == 0 && f.position[1] == 0 && f.rotation[3] == 1 && f.count_x >= 64) {
						ground = &f;
						break;
					}
				int W = 0;
				for (auto &c : nav) W = std::max(W, (c.x + 1) * 64), W = std::max(W, (c.y + 1) * 64);
				std::vector<uint8_t> wall(size_t(W) * size_t(W), 0);
				for (auto &m : coll.meshes)
					for (size_t t = 0; t < m.triangles.size(); ++t) {
						if (std::abs(game::collision_normal_z(m, t)) > 0.7f) continue;
						float lo[3] = {1e9f, 1e9f, 1e9f}, hi[3] = {-1e9f, -1e9f, -1e9f};
						for (int k = 0; k < 3; ++k)
							for (int q = 0; q < 3; ++q) lo[q] = std::min(lo[q], m.vertices[m.triangles[t][k]][q]), hi[q] = std::max(hi[q], m.vertices[m.triangles[t][k]][q]);
						if (lo[2] > 3.0f) continue;
						int x0 = std::max(0, int(lo[0] * 2)), x1 = std::min(W - 1, int(hi[0] * 2)), y0 = std::max(0, int(lo[1] * 2)), y1 = std::min(W - 1, int(hi[1] * 2));
						for (int y = y0; y <= y1; ++y)
							for (int x = x0; x <= x1; ++x) wall[size_t(y) * size_t(W) + size_t(x)] = 1;
					}
				for (auto &c : nav) {
					++cells, blocks += size_t(c.blocks), skipped += size_t(c.blocks_skipped), plain += size_t(c.blocks_plain);
					// W6m: the section 14 run, tags and neighbour regions
					parsed += c.links_parsed;
					std::vector<int> nreg(64, 0);
					for (auto &g : c.regions) nreg[size_t(g.block)] = std::max(nreg[size_t(g.block)], g.index + 1);
					for (auto &g : c.regions) {
						++regions, extra_regions += g.index > 0;
						int bx = (g.block >> 2) & 3, by = (g.block >> 4) & 3, bz = g.block & 3;
						for (size_t j = 0; j < g.links.size(); ++j) {
							uint32_t w = g.links[j];
							tag_ok += (w >> 26) == j, tag_bad += (w >> 26) != j;
							for (int k = 0; k < 26; ++k) {
								if (!((w >> k) & 1)) continue;
								int qx = bx + game::NAV_DIRECTIONS[k][0], qy = by + game::NAV_DIRECTIONS[k][1], qz = bz + game::NAV_DIRECTIONS[k][2];
								if (qx < 0 || qx > 3 || qy < 0 || qy > 3 || qz < 0 || qz > 3) {
									++link_out;
									continue;
								}
								(size_t(w >> 26) < size_t(nreg[size_t(qz + qx * 4 + qy * 16)]) ? link_ok : link_bad) += 1;
							}
						}
					}
					if (c.level != 0x80 || !ground) continue;
					double a = 0, b = 0, cc = 0, d = 0;
					for (int y = 0; y < 64; ++y)
						for (int x = 0; x < 64; ++x) {
							size_t i = size_t(y * 64 + x);
							if (!c.known[i]) continue;
							int gx = c.x * 64 + x, gy = c.y * 64 + y;
							if (gx >= ground->count_x || gy >= ground->count_y) continue;
							float g = ground->heights[size_t(gy) * size_t(ground->count_x) + size_t(gx)];
							++columns;
							auto su = c.surfaces(i);
							if (!su.empty()) ++diff[int(std::floor((su[0] - g) / 0.5f))];
							int v0 = int(std::floor((g + 1.5f - c.origin[2]) / 0.5f)), v1 = int(std::floor((g + 2.5f - c.origin[2]) / 0.5f));
							bool p = false;
							for (int v = std::max(0, v0); v <= std::min(63, v1); ++v) p |= ((c.known[i] >> v) & 1) && !((c.free[i] >> v) & 1);
							bool w = wall[size_t(gy) * size_t(W) + size_t(gx)] != 0;
							(p ? (w ? a : b) : (w ? cc : d)) += 1;
						}
					double den = std::sqrt((a + b) * (cc + d) * (a + cc) * (b + d));
					if (den <= 0) continue;
					double phi = (a * d - b * cc) / den;
					++compared, phi_sum += phi, positive += phi > 0.05;
				}
			}
			std::printf("scenes %zu, unreadable %zu; cells %zu; 8 m blocks read %zu, not read %zu, without a tree %zu\n", n, failed, cells, blocks, skipped, plain);
			size_t near = 0, all = 0;
			for (auto &kv : diff) all += kv.second, near += kv.first >= 0 && kv.first <= 2 ? kv.second : 0;
			std::printf("section 14 split without remainder in %zu cells; regions %zu (%zu beyond the first of a block)\n", parsed, regions, extra_regions);
			std::printf("link words tagged with their index %zu, not %zu; link bits to a neighbour that has that region %zu, lacks it %zu, outside the cell %zu\n",
						tag_ok, tag_bad, link_ok, link_bad, link_out);
			std::printf("ground columns %zu; lowest surface minus ground, 0.5 m steps:", columns);
			for (auto &kv : diff)
				if (kv.second * 200 >= all) std::printf(" %+d:%zu", kv.first, kv.second);
			std::printf("\n  within 0-1.5 m above the ground: %zu of %zu\n", near, all);
			std::printf("blocked columns against collision walls, ground cells %zu: mean phi %.3f, phi > 0.05 in %zu\n", compared,
						compared ? phi_sum / double(compared) : 0.0, positive);
			return 0;
		} else if (cmd == "navplain") {
			// W6q: plain block records (bits 36+ zero) against the terrain: where the block sits
			// (under the ground, holding it, above it) per value of bits 32-35; and YY order.
			// navplain <defs> <world> <cx> <cy> <radius>
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			auto w = game::load_world(st, defs, std::stoi(arg(4)));
			float cx = std::stof(arg(5)), cy = std::stof(arg(6)), rad = std::stof(arg(7));
			std::map<int, std::array<size_t, 4>> byN;  // N -> under, holds, above, no terrain
			std::map<int, size_t> yydelta, bits;
			size_t dn[2] = {}, inside[2] = {}, shown14 = 0;
			std::map<int, size_t> firstw;
			size_t plain = 0, real = 0, scenes = 0;
			std::set<int> seen;
			for (auto &ch : w.chunks) {
				float dx = ch.position[0] - cx, dy = ch.position[1] - cy;
				if (dx * dx + dy * dy > rad * rad || !seen.insert(ch.scene).second) continue;
				++scenes;
				game::SceneLayout L;
				std::vector<game::NavCell> cells;
				try {
					L = game::load_scene(st, defs, ch.scene);
					cells = game::load_navigation(st, defs, ch.scene);
				} catch (const std::exception &) {
					continue;
				}
				for (auto &c : cells) {
					long prev = -1, prevN = 0;
					for (int b = 0; b < int(c.block_records.size()); ++b) {
						uint64_t r = c.block_records[size_t(b)];
						if (r >> 36) {
							++real;
							continue;
						}
						++plain;
						int N = int((r >> 32) & 15);
						{
							size_t at = size_t(r & 0xffffffff);
							if (at + size_t(N) > c.section14.size()) inside[0]++;
							else {
								inside[1]++;
								uint32_t w0 = c.section14[at];
								firstw[w0 >= 0x800 ? -1 : int(std::min<uint32_t>(w0, 40)) - N]++;
								if (shown14 < 6) {
									++shown14;
									std::printf("  plain N %d at %zu (s14 %zu words):", N, at, c.section14.size());
									for (int q = -1; q <= N && at + size_t(q) < c.section14.size(); ++q)
										if (int(at) + q >= 0) std::printf(" %08x", c.section14[at + size_t(q)]);
									std::printf("\n");
								}
							}
						}
						for (int k = 0; k < 32; ++k)
							if ((r >> k) & 1) bits[k]++;
						long yy = long(r & 0xffffffff);
						if (prev >= 0) yydelta[int(std::clamp(yy - prev, -5L, 40L))]++, dn[(yy - prev) == prevN ? 1 : 0]++;
						prev = yy, prevN = long((r >> 32) & 15);
						int bx = (b >> 2) & 3, by = (b >> 4) & 3, bz = b & 3;
						float mx = c.origin[0] + bx * 8 + 4, my = c.origin[1] + by * 8 + 4, z0 = c.origin[2] + bz * 8;
						float h = 0;
						bool have = false;
						for (auto &tr : L.terrains)
							if (!tr.water && mx >= tr.position[0] && my >= tr.position[1] && mx < tr.position[0] + tr.size_x && my < tr.position[1] + tr.size_y)
								h = tr.position[2] + tr.raw_at(mx, my) * game::terrain_unit, have = true;
						byN[N][!have ? 3 : z0 + 8 <= h ? 0 : z0 > h ? 2 : 1]++;
					}
				}
			}
			std::printf("scenes %zu, block records: real %zu, plain %zu\n", scenes, real, plain);
			for (auto &kv : byN) std::printf("  N %2d: under ground %zu, holds it %zu, above %zu, no terrain %zu\n", kv.first, kv.second[0], kv.second[1], kv.second[2], kv.second[3]);
			std::printf("  bits 0-31 set:");
			for (auto &kv : bits) std::printf(" %d:%zu", kv.first, kv.second);
			std::printf("\n  delta == previous N: %zu, not %zu; span inside section 14: %zu, not %zu\n  first word minus N (-1 = header):", dn[1], dn[0], inside[1], inside[0]);
			for (auto &kv : firstw) std::printf(" %d:%zu", kv.first, kv.second);
			std::printf("\n  low word minus the previous plain one in the cell:");
			for (auto &kv : yydelta) std::printf(" %d:%zu", kv.first, kv.second);
			std::printf("\n");
			return 0;
		} else if (cmd == "navfit") {
			// per 8 m block: surfaces (solid, free above) against the terrain under them, in voxels
			// navfit <defs> <scene>...
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			for (int ai = 4; ai < argc; ++ai) {
				int scene = std::stoi(arg(ai));
				auto L = game::load_scene(st, defs, scene);
				auto ground = [&](float mx, float my, float &h) {
					for (auto &tr : L.terrains)
						if (!tr.water && mx >= tr.position[0] && my >= tr.position[1] && mx < tr.position[0] + tr.size_x && my < tr.position[1] + tr.size_y) {
							h = tr.position[2] + tr.raw_at(mx, my) * game::terrain_unit;
							return true;
						}
					return false;
				};
				for (auto &c : game::load_navigation(st, defs, scene)) {
					std::printf("scene %d cell %08x level %d:\n", scene, c.id, c.level - 0x80);
					for (int b = 0; b < 64 && b < int(c.block_records.size()); ++b) {
						int bx = (b >> 2) & 3, by = (b >> 4) & 3, bz = b & 3;
						std::map<int, int> d;
						int n = 0, cols = 0;
						for (int Y = by * 16; Y < by * 16 + 16; ++Y)
							for (int X = bx * 16; X < bx * 16 + 16; ++X) {
								size_t i = size_t(Y * 64 + X);
								float h;
								if (!ground(c.origin[0] + (X + 0.5f) * 0.5f, c.origin[1] + (Y + 0.5f) * 0.5f, h)) continue;
								++cols;
								int gz = int(std::lround((h - c.origin[2]) / 0.5f));
								for (int z = bz * 16; z < bz * 16 + 16 && z < 63; ++z) {
									bool sol = ((c.known[i] >> z) & 1) && !((c.free[i] >> z) & 1);
									bool fa = ((c.known[i] >> (z + 1)) & 1) && ((c.free[i] >> (z + 1)) & 1);
									if (sol && fa) d[z + 1 - gz]++, ++n;
								}
							}
						if (!n) continue;
						int best = 0, bc = 0;
						for (auto &kv : d)
							if (kv.second > bc) best = kv.first, bc = kv.second;
						uint64_t r = c.block_records[size_t(b)];
						std::printf("  block %2d (x%d y%d z%d) rec %016llx: surfaces %4d, top diff %+4d (%d)  lo20 %05llx b28-35 %02llx b45+ %05llx\n", b, bx, by,
									bz, (unsigned long long)r, n, best, bc, (unsigned long long)(r & 0xfffff), (unsigned long long)((r >> 28) & 0xff),
									(unsigned long long)(r >> 45));
					}
				}
			}
			return 0;
		} else if (cmd == "hero") {
			// M8: hero <defs> <actor> [key part]: a player actor's body parts and its animation keys
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			auto a = game::load_actor(st, defs, std::stoi(arg(4)));
			std::string want = arg(5, "AnimKey_");
			std::printf("%s: appearance %d, %zu anim sets\n", a.name.c_str(), a.appearance, a.anim_sets.size());
			auto body = game::hero_body(st, a);
			for (auto &p : body) std::printf("  part %d %s\n", p.appearance, p.name.c_str());
			auto skin = game::hero_skin(st, defs, body);
			std::printf("  skin carrier %d, stand-ins", skin.carrier);
			for (int32_t m : skin.stand_ins) std::printf(" %d", m);
			std::printf("\n");
			for (auto &kv : game::actor_animations(st, defs, a))
				if (kv.first.find(want) != std::string::npos) {
					auto e = st.toc().by_id(kv.second);
					std::printf("  %s -> %d %s\n", kv.first.c_str(), kv.second, e ? e->name.c_str() : "?");
				}
		} else if (cmd == "navscene") {
			// M6: a path in one scene, with its terrain: navscene <defs> <scene> <x0 y0 z0> <x1 y1 z1>
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			int scene = std::stoi(arg(4));
			game::NavGrid g;
			g.add(game::load_navigation(st, defs, scene), {0, 0, 0}, {0, 0, 0, 1});
			for (auto &t : game::load_scene(st, defs, scene).terrains) g.add_terrain(t, {0, 0, 0}, {0, 0, 0, 1});
			std::array<float, 3> a{std::stof(arg(5)), std::stof(arg(6)), std::stof(arg(7))}, b{std::stof(arg(8)), std::stof(arg(9)), std::stof(arg(10))};
			std::array<int, 3> ca{}, cb{};
			bool sa = g.snap(a, ca), sb = g.snap(b, cb);
			auto path = g.find_path(a, b);
			std::printf("columns %zu; start snaps %d (%d %d %d), goal snaps %d (%d %d %d); path %zu steps, expanded %zu\n", g.columns(), sa, ca[0], ca[1],
						ca[2], sb, cb[0], cb[1], cb[2], path.size(), g.last_expanded);
		} else if (cmd == "navpieces") {
			// A world's grid put together from its parts against the one laid whole, as chunks come and go:
			// navpieces <defs> <world> <cx> <cy> <radius> [<marker set>...]: the last two chunks come one by one, the first
			// goes and comes back
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			float cx = std::stof(arg(5)), cy = std::stof(arg(6)), rad = std::stof(arg(7));
			std::vector<int32_t> sets;
			for (int i = 8; i < argc; ++i) sets.push_back(std::stoi(argv[i]));
			std::vector<game::NavChunk> all;
			for (auto &c : game::load_world(st, defs, std::stoi(arg(4))).chunks) {
				float dx = c.position[0] + 48 - cx, dy = c.position[1] + 48 - cy;
				if (dx * dx + dy * dy > rad * rad) continue;
				game::NavChunk n;
				n.scene = c.scene, n.position = c.position, n.rotation = c.rotation;
				all.push_back(n);
			}
			std::map<int32_t, std::vector<game::NavCell>> cells;
			std::map<int32_t, std::shared_ptr<const game::SceneLayout>> scenes;
			std::map<int32_t, std::vector<game::CollisionMesh>> solids;
			std::shared_ptr<const game::SceneLayout> layers;
			if (!sets.empty()) layers = std::make_shared<const game::SceneLayout>(game::load_layout(st, defs, -1, sets));
			game::NavSources src;
			src.cells = [&](int32_t id) -> const std::vector<game::NavCell> * {
				if (!cells.count(id)) cells[id] = game::load_navigation(st, defs, id);
				return &cells[id];
			};
			src.scene = [&](int32_t id) {
				if (!scenes.count(id)) scenes[id] = std::make_shared<const game::SceneLayout>(game::load_scene(st, defs, id));
				return scenes[id];
			};
			src.collision = [&](int32_t id) -> const std::vector<game::CollisionMesh> & {
				auto it = solids.find(id);
				if (it != solids.end()) return it->second;
				try {
					return solids[id] = game::load_collision(st, defs, id);
				} catch (const std::exception &) {
					return solids[id];
				}
			};
			src.condition = [](int32_t) { return true; };
			src.layers = [&](size_t) { return layers; };
			game::NavPieces pieces;
			auto now = [] { return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count(); };
			bool good = all.size() > 3;
			auto tell = [&](const char *what, const std::vector<game::NavChunk> &chunks) {
				game::NavBuild a(chunks, src), b(chunks, src, &pieces);
				a.step();   // the first: it reads the files for both
				double t0 = now();
				game::NavBuild again(chunks, src);
				again.step();
				double t1 = now();
				b.step();
				double t2 = now();
				auto x = a.take(), y = b.take();
				bool same = x->same(*y);
				good = good && same;
				std::printf("%-22s %zu chunks, %zu columns: %s; whole %.0f ms, from parts %.0f ms (%zu laid, %zu kept, joined in %.0f ms), %zu MB kept\n", what, chunks.size(),
							x->columns(), same ? "the same" : "OTHERWISE", t1 - t0, t2 - t1, b.pieces_laid, b.pieces_kept, b.ms_join, pieces.bytes() >> 20);
			};
			if (good) {
				std::vector<game::NavChunk> some(all.begin(), all.end() - 2);
				tell("begun", some);
				some.push_back(all[all.size() - 2]);
				tell("one comes", some);
				some.push_back(all.back());
				tell("another comes", some);
				some.erase(some.begin());
				tell("the first goes", some);
				some.push_back(all.front());
				tell("and comes back", some);
			}
			std::printf("%s\n", good ? "all the same" : "NOT ALL THE SAME");
			return good ? 0 : 1;
		} else if (cmd == "navpath") {
			// W6o: a path over a world's chunks within a radius: navpath <defs> <world> <cx> <cy> <radius> <x0> <y0> <z0> <x1> <y1> <z1>
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			int world = std::stoi(arg(4));
			float cx = std::stof(arg(5)), cy = std::stof(arg(6)), rad = std::stof(arg(7));
			std::array<float, 3> a{std::stof(arg(8)), std::stof(arg(9)), std::stof(arg(10))}, b{std::stof(arg(11)), std::stof(arg(12)), std::stof(arg(13))};
			auto w = game::load_world(st, defs, world);
			const char *ce = std::getenv("SW_CLIMB"), *he = std::getenv("SW_HEADROOM");
			game::NavGrid g(he ? std::atoi(he) : 4, ce ? std::atoi(ce) : 1);
			for (auto &c : w.chunks) {
				float dx = c.position[0] - cx, dy = c.position[1] - cy;
				if (dx * dx + dy * dy > rad * rad) continue;
				auto nav = game::load_navigation(st, defs, c.scene);
				bool ok = g.add(nav, c.position, c.rotation);
				size_t ter = 0;
				for (auto &t : game::load_scene(st, defs, c.scene).terrains) ter += g.add_terrain(t, c.position, c.rotation);
				std::printf("chunk scene %d at (%.1f, %.1f, %.1f) rot (%.3f %.3f %.3f %.3f): %zu cells, added %d, terrains %zu\n", c.scene, c.position[0], c.position[1],
							c.position[2], c.rotation[0], c.rotation[1], c.rotation[2], c.rotation[3], nav.size(), ok, ter);
			}
			{
				// share of columns with a standing place, per chunk square; and the levels present
				for (auto &c : w.chunks) {
					float dx = c.position[0] - cx, dy = c.position[1] - cy;
					if (dx * dx + dy * dy > rad * rad) continue;
					size_t cols = 0, stand = 0;
					std::map<int, size_t> lv;
					for (auto &nc : game::load_navigation(st, defs, c.scene)) lv[nc.level - 0x80]++;
					int x0 = int(c.position[0] / 0.5f), y0 = int(c.position[1] / 0.5f);
					for (int y = 0; y < 192; ++y)
						for (int x = 0; x < 192; ++x) {
							++cols;
							bool any = false;
							for (int z = -128; z < 320 && !any; ++z) any = g.standable(x0 + x, y0 + y, z);
							stand += any;
						}
					std::printf("  scene %d: columns with a standing place %zu of %zu; levels", c.scene, stand, cols);
					for (auto &kv : lv) std::printf(" %d:%zu", kv.first, kv.second);
					std::printf("\n");
				}
			}
			if (const char *col = std::getenv("SW_COL")) {
				int X = std::atoi(col), Y = std::atoi(std::strchr(col, ',') + 1);
				std::string runs;
				char prev = 0;
				int start = 0;
				for (int z = -256; z <= 512; ++z) {
					char ch = z == 512 ? 0 : g.solid(X, Y, z) ? '#' : g.free(X, Y, z) ? '.' : '?';
					if (ch != prev) {
						if (prev) runs += std::string(1, prev) + "[" + std::to_string(start) + ".." + std::to_string(z - 1) + "] ";
						prev = ch, start = z;
					}
				}
				std::printf("column (%d %d), z in voxels: %s\n", X, Y, runs.c_str());
			}
			std::array<int, 3> sa, sb;
			bool fa = g.snap(a, sa);
			bool fb = g.snap(b, sb);
			std::fflush(stdout);
			std::printf("columns %zu; start snaps %d (%d %d %d), goal snaps %d (%d %d %d)\n", g.columns(), fa, sa[0], sa[1], sa[2], fb, sb[0], sb[1], sb[2]);
			std::vector<std::array<int, 3>> reached;
			g.reached_out = &reached;
			auto t0 = std::chrono::steady_clock::now();
			auto p = g.find_path(a, b);
			double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
			auto t1 = std::chrono::steady_clock::now();
			auto sm = g.smooth(p);
			double ms2 = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t1).count();
			float sl = 0;
			for (size_t i = 1; i < sm.size(); ++i) sl += std::hypot(sm[i][0] - sm[i - 1][0], sm[i][1] - sm[i - 1][1]);
			std::printf("search %.0f ms; smoothed: %zu points, %.1f m across, %.0f ms\n", ms, sm.size(), sl, ms2);
			if (const char *img = std::getenv("SW_MAP")) {
				// a top view of the radius square: white = reached, grey = a standing place, black = none
				int x0 = int(std::floor((cx - rad) / 0.5f)), y0 = int(std::floor((cy - rad) / 0.5f)), n = int(2 * rad / 0.5f);
				std::vector<uint8_t> px(size_t(n) * size_t(n), 0);
				for (int y = 0; y < n; ++y)
					for (int x = 0; x < n; ++x)
						for (int z = -128; z < 512; ++z)
							if (g.standable(x0 + x, y0 + y, z)) {
								px[size_t(n - 1 - y) * size_t(n) + size_t(x)] = 90;
								break;
							}
				for (auto &r : reached) {
					int x = r[0] - x0, y = r[1] - y0;
					if (x >= 0 && y >= 0 && x < n && y < n) px[size_t(n - 1 - y) * size_t(n) + size_t(x)] = 255;
				}
				FILE *f = std::fopen(img, "wb");
				std::fprintf(f, "P5 %d %d 255\n", n, n);
				std::fwrite(px.data(), 1, px.size(), f);
				std::fclose(f);
			}
			float len = 0;
			for (size_t i = 1; i < p.size(); ++i)
				len += std::sqrt((p[i][0] - p[i - 1][0]) * (p[i][0] - p[i - 1][0]) + (p[i][1] - p[i - 1][1]) * (p[i][1] - p[i - 1][1]) +
								 (p[i][2] - p[i - 1][2]) * (p[i][2] - p[i - 1][2]));
			std::printf("path %zu steps, %.1f m; expanded %zu standing places\n", p.size(), len, g.last_expanded);
			std::fflush(stdout);
			// the standing places along the line from start to goal (each column: its floors near the start's height)
			{
				int n = std::max(std::abs(sb[0] - sa[0]), std::abs(sb[1] - sa[1]));
				for (int i = 0; i <= n; ++i) {
					int x = sa[0] + (sb[0] - sa[0]) * i / std::max(n, 1), y = sa[1] + (sb[1] - sa[1]) * i / std::max(n, 1);
					std::printf("  (%d %d):", x, y);
					for (int z = sa[2] - 24; z <= sa[2] + 24; ++z)
						if (g.standable(x, y, z)) std::printf(" %d", z - sa[2]);
					std::printf("   solid/free/unknown at start z-2..z+3:");
					for (int z = sa[2] - 2; z <= sa[2] + 3; ++z) std::printf(" %c", g.solid(x, y, z) ? '#' : g.free(x, y, z) ? '.' : '?');
					std::printf("\n");
				}
			}
			// the standing places around the start: a 9 x 9 m patch, one row per 1 m, the floor height
			// (dm above the start) or '.' when none within 2 m
			for (int dy = 8; dy >= -8; dy -= 2) {
				std::string row;
				for (int dx = -8; dx <= 8; dx += 2) {
					int z = -999;
					for (int dz = -4; dz <= 4 && z == -999; ++dz)
						for (int sgn : {1, -1})
							if (g.standable(sa[0] + dx, sa[1] + dy, sa[2] + sgn * dz)) {
								z = sgn * dz;
								break;
							}
					char buf[8];
					std::snprintf(buf, sizeof buf, "%4s", z == -999 ? "." : std::to_string(z * 5).c_str());
					row += buf;
				}
				std::printf("  %s\n", row.c_str());
			}
			return 0;
		} else if (cmd == "collisions") {
			// W9: the collision meshes of scenes' own appearances: counts, flags, facing, coverage.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			size_t limit = std::stoul(arg(4, "300")), n = 0, failed = 0, with = 0, meshes = 0, tris = 0, covered = 0;
			std::map<std::string, size_t> flags, mesh_flags;
			size_t fields = 0, water = 0, samples = 0, holes = 0, full_ground = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != game::SCENE_GROUP) continue;
				if (n + failed >= limit) break;
				game::SceneLayout sc;
				std::vector<game::CollisionMesh> cm;
				try {
					sc = game::load_scene(st, defs, e.id);
					if (sc.appearance > 0) {
						auto all = game::load_collision_all(st, defs, sc.appearance);
						cm = std::move(all.meshes);
						for (auto &f : all.heightfields) {
							++fields, water += f.water, samples += f.heights.size();
							for (size_t i = 0; i < f.heights.size(); ++i) holes += f.hole(i);
							if (f.count_x == 193 && f.count_y == 193 && !f.water) ++full_ground;
						}
					}
				} catch (const std::exception &) {
					++failed;
					continue;
				}
				++n;
				if (cm.empty()) continue;
				++with;
				float lo[2] = {1e9f, 1e9f}, hi[2] = {-1e9f, -1e9f};
				for (auto &m : cm) {
					++meshes, ++mesh_flags[std::to_string(m.flags)];
					for (auto &v : m.vertices)
						for (int k = 0; k < 2; ++k) lo[k] = std::min(lo[k], v[size_t(k)]), hi[k] = std::max(hi[k], v[size_t(k)]);
					for (size_t t = 0; t < m.triangles.size(); ++t) {
						++tris;
						float z = game::collision_normal_z(m, t);
						const char *face = z > 0.7f ? "up" : z < -0.7f ? "down" : z == 0 && m.vertices[m.triangles[t][0]] == m.vertices[m.triangles[t][1]] ? "degenerate" : "side";
						++flags["flags " + std::to_string(m.game_flags[t]) + " " + face];
					}
				}
				// Covered: the meshes span at least 90% of the scene's tile on both axes.
				bool c = (hi[0] - lo[0]) >= 0.9f * sc.tile_x && (hi[1] - lo[1]) >= 0.9f * sc.tile_y;
				covered += c;
			}
			std::printf("scenes %zu, unreadable %zu; with collision %zu (spanning 90%% of the tile %zu); meshes %zu, triangles %zu\n", n, failed, with,
						covered, meshes, tris);
			for (auto &kv : mesh_flags) std::printf("  mesh uFlags %s x%zu\n", kv.first.c_str(), kv.second);
			std::printf("height fields %zu (water %zu, 193x193 ground %zu): samples %zu, with bit 128 %zu\n", fields, water, full_ground, samples, holes);
			std::vector<std::pair<size_t, std::string>> top;
			for (auto &kv : flags) top.push_back({kv.second, kv.first});
			std::sort(top.rbegin(), top.rend());
			for (size_t i = 0; i < top.size() && i < 20; ++i) std::printf("  %s x%zu\n", top[i].second.c_str(), top[i].first);
			return 0;
		} else if (cmd == "terrains") {
			// W4a: fit the height field's border and unit to foliage standing on the ground.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			size_t limit = std::stoul(arg(4, "150"));
			const float units[] = {1.0f / 64, 1.0f / 100, 1.0f / 128, 1.0f / 256};
			for (int border : {3, 4, 5}) {
				game::terrain_border = border;
				size_t scenes = 0, with = 0, n = 0;
				std::vector<float> res[4], res_off[4];
				for (auto &e : st.toc().entries()) {
					if (e.group != game::SCENE_GROUP || with >= limit) continue;
					game::SceneLayout sc;
					try {
						sc = game::load_scene(st, defs, e.id);
					} catch (const std::exception &) {
						continue;
					}
					++scenes;
					if (sc.terrains.size() != 1) continue;
					++with;
					auto &t = sc.terrains[0];
					for (auto &i : sc.instances) {
						auto ae = st.toc().by_id(i.appearance);
						if (!ae) continue;
						const std::string &nm = ae->name;
						if (nm.find("Tree") == std::string::npos && nm.find("Bush") == std::string::npos && nm.find("Grass") == std::string::npos) continue;
						if (i.position[0] < t.position[0] || i.position[1] < t.position[1] || i.position[0] > t.position[0] + t.size_x ||
							i.position[1] > t.position[1] + t.size_y)
							continue;
						float r = t.raw_at(i.position[0], i.position[1]);
						++n;
						for (int k = 0; k < 4; ++k) res[k].push_back(std::abs(i.position[2] - (t.position[2] + r * units[k])));
					}
				}
				std::printf("border %d: scenes read %zu, with one terrain %zu, foliage on it %zu; median |z - ground|:", border, scenes, with, n);
				for (int k = 0; k < 4; ++k) {
					auto &v = res[k];
					if (v.empty()) continue;
					std::sort(v.begin(), v.end());
					size_t close = 0;
					for (float x : v) close += x < 0.1f;
					std::printf("  1/%.0f %.3f (within 0.1 m %zu)", 1 / units[k], v[v.size() / 2], close);
				}
				std::printf("\n");
			}
			return 0;
		} else if (cmd == "depends") {
			// swprobe <game> depends <id> ...: what the dependency table (base/DependencyTable.dat) lists for a record, and
			// which records list it; also those the core TOC does not have.
			auto dt = tables::DependencyTable::parse(s.read("base/DependencyTable.dat"));
			game::SnoStore st(s);
			auto told = [&](int group, int32_t id) {
				auto e = st.toc().by_id(id);
				std::printf("%d:%d %s", group, id, e ? e->name.c_str() : "(not in the TOC)");
			};
			for (int a = 3; a < argc; ++a) {
				const int32_t id = std::stoi(arg(a));
				for (auto &e : dt.entries)
					for (uint32_t k = 0; k < e.count; ++k) {
						auto &r = dt.refs[e.first + k];
						if (e.sno.id != id && r.id != id) continue;
						std::printf(e.sno.id == id ? "%d lists " : "%d is listed by ", id);
						if (e.sno.id == id) told(int(r.group), r.id);
						else told(int(e.sno.group), e.sno.id);
						std::printf("\n");
					}
			}
			return 0;
		} else if (cmd == "rooms") {
			// swprobe <game> rooms <defs.json> <world>[,<scene>:<in>:<out>...] ...: whether the rooms quests go through have their
			// place among a world's tiles (09 DG), over 8 seeds; the tiles of its pools.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			auto edges = dungeon::dungeon_edges(s);
			dungeon::SceneTileCache tiles(st, defs);
			for (int a = 4; a < argc; ++a) {
				std::stringstream parts(argv[a]);
				std::string part;
				std::getline(parts, part, ',');
				const int32_t world = std::stoi(part);
				auto pools = dungeon::dungeon_pools(world, edges, tiles);
				dungeon::Params p;
				std::vector<int32_t> need;
				while (std::getline(parts, part, ',')) {
					int32_t scene = 0;
					int in = 0, out = 0;
					std::sscanf(part.c_str(), "%d:%d:%d", &scene, &in, &out);
					need.push_back(scene);
					p.rooms.push_back({scene, in & 15, out, int(need.size()), (in & 16) != 0, {}});
				}
				dungeon::need_tiles(pools.tiles, need);
				auto named = st.toc().by_id(world);
				std::printf("%d %s\n", world, named ? named->name.c_str() : "");
				std::map<std::string, int> many;
				for (auto &t : pools.tiles) {
					if (t.must || t.role != dungeon::Role::Filler) std::printf("  %-10s %d %s, %d x %d, exits %d, pool %d, set %d%s%s\n", dungeon::role_name(t.role), t.id, t.name.c_str(), t.w, t.h, t.mask, t.pool, t.set, t.must ? ", must" : "", t.joins ? ", joins" : "");
					else ++many[std::to_string(t.pool) + " set " + std::to_string(t.set) + " exits " + std::to_string(t.mask)];
				}
				for (auto &m : many) std::printf("  filler, pool %s: %d\n", m.first.c_str(), m.second);
				for (uint64_t seed = 1; seed <= 8; ++seed) {
					auto l = dungeon::Generator(pools.tiles, p).run(seed);
					std::set<int> stand;
					for (auto &x : l.placed) stand.insert(x.variant);
					stand.erase(0);
					std::printf("  seed %d: %s, %zu tiles, %zu of %zu rooms;", int(seed), l.ok ? "ok" : "none", l.placed.size(), stand.size(), need.size());
					for (auto &n : l.notes) std::printf(" %s;", n.c_str());
					std::printf("\n");
				}
			}
			return 0;
		} else if (cmd == "customs") {
			// swprobe <game> customs <defs.json> [out.tsv]: MarkerPrefabData.arPrefabCustomizations of every marker set (09 W3n).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			static const std::set<std::string> wanted = {"tMarkerSet", "ptBase", "arPrefabCustomizations", "snoPrefab", "arCustomizedMarkers", "tMarker", "nID",
														 "snoname", "transform", "vecScale", "wp", "q", "x", "y", "z", "w", "dwMarkerFlags", "eType", "ptChunks",
														 "ptInstanceGroups", "ptInstances", "snoDebugMarkerSet", "nDebugMarkerIndex"};
			rr.keep = [&](const game::TypeDef &, const game::FieldDef &f) { return wanted.count(f.name) != 0; };
			std::map<int32_t, std::shared_ptr<const json::Value>> had;
			auto read = [&](int32_t id) {
				auto it = had.find(id);
				if (it != had.end()) return it->second;
				std::shared_ptr<const json::Value> v;
				try {
					auto rec = st.record(id);
					auto pay = st.try_read(game::Part::Payload, id);
					rr.external = pay ? &*pay : nullptr;
					if (rec) v = std::make_shared<const json::Value>(rr.read_record(*rec, st.record_format_hash(id)));
				} catch (const std::exception &e) {
					std::printf("prefab %d: %s\n", id, e.what());
				}
				rr.external = nullptr;
				return had.emplace(id, v).first->second;
			};
			auto id_of = [](const json::Value *v) { return !v ? -1 : v->is_object() ? (v->find("sno") ? int32_t(v->find("sno")->as_int(-1)) : -1) : int32_t(v->as_int(-1)); };
			auto num = [](const json::Value &v, const char *k) { return v.find(k) ? int64_t(v.find(k)->as_int(-1)) : int64_t(-1); };
			std::ofstream out(arg(4, "customs.tsv"));
			if (!out) std::printf("%s cannot be written\n", arg(4, "customs.tsv").c_str());
			size_t sets = 0, failed = 0, holders = 0, changes = 0, deeper = 0, no_prefab = 0, no_marker = 0, other = 0, moved = 0, baked = 0;
			std::map<std::string, size_t> kinds;
			for (auto &e : st.toc().entries()) {
				if (e.group != game::MARKER_SET_GROUP) continue;
				++sets;
				std::shared_ptr<const json::Value> v;
				try {
					auto rec = st.record(e.id);
					if (rec) v = std::make_shared<const json::Value>(rr.read_record(*rec, st.record_format_hash(e.id)));
				} catch (const std::exception &) {
				}
				if (!v) { ++failed; continue; }
				auto ms = v->find("tMarkerSet");
				size_t here = 0;
				if (ms && ms->is_array())
					for (auto &m : ms->items) {
						auto bs = m.find("ptBase");
						if (!bs || !bs->is_array()) continue;
						for (auto &b : bs->items) {
							auto cs = b.find("arPrefabCustomizations");
							if (!cs || !cs->is_array()) continue;
							for (auto &c : cs->items) {
								const int32_t prefab = id_of(c.find("snoPrefab"));
								auto list = c.find("arCustomizedMarkers");
								if (!list || !list->is_array()) continue;
								auto pre = list->items.empty() ? nullptr : read(prefab);
								for (auto &cm : list->items) {
									auto t = cm.find("tMarker");
									if (!t) continue;
									++changes, ++here;
									deeper += prefab != id_of(m.find("snoname"));
									std::string kind = "group " + std::to_string(t->find("snoname") && t->find("snoname")->is_object() ? num(*t->find("snoname"), "group") : -1);
									if (auto tb = t->find("ptBase"); tb && tb->is_array() && !tb->items.empty() && tb->items[0].find("__type")) kind += " " + tb->items[0].find("__type")->as_string();
									++kinds[kind];
									const json::Value *was = nullptr;
									size_t at = 0;
									if (!pre) ++no_prefab;
									else if (auto pm = pre->find("tMarkerSet"); pm && pm->is_array())
										for (size_t k = 0; k < pm->items.size() && !was; ++k)
											if (num(pm->items[k], "nID") == num(*t, "nID")) was = &pm->items[k], at = k;
									if (pre && !was) ++no_marker;
									bool in_chunks = false;
									if (was) {
										other += id_of(was->find("snoname")) != id_of(t->find("snoname"));
										std::string before, now;
										json::write(before, *was->find("transform"), -1), json::write(now, *t->find("transform"), -1);
										moved += before != now;
										if (auto ch = pre->find("ptChunks"); ch && ch->is_array())
											for (auto &x : ch->items)
												if (auto gs = x.find("ptInstanceGroups"); gs && gs->is_array())
													for (auto &g : gs->items)
														if (auto is = g.find("ptInstances"); is && is->is_array())
															for (auto &i : is->items)
																in_chunks = in_chunks || (id_of(i.find("snoDebugMarkerSet")) == prefab && num(i, "nDebugMarkerIndex") == int64_t(at));
										baked += in_chunks;
									}
									out << e.id << "\t" << e.name << "\t" << num(m, "nID") << "\t" << prefab << "\t" << num(*t, "nID") << "\t" << kind << "\t" << (was ? 1 : 0) << "\t"
										<< (in_chunks ? 1 : 0) << "\n";
								}
							}
						}
					}
				holders += here > 0;
			}
			std::printf("marker sets %zu, unreadable %zu; with customized markers %zu\n", sets, failed, holders);
			std::printf("customized markers %zu: of a prefab deeper than the marker's own %zu, prefab unreadable %zu, not in the prefab %zu, other SNO %zu, moved %zu, baked in the prefab too %zu\n",
						changes, deeper, no_prefab, no_marker, other, moved, baked);
			for (auto &k : kinds) std::printf("  %s: %zu\n", k.first.c_str(), k.second);
		} else if (cmd == "lights") {
			// swprobe <game> lights <defs.json> [out.ndjson]: LightInstanceData of every light definition and of every marker set's
			// lights, whole, a line each (09 W7).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			static const std::set<std::string> wanted = {"tMarkerSet", "ptBase", "nID", "snoname", "tInstanceData", "fUseLightSNOData"};
			rr.keep = [&](const game::TypeDef &t, const game::FieldDef &f) {
				return wanted.count(f.name) != 0 || t.name == "LightInstanceData" || t.name == "LightStateParams" || t.name == "InterpolationScalar" ||
					   t.name == "MaterialTexture" || t.name.find("Path") != std::string::npos || t.name.find("Interpolation") != std::string::npos || t.name.find("Range") != std::string::npos;
			};
			std::ofstream out(arg(4, "lights.ndjson"));
			size_t sets = 0, failed = 0, lights = 0, definitions = 0;
			auto line = [&](int32_t of, const std::string &name, int64_t nid, int64_t sno, int64_t use, const json::Value &data) {
				std::string t;
				json::write(t, data, -1);
				out << "{\"of\":" << of << ",\"name\":\"" << name << "\",\"nid\":" << nid << ",\"sno\":" << sno << ",\"use\":" << use << ",\"d\":" << t << "}\n";
			};
			for (auto &e : st.toc().entries()) {
				if (e.group != game::MARKER_SET_GROUP && e.group != 23) continue;
				sets += e.group != 23;
				try {
					auto rec = st.record(e.id);
					if (!rec) { ++failed; continue; }
					auto v = rr.read_record(*rec, st.record_format_hash(e.id));
					if (e.group == 23) {
						if (auto d = v.find("tInstanceData")) line(e.id, e.name, -1, e.id, -1, *d), ++definitions;
						continue;
					}
					auto ms = v.find("tMarkerSet");
					if (!ms || !ms->is_array()) continue;
					for (auto &m : ms->items) {
						auto bs = m.find("ptBase");
						if (!bs || !bs->is_array()) continue;
						for (auto &b : bs->items) {
							auto ty = b.find("__type");
							auto d = b.find("tInstanceData");
							if (!ty || ty->as_string() != "MarkerLightData" || !d) continue;
							auto sn = m.find("snoname");
							auto n = m.find("nID"), use = b.find("fUseLightSNOData");
							line(e.id, e.name, n ? n->as_int(-1) : -1, sn && sn->is_object() && sn->find("sno") ? sn->find("sno")->as_int(-1) : -1, use ? use->as_int(0) : 0, *d);
							++lights;
						}
					}
				} catch (const std::exception &) {
					++failed;
				}
			}
			std::printf("marker sets %zu, light definitions %zu, unreadable %zu; lights %zu\n", sets, definitions, failed, lights);
		} else if (cmd == "scene" || cmd == "scenes") {
			// S7 (09 W1-W3): one scene's layout, or a sweep of group 33.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(cmd == "scene" ? 4 : 3)));
			if (cmd == "scene") {
				auto sc = game::load_scene(st, defs, std::stoi(arg(3)));
				std::printf("scene %d %s: appearance %d, tile %gx%g, grid %g, %zu instances, %zu markers\n", sc.id, sc.name.c_str(), sc.appearance,
							sc.tile_x, sc.tile_y, sc.grid, sc.instances.size(), sc.markers.size());
				std::printf("  nested marker sets placed %zu, actor markers placed %zu, customized %zu\n", sc.nested, sc.actors_placed, sc.customized);
				for (auto &l : sc.layers) std::printf("  layer %d %s: %zu instances, %zu markers\n", l.marker_set, l.name.c_str(), l.instances, l.markers);
				for (auto &t : sc.terrains) {
					float lo = 1e30f, hi = -1e30f;
					for (float r : t.raw) lo = std::min(lo, r), hi = std::max(hi, r);
					std::printf("  terrain at %g,%g,%g size %gx%g density %d samples %dx%d raw %g..%g mask %dx%d layers %zu\n", t.position[0], t.position[1],
								t.position[2], t.size_x, t.size_y, t.density, t.samples_x, t.samples_y, lo, hi, t.mask_w, t.mask_h, t.layers.size());
					// W4b: how much of the tile each layer covers (its weights' share)
					std::vector<double> share(t.layers.size(), 0);
					size_t empty = 0;
					if (const char *out = std::getenv("SW_MASK_OUT"); out && !t.mask.empty()) {  // the ground from above, a PPM (y down)
						std::vector<std::array<double, 3>> mean;
						for (int32_t l : t.layers) {
							auto dm = game::draw_material(st, defs, l, true);
							std::array<double, 3> c{};
							for (size_t p = 0; p + 3 < dm.color.rgba.size(); p += 4)
								for (size_t q = 0; q < 3; ++q) c[q] += dm.color.rgba[p + q] / double(dm.color.rgba.size() / 4);
							mean.push_back(c);
						}
						std::ofstream f(out, std::ios::binary);
						f << "P6 " << t.mask_w << " " << t.mask_h << " 255\n";
						for (size_t k = 0; k + 3 < t.mask.size(); k += 4)
							for (size_t q = 0; q < 3; ++q) {
								double v = 0;
								for (size_t c = 0; c < 4; ++c) v += t.mask[k + c] / 255.0 * mean[t.mask_ids[k + c]][q];
								f.put(char(int(std::min(255.0, v))));
							}
					}
					for (size_t k = 0; k + 3 < t.mask.size(); k += 4) {
						int sum = 0;
						for (size_t c = 0; c < 4; ++c) {
							sum += t.mask[k + c];
							if (t.mask_ids[k + c] < share.size()) share[t.mask_ids[k + c]] += t.mask[k + c];
						}
						empty += sum == 0;
					}
					for (size_t k = 0; k < t.layers.size(); ++k) {
						auto le = st.toc().by_id(t.layers[k]);
						auto dm = game::draw_material(st, defs, t.layers[k], true);
						double cr = 0, cg = 0, cb = 0, n = double(dm.color.rgba.size() / 4);
						for (size_t p = 0; p + 3 < dm.color.rgba.size(); p += 4) cr += dm.color.rgba[p], cg += dm.color.rgba[p + 1], cb += dm.color.rgba[p + 2];
						std::printf("    layer %zu: %d %s, %.1f%%, colour %ux%u mean %.0f %.0f %.0f\n", k, t.layers[k], le ? le->name.c_str() : "?",
									100.0 * share[k] / (255.0 * std::max<double>(1, double(t.mask.size() / 4))), dm.color.width, dm.color.height, n ? cr / n : 0, n ? cg / n : 0, n ? cb / n : 0);
					}
					if (!t.mask.empty()) std::printf("    texels without weights: %zu of %zu; water %d material %d\n", empty, t.mask.size() / 4, int(t.water), t.material);
				}
				std::map<int32_t, size_t> apps;
				for (auto &i : sc.instances) ++apps[i.appearance];
				for (auto &kv : apps) {
					auto e = st.toc().by_id(kv.first);
					std::printf("  %7d x%-4zu %s\n", kv.first, kv.second, e ? e->name.c_str() : "?");
				}
				std::map<std::string, size_t> mk;
				for (auto &m : sc.markers) ++mk["group " + std::to_string(m.group) + " type " + std::to_string(m.type)];
				for (auto &kv : mk) std::printf("  markers %s: %zu\n", kv.first.c_str(), kv.second);
				return 0;
			}
			size_t limit = std::stoul(arg(4, "1000000")), n = 0, failed = 0, with_app = 0, app_stored = 0, inst = 0, inside = 0, unit_q = 0,
				   markers = 0, inst_app_stored = 0, checked_apps = 0, nested = 0, actors_placed = 0, lights = 0, light_in = 0, particles = 0,
				   effect_groups = 0;
			std::map<int, size_t> light_types;
			std::set<int32_t> particle_ids;
			std::map<int32_t, size_t> marker_groups;
			std::set<int32_t> apps;
			for (auto &e : st.toc().entries()) {
				if (e.group != game::SCENE_GROUP) continue;
				if (n + failed >= limit) break;
				game::SceneLayout sc;
				try {
					sc = game::load_scene(st, defs, e.id);
				} catch (const std::exception &) {
					++failed;
					continue;
				}
				++n;
				if (sc.appearance > 0) ++with_app, app_stored += st.record(sc.appearance).has_value();
				for (auto &i : sc.instances) {
					++inst;
					apps.insert(i.appearance);
					bool in = true;
					for (int k = 0; k < 3; ++k)
						in &= std::abs(i.position[size_t(k)] - sc.bounds_center[size_t(k)]) <= sc.bounds_extent[size_t(k)] + 1.0f;
					inside += in;
					float qq = 0;
					for (float c : i.rotation) qq += c * c;
					unit_q += std::abs(qq - 1) < 1e-3f;
				}
				markers += sc.markers.size();
				nested += sc.nested, actors_placed += sc.actors_placed;
				for (auto &m : sc.markers) ++marker_groups[m.group];
				for (auto &l : sc.lights) {
					++lights, ++light_types[l.type];
					bool in = l.radius > 0 && l.intensity >= 0;
					for (int k = 0; k < 3; ++k)
						in &= std::abs(l.position[size_t(k)] - sc.bounds_center[size_t(k)]) <= sc.bounds_extent[size_t(k)] + 1.0f;
					light_in += in;
				}
				particles += sc.particles.size(), effect_groups += sc.effect_groups;
				for (auto &p : sc.particles) particle_ids.insert(p.particle);
			}
			for (int32_t a : apps) {
				if (checked_apps >= 2000) break;
				++checked_apps, inst_app_stored += st.record(a).has_value();
			}
			std::printf("scenes %zu, unreadable %zu; with an appearance %zu (stored %zu)\n", n, failed, with_app, app_stored);
			std::printf("instances %zu: inside the scene bounds (+1 m) %zu, unit rotation %zu; distinct appearances %zu, of %zu checked stored %zu\n", inst,
						inside, unit_q, apps.size(), checked_apps, inst_app_stored);
			std::printf("nested marker sets placed %zu, actor markers placed as their appearance %zu (both in the instances above)\n", nested, actors_placed);
			std::printf("lights %zu (inside the bounds with a radius %zu):", lights, light_in);
			for (auto &kv : light_types) std::printf(" type %d x%zu", kv.first, kv.second);
			std::printf("\nparticle placements %zu from %zu effect group markers; distinct particles %zu\n", particles, effect_groups, particle_ids.size());
			size_t p_read = 0, p_fail = 0, p_mesh = 0, p_emits = 0, p_mask = 0, p_color = 0;
			std::map<std::string, size_t> emitters;
			for (int32_t id : particle_ids) {
				if (p_read + p_fail >= 1500) break;
				try {
					auto p = game::load_particle(st, defs, id);
					++p_read, p_mesh += p.appearance > 0, p_emits += (p.spawn_rate > 0 || p.count > 0);
					p_mask += p.mask_texture > 0, p_color += p.color_texture > 0;
					++emitters[p.emitter.empty() ? "(none)" : p.emitter];
				} catch (const std::exception &) {
					++p_fail;
				}
			}
			std::printf("particles read %zu, failed %zu: mesh %zu, emitting (rate or count) %zu, mask slot 12 %zu, colour slot 11 %zu\n", p_read, p_fail,
						p_mesh, p_emits, p_mask, p_color);
			for (auto &kv : emitters) std::printf("  emitter %s x%zu\n", kv.first.c_str(), kv.second);
			std::printf("markers naming an SNO %zu:", markers);
			for (auto &kv : marker_groups) std::printf(" group %d x%zu", kv.first, kv.second);
			std::printf("\n");
			return 0;
		} else if (cmd == "npcsets") {
			// NPC component sets (group 2): which appearance suffix each component type takes (07 A14).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t sets = 0, failed = 0, with_looks = 0;
			std::map<std::string, size_t> pair;  // "type N -> SUF" when the suffix's style numbers equal the type's styles
			std::map<std::string, size_t> suffixes;
			for (auto &e : st.toc().entries()) {
				if (e.group != 2) continue;
				json::Value r;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					r = rr.read_record(*rec, st.record_format_hash(e.id));
				} catch (const std::exception &) {
					++failed;
					continue;
				}
				auto t = r.find("__type");
				if (!t || t->as_string() != "NPCComponentSetDefinition") continue;
				++sets;
				std::map<std::string, std::set<int>> by_suffix;
				if (auto apps = r.find("arAppearances"); apps && apps->is_array())
					for (auto &a : apps->items) {
						auto n = a.find("name");
						if (!n) continue;
						std::string name = n->as_string();
						// ..._NN_SUF
						auto u2 = name.rfind('_');
						if (u2 == std::string::npos || u2 < 3) continue;
						auto u1 = name.rfind('_', u2 - 1);
						if (u1 == std::string::npos) continue;
						std::string nn = name.substr(u1 + 1, u2 - u1 - 1), suf = name.substr(u2 + 1);
						if (nn.empty() || nn.find_first_not_of("0123456789") != std::string::npos) continue;
						by_suffix[suf].insert(std::stoi(nn));
						++suffixes[suf];
					}
				if (auto ps = r.find("arNPCComponentStylesPerType"); ps && ps->is_array())
					for (size_t ty = 0; ty < ps->items.size(); ++ty) {
						std::set<int> styles;
						for (auto &v : ps->items[ty].items) styles.insert(int(v.as_int()));
						if (styles.empty()) continue;
						std::vector<std::string> hits;
						for (auto &kv : by_suffix)
							if (kv.second == styles) hits.push_back(kv.first);
						if (hits.size() == 1) ++pair["type " + std::to_string(ty) + " -> " + hits[0] + " (only match)"];
						else ++pair["type " + std::to_string(ty) + " -> " + std::to_string(hits.size()) + " matches"];
					}
			}
			std::printf("component sets %zu, unreadable %zu\n", sets, failed);
			for (auto &kv : pair) std::printf("  %-22s %zu\n", kv.first.c_str(), kv.second);
			std::printf("suffixes:");
			for (auto &kv : suffixes) std::printf(" %s %zu", kv.first.c_str(), kv.second);
			std::printf("\n");
			(void)with_looks;
			return 0;
		} else if (cmd == "animroot") {
			// 10 M4: which animations carry per-keyframe root motion (pwvNonlinearOffset, pflFacingYaw,
			// pflRootScale, and the two unnamed arrays beside them): animroot <defs> [limit] [name part]
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			size_t limit = std::stoul(arg(4, "100000"));
			std::string part = arg(5);
			game::RecordReader rr(defs);
			std::map<std::string, size_t> nonempty;
			size_t n = 0, shown = 0;
			const char *keys[] = {"pwvNonlinearOffset", "unk_5cd81c8", "unk_fa7ecfb", "pflFacingYaw", "pflRootScale", "unk_7c60205"};
			for (auto &e : st.toc().entries()) {
				if (e.group != 6 || n >= limit) continue;
				if (!part.empty()) {
					std::string lo = e.name;
					for (auto &ch : lo) ch = char(std::tolower(ch));
					if (lo.find(part) == std::string::npos) continue;
				}
				try {
					auto rec = st.record(e.id);
					auto pl = st.try_read(game::Part::Payload, e.id);
					if (!rec || !pl) continue;
					rr.external = &*pl;
					json::Value v = rr.read_record(*rec, st.record_format_hash(e.id));
					++n;
					auto perms = v.find("ptPermutations");
					if (!perms || perms->items.empty()) continue;
					auto pd = perms->items[0].find("ptPayloadData");
					if (!pd || !pd->is_array() || pd->items.empty()) continue;
					std::string line;
					for (auto k : keys) {
						auto a = pd->items[0].find(k);
						if (a && a->is_array() && !a->items.empty()) {
							nonempty[k]++;
							std::string js;
							json::Value first = a->items.front(), last = a->items.back();
							std::string f, l;
							json::write(f, first, 0), json::write(l, last, 0);
							line += std::string(" ") + k + "[" + std::to_string(a->items.size()) + "] " + f + " .. " + l;
						}
					}
					if (!line.empty() && shown < 40) {
						++shown;
						auto vel = perms->items[0].find("wvAvgVel");
						std::string vs;
						if (vel) json::write(vs, *vel, 0);
						std::printf("%d %s (vel %s):%s\n", e.id, e.name.c_str(), vs.c_str(), line.c_str());
					}
				} catch (const std::exception &) {
				}
			}
			std::printf("animations read %zu\n", n);
			for (auto &kv : nonempty) std::printf("  %s non-empty in %zu\n", kv.first.c_str(), kv.second);
			return 0;
		} else if (cmd == "anim" || cmd == "anims") {
			// Animations (08): one, with its binding to its appearance's skeleton and frame 0 against
			// the bind pose; or a sweep over group 6.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(cmd == "anim" ? 4 : 3)));
			auto load_anim = [&](int32_t id) { return game::load_animation(st, defs, id); };
			std::map<int32_t, game::Appearance> apps;
			auto app_of = [&](int32_t id) -> const game::Appearance * {
				auto it = apps.find(id);
				if (it == apps.end()) {
					try {
						Bytes pl;
						it = apps.emplace(id, game::load_appearance(st, defs, id, pl)).first;
					} catch (const std::exception &) {
						return nullptr;
					}
				}
				return &it->second;
			};
			// Frame 0 against the bind pose (parent-relative): rotation angle and translation distance.
			struct Cmp {
				size_t bones = 0, bound = 0, rot = 0, rot_close = 0, rot_none = 0, tr = 0, tr_close = 0, tr_none = 0, none_rest_identity = 0;
				double rot_err = 0, tr_err = 0;
			};
			auto compare = [&](const game::Permutation &p, const game::Appearance &a, Cmp &c) {
				auto bind = game::bind_bones(p, a);
				auto pose = p.sample(0);
				for (size_t b = 0; b < bind.size(); ++b) {
					++c.bones;
					if (bind[b] < 0) continue;
					++c.bound;
					const auto &rest = a.bones[size_t(bind[b])].parent_relative;
					if (pose[b].has_rotation) {
						float d = std::fabs(pose[b].q[0] * rest.q[0] + pose[b].q[1] * rest.q[1] + pose[b].q[2] * rest.q[2] + pose[b].q[3] * rest.q[3]);
						double ang = 2 * std::acos(std::min(d, 1.f)) * 57.2958;
						++c.rot, c.rot_close += ang < 30, c.rot_err += ang;
					} else {
						++c.rot_none;
						float w = std::fabs(rest.q[3]);
						c.none_rest_identity += 2 * std::acos(std::min(w, 1.f)) * 57.2958 < 1;
					}
					if (pose[b].has_translation) {
						double dd = 0;
						for (int k = 0; k < 3; ++k) dd += (pose[b].t[k] - rest.p[k]) * (pose[b].t[k] - rest.p[k]);
						double rl = std::sqrt(rest.p[0] * rest.p[0] + rest.p[1] * rest.p[1] + rest.p[2] * rest.p[2]);
						++c.tr, c.tr_close += std::sqrt(dd) < 0.1 * std::max(rl, 0.05), c.tr_err += std::sqrt(dd);
					} else {
						++c.tr_none;
					}
				}
			};
			auto print_cmp = [](const Cmp &c) {
				std::printf("bones %zu, bound to the skeleton %zu; frame 0 vs bind: rotation curves %zu (within 30 deg %zu, mean %.1f deg), none %zu; "
							
							"translation curves %zu (within 10%% %zu, mean %.4f), none %zu; bones without rotation whose bind rotation is identity: %zu\n",
							c.bones, c.bound, c.rot, c.rot_close, c.rot ? c.rot_err / c.rot : 0, c.rot_none, c.tr, c.tr_close, c.tr ? c.tr_err / c.tr : 0, c.tr_none,
							c.none_rest_identity);
			};
			if (cmd == "anim") {
				int32_t id = std::stoi(arg(3));
				auto an = load_anim(id);
				std::printf("animation %d %s: appearance %d, playback %d, permutations %zu\n", id, an.name.c_str(), an.appearance, an.playback, an.permutations.size());
				for (auto &p : an.permutations) {
					std::printf("  permutation %u: flags %x, %d keyframes at %.0f fps (%.2f s), bones %zu, scale curves %zu, root offset %zu facing %zu root scale %zu\n", p.id, p.flags, p.keyframes, p.fps,
								p.duration(), p.bone_hashes.size(), p.scale.size(), p.root_offset.size(), p.facing_yaw.size(), p.root_scale.size());
					if (auto a = app_of(an.appearance)) {
						Cmp c;
						compare(p, *a, c);
						std::printf("  ");
						print_cmp(c);
					}
					if (!p.root_offset.empty() || !p.facing_yaw.empty() || !p.root_scale.empty()) {
						auto r0 = p.sample_root_motion(0.f);
						auto r1 = p.sample_root_motion(float(std::max(p.keyframes - 1, 0)));
						std::printf("    root motion: start off (%.3f %.3f %.3f) yaw %.3f scale %.3f; end off (%.3f %.3f %.3f) yaw %.3f scale %.3f\n",
									r0.offset[0], r0.offset[1], r0.offset[2], r0.yaw, r0.scale,
									r1.offset[0], r1.offset[1], r1.offset[2], r1.yaw, r1.scale);
						if (auto a2 = app_of(an.appearance)) {
							size_t pi = size_t(&p - an.permutations.data());
							auto clip = game::make_clip(an, pi, *a2);
							auto c0 = clip.sample_root_motion(0.f);
							auto c1 = clip.sample_root_motion(clip.times.empty() ? 0.f : clip.times.back());
							std::printf("    clip root: start (%.3f %.3f %.3f) yaw %.3f scale %.3f; end (%.3f %.3f %.3f) yaw %.3f scale %.3f\n",
										c0.offset[0], c0.offset[1], c0.offset[2], c0.yaw, c0.scale,
										c1.offset[0], c1.offset[1], c1.offset[2], c1.yaw, c1.scale);
						}
					}
				}
				return 0;
			}
			if (arg(4, "") == "index") {
				auto t0 = std::chrono::steady_clock::now();
				auto idx = game::animation_index(st, defs);
				size_t total = 0, most = 0;
				int32_t most_id = 0;
				for (auto &kv : idx) {
					total += kv.second.size();
					if (kv.second.size() > most) most = kv.second.size(), most_id = kv.first;
				}
				std::printf("index: %zu appearances with %zu animations; most: appearance %d with %zu; %.1f s\n", idx.size(), total, most_id, most,
							std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count());
				auto g = idx.find(111885);
				if (g != idx.end()) std::printf("Goatman_melee (111885): %zu animations\n", g->second.size());
				return 0;
			}
			size_t want = std::stoul(arg(4, "500")), n = 0, ok = 0, failed = 0, unread = 0, no_app = 0, perms = 0, curves = 0, keys = 0;
			std::map<std::string, size_t> errors;
			std::map<int, size_t> widths;
			Cmp total;
			std::vector<int32_t> ids;
			for (auto &e : st.toc().entries())
				if (e.group == game::ANIMATION_GROUP) ids.push_back(e.id);
			size_t step = std::max<size_t>(1, ids.size() / std::max<size_t>(want, 1));
			auto t0 = std::chrono::steady_clock::now();
			for (size_t i = 0; i < ids.size() && n < want; i += step) {
				++n;
				game::Animation an;
				try {
					an = load_anim(ids[i]);
				} catch (const NotFoundError &) {
					++unread;
					continue;
				} catch (const std::exception &ex) {
					++failed, ++errors[ex.what()];
					continue;
				}
				++ok;
				for (auto &p : an.permutations) {
					++perms, ++widths[p.keyframes < 256 ? 1 : p.keyframes < 65536 ? 2 : 4];
					for (auto *set : {&p.rotation, &p.translation, &p.scale})
						for (auto &c : *set) curves += !c.empty(), keys += c.frames.size();
					if (auto a = app_of(an.appearance)) compare(p, *a, total);
					else ++no_app;
				}
			}
			double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
			std::printf("animations tried %zu: read %zu, failed %zu, not stored %zu; permutations %zu (index width 1/2/4: %zu/%zu/%zu), curves %zu, keys %zu, "
						"appearance not readable %zu; %.1f s\n",
						n, ok, failed, unread, perms, widths[1], widths[2], widths[4], curves, keys, no_app, secs);
			print_cmp(total);
			for (auto &kv : errors) std::printf("  %zu  %s\n", kv.second, kv.first.c_str());
			return 0;
		} else if (cmd == "fields") {
			// What the records of a group fill their fields with: fields <group> <defs> [names not to read, by commas].
			// A line per field: in how many records it stands, in how many unlike the commonest, the values with the first records of each.
			const int32_t group = std::stoi(arg(3));
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(4)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			std::set<std::string> without;
			std::stringstream names(arg(5, ""));
			for (std::string one; std::getline(names, one, ',');) without.insert(one);
			rr.keep = [&](const game::TypeDef &, const game::FieldDef &f) { return !without.count(f.name); };
			struct Seen {
				size_t n = 0;
				std::string who;
			};
			std::map<std::string, std::map<std::string, Seen>> all;
			std::map<std::string, std::string> here;
			std::function<void(const json::Value &, const std::string &, int)> walk = [&](const json::Value &v, const std::string &path, int deep) {
				if (v.is_object() && !v.find("sno") && deep < 7) {
					for (auto &kv : v.fields)
						if (kv.first != "__type") walk(kv.second, path + "." + kv.first, deep + 1);
				} else if (v.is_array() && !v.items.empty() && v.items[0].is_object()) {
					here[path + "#"] = std::to_string(v.items.size());
					for (size_t i = 0; i < v.items.size() && i < 24; ++i) walk(v.items[i], path + "[]", deep + 1);
				} else {
					std::string out;
					if (auto n = v.is_object() ? v.find("name") : nullptr) out = n->as_string();
					else json::write(out, v, -1);
					auto &to = here[path];
					// (of many in one record the first that says something)
					if (to.empty() || to == "0" || to == "0.0" || to == "null" || to == "[]") to = out.substr(0, 60);
				}
			};
			size_t records = 0, bad = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != group) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					here.clear();
					walk(rr.read_record(*rec, st.record_format_hash(e.id)), "", 0);
					++records;
				} catch (const std::exception &) {
					++bad;
					continue;
				}
				for (auto &kv : here) {
					auto &vs = all[kv.first];
					auto &x = vs[vs.size() < 300 || vs.count(kv.second) ? kv.second : std::string("(others)")];
					if (x.n++ < 3) x.who += " " + std::to_string(e.id) + ":" + e.name;
				}
			}
			std::cout << "records " << records << ", failed " << bad << "\n";
			for (auto &kv : all) {
				size_t n = 0, most = 0;
				std::vector<std::pair<size_t, std::string>> top;
				for (auto &x : kv.second) n += x.second.n, most = std::max(most, x.second.n), top.push_back({x.second.n, x.first});
				std::sort(top.rbegin(), top.rend());
				std::cout << kv.first << "\tin " << n << "\tunlike the commonest " << n - most << "\t";
				for (size_t i = 0; i < top.size() && i < 14; ++i) std::cout << (i ? " | " : "") << top[i].second << " x" << top[i].first;
				std::cout << "\n";
				for (size_t i = 1; i < top.size() && i < 7; ++i) std::cout << "    " << top[i].second << ":" << kv.second[top[i].second].who << "\n";
			}
			return 0;
		} else if (cmd == "materials") {
			// Sweep of group 57 (A8): shaders, flag bits, texture slots and values per shader.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "1000000")), n = 0, bad = 0, unreadable = 0;
			std::map<std::string, size_t> shaders, values, slots_named;
			std::map<int, size_t> bits, slots;
			for (auto &e : st.toc().entries()) {
				if (e.group != game::MATERIAL_GROUP || n >= limit) continue;
				std::optional<Bytes> rec;
				try {
					rec = st.record(e.id);
				} catch (const std::exception &) {
					++unreadable;  // encrypted (content not yet released) and similar
					continue;
				}
				if (!rec) continue;
				++n;
				try {
					auto m = game::material_params(rr.read_record(*rec, st.record_format_hash(e.id)));
					++shaders[m.shader_name];
					for (int b = 0; b < 32; ++b) bits[b] += (m.flags >> b) & 1;
					for (auto &t : m.textures) ++slots[t.slot], ++slots_named[m.shader_name + " / slot " + std::to_string(t.slot)];
					for (auto &kv : m.value_names)
						++values[std::string(m.vectors.count(kv.first) ? "vec " : "scalar ") + std::to_string(kv.first) + " " + kv.second];
				} catch (const std::exception &) {
					++bad;
				}
			}
			auto top = [](const char *title, auto &m, size_t k) {
				std::vector<std::pair<size_t, std::string>> v;
				for (auto &kv : m) {
					std::ostringstream o;
					o << kv.first;
					v.push_back({kv.second, o.str()});
				}
				std::sort(v.rbegin(), v.rend());
				std::cout << title << " (" << v.size() << ")\n";
				for (size_t i = 0; i < v.size() && i < k; ++i) std::cout << "  " << v[i].first << "\t" << v[i].second << "\n";
			};
			std::cout << "materials " << n << ", failed " << bad << ", unreadable " << unreadable << "\n";
			top("shaders", shaders, 40);
			top("flag bits", bits, 32);
			top("texture slots", slots, 60);
			top("values", values, 120);
			top("slots by shader", slots_named, 80);
			return 0;
		} else if (cmd == "record" || cmd == "records") {
			game::SnoStore st(s);
			if (const char *loc = std::getenv("SW_LOCALE")) st.set_locale(loc);
			game::TypeDefs defs = game::TypeDefs::load(read_file(cmd == "record" ? arg(4) : arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			if (cmd == "record" && (arg(3).find(',') != std::string::npos || arg(3)[0] == '@')) {
				// A comma-separated list ("@file" reads it from a file): "<id>\t<json>" per record.
				std::string list = arg(3);
				if (list[0] == '@') {
					Bytes b = read_file(list.substr(1));
					list.assign(b.begin(), b.end());
					while (!list.empty() && (list.back() == '\n' || list.back() == '\r')) list.pop_back();
				}
				for (size_t a = 0; a < list.size();) {
					size_t b = list.find(',', a);
					if (b == std::string::npos) b = list.size();
					int32_t id = std::stoi(list.substr(a, b - a));
					a = b + 1;
					try {
						auto rec = st.record(id);
						if (!rec) continue;
						std::string out;
						json::write(out, rr.read_record(*rec, st.record_format_hash(id)), 0);
						std::cout << id << "\t" << out << "\n";
					} catch (const std::exception &ex) {
						std::cerr << id << ": " << ex.what() << "\n";
					}
				}
				return 0;
			}
			if (cmd == "record") {
				int32_t id = std::stoi(arg(3));
				auto e = st.toc().by_id(id);
				if (!e) throw NotFoundError("SNO " + arg(3) + " is not in CoreTOC");
				game::RecordStats stats;
				auto rec = st.record(id);
				if (!rec) throw NotFoundError("no record for SNO " + arg(3));
				// SW_EXTERNAL=1: read external struct arrays from the payload (04 R3a).
				std::optional<Bytes> ext_payload;
				if (std::getenv("SW_EXTERNAL")) {
					ext_payload = st.try_read(game::Part::Payload, id);
					if (ext_payload) rr.external = &*ext_payload;
				}
				json::Value v = rr.read_record(*rec, st.record_format_hash(id), &stats);
				std::string out;
				json::write(out, v, 1);
				std::cout << out << "\n";
				for (auto &kv : stats.other_kinds) std::cerr << "raw kind " << kv.first << ": " << kv.second << "\n";
				return 0;
			}
			// Sweep: up to `per` records spread over each group.
			size_t per = std::stoul(arg(4, "50"));
			std::map<int32_t, std::vector<int32_t>> ids;
			for (auto &e : st.toc().entries()) ids[e.group].push_back(e.id);
			game::RecordStats stats;
			size_t ok = 0, bad = 0, missing = 0, notype = 0;
			for (auto &kv : ids) {
				int32_t g = kv.first;
				uint32_t fmt = st.toc().format_hash(g);
				if (!defs.by_format_hash(fmt)) {
					notype += kv.second.size();
					std::printf("group %d: no record type for format hash %08x (%zu SNOs)\n", g, fmt, kv.second.size());
					continue;
				}
				size_t step = std::max<size_t>(1, kv.second.size() / per), gok = 0, gbad = 0, gmiss = 0;
				std::string first_error;
				for (size_t i = 0; i < kv.second.size(); i += step) {
					std::optional<Bytes> rec;
					uint32_t rfmt = fmt;
					try {
						rec = st.record(kv.second[i]);
						rfmt = st.record_format_hash(kv.second[i]);
					} catch (const std::exception &) {
					}
					if (!rec) {
						++gmiss;
						continue;
					}
					try {
						rr.read_record(*rec, rfmt, &stats);
						++gok;
					} catch (const std::exception &ex) {
						if (gbad++ == 0) first_error = "SNO " + std::to_string(kv.second[i]) + ": " + ex.what();
					}
				}
				ok += gok, bad += gbad, missing += gmiss;
				std::printf("group %d %s: ok %zu, failed %zu, no record %zu%s%s\n", g, defs.by_format_hash(fmt)->name.c_str(), gok, gbad, gmiss,
							first_error.empty() ? "" : " | ", first_error.c_str());
			}
			std::printf("records ok %zu, failed %zu, no record %zu, SNOs in groups without a type %zu, external arrays %zu, combined files %zu\n",
						ok, bad, missing, notype, stats.external_arrays, st.combined_files_read());
			for (auto &kv : stats.other_kinds) std::printf("raw kind %s: %zu\n", kv.first.c_str(), kv.second);
			return bad ? 1 : 0;
		} else if (cmd == "model" || cmd == "models") {
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(cmd == "model" ? arg(4) : arg(3)));
			auto load_app = [&](int32_t id, Bytes &payload) { return game::load_appearance(st, defs, id, payload); };
			std::map<int32_t, std::optional<game::RgbaImage>> tex_cache;
			auto color_of = [&](int32_t material) {
				auto it = tex_cache.find(material);
				if (it == tex_cache.end()) it = tex_cache.emplace(material, game::material_color(st, defs, material)).first;
				return it->second;
			};
			auto textures_for = [&](const std::vector<game::Mesh> &meshes) {
				std::map<int32_t, game::RgbaImage> m;
				for (auto &x : meshes)
					if (x.material > 0 && !m.count(x.material))
						if (auto c = color_of(x.material)) m[x.material] = *c;
				return m;
			};
			// A5 check: does composing parent_relative give `transform`?
			auto bone_check = [&](const game::Appearance &a, size_t &ok, size_t &bad) {
				auto w = game::bone_world_matrices(a);
				for (size_t i = 0; i < a.bones.size(); ++i) {
					auto t = game::transform_matrix(a.bones[i].transform);
					float d = 0;
					for (int k = 0; k < 16; ++k) d = std::max(d, std::fabs(t[k] - w[i][k]));
					d < 1e-3f ? ++ok : ++bad;
				}
			};
			if (cmd == "model") {
				int32_t id = std::stoi(arg(3));
				size_t lod = std::stoul(arg(6, "0")), look = std::stoul(arg(7, "0"));
				Bytes payload;
				game::Appearance a = load_app(id, payload);
				game::MeshStats ms;
				auto meshes = game::build_meshes(a, payload, lod, look, &ms);
				size_t verts = 0, tris = 0;
				for (auto &m : meshes) verts += m.positions.size() / 3, tris += m.indices.size() / 3;
				size_t bok = 0, bbad = 0;
				bone_check(a, bok, bbad);
				std::printf("appearance %d %s: chunks %zu, LODs %zu, bones %zu (transform = composed parent-relative: %zu, differs %zu), looks %zu, materials %zu\n", id,
							a.name.c_str(), a.chunks.size(), a.lod_count(), a.bones.size(), bok, bbad, a.looks.size(), a.materials.size());
				std::printf("LOD %zu look %zu: meshes %zu, vertices %zu, triangles %zu; unknown formats %zu, bad ranges %zu, bad indices %zu, bad bones %zu\n", lod,
							look, meshes.size(), verts, tris, ms.unknown_formats, ms.bad_ranges, ms.bad_indices, ms.bad_bones);
				for (auto &c : a.chunks)
					for (auto &vb : c.vertex_buffers) {
						std::printf("  vertex buffer format %d stride %u%s:", vb.format, vb.stride, vb.optional ? " optional" : "");
						for (auto &e : vb.elements) std::printf(" %u/%u@%u", e.semantic, e.format, e.offset);
						std::printf("\n");
					}
				auto tex = textures_for(meshes);
				std::map<int32_t, game::DrawMaterial> draw;
				for (auto &m : meshes)
					if (m.material > 0 && !draw.count(m.material)) {
						auto &d = draw[m.material] = game::draw_material(st, defs, m.material);
						std::printf("  material %d: shader %s, alpha %d%s%s, colour %s, normal %s, orm %s, emissive %s\n", m.material, d.shader.c_str(), int(d.alpha),
									d.double_sided ? ", two-sided" : "", d.unlit ? ", unlit" : "", d.color.rgba.empty() ? "-" : "yes", d.normal.rgba.empty() ? "-" : "yes",
									d.apart ? "apart" : d.orm.rgba.empty() ? "-" : "yes", d.emissive.rgba.empty() ? "-" : "yes");
					}
				for (auto &m : meshes)
					std::printf("  mesh chunk %d sub %d: %zu vertices, %zu triangles, material %d%s%s%s\n", m.chunk, m.sub_object, m.positions.size() / 3,
								m.indices.size() / 3, m.material, tex.count(m.material) ? " (colour texture)" : "", m.joints.empty() ? "" : ", skinned",
								m.visible ? "" : ", hidden in this look");
				// SW_ANIMS=<id>,<id>,...: add those animations to the GLB.
				std::vector<game::Clip> clips;
				if (const char *al = std::getenv("SW_ANIMS")) {
					std::string list = al;
					for (size_t at = 0; at < list.size();) {
						size_t comma = list.find(',', at);
						int32_t an = std::stoi(list.substr(at, comma - at));
						auto anim = game::load_animation(st, defs, an);
						clips.push_back(game::make_clip(anim, 0, a));
						std::printf("  animation %d %s: %zu keys, %zu tracks\n", an, anim.name.c_str(), clips.back().times.size(), clips.back().tracks.size());
						if (comma == std::string::npos) break;
						at = comma + 1;
					}
				}
				Bytes glb = game::export_glb(a, meshes, draw, clips);
				std::string gp = arg(5) + ".glb";
				FILE *f = std::fopen(gp.c_str(), "wb");
				if (!f) throw NotFoundError("cannot write " + gp);
				std::fwrite(glb.data(), 1, glb.size(), f);
				std::fclose(f);
				auto img = game::render_preview(meshes, tex);
				png::write_rgba(arg(5) + ".png", img.rgba.data(), img.width, img.height);
				std::printf("written %s and %s.png\n", gp.c_str(), arg(5).c_str());
				return 0;
			}
			size_t want = std::stoul(arg(4, "300"));
			std::string out_dir = arg(5);
			std::vector<int32_t> ids;
			for (auto &e : st.toc().entries())
				if (e.group == game::APPEARANCE_GROUP) ids.push_back(e.id);
			size_t step = std::max<size_t>(1, ids.size() / std::max<size_t>(1, want));
			size_t tan_tris = 0, tan_u = 0, tan_v = 0, tan_nv = 0;
			size_t tried = 0, ok = 0, no_record = 0, no_payload = 0, failed = 0, empty = 0, skinned = 0, written = 0, bones_ok = 0, bones_bad = 0;
			game::MeshStats ms;
			std::map<std::string, size_t> layouts;
			std::string first_fail;
			for (size_t i = 0; i < ids.size(); i += step) {
				++tried;
				Bytes payload;
				game::Appearance a;
				try {
					a = load_app(ids[i], payload);
				} catch (const NotFoundError &ex) {
					std::string w = ex.what();
					w.find("payload") != std::string::npos ? ++no_payload : ++no_record;
					continue;
				} catch (const std::exception &ex) {
					if (failed++ == 0) first_fail = std::to_string(ids[i]) + ": " + ex.what();
					continue;
				}
				try {
					auto meshes = game::build_meshes(a, payload, 0, 0, &ms);
					for (auto &mm : meshes) {
						auto tc = game::check_tangents(mm);
						tan_tris += tc.triangles, tan_u += tc.t_along_u, tan_v += tc.b_along_v, tan_nv += tc.b_against_v;
					}
					bone_check(a, bones_ok, bones_bad);
					for (auto &c : a.chunks)
						for (auto &vb : c.vertex_buffers) {
							std::string k = "format " + std::to_string(vb.format) + " stride " + std::to_string(vb.stride) + ":";
							for (auto &e : vb.elements) k += " " + std::to_string(e.semantic) + "/" + std::to_string(e.format);
							++layouts[k];
						}
					if (meshes.empty()) {
						++empty;
						continue;
					}
					++ok;
					bool sk = false;
					for (auto &m : meshes) sk |= !m.joints.empty();
					skinned += sk;
					if (!out_dir.empty() && written < 40 && (written < 20 || sk)) {
						auto img = game::render_preview(meshes, textures_for(meshes), 384);
						png::write_rgba(out_dir + "/" + std::to_string(a.id) + "_" + a.name + ".png", img.rgba.data(), img.width, img.height);
						++written;
					}
				} catch (const std::exception &ex) {
					if (failed++ == 0) first_fail = std::to_string(ids[i]) + ": " + ex.what();
				}
			}
			std::printf("appearances tried %zu: meshes built %zu (skinned %zu), no meshes %zu, no record %zu, no payload %zu, failed %zu%s%s\n", tried, ok,
						skinned, empty, no_record, no_payload, failed, first_fail.empty() ? "" : "; first: ", first_fail.c_str());
			std::printf("unknown formats %zu, bad ranges %zu, bad indices %zu, bad bones %zu; bone transform = composed parent-relative %zu, differs %zu\n",
						ms.unknown_formats, ms.bad_ranges, ms.bad_indices, ms.bad_bones, bones_ok, bones_bad);
			std::printf("sub-objects not drawn at LOD 0, look 0: no material %zu, hidden in the look %zu\n", ms.no_material, ms.hidden);
			std::printf("tangents (A2b): triangles %zu, T along +U %zu, w*cross(N,T) along +V %zu, along -V %zu\n", tan_tris, tan_u, tan_v, tan_nv);
			std::vector<std::pair<size_t, std::string>> top;
			for (auto &kv : layouts) top.push_back({kv.second, kv.first});
			std::sort(top.rbegin(), top.rend());
			for (size_t i = 0; i < top.size() && i < 20; ++i) std::printf("  %5zu  %s\n", top[i].first, top[i].second.c_str());
			return 0;
		} else if (cmd == "text" || cmd == "texts" || cmd == "balance" || cmd == "links" || cmd == "graph") {
			game::SnoStore st(s);
			if (const char *loc = std::getenv("SW_LOCALE")) st.set_locale(loc);
			bool id_first = cmd == "text" || cmd == "links";
			game::TypeDefs defs = game::TypeDefs::load(read_file(id_first ? arg(4) : arg(3)));
			auto name_of = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? std::to_string(e->group) + ":" + e->name : std::string("(not in CoreTOC)");
			};
			game::Texts texts(st, defs);
			if (cmd == "text") {
				int32_t id = std::stoi(arg(3));
				auto e = st.toc().by_id(id);
				if (!e) throw NotFoundError("SNO " + arg(3) + " is not in CoreTOC");
				const game::StringTable *t = e->group == game::STRING_LIST_GROUP ? texts.list(id) : texts.list_for(id);
				if (!t) {
					std::printf("%s: no string list (looked for %s_%s)\n", name_of(id).c_str(), texts.group_prefix(e->group).c_str(), e->name.c_str());
					return 1;
				}
				std::printf("%s -> string list %d %s, %zu entries\n", name_of(id).c_str(), t->id, t->name.c_str(), t->entries.size());
				for (auto &x : t->entries) std::printf("  %-24s %08x %s\n", x.label.c_str(), x.hash, x.text.c_str());
				return 0;
			}
			if (cmd == "texts") {
				// T2 on CoreTOC alone: names "<prefix>_<SNO name>" against the groups' prefixes.
				std::map<std::string, std::vector<int32_t>> groups_of_prefix;
				for (auto &kv : st.toc().counts_per_group()) {
					std::string p = texts.group_prefix(kv.first);
					if (!p.empty()) groups_of_prefix[p].push_back(kv.first);
				}
				size_t lists = 0, named = 0, no_prefix = 0, no_target = 0;
				std::map<std::string, size_t> unmatched_prefixes, other_prefix_group;
				for (auto &e : st.toc().entries()) {
					if (e.group != game::STRING_LIST_GROUP) continue;
					++lists;
					size_t us = e.name.find('_');
					std::string p = us == std::string::npos ? std::string() : e.name.substr(0, us);
					auto g = groups_of_prefix.find(p);
					if (g == groups_of_prefix.end()) {
						++no_prefix;
						++unmatched_prefixes[p];
						// Which group holds a SNO of the rest of the name?
						if (us != std::string::npos)
							for (auto &kv : st.toc().counts_per_group())
								if (st.toc().by_name(kv.first, e.name.substr(us + 1))) {
									++other_prefix_group[p + " -> " + texts.group_prefix(kv.first) + " (" + std::to_string(kv.first) + ")"];
									break;
								}
						continue;
					}
					bool found = false;
					for (int32_t gr : g->second)
						if (st.toc().by_name(gr, e.name.substr(us + 1))) found = true;
					found ? ++named : ++no_target;
				}
				std::printf("string lists %zu: named after a SNO %zu, prefix of a group but no such SNO %zu, other names %zu\n", lists, named, no_target,
							no_prefix);
				std::vector<std::pair<size_t, std::string>> top;
				for (auto &kv : unmatched_prefixes) top.push_back({kv.second, kv.first});
				std::sort(top.rbegin(), top.rend());
				std::printf("most common other prefixes:");
				for (size_t i = 0; i < top.size() && i < 12; ++i) std::printf(" %s(%zu)", top[i].second.c_str(), top[i].first);
				std::printf("\n");
				for (auto &kv : other_prefix_group)
					if (kv.second >= 5) std::printf("  other prefix %s: %zu\n", kv.first.c_str(), kv.second);
				// T1 on a sample of records.
				size_t want = std::stoul(arg(4, "2000")), step = std::max<size_t>(1, lists / std::max<size_t>(1, want));
				size_t read = 0, missing = 0, failed = 0, entries = 0, hash_ok = 0, hash_bad = 0, i = 0;
				std::string bad;
				for (auto &e : st.toc().entries()) {
					if (e.group != game::STRING_LIST_GROUP || i++ % step) continue;
					try {
						auto t = texts.list(e.id);
						if (!t) {
							++missing;
							continue;
						}
						++read;
						for (auto &x : t->entries) {
							++entries;
							if (game::label_hash(x.label) == x.hash) ++hash_ok;
							else if (hash_bad++ == 0) bad = x.label + " in " + e.name;
						}
					} catch (const std::exception &ex) {
						if (failed++ == 0) std::printf("first failure %d: %s\n", e.id, ex.what());
					}
				}
				std::printf("sample: lists read %zu, no record %zu, failed %zu; entries %zu, hLabel = label hash %zu, differs %zu%s%s\n", read, missing, failed,
							entries, hash_ok, hash_bad, bad.empty() ? "" : ", first: ", bad.c_str());
				return 0;
			}
			if (cmd == "balance") {
				game::Balance b;
				game::BalanceStats bs;
				b.load(st, defs, &bs);
				std::printf("GameBalance SNOs %zu: no record %zu, failed %zu%s%s\n", bs.snos, bs.no_record, bs.failed, bs.first_failure.empty() ? "" : "; first: ",
							bs.first_failure.c_str());
				std::printf("tables %zu, rows %zu, named rows %zu: gbid = hash of name %zu, differs %zu%s%s; gbids used twice %zu\n", bs.tables, bs.rows,
							bs.named_rows, bs.gbid_matches_name, bs.gbid_differs, bs.first_difference.empty() ? "" : ", first: ", bs.first_difference.c_str(),
							bs.duplicate_gbids);
				std::string q = arg(4);
				if (q.empty()) {
					std::map<int32_t, std::pair<size_t, std::string>> by_type;
					for (auto &t : b.tables()) {
						auto &x = by_type[t.balance_type];
						x.first += t.rows.items.size();
						if (x.second.find(t.type_name) == std::string::npos) x.second += (x.second.empty() ? "" : ", ") + t.type_name;
					}
					for (auto &kv : by_type) std::printf("  type %3d: %6zu rows  %s\n", kv.first, kv.second.first, kv.second.second.c_str());
					return 0;
				}
				uint32_t gbid = q.rfind("0x", 0) == 0 ? uint32_t(std::stoul(q, nullptr, 16)) : game::gbid_hash(q);
				auto r = b.row(gbid);
				if (!r) {
					std::printf("no row with gbid %08x\n", gbid);
					return 1;
				}
				auto &t = b.tables()[r->table];
				std::printf("row %s (%08x): %s in %s (SNO %d, type %d), row %zu\n", r->name.c_str(), gbid, t.type_name.c_str(), t.sno_name.c_str(), t.sno,
							t.balance_type, r->row);
				std::string out;
				json::write(out, b.row_value(*r));
				std::printf("%s\n", out.c_str());
				return 0;
			}
			if (cmd == "links") {
				int32_t id = std::stoi(arg(3));
				auto rec = st.record(id);
				if (!rec) throw NotFoundError("no record for SNO " + arg(3));
				auto l = game::collect_links(defs, *rec, st.record_format_hash(id));
				std::printf("%s: %zu SNO references, %zu balance references\n", name_of(id).c_str(), l.snos.size(), l.gbids.size());
				for (auto &x : l.snos) {
					auto e = st.toc().by_id(x.id);
					std::printf("  sno %d (field group %d) -> %s%s\n", x.id, x.group, name_of(x.id).c_str(),
								e && x.group >= 0 && e->group != x.group ? "  [group differs]" : "");
				}
				if (!l.gbids.empty()) {
					game::Balance b;
					b.load(st, defs);
					for (auto &g : l.gbids) {
						auto r = b.row(g.gbid, g.type);
						std::printf("  gbid %08x (type %d) -> %s\n", g.gbid, g.type, r ? r->name.c_str() : (b.row(g.gbid) ? "(row of another type)" : "(no row)"));
					}
				}
				return 0;
			}
			// graph
			size_t per_group = std::stoul(arg(4, "0"));  // 0: every SNO with a record
			std::string edges_path = arg(5);
			game::Balance b;
			b.load(st, defs);
			game::LinkGraph g;
			std::map<int32_t, size_t> seen;
			size_t records = 0, missing = 0, failed = 0, refs = 0, ref_no_group = 0, ref_group_ok = 0, ref_group_differs = 0, ref_not_in_toc = 0;
			size_t gb = 0, gb_ok = 0, gb_other_type = 0, gb_none = 0;
			std::map<std::pair<int32_t, int32_t>, size_t> differs;  // (field group, actual group)
			std::map<std::pair<int32_t, int32_t>, size_t> group_edges;
			for (auto &e : st.toc().entries()) {
				if (per_group && seen[e.group]++ >= per_group) continue;
				std::optional<Bytes> rec;
				try {
					rec = st.record(e.id);
				} catch (const std::exception &) {
				}
				if (!rec) {
					++missing;
					continue;
				}
				game::RecordLinks l;
				try {
					l = game::collect_links(defs, *rec, st.record_format_hash(e.id));
				} catch (const std::exception &ex) {
					if (failed++ == 0) std::printf("first failure %d: %s\n", e.id, ex.what());
					continue;
				}
				++records;
				for (auto &x : l.snos) {
					++refs;
					auto t = st.toc().by_id(x.id);
					if (!t) {
						++ref_not_in_toc;
						continue;
					}
					++group_edges[{e.group, t->group}];
					if (x.group < 0) ++ref_no_group;
					else if (x.group == t->group) ++ref_group_ok;
					else ++ref_group_differs, ++differs[{x.group, t->group}];
				}
				for (auto &x : l.gbids) {
					++gb;
					if (b.row(x.gbid, x.type)) ++gb_ok;
					else if (b.row(x.gbid)) ++gb_other_type;
					else ++gb_none;
				}
				g.add(e.id, l);
			}
			std::printf("records %zu (no record %zu, failed %zu); graph: %zu nodes with links out, %zu edges\n", records, missing, failed, g.node_count(),
						g.edge_count());
			std::printf("SNO references %zu: field group = target's group %zu, field names no group %zu, group differs %zu, target not in CoreTOC %zu\n",
						refs, ref_group_ok, ref_no_group, ref_group_differs, ref_not_in_toc);
			for (auto &kv : differs)
				if (kv.second >= 10) std::printf("  field group %d -> SNO of group %d: %zu\n", kv.first.first, kv.first.second, kv.second);
			std::printf("balance references %zu: row of the named type %zu, row of another type %zu, no row %zu\n", gb, gb_ok, gb_other_type, gb_none);
			std::vector<std::pair<size_t, std::pair<int32_t, int32_t>>> top;
			for (auto &kv : group_edges) top.push_back({kv.second, kv.first});
			std::sort(top.rbegin(), top.rend());
			std::printf("most common group -> group references:");
			for (size_t i = 0; i < top.size() && i < 15; ++i) std::printf(" %d->%d(%zu)", top[i].second.first, top[i].second.second, top[i].first);
			std::printf("\n");
			if (!edges_path.empty()) {
				FILE *f = std::fopen(edges_path.c_str(), "wb");
				if (!f) throw NotFoundError("cannot write " + edges_path);
				for (auto &kv : g.all_out())
					for (int32_t to : kv.second) std::fprintf(f, "%d\t%d\n", kv.first, to);
				std::fclose(f);
				std::printf("edges written to %s\n", edges_path.c_str());
			}
			return 0;
		} else if (cmd == "refs") {
			// swprobe <game> refs <id> <defs.json> [groups]: reverse SNO links (who points to this SNO).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(4)));
			int32_t target = std::stoi(arg(3));
			std::set<int32_t> groups;
			if (argc > 5 && !arg(5).empty()) {
				for (size_t a = 0; a < arg(5).size();) {
					size_t b = arg(5).find(',', a);
					if (b == std::string::npos) b = arg(5).size();
					groups.insert(std::stoi(arg(5).substr(a, b - a)));
					a = b + 1;
				}
			}
			auto name_of = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			game::LinkGraph g;
			size_t scanned = 0;
			for (auto &e : st.toc().entries()) {
				if (!groups.empty() && !groups.count(e.group)) continue;
				std::optional<Bytes> rec;
				try { rec = st.record(e.id); } catch (const std::exception &) {}
				if (!rec) continue;
				game::RecordLinks l;
				try { l = game::collect_links(defs, *rec, st.record_format_hash(e.id)); } catch (const std::exception &) { continue; }
				++scanned;
				g.add(e.id, l);
			}
			std::printf("refs of %d (%s):\n", target, name_of(target).c_str());
			auto &in = g.in(target);
			std::printf("  %zu records point to it:\n", in.size());
			for (int32_t from : in) {
				auto e = st.toc().by_id(from);
				std::printf("    %d (group %d) %s\n", from, e ? e->group : -1, name_of(from).c_str());
			}
			auto &out = g.out(target);
			std::printf("  it points to %zu SNOs:\n", out.size());
			for (int32_t to : out) std::printf("    %d %s\n", to, name_of(to).c_str());
			std::printf("scanned %zu records\n", scanned);
			return 0;
		} else if (cmd == "texture" || cmd == "textures") {
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(cmd == "texture" ? arg(4) : arg(3)));
			game::RecordReader rr(defs);
			auto load = [&](int32_t id) {
				auto rec = st.record(id);
				if (!rec) throw NotFoundError("no record for SNO " + std::to_string(id));
				return game::Texture::from_record(id, rr.read_record(*rec, st.record_format_hash(id)), *rec);
			};
			auto part_bytes = [&](int32_t id, game::Part p) -> std::optional<Bytes> {
				try {
					return st.try_read(p, id);
				} catch (const NotFoundError &) {
					return std::nullopt;  // listed, not stored locally
				}
			};
			if (cmd == "texture") {
				int32_t id = std::stoi(arg(3));
				game::Texture t = load(id);
				auto f = game::tex_format(t.format);
				std::printf("texture %d: %s (%u) %ux%u depth %u faces %u mips %u-%u record flags %08x\n", id, f->name, t.format, t.width, t.height,
							t.depth, t.faces, t.mip_min, t.mip_max, t.record_flags);
				std::map<int, std::optional<Bytes>> parts;
				for (auto &lv : t.levels) {
					auto &pb = parts[int(lv.part)];
					if (!pb && !parts.count(int(lv.part) + 100)) {
						pb = part_bytes(id, lv.part);
						parts[int(lv.part) + 100];
					}
					std::printf("  face %u level %u %ux%u in %s at %u size %u: ", lv.face, lv.level, lv.width, lv.height, game::part_folder(lv.part),
								lv.offset, lv.size);
					if (!pb) {
						std::printf("part not stored\n");
						continue;
					}
					try {
						auto rgba = game::decode_level(t, lv, *pb);
						std::string out = arg(5) + "_" + std::to_string(lv.face) + "_" + std::to_string(lv.level) + ".png";
						png::write_rgba(out, rgba.data(), lv.width, lv.height);
						std::printf("written %s\n", out.c_str());
					} catch (const std::exception &ex) {
						std::printf("%s\n", ex.what());
					}
				}
				return 0;
			}
			size_t want = std::stoul(arg(4, "300"));
			std::string out_dir = arg(5);
			std::vector<int32_t> ids;
			for (auto &e : st.toc().entries())
				if (e.group == 44 && !e.name.empty()) ids.push_back(e.id);
			size_t step = std::max<size_t>(1, ids.size() / std::max<size_t>(1, want));
			struct Count {
				size_t ok = 0, failed = 0, not_stored = 0, written = 0, cubes = 0, cube_faces_ok = 0;
				std::string first_error;
			};
			std::map<std::string, Count> by;
			const char *only_format = std::getenv("SW_TEXFMT");  // e.g. BC6H_UF16: decode only that format
			size_t no_record = 0, record_failed = 0;
			std::map<std::string, std::vector<int32_t>> unknown_formats;  // format code -> textures
			for (size_t i = 0; i < ids.size(); i += step) {
				game::Texture t;
				try {
					t = load(ids[i]);
				} catch (const NotFoundError &) {
					++no_record;
					continue;
				} catch (const std::exception &ex) {
					std::string m = ex.what();
					auto at = m.find("unknown format ");
					if (at != std::string::npos) unknown_formats[m.substr(at + 15)].push_back(ids[i]);
					else if (record_failed < 3) std::printf("record of %d: %s\n", ids[i], ex.what());
					++record_failed;
					continue;
				}
				auto f = game::tex_format(t.format);
				if (only_format && std::string(f->name) != only_format) continue;
				Count &c = by[f->name];
				// The largest level whose part is stored.
				bool done = false;
				std::map<int, std::optional<Bytes>> parts;
				for (auto &lv : t.levels) {
					if (lv.face) continue;
					if (!parts.count(int(lv.part))) parts[int(lv.part)] = part_bytes(ids[i], lv.part);
					auto &pb = parts[int(lv.part)];
					if (!pb) continue;
					try {
						auto rgba = game::decode_level(t, lv, *pb);
						++c.ok;
						if (!out_dir.empty() && c.written < 3) {
							auto e = st.toc().by_id(ids[i]);
							png::write_rgba(out_dir + "/" + f->name + "_" + std::to_string(ids[i]) + "_" + (e ? e->name : "") + "_L" + std::to_string(lv.level) + ".png",
											rgba.data(), lv.width, lv.height);
							++c.written;
						}
					} catch (const std::exception &ex) {
						if (c.failed++ == 0) c.first_error = std::to_string(ids[i]) + ": " + ex.what();
					}
					done = true;
					break;
				}
				if (!done) ++c.not_stored;
				if (t.faces == 6) {  // every face of the first level stored here
					++c.cubes;
					uint32_t first = ~0u;
					for (auto &lv : t.levels) {
						if (!parts.count(int(lv.part))) parts[int(lv.part)] = part_bytes(ids[i], lv.part);
						if (first == ~0u && parts[int(lv.part)]) first = lv.level;
						if (lv.level != first) continue;
						try {
							game::decode_level(t, lv, *parts[int(lv.part)]);
							++c.cube_faces_ok;
						} catch (const std::exception &) {
						}
					}
				}
			}
			for (auto &kv : by)
				std::printf("%-16s ok %zu, failed %zu, no stored level %zu, cubes %zu (faces decoded %zu)%s%s\n", kv.first.c_str(), kv.second.ok, kv.second.failed,
							kv.second.not_stored, kv.second.cubes, kv.second.cube_faces_ok,
							kv.second.first_error.empty() ? "" : " | ", kv.second.first_error.c_str());
			std::printf("textures without a record %zu, records not read %zu\n", no_record, record_failed);
			for (auto &kv : unknown_formats) {
				std::printf("unknown format %s: %zu textures, e.g.", kv.first.c_str(), kv.second.size());
				for (size_t k = 0; k < kv.second.size() && k < 8; ++k) std::printf(" %d", kv.second[k]);
				std::printf("\n");
			}
			return 0;
		} else if (cmd == "toc" || cmd == "sno") {
			game::SnoStore st(s);
			if (cmd == "toc") {
				std::cout << "groups in header: " << st.toc().group_count() << ", entries: " << st.toc().entries().size()
						  << ", trailing value: " << st.toc().trailing_value() << ", shared payloads: " << st.shared().map.size() << "\n";
				if (argc > 3) {
					int g = std::stoi(arg(3));
					for (auto &e : st.toc().entries())
						if (e.group == g) std::cout << e.id << "\t" << e.name << "\n";
				} else {
					for (auto &kv : st.toc().counts_per_group()) {
						std::cout << "group " << kv.first << ": " << kv.second;
						std::printf(" (format hash %08x)", st.toc().format_hash(kv.first));
						std::cout << "\n";
					}
				}
			} else {
				int32_t id = std::stoi(arg(3));
				if (argc > 4)  // sno <id> <file>: its payload written to a file
					if (auto b = st.try_read(game::Part::Payload, id)) {
						std::ofstream f(arg(4), std::ios::binary);
						f.write(reinterpret_cast<const char *>(b->data()), std::streamsize(b->size()));
					}
				if (auto e = st.toc().by_id(id)) std::cout << "group " << e->group << " name " << e->name << "\n";
				for (auto p : {game::Part::Meta, game::Part::Payload, game::Part::PayLow, game::Part::PayMed}) {
					std::optional<Bytes> b;
					try {
						b = st.try_read(p, id);
					} catch (const NotFoundError &) {
						std::cout << game::part_folder(p) << ": listed, not stored locally\n";
						continue;
					}
					std::cout << game::part_folder(p) << ": " << (b ? std::to_string(b->size()) + " bytes" : "none") << "\n";
					if (p == game::Part::Meta && b && b->size() >= 16) {
						std::cout << "  first bytes " << to_hex(b->data(), std::min<size_t>(32, b->size())) << "\n";
						auto h = game::SnoHeader::parse(*b);
						std::printf("  format hash %08x, +8 %08x, xml hash %08x\n", h.format_hash, h.unknown_08, h.xml_hash);
					}
				}
			}
		} else if (cmd == "icons") {
			// swprobe <game> icons [handle_hex]: the 2d_table index (handle -> texture, frame).
			Bytes b = s.read("base/misc/2d_table.dat");
			auto idx = tables::IconIndex::parse(b);
			std::cout << "2d_table: " << idx.entries.size() << " entries, " << idx.by_handle.size() << " distinct handles\n";
			if (argc > 3) {
				uint32_t h = uint32_t(std::stoul(arg(3), nullptr, 16));
				if (auto e = idx.find(h)) std::printf("handle %08x -> texture %d frame %d\n", h, e->texture, e->frame);
				else std::printf("handle %08x: not found\n", h);
			}
		} else if (cmd == "store") {
			// swprobe <game> store <defs.json> [limit]: StoreProduct (group 110) contents as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto sno_list = [&](const json::Value *v) -> std::string {
				std::string out;
				if (v && v->is_array())
					for (size_t i = 0; i < v->items.size(); ++i) {
						if (i) out += ",";
						out += std::to_string(sno(&v->items[i]));
					}
				return out;
			};
			const char *cols[] = {"snoItemTransmog", "snoMount", "snoEmote", "snoMarkingShape", "snoJewelry",
								  "snoEmblem", "snoPower", "snoDyeArmor", "snoHairStyle", "snoFacialHair",
								  "snoCompanion", "snoTownPortal"};
			std::cout << "id\tname\teType";
			for (auto c : cols) std::cout << "\t" << c;
			std::cout << "\tbundles\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 110 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eType");
					for (auto c : cols) std::cout << "\t" << sno(r.find(c));
					std::cout << "\t" << sno_list(r.find("arBundledProducts")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "store products shown " << shown << "\n";
		} else if (cmd == "powers") {
			// swprobe <game> powers <defs.json> [limit]: PowerDefinition (group 29) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto sno_list = [&](const json::Value *v) -> std::string {
				std::string out;
				if (v && v->is_array())
					for (size_t i = 0; i < v->items.size(); ++i) {
						if (i) out += ",";
						out += std::to_string(sno(&v->items[i]));
					}
				return out;
			};
			const char *cols[] = {"snoClassRequirement", "snoItemRequirement", "snoSkillRequirement",
								  "snoHeroConditionRequirement", "snoEffectGroupCastConfirmation"};
			std::cout << "id\tname\teType\teCategory\tdefensive\tchannelled\tbasic\tpassive\taimed";
			for (auto c : cols) std::cout << "\t" << c;
			std::cout << "\tlinkedPassives\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 29 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eType") << "\t" << num(r, "eCategory")
							  << "\t" << num(r, "bDefensive") << "\t" << num(r, "bChannelled")
							  << "\t" << num(r, "bIsBasicAttack") << "\t" << num(r, "bIsPassive") << "\t" << num(r, "bAimedPower");
					for (auto c : cols) std::cout << "\t" << sno(r.find(c));
					std::cout << "\t" << sno_list(r.find("arLinkedPassivePowers")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "powers shown " << shown << "\n";
		} else if (cmd == "effects") {
			// swprobe <game> effects <defs.json> [limit]: EffectGroupDefinition (group 14) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto flt = [&](const json::Value &o, const char *k) -> double {
				auto v = o.find(k);
				return (v && v->kind == json::Value::Kind::Number) ? v->num : 0.0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tflDuration\tflags\tframeRateMode\tweightMethod\tsnoPower\tsnoConversation\teffects\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 14 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto pe = r.find("ptEffects");
					size_t nfx = (pe && pe->is_array()) ? pe->items.size() : 0;
					std::cout << e.id << "\t" << e.name << "\t" << flt(r, "flDuration")
							  << "\t" << num(r, "dwEffectFlags") << "\t" << num(r, "eFrameRateMode")
							  << "\t" << num(r, "nEffectWeightMethod") << "\t" << sno(r.find("snoPower"))
							  << "\t" << sno(r.find("snoConversation")) << "\t" << nfx << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "effects shown " << shown << "\n";
		} else if (cmd == "items") {
			// swprobe <game> items <defs.json> [limit]: ItemDefinition (group 73) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tmagicType\tsnoActor\tsnoItemType\tsnoBaseItem\tcomponentStyle\tcost\tcurrency\trequiredLevel\tmaxStack\tsnoPower\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 73 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eMagicType")
							  << "\t" << sno(r.find("snoActor")) << "\t" << sno(r.find("snoItemType"))
							  << "\t" << sno(r.find("snoBaseItem")) << "\t" << num(r, "dwComponentStyle")
							  << "\t" << num(r, "nBaseCostCurrency") << "\t" << num(r, "eCurrencyType")
							  << "\t" << num(r, "nExplicitRequiredLevel") << "\t" << num(r, "nMaxStackSize")
							  << "\t" << sno(r.find("snoPower")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "items shown " << shown << "\n";
		} else if (cmd == "affixes") {
			// swprobe <game> affixes <defs.json> [limit]: AffixDefinition (group 104) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tmagicType\tcategory\taffixType\tpowerMin\tpowerMax\tweight\ttempered\tsnoPassivePower\tsnoClassRequirement\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 104 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eMagicType")
							  << "\t" << num(r, "eCategory") << "\t" << num(r, "eAffixType")
							  << "\t" << num(r, "nItemPowerMin") << "\t" << num(r, "nItemPowerMax")
							  << "\t" << num(r, "nWeight") << "\t" << num(r, "bIsTemperedAffix")
							  << "\t" << sno(r.find("snoPassivePower")) << "\t" << sno(r.find("snoClassRequirement")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "affixes shown " << shown << "\n";
		} else if (cmd == "skillkits") {
			// swprobe <game> skillkits <defs.json> [limit]: SkillKitDefinition (group 39) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto sno_list = [&](const json::Value *v) -> std::string {
				std::string out;
				if (v && v->is_array())
					for (size_t i = 0; i < v->items.size(); ++i) {
						if (i) out += ",";
						out += std::to_string(sno(&v->items[i]));
					}
				return out;
			};
			auto powers = [&](const json::Value *v) -> std::string {
				std::string out;
				if (v && v->is_array())
					for (size_t i = 0; i < v->items.size(); ++i) {
						if (i) out += ",";
						out += std::to_string(sno(v->items[i].find("snoPower")));
					}
				return out;
			};
			std::cout << "id\tname\ttreeType\tactiveSkills\tdefaultLoadout\tnodes\tconnections\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 39 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto nodes = r.find("arNodes"), conns = r.find("arConnections");
					size_t nn = (nodes && nodes->is_array()) ? nodes->items.size() : 0;
					size_t nc = (conns && conns->is_array()) ? conns->items.size() : 0;
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eSkillTreeType")
							  << "\t" << powers(r.find("arActiveSkillEntries"))
							  << "\t" << sno_list(r.find("arDefaultSkillLoadout"))
							  << "\t" << nn << "\t" << nc << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "skillkits shown " << shown << "\n";
		} else if (cmd == "itemtypes") {
			// swprobe <game> itemtypes <defs.json> [limit]: ItemTypeDefinition (group 98) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto int_list = [&](const json::Value *v) -> std::string {
				std::string out;
				if (v && v->is_array())
					for (size_t i = 0; i < v->items.size(); ++i) {
						if (i) out += ",";
						out += std::to_string(v->items[i].as_int(0));
					}
				return out;
			};
			std::cout << "id\tname\tpackSlot\tweaponClass\tbodySlots\tusableByClass\tenchantCost\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 98 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "ePackSlot")
							  << "\t" << num(r, "eWeaponClass") << "\t" << int_list(r.find("arBodySlots"))
							  << "\t" << int_list(r.find("fUsableByClass")) << "\t" << num(r, "nEnchantmentCost") << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "itemtypes shown " << shown << "\n";
		} else if (cmd == "recipes") {
			// swprobe <game> recipes <defs.json> [limit]: RecipeDefinition (group 49) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\trecipeType\tcrafterType\thidden\tcost\tamount\tpowerBonus\tsnoItem\tsnoDungeon\tingredients\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 49 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto ing = r.find("arIngredients");
					size_t ni = (ing && ing->is_array()) ? ing->items.size() : 0;
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eRecipeType")
							  << "\t" << num(r, "eCrafterType") << "\t" << num(r, "bRecipeIsHidden")
							  << "\t" << num(r, "nCost") << "\t" << num(r, "dwAmount")
							  << "\t" << num(r, "nItemPowerBonus") << "\t" << sno(r.find("snoItem"))
							  << "\t" << sno(r.find("snoDungeon")) << "\t" << ni << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "recipes shown " << shown << "\n";
		} else if (cmd == "players") {
			// swprobe <game> players <defs.json> [limit]: PlayerClassDefinition (group 74) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tsnoSkillKit\tsnoDefaultBasicAttack\tsnoActorMale\tsnoActorFemale\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 74 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoSkillKit"))
							  << "\t" << sno(r.find("snoDefaultBasicAttack")) << "\t" << sno(r.find("snoActorMale"))
							  << "\t" << sno(r.find("snoActorFemale")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "players shown " << shown << "\n";
		} else if (cmd == "sets") {
			// swprobe <game> sets <defs.json> [limit]: SetItemBonusDefinition (group 109) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\ttiers\ttierList\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 109 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto pt = r.find("ptTiers");
					size_t nt = (pt && pt->is_array()) ? pt->items.size() : 0;
					std::string list;
					if (pt && pt->is_array()) {
						for (size_t i = 0; i < pt->items.size(); ++i) {
							auto &t = pt->items[i];
							if (i) list += ",";
							list += std::to_string(num(t, "nRequired")) + ":" + std::to_string(sno(t.find("snoAffix")));
						}
					}
					std::cout << e.id << "\t" << e.name << "\t" << nt << "\t" << list << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "sets shown " << shown << "\n";
		} else if (cmd == "conditions") {
			// swprobe <game> conditions <defs.json> [limit]: ConditionDefinition (group 51) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\trootType\trootSno\tnegate\tmaxDepth\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 51 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto pr = r.find("ptRootCondition");
					std::string root_type, root_sno = "-1", negate = "0", maxd = "0";
					if (pr && pr->is_array() && !pr->items.empty()) {
						auto &c = pr->items[0];
						if (auto ty = c.find("__type")) root_type = ty->as_string();
						root_sno = std::to_string(sno(c.find("snoCondition")));
						negate = std::to_string(num(c, "bNegate"));
						maxd = std::to_string(num(c, "nMaxDepth"));
					}
					std::cout << e.id << "\t" << e.name << "\t" << root_type << "\t" << root_sno
							  << "\t" << negate << "\t" << maxd << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "conditions shown " << shown << "\n";
		} else if (cmd == "emotes") {
			// swprobe <game> emotes <defs.json> [limit]: EmoteDefinition (group 118) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tsnoPower\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 118 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoPower")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "emotes shown " << shown << "\n";
		} else if (cmd == "monsteraffixes") {
			// swprobe <game> monsteraffixes <defs.json> [limit]: MonsterAffixDefinition (group 107) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tshown\tonDeathPower\tspawnPower\tdisabledCondition\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 107 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "bShown")
							  << "\t" << sno(r.find("snoOnDeathPower")) << "\t" << sno(r.find("snoSpawnPower"))
							  << "\t" << sno(r.find("snoDisabledCondition")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "monsteraffixes shown " << shown << "\n";
		} else if (cmd == "dyes") {
			// swprobe <game> dyes <defs.json> [limit]: DyeDefinition (group 122) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto swatch = [&](const json::Value *v) -> std::string {
				if (!v || v->is_null()) return "";
				std::string out;
				json::write(out, *v, -1);
				return out;
			};
			std::cout << "id\tname\thidden\tswatch\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 122 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "fHiddenFromUI")
							  << "\t" << swatch(r.find("rgbaWardrobeColorSwatch")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "dyes shown " << shown << "\n";
		} else if (cmd == "monsterfamilies") {
			// swprobe <game> monsterfamilies <defs.json> [limit]: MonsterFamilyDefinition (group 82) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto flt = [&](const json::Value &o, const char *k) -> double {
				auto v = o.find(k);
				return (v && v->kind == json::Value::Kind::Number) ? v->num : 0.0;
			};
			std::cout << "id\tname\tnArchetypes\trunSpeed\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 82 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto ar = r.find("arArchetypes");
					size_t na = (ar && ar->is_array()) ? ar->items.size() : 0;
					double run = 0.0;
					if (ar && ar->is_array() && !ar->items.empty()) run = flt(ar->items[0], "flSpeedRunning");
					std::cout << e.id << "\t" << e.name << "\t" << na << "\t" << run << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "monsterfamilies shown " << shown << "\n";
		} else if (cmd == "aspects") {
			// swprobe <game> aspects <defs.json> [limit]: AspectDefinition (group 128) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tsnoAffix\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 128 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoAffix")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "aspects shown " << shown << "\n";
		} else if (cmd == "worldstates") {
			// swprobe <game> worldstates <defs.json> [limit]: WorldStateDefinition (group 86) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			std::cout << "id\tname\tdwFlags\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 86 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "dwFlags") << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "worldstates shown " << shown << "\n";
		} else if (cmd == "achievements") {
			// swprobe <game> achievements <defs.json> [limit]: AchievementDefinition (group 99) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tpoints\tminCriteria\tsupersedes\tcriteria\trewards\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 99 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto cr = r.find("arCriteriaList");
					auto rw = r.find("arRewardList");
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "uPointsValue")
							  << "\t" << num(r, "uMinRequiredCriteria") << "\t" << sno(r.find("snoSupersedes"))
							  << "\t" << (cr && cr->is_array() ? cr->items.size() : 0)
							  << "\t" << (rw && rw->is_array() ? rw->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "achievements shown " << shown << "\n";
		} else if (cmd == "questchains") {
			// swprobe <game> questchains <defs.json> [limit]: QuestChainDefinition (group 96) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto sno_list = [&](const json::Value *v) -> std::string {
				std::string out;
				if (v && v->is_array())
					for (size_t i = 0; i < v->items.size(); ++i) {
						if (i) out += ",";
						out += std::to_string(sno(&v->items[i]));
					}
				return out;
			};
			std::cout << "id\tname\tsubzone\ttype\trequiredChains\tsteps\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 96 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto st2 = r.find("arSteps");
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoSubzone"))
							  << "\t" << num(r, "eQuestChainType")
							  << "\t" << sno_list(r.find("arRequiredCompletedQuestChains"))
							  << "\t" << (st2 && st2->is_array() ? st2->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "questchains shown " << shown << "\n";
		} else if (cmd == "subzones") {
			// swprobe <game> subzones <defs.json> [limit]: SubzoneDefinition (group 80) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto sno_list = [&](const json::Value *v) -> std::string {
				std::string out;
				if (v && v->is_array())
					for (size_t i = 0; i < v->items.size(); ++i) {
						if (i) out += ",";
						out += std::to_string(sno(&v->items[i]));
					}
				return out;
			};
			std::cout << "id\tname\tworld\tlevelAreas\ttype\tterritory\thasWorldEvent\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 80 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoPrimaryWorld"))
							  << "\t" << sno_list(r.find("arLevelAreas")) << "\t" << num(r, "eType")
							  << "\t" << sno(r.find("snoTerritory")) << "\t" << num(r, "bHasWorldEvent") << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "subzones shown " << shown << "\n";
		} else if (cmd == "collectiblepowers") {
			// swprobe <game> collectiblepowers <defs.json> [limit]: CollectiblePowerDefinition (group 151) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\ttype\tpower\tpassive\tapplyToPlayer\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 151 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eType")
							  << "\t" << sno(r.find("snoPower")) << "\t" << num(r, "bIsPassivePower")
							  << "\t" << num(r, "bApplyPowerToPlayer") << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "collectiblepowers shown " << shown << "\n";
		} else if (cmd == "dungeonaffixes") {
			// swprobe <game> dungeonaffixes <defs.json> [limit]: DungeonAffixDefinition (group 135) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tweight\tcategory\thidden\tcondition\treplacement\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 135 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "nWeight")
							  << "\t" << num(r, "eAffixCategory") << "\t" << num(r, "bIsHiddenAffix")
							  << "\t" << sno(r.find("snoCondition")) << "\t" << sno(r.find("snoReplacementAffix")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "dungeonaffixes shown " << shown << "\n";
		} else if (cmd == "playertitles") {
			// swprobe <game> playertitles <defs.json> [limit]: PlayerTitleDefinition (group 120) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			std::cout << "id\tname\tseasonal\tprestige\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 120 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "bIsSeasonal")
							  << "\t" << num(r, "bIsPrestigeTitle") << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "playertitles shown " << shown << "\n";
		} else if (cmd == "paragonnodes") {
			// swprobe <game> paragonnodes <defs.json> [limit]: ParagonNodeDefinition (group 106) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\trarity\tpassivePower\tsocket\tgate\tskillTags\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 106 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto st2 = r.find("arSkillTags");
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eRarityOverride")
							  << "\t" << sno(r.find("snoPassivePower")) << "\t" << num(r, "bHasSocket")
							  << "\t" << num(r, "bIsGate") << "\t"
							  << (st2 && st2->is_array() ? st2->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "paragonnodes shown " << shown << "\n";
		} else if (cmd == "paragonboards") {
			// swprobe <game> paragonboards <defs.json> [limit]: ParagonBoardDefinition (group 108) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			std::cout << "id\tname\twidth\tentries\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 108 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto en = r.find("arEntries");
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "nWidth")
							  << "\t" << (en && en->is_array() ? en->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "paragonboards shown " << shown << "\n";
		} else if (cmd == "paragonglyphs") {
			// swprobe <game> paragonglyphs <defs.json> [limit]: ParagonGlyphDefinition (group 111) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto raw = [&](const json::Value *v) -> std::string {
				if (!v || v->is_null()) return "";
				std::string out;
				json::write(out, *v, -1);
				return out;
			};
			std::cout << "id\tname\trarity\tusableByClass\taffixes\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 111 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto af = r.find("arAffixes");
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eRarity")
							  << "\t" << raw(r.find("fUsableByClass"))
							  << "\t" << (af && af->is_array() ? af->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "paragonglyphs shown " << shown << "\n";
		} else if (cmd == "paragonglyphaffixes") {
			// swprobe <game> paragonglyphaffixes <defs.json> [limit]: ParagonGlyphAffixDefinition (group 112) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto flt = [&](const json::Value &o, const char *k) -> double {
				auto v = o.find(k);
				return (v && v->kind == json::Value::Kind::Number) ? v->num : 0.0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tnodeRarity\tbonusPower\tstartScalar\tperLevelScalar\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 112 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eAffectedNodeRarity")
							  << "\t" << sno(r.find("snoBonusPassivePower"))
							  << "\t" << flt(r, "flStartingBonusScalar")
							  << "\t" << flt(r, "flAddedBonusScalarPerLevel") << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "paragonglyphaffixes shown " << shown << "\n";
		} else if (cmd == "eyecolors") {
			// swprobe <game> eyecolors <defs.json> [limit]: EyeColorDefinition (group 131) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto raw = [&](const json::Value *v) -> std::string {
				if (!v || v->is_null()) return "";
				std::string out;
				json::write(out, *v, -1);
				return out;
			};
			std::cout << "id\tname\tsortOrder\tusableByClass\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 131 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "nSortOrder")
							  << "\t" << raw(r.find("fUsableByClass")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "eyecolors shown " << shown << "\n";
		} else if (cmd == "haircolors") {
			// swprobe <game> haircolors <defs.json> [limit]: HairColorDefinition (group 134) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto raw = [&](const json::Value *v) -> std::string {
				if (!v || v->is_null()) return "";
				std::string out;
				json::write(out, *v, -1);
				return out;
			};
			std::cout << "id\tname\tsortOrder\tusableByClass\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 134 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "nSortOrder")
							  << "\t" << raw(r.find("fUsableByClass")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "haircolors shown " << shown << "\n";
		} else if (cmd == "makeup") {
			// swprobe <game> makeup <defs.json> [limit]: MakeupDefinition (group 132) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto flt = [&](const json::Value &o, const char *k) -> double {
				auto v = o.find(k);
				return (v && v->kind == json::Value::Kind::Number) ? v->num : 0.0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tsnoMakeup\tintensity\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 132 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoMakeup"))
							  << "\t" << flt(r, "flIntensity") << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "makeup shown " << shown << "\n";
		} else if (cmd == "markingcolors") {
			// swprobe <game> markingcolors <defs.json> [limit]: MarkingColorDefinition (group 133) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			std::cout << "id\tname\tsortOrder\tisTattoo\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 133 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "nSortOrder")
							  << "\t" << num(r, "fIsTattoo") << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "markingcolors shown " << shown << "\n";
		} else if (cmd == "hairstyles") {
			// swprobe <game> hairstyles <defs.json> [limit]: HairStyleDefinition (group 138) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto raw = [&](const json::Value *v) -> std::string {
				if (!v || v->is_null()) return "";
				std::string out;
				json::write(out, *v, -1);
				return out;
			};
			std::cout << "id\tname\tsubObjectStyle\tusableByClass\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 138 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "dwSubObjectStyle")
							  << "\t" << raw(r.find("fUsableByClass")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "hairstyles shown " << shown << "\n";
		} else if (cmd == "facialhairs") {
			// swprobe <game> facialhairs <defs.json> [limit]: FacialHairDefinition (group 139) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto raw = [&](const json::Value *v) -> std::string {
				if (!v || v->is_null()) return "";
				std::string out;
				json::write(out, *v, -1);
				return out;
			};
			std::cout << "id\tname\tmatM\tmatF\tusableByClass\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 139 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoShellMaterialM"))
							  << "\t" << sno(r.find("snoShellMaterialF")) << "\t" << raw(r.find("fUsableByClass")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "facialhairs shown " << shown << "\n";
		} else if (cmd == "markingshapes") {
			// swprobe <game> markingshapes <defs.json> [limit]: MarkingShapeDefinition (group 115) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tclassRestriction\tmaskFace\tmaskBody\tdefaultColor\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 115 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eClassRestriction")
							  << "\t" << sno(r.find("snoMaskFace")) << "\t" << sno(r.find("snoMaskBody"))
							  << "\t" << sno(r.find("snoDefaultColor")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "markingshapes shown " << shown << "\n";
		} else if (cmd == "reputation") {
			// swprobe <game> reputation <defs.json> [limit]: ReputationDefinition (group 105) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tflags\tlevels\tcondition\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 105 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto lv = r.find("arReputationLevelList");
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "dwFlags")
							  << "\t" << (lv && lv->is_array() ? lv->items.size() : 0)
							  << "\t" << sno(r.find("snoReputationGainActiveCondition")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "reputation shown " << shown << "\n";
		} else if (cmd == "crafters") {
			// swprobe <game> crafters <defs.json> [limit]: CrafterDefinition (group 100) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			std::cout << "id\tname\ttype\tlegacyUI\ttabs\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 100 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto tb = r.find("arCrafterTabs");
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eCrafterType")
							  << "\t" << num(r, "bIsLegacyUI")
							  << "\t" << (tb && tb->is_array() ? tb->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "crafters shown " << shown << "\n";
		} else if (cmd == "vendors") {
			// swprobe <game> vendors <defs.json> [limit]: VendorDefinition (group 169) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto flt = [&](const json::Value &o, const char *k) -> double {
				auto v = o.find(k);
				return (v && v->kind == json::Value::Kind::Number) ? v->num : 0.0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tcurrency\tmarkup\tbuyback\trestockWorldState\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 169 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eCurrency")
							  << "\t" << flt(r, "flPriceMarkup") << "\t" << num(r, "fSupportsBuyback")
							  << "\t" << sno(r.find("snoRestockWorldState")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "vendors shown " << shown << "\n";
		} else if (cmd == "mountprofiles") {
			// swprobe <game> mountprofiles <defs.json> [limit]: MountProfileDefinition (group 143) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tmountType\tcarrotPower\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 143 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eMountType")
							  << "\t" << sno(r.find("snoCarrotPowerDefault")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "mountprofiles shown " << shown << "\n";
		} else if (cmd == "mercenaryclasses") {
			// swprobe <game> mercenaryclasses <defs.json> [limit]: MercenaryClassDefinition (group 141) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tactor\tunlockQuest\tskillKit\treputation\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 141 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoActor"))
							  << "\t" << sno(r.find("snoUnlockQuest")) << "\t" << sno(r.find("snoSkillKit"))
							  << "\t" << sno(r.find("snoReputation")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "mercenaryclasses shown " << shown << "\n";
		} else if (cmd == "quests") {
			// swprobe <game> quests <defs.json> [limit]: QuestDefinition (group 31) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\ttype\tplayerType\tlevelArea\tworld\tphases\trequiredQuests\tstartCondition\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 31 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto ph = r.find("arQuestPhases");
					auto rq = r.find("arRequiredCompletedQuests");
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eQuestType")
							  << "\t" << num(r, "ePlayerQuestType") << "\t" << sno(r.find("snoLevelArea"))
							  << "\t" << sno(r.find("snoWorldStartLocation"))
							  << "\t" << (ph && ph->is_array() ? ph->items.size() : 0)
							  << "\t" << (rq && rq->is_array() ? rq->items.size() : 0)
							  << "\t" << sno(r.find("snoStartCondition")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "quests shown " << shown << "\n";
		} else if (cmd == "quest") {
			// swprobe <game> quest <id> <defs.json>: one QuestDefinition's phase graph, readable.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(4)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			int32_t id = std::stoi(arg(3));
			auto rec = st.record(id);
			if (!rec) throw NotFoundError("no record for SNO " + arg(3));
			json::Value r = rr.read_record(*rec, st.record_format_hash(id));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto name_of = [&](int32_t s) -> std::string {
				std::string n = rr.sno_name(s);
				return n.empty() ? std::to_string(s) : n;
			};
			auto e = st.toc().by_id(id);
			std::cout << "quest " << id << " " << (e ? e->name : "") << " type=" << num(r, "eQuestType")
					  << " levelArea=" << name_of(sno(r.find("snoLevelArea")))
					  << " world=" << name_of(sno(r.find("snoWorldStartLocation"))) << "\n";
			auto ph = r.find("arQuestPhases");
			if (ph && ph->is_array()) {
				for (auto &p : ph->items) {
					std::cout << "phase " << num(p, "dwUID") << " type=" << num(p, "eType") << "\n";
					auto cbs = p.find("arCallbackSets");
					if (!cbs || !cbs->is_array()) continue;
					for (auto &cs : cbs->items) {
						auto cb = cs.find("arCallbacks");
						if (!cb || !cb->is_array()) continue;
						for (auto &c : cb->items) {
							auto sm = c.find("tScriptMessageMap");
							int64_t ev = sm ? num(*sm, "eEventType") : 0;
							std::string targets;
							if (sm) {
								auto fl = sm->find("arEventFilters");
								if (fl && fl->is_array()) {
									for (auto &f : fl->items) {
										auto pf = f.find("pMessageFilter");
										if (!pf || !pf->is_array() || pf->items.empty()) continue;
										auto &m = pf->items[0];
										if (!targets.empty()) targets += ", ";
										if (auto mh = m.find("tMarkerHandle")) {
											targets += "marker " + name_of(sno(mh->find("snoMarkerSet"))) + ":" + std::to_string(num(*mh, "nID"));
										} else if (auto sc = m.find("snoConversation")) {
											targets += "conv " + name_of(sno(sc));
										} else if (auto la = m.find("snoLevelArea")) {
											targets += "area " + name_of(sno(la));
										} else if (auto sz = m.find("snoSubzone")) {
											targets += "subzone " + name_of(sno(sz));
										} else if (auto w = m.find("snoWorld")) {
											targets += "world " + name_of(sno(w));
										} else if (auto ty = m.find("__type")) {
											targets += ty->as_string();
										}
									}
								}
							}
							std::cout << "  callback " << num(c, "dwUID") << " event=" << ev
									  << " needed=" << num(c, "nNeeded") << " -> " << targets << "\n";
						}
					}
				}
			}
			return 0;
		} else if (cmd == "seasons") {
			// swprobe <game> seasons <defs.json> [limit]: SeasonDefinition (group 137) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tseasonFeature\tpremiumPass\tchapters\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 137 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "uSeasonFeature")
							  << "\t" << sno(r.find("snoPremiumPass")) << "\t" << sno(r.find("snoChapters")) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "seasons shown " << shown << "\n";
		} else if (cmd == "conversations") {
			// swprobe <game> conversations <defs.json> [limit]: ConversationDefinition (group 12) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			std::cout << "id\tname\ttype\tjournalVO\tbookend\trootNodes\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 12 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto rn = r.find("arRootNodes");
					std::cout << e.id << "\t" << e.name << "\t" << num(r, "eConvType")
							  << "\t" << num(r, "bJournalVO") << "\t" << num(r, "bBookendConversation")
							  << "\t" << (rn && rn->is_array() ? rn->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "conversations shown " << shown << "\n";
		} else if (cmd == "questevents") {
			// swprobe <game> questevents <defs.json>: tScriptMessageMap.eEventType counts and the
			// eParamType filter kinds that appear with each, across every quest (group 31).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			std::map<int64_t, size_t> counts;
			std::map<int64_t, std::set<int64_t>> params;
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			size_t quests = 0, callbacks = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 31) continue;
				auto rec = st.record(e.id);
				if (!rec) continue;
				try {
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					++quests;
					auto ph = r.find("arQuestPhases");
					if (!ph || !ph->is_array()) continue;
					for (auto &p : ph->items) {
						auto cbs = p.find("arCallbackSets");
						if (!cbs || !cbs->is_array()) continue;
						for (auto &cs : cbs->items) {
							auto cb = cs.find("arCallbacks");
							if (!cb || !cb->is_array()) continue;
							for (auto &c : cb->items) {
								auto sm = c.find("tScriptMessageMap");
								if (!sm) continue;
								int64_t ev = num(*sm, "eEventType");
								++counts[ev];
								++callbacks;
								auto fl = sm->find("arEventFilters");
								if (fl && fl->is_array()) {
									for (auto &f : fl->items) {
										auto pf = f.find("pMessageFilter");
										if (!pf || !pf->is_array()) continue;
										for (auto &m : pf->items) params[ev].insert(num(m, "eParamType"));
									}
								}
							}
						}
					}
				} catch (const std::exception &) {
				}
			}
			std::cout << "eventType\tcount\tparamTypes\n";
			for (auto &kv : counts) {
				std::string ps;
				for (int64_t pt : params[kv.first]) {
					if (!ps.empty()) ps += ",";
					ps += std::to_string(pt);
				}
				std::cout << kv.first << "\t" << kv.second << "\t" << ps << "\n";
			}
			std::cout << "quests " << quests << ", callbacks " << callbacks << "\n";
		} else if (cmd == "markersets") {
			// swprobe <game> markersets <defs.json> [limit]: MarkerSetDefinition (group 24) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tlabel\tcondition\tmarkers\tchunks\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 24 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto tm = r.find("tMarkerSet");
					auto ch = r.find("ptChunks");
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("nLabel"))
							  << "\t" << sno(r.find("snoCampaignEnableCondition"))
							  << "\t" << (tm && tm->is_array() ? tm->items.size() : 0)
							  << "\t" << (ch && ch->is_array() ? ch->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "markersets shown " << shown << "\n";
		} else if (cmd == "markerset") {
			// swprobe <game> markerset <id> <defs.json>: one MarkerSetDefinition's markers, readable.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(4)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			int32_t id = std::stoi(arg(3));
			auto rec = st.record(id);
			if (!rec) throw NotFoundError("no record for SNO " + arg(3));
			json::Value r = rr.read_record(*rec, st.record_format_hash(id));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto e = st.toc().by_id(id);
			std::cout << "markerset " << id << " " << (e ? e->name : "") << "\n";
			auto tm = r.find("tMarkerSet");
			if (tm && tm->is_array()) {
				for (auto &m : tm->items) {
					int64_t nid = num(m, "nID");
					int32_t sn = sno(m.find("snoname"));
					std::string nm = rr.sno_name(sn);
					char pos[96] = "";
					if (auto tr = m.find("transform")) {
						if (auto wp = tr->find("wp")) {
							if (wp && wp->is_array() && wp->items.size() >= 3)
								std::snprintf(pos, sizeof(pos), " (%.1f, %.1f, %.1f)",
											  wp->items[0].num, wp->items[1].num, wp->items[2].num);
						}
					}
					std::cout << "  " << nid << " type=" << num(m, "eType") << " "
							  << (nm.empty() ? std::to_string(sn) : nm) << pos << "\n";
				}
			}
			return 0;
		} else if (cmd == "appearancesets") {
			// swprobe <game> appearancesets <defs.json> [limit]: AppearanceSetDefinition (group 152) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			std::cout << "id\tname\tappearances\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 152 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto ap = r.find("arAppearances");
					std::cout << e.id << "\t" << e.name << "\t" << (ap && ap->is_array() ? ap->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "appearancesets shown " << shown << "\n";
		} else if (cmd == "actorservices") {
			// swprobe <game> actorservices <defs.json> [limit]: ActorServiceDefinition (group 167) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			std::cout << "id\tname\tvisibleCondition\tisWardrobe\tlocks\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 167 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto lk = r.find("arLockConditions");
					std::cout << e.id << "\t" << e.name << "\t" << sno(r.find("snoVisibleCondition"))
							  << "\t" << num(r, "fIsWardrobe")
							  << "\t" << (lk && lk->is_array() ? lk->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "actorservices shown " << shown << "\n";
		} else if (cmd == "actorbody") {
			// swprobe <game> actorbody <id> <defs.json>: an actor's collision body. ActorDefinition
			// holds a wire-cylinder bound (wcylBounds: wdRadius/wdHeight) and, per entry of ptCollData[]
			// (ActorCollisionData), the shape (eCollisionShape), its cylinder (wcylCollision), the
			// step-up height (flStepUpHeight) and nav behaviour (eNavBehavior), plus the collision
			// flags (uDynamicFlagsNoOverlap / uDynamicMyFlags) that say what it passes through.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(4)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			int32_t id = std::stoi(arg(3));
			auto rec = st.record(id);
			if (!rec) throw NotFoundError("no record for SNO " + arg(3));
			json::Value r = rr.read_record(*rec, st.record_format_hash(id));
			auto e = st.toc().by_id(id);
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto flt = [&](const json::Value &o, const char *k) -> double {
				auto v = o.find(k);
				return (v && v->kind == json::Value::Kind::Number) ? v->num : 0.0;
			};
			auto vec = [&](const json::Value *o, const char *k, std::string &out) {
				out.clear();
				auto v = o ? o->find(k) : nullptr;
				if (!v || !v->is_array()) return;
				for (size_t i = 0; i < v->items.size(); ++i) {
					if (i) out += ",";
					char b[32];
					std::snprintf(b, sizeof b, "%g", v->items[i].kind == json::Value::Kind::Number ? v->items[i].num : 0.0);
					out += b;
				}
			};
			// An AxialCylinder: radius and height, plus its base point.
			auto cyl = [&](const json::Value *c, double &rad, double &h, std::string &base) {
				rad = 0.0, h = 0.0, base.clear();
				if (!c || !c->is_object()) return;
				rad = flt(*c, "wdRadius");
				h = flt(*c, "wdHeight");
				vec(c, "wpBase", base);
			};
			std::string bbase, cbase;
			double brad = 0, bh = 0;
			cyl(r.find("wcylBounds"), brad, bh, bbase);
			std::printf("actorbody %d %s\n", id, e ? e->name.c_str() : "");
			std::printf("  eType %lld  dwFlags 0x%08x  dwFlagsEx 0x%08x\n", (long long)num(r, "eType"), (unsigned)num(r, "dwFlags"),
						(unsigned)num(r, "dwFlagsEx"));
			std::printf("  wcylBounds radius %g height %g base (%s)\n", brad, bh, bbase.c_str());
			if (auto ws = r.find("wsBounds")) {
				std::string wc;
				double srad = flt(*ws, "wdRadius");
				vec(ws, "wpCenter", wc);
				std::printf("  wsBounds radius %g centre (%s)\n", srad, wc.c_str());
			}
			auto pd = r.find("ptCollData");
			if (pd && pd->is_array()) {
				if (pd->items.empty()) std::printf("  ptCollData: none\n");
				for (size_t i = 0; i < pd->items.size(); ++i) {
					const json::Value &cd = pd->items[i];
					double crad = 0, ch = 0;
					cyl(cd.find("wcylCollision"), crad, ch, cbase);
					std::printf("  ptCollData[%zu] eCollisionShape %lld  wcylCollision radius %g height %g  flStepUpHeight %g  eNavBehavior %lld\n",
								i, (long long)num(cd, "eCollisionShape"), crad, ch, flt(cd, "flStepUpHeight"), (long long)num(cd, "eNavBehavior"));
					if (auto ts = cd.find("tCollisionSettings")) {
						auto cf = ts->find("tCustomCollFlags");
						int64_t no = cf ? num(*cf, "uDynamicFlagsNoOverlap") : 0;
						int64_t my = cf ? num(*cf, "uDynamicMyFlags") : 0;
						std::string cname;
						if (auto sc = ts->find("snoCollision"))
							if (auto nm = sc->find("name")) cname = nm->str;
						std::printf("    tCollisionSettings %s  uDynamicFlagsNoOverlap 0x%08x  uDynamicMyFlags 0x%08x\n", cname.c_str(),
									(unsigned)no, (unsigned)my);
					}
				}
			}
			return 0;
		} else if (cmd == "speakers") {
			// swprobe <game> speakers <defs.json> [limit]: SpeakerDefinition (group 72) as TSV.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			size_t limit = std::stoul(arg(4, "100000"));
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			std::cout << "id\tname\tvoParams\n";
			size_t shown = 0;
			for (auto &e : st.toc().entries()) {
				if (e.group != 72 || shown >= limit) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					auto vo = r.find("ptVOParameters");
					std::cout << e.id << "\t" << e.name << "\t" << (vo && vo->is_array() ? vo->items.size() : 0) << "\n";
					++shown;
				} catch (const std::exception &) {
				}
			}
			std::cout << "speakers shown " << shown << "\n";
		} else if (cmd == "igcs") {
			// swprobe <game> igcs <defs.json>: IGC (cutscene) codes and stats, from EffectGroupDefinition (group 14).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(3)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto flt = [&](const json::Value &o, const char *k) -> double {
				auto v = o.find(k);
				return (v && v->kind == json::Value::Kind::Number) ? v->num : 0.0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			struct Agg { size_t groups = 0; bool has_main = false; double dur = 0.0; std::set<std::string> convs; int32_t main_id = 0; };
			std::map<std::string, Agg> agg;
			for (auto &e : st.toc().entries()) {
				if (e.group != 14) continue;
				if (e.name.rfind("IGC_", 0) != 0) continue;
				std::string code = e.name.substr(4, 3);
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					Agg &a = agg[code];
					++a.groups;
					a.dur += flt(r, "flDuration");
					if (int32_t c = sno(r.find("snoConversation")); c >= 0) {
						std::string nm = rr.sno_name(c);
						if (!nm.empty()) a.convs.insert(nm);
					}
					if (e.name.find("_Main") != std::string::npos) { a.has_main = true; a.main_id = e.id; }
				} catch (const std::exception &) {
				}
			}
			std::cout << "code\tgroups\thasMain\tmainId\ttotalDuration\tconversations\n";
			for (auto &kv : agg) {
				auto &a = kv.second;
				std::string cs;
				for (auto &c : a.convs) { if (!cs.empty()) cs += ","; cs += c; }
				std::cout << kv.first << "\t" << a.groups << "\t" << (a.has_main ? 1 : 0) << "\t" << a.main_id
						  << "\t" << a.dur << "\t" << cs << "\n";
			}
			std::cout << "igcs codes " << agg.size() << "\n";
		} else if (cmd == "igc") {
			// swprobe <game> igc <id> <defs.json>: one IGC group's readable timeline (events with delay + targets).
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(4)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			auto num = [&](const json::Value &o, const char *k) -> int64_t {
				auto v = o.find(k);
				return v ? v->as_int(0) : 0;
			};
			auto flt = [&](const json::Value &o, const char *k) -> double {
				auto v = o.find(k);
				return (v && v->kind == json::Value::Kind::Number) ? v->num : 0.0;
			};
			auto sno = [&](const json::Value *v) -> int32_t {
				if (!v || v->is_null()) return -1;
				if (v->is_object()) return int32_t(num(*v, "sno"));
				return int32_t(v->as_int(-1));
			};
			auto sstr = [&](const json::Value *v) -> std::string {
				if (!v || v->is_null()) return "";
				if (v->is_object()) return v->as_string();
				return std::to_string(v->as_int(-1));
			};
			auto delay_of = [&](const json::Value &ev) -> double {
				if (auto d = ev.find("tDelay")) return d->num;
				if (auto tc = ev.find("tConditions"))
					if (auto d = tc->find("tDelay")) return d->num;
				return 0.0;
			};
			int32_t id = std::stoi(arg(3));
			std::function<void(int32_t, double, int)> walk = [&](int32_t gid, double base, int depth) {
				if (depth > 8) return;
				auto rec = st.record(gid);
				if (!rec) return;
				json::Value r = rr.read_record(*rec, st.record_format_hash(gid));
				if (depth == 0) {
					auto e = st.toc().by_id(gid);
					std::cout << "igc " << gid << " " << (e ? e->name : "") << " duration=" << flt(r, "flDuration") << "\n";
				}
				auto fx = r.find("ptEffects");
				if (!fx || !fx->is_array()) return;
				for (auto &pe : fx->items) {
					auto tme = pe.find("tMsgTriggeredEvents");
					if (!tme) continue;
					auto tr = tme->find("ptTriggerEvent");
					if (!tr || !tr->is_array()) continue;
					for (auto &ev : tr->items) {
						auto ty = ev.find("__type");
						std::string t = ty ? ty->as_string() : "?";
						if (t.rfind("TriggerEvent", 0) == 0) t = t.substr(12);
						double d = base + delay_of(ev);
						std::string target;
						for (auto k : {"name", "szName"}) if (auto v = ev.find(k)) { std::string x = sstr(v); if (!x.empty()) target = x; }
						int32_t sg = sno(ev.find("snoEffectGroup"));
						if (sg >= 0) target = "-> " + rr.sno_name(sg) + " [" + std::to_string(sg) + "]";
						int32_t sc = sno(ev.find("snoConversation"));
						if (sc >= 0) target += (target.empty() ? "" : " ") + ("conv:" + rr.sno_name(sc));
						int32_t sa = sno(ev.find("snoActor"));
						if (sa >= 0) target += (target.empty() ? "" : " ") + ("actor:" + rr.sno_name(sa));
						std::cout << "  " << d << "s  " << t << (target.empty() ? "" : "  " + target) << "\n";
						if (sg >= 0) walk(sg, d, depth + 1);
					}
				}
			};
			walk(id, 0.0, 0);
			return 0;
		} else if (cmd == "hashfind") {
			// swprobe <game> hashfind <hash> <defs.json> [groups]: find a 32-bit hash (locator name, djb2) across records.
			game::SnoStore st(s);
			game::TypeDefs defs = game::TypeDefs::load(read_file(arg(4)));
			game::RecordReader rr(defs);
			rr.sno_name = [&](int32_t id) {
				auto e = st.toc().by_id(id);
				return e ? e->name : std::string();
			};
			uint32_t hash = (uint32_t)std::stoul(arg(3));
			std::set<int32_t> groups;
			if (argc > 5 && !arg(5).empty()) {
				for (size_t a = 0; a < arg(5).size();) {
					size_t b = arg(5).find(',', a);
					if (b == std::string::npos) b = arg(5).size();
					groups.insert(std::stoi(arg(5).substr(a, b - a)));
					a = b + 1;
				}
			}
			std::function<void(const json::Value &, const std::string &)> search = [&](const json::Value &v, const std::string &path) {
				if (v.kind == json::Value::Kind::Number) {
					if ((uint32_t)v.integer == hash) std::cout << "    " << path << " = " << v.integer << "\n";
				} else if (v.kind == json::Value::Kind::Object) {
					for (auto &kv : v.fields) search(kv.second, path.empty() ? kv.first : path + "." + kv.first);
				} else if (v.kind == json::Value::Kind::Array) {
					for (size_t i = 0; i < v.items.size(); i++) search(v.items[i], path + "[" + std::to_string(i) + "]");
				}
			};
			size_t matches = 0;
			std::string hs = std::to_string(hash);
			std::string hsn = std::to_string((int32_t)hash);
			for (auto &e : st.toc().entries()) {
				if (!groups.empty() && !groups.count(e.group)) continue;
				try {
					auto rec = st.record(e.id);
					if (!rec) continue;
					json::Value r = rr.read_record(*rec, st.record_format_hash(e.id));
					std::string out;
					json::write(out, r, -1);
					if (out.find(hs) == std::string::npos && out.find(hsn) == std::string::npos) continue;
					++matches;
					std::cout << "group " << e.group << " " << e.id << " " << e.name << "\n";
					search(r, "");
				} catch (const std::exception &) {
				}
			}
			std::cout << "hashfind " << hash << " matches " << matches << "\n";
			return 0;
		} else {
			return usage();
		}
	} catch (const std::exception &e) {
		std::cerr << "error: " << e.what() << "\n";
		return 1;
	}
	return 0;
}
