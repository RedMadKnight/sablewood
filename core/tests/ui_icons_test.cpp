// Synthetic tests for sw::tables::IconIndex (docs/12_ui_icons.md). Run by swcore_tests.
#include <cstdio>
#include <cstring>

#include "game/ui_icons.h"

namespace {

int g_failures = 0;

#define C(cond)                                                  \
	do {                                                         \
		if (!(cond)) {                                           \
			++g_failures;                                        \
			std::fprintf(stderr, "ui_icons_test: CHECK failed: %s\n", #cond); \
		}                                                        \
	} while (0)

void put_u32(sw::Bytes &b, uint32_t v) {
	b.push_back(uint8_t(v));
	b.push_back(uint8_t(v >> 8));
	b.push_back(uint8_t(v >> 16));
	b.push_back(uint8_t(v >> 24));
}

sw::Bytes make_table() {
	sw::Bytes b;
	put_u32(b, 0xBBCC0005u);
	struct Row {
		uint32_t handle;
		int32_t texture, frame;
	};
	Row rows[] = {{0x11111111u, 100, 0}, {0x22222222u, 100, 1}, {0x33333333u, 200, 0}};
	for (auto &r : rows) {
		put_u32(b, r.handle);
		put_u32(b, uint32_t(r.texture));
		put_u32(b, uint32_t(r.frame));
	}
	return b;
}

}  // namespace

int ui_icons_test_run() {
	g_failures = 0;
	auto idx = sw::tables::IconIndex::parse(make_table());
	C(idx.entries.size() == 3);
	C(idx.entries[0].handle == 0x11111111u && idx.entries[0].texture == 100 && idx.entries[0].frame == 0);
	if (auto e = idx.find(0x22222222u)) {
		C(e->texture == 100 && e->frame == 1);
	} else {
		C(false);
	}
	C(idx.find(0x44444444u) == nullptr);

	// bad magic
	{
		sw::Bytes b = make_table();
		b[0] = 0;
		bool threw = false;
		try {
			sw::tables::IconIndex::parse(b);
		} catch (const sw::FormatError &) {
			threw = true;
		}
		C(threw);
	}
	// trailing bytes: not 4 + 12 * N
	{
		sw::Bytes b = make_table();
		b.push_back(0);
		bool threw = false;
		try {
			sw::tables::IconIndex::parse(b);
		} catch (const sw::FormatError &) {
			threw = true;
		}
		C(threw);
	}
	return g_failures;
}
