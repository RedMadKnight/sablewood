#include "heap.h"

#include <atomic>
#include <cstdlib>
#include <new>

#ifdef _MSC_VER
#include <malloc.h>
#endif
#ifdef _WIN32
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

namespace {
std::atomic<int64_t> g_held{0}, g_most{0};
thread_local int64_t t_mine = 0;

#ifdef _MSC_VER
void count(int64_t n) {
	t_mine += n;
	const int64_t now = g_held.fetch_add(n, std::memory_order_relaxed) + n;
	if (n > 0 && now > g_most.load(std::memory_order_relaxed)) g_most.store(now, std::memory_order_relaxed);
}
#endif
}  // namespace

#ifdef _MSC_VER
// The other forms (arrays, sized, nothrow) come down to these two.
void *operator new(size_t n) {
	for (;;) {
		if (void *p = std::malloc(n ? n : 1)) {
			count(int64_t(_msize(p)));
			return p;
		}
		std::new_handler h = std::get_new_handler();
		if (!h) throw std::bad_alloc();
		h();
	}
}
void operator delete(void *p) noexcept {
	if (!p) return;
	count(-int64_t(_msize(p)));
	std::free(p);
}
#endif

namespace sw::heap {

int64_t held() { return g_held.load(std::memory_order_relaxed); }
int64_t most() { return g_most.load(std::memory_order_relaxed); }
int64_t most_from_now() { return g_most.exchange(g_held.load(std::memory_order_relaxed), std::memory_order_relaxed); }
int64_t mine() { return t_mine; }

int64_t give_back() {
#ifdef _WIN32
	auto committed = [] {
		for (auto &p : process(true))
			if (p.first == "heaps_committed") return p.second;
		return int64_t(0);
	};
	const int64_t before = committed();
	HANDLE heaps[256];
	const DWORD n = GetProcessHeaps(256, heaps);
	for (DWORD i = 0; i < n && i < 256; ++i) HeapCompact(heaps[i], 0);
	// the caches of the small sizes, which HeapCompact leaves (HeapOptimizeResources, Windows 8.1 on)
	struct {
		DWORD version, flags;
	} ask{1, 0};
	HeapSetInformation(nullptr, HEAP_INFORMATION_CLASS(3), &ask, sizeof ask);
	return before - committed();
#else
	return 0;
#endif
}

std::vector<std::pair<std::string, int64_t>> process(bool heaps_only) {
	std::vector<std::pair<std::string, int64_t>> out;
#ifdef _WIN32
	struct Summary {
		DWORD cb;
		SIZE_T allocated, committed, reserved, most;
	};
	using Ask = BOOL(WINAPI *)(HANDLE, DWORD, Summary *);
	int64_t used = 0, committed = 0;
	HANDLE heaps[256];
	const DWORD n = GetProcessHeaps(256, heaps);
	if (HMODULE k = GetModuleHandleW(L"kernelbase.dll"))
		if (Ask ask = reinterpret_cast<Ask>(reinterpret_cast<void *>(GetProcAddress(k, "HeapSummary"))))
			for (DWORD i = 0; i < n && i < 256; ++i) {
				Summary s{};
				s.cb = sizeof s;
				if (ask(heaps[i], 0, &s)) used += int64_t(s.allocated), committed += int64_t(s.committed);
			}
	out = {{"heaps", used}, {"heaps_committed", committed}};
	if (heaps_only) return out;
	int64_t priv = 0, image = 0, mapped = 0, by[4] = {0, 0, 0, 0};
	char *at = nullptr;
	void *base = nullptr;
	int64_t of_base = 0;
	auto close = [&] {
		by[of_base >= (64 << 20) ? 0 : of_base >= (16 << 20) ? 1 : of_base >= (1 << 20) ? 2 : 3] += of_base;
		of_base = 0;
	};
	MEMORY_BASIC_INFORMATION m;
	while (VirtualQuery(at, &m, sizeof m) == sizeof m) {
		if (m.State != MEM_FREE && m.AllocationBase != base) {
			close();
			base = m.AllocationBase;
		}
		if (m.State == MEM_COMMIT) {
			if (m.Type == MEM_PRIVATE)
				priv += int64_t(m.RegionSize), of_base += int64_t(m.RegionSize);
			else
				(m.Type == MEM_IMAGE ? image : mapped) += int64_t(m.RegionSize);
		}
		at = static_cast<char *>(m.BaseAddress) + m.RegionSize;
	}
	close();
	out = {{"heaps", used}, {"heaps_committed", committed}, {"private", priv}, {"private_64mb", by[0]}, {"private_16mb", by[1]},
		   {"private_1mb", by[2]}, {"private_small", by[3]}, {"images", image}, {"mapped", mapped}};
#endif
	return out;
}

}  // namespace sw::heap
