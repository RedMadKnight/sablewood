#include "storage.h"

#include <algorithm>
#include <cctype>
#include <cstring>
#include <filesystem>
#include <fstream>

#include "blte.h"

namespace sw {

std::string Storage::normalize(const std::string &path) {
	std::string s;
	s.reserve(path.size());
	for (char c : path) {
		c = c == '\\' ? '/' : char(std::tolower(static_cast<unsigned char>(c)));
		if (c == '/' && (s.empty() || s.back() == '/')) continue;
		s.push_back(c);
	}
	if (!s.empty() && s.back() == '/') s.pop_back();
	return s;
}

Storage::Storage(const std::string &game_dir, StorageOptions opt) : dir_(game_dir), opt_(opt) {
	Bytes bi = read_file(dir_ + "/.build.info");
	build_row_ = BuildInfo::parse(std::string(bi.begin(), bi.end())).active();
	auto it = build_row_.find("Build Key");
	if (it == build_row_.end() || it->second.empty()) throw FormatError(".build.info: no Build Key in the active row");
	Bytes cfg = read_file(config_path(dir_, it->second));
	config_ = KeyValueConfig::parse(std::string(cfg.begin(), cfg.end()));
	local_ = std::make_unique<LocalStorage>(dir_ + "/Data/data");

	for (auto &kv : config_.values) {  // vfs-1, vfs-2, ...: nested manifests
		const std::string &k = kv.first;
		if (k.rfind("vfs-", 0) == 0 && k.find("-size") == std::string::npos && k != "vfs-root" && kv.second.size() >= 2) {
			Bytes ek = from_hex(kv.second[1]);
			if (ek.size() >= 9) nested_[key9(ek.data())] = k;
		}
	}
	add_manifest(read_config_pair("vfs-root"), "", 0);
	sort_rows();
}

// Rows by path; of two rows of one path the one added later stays (as a map's assignment did).
void Storage::sort_rows() {
	std::vector<uint32_t> order(rows_.size());
	for (uint32_t i = 0; i < order.size(); ++i) order[i] = i;
	auto cmp = [&](uint32_t a, uint32_t b) {
		const FileRow &x = rows_[a], &y = rows_[b];
		int c = std::memcmp(names_.data() + x.name_at, names_.data() + y.name_at, std::min(x.name_len, y.name_len));
		if (c != 0) return c < 0;
		if (x.name_len != y.name_len) return x.name_len < y.name_len;
		return a < b;
	};
	std::sort(order.begin(), order.end(), cmp);
	std::vector<FileRow> sorted;
	sorted.reserve(rows_.size());
	for (size_t i = 0; i < order.size(); ++i) {
		const FileRow &r = rows_[order[i]];
		if (i + 1 < order.size()) {
			const FileRow &n = rows_[order[i + 1]];
			if (n.name_len == r.name_len && std::memcmp(names_.data() + n.name_at, names_.data() + r.name_at, r.name_len) == 0) continue;
		}
		sorted.push_back(r);
	}
	rows_.swap(sorted);
	names_.shrink_to_fit();
	spans_.shrink_to_fit();
}

const Storage::FileRow *Storage::row_of(const std::string &normalized) const {
	size_t lo = 0, hi = rows_.size();
	while (lo < hi) {
		size_t mid = (lo + hi) / 2;
		const FileRow &r = rows_[mid];
		int c = std::memcmp(names_.data() + r.name_at, normalized.data(), std::min(size_t(r.name_len), normalized.size()));
		if (c == 0 && r.name_len == normalized.size()) return &r;
		if (c < 0 || (c == 0 && r.name_len < normalized.size())) lo = mid + 1;
		else hi = mid;
	}
	return nullptr;
}

const Encoding &Storage::encoding() {
	std::lock_guard<std::mutex> lock(encoding_lock_);
	if (!encoding_) {
		auto v = config_.get("encoding");
		if (!v || v->size() < 2) throw FormatError("build config has no encoding key for 'encoding'");
		Bytes ek = from_hex((*v)[1]);
		encoding_ = std::make_unique<Encoding>(blte_decode(local_->read_blob(ek.data())));
	}
	return *encoding_;
}

Bytes Storage::read_config_pair(const std::string &key) {
	auto v = config_.get(key);
	if (!v || v->empty()) throw FormatError("build config has no '" + key + "'");
	if (v->size() >= 2) {  // C2: content key, then encoding key
		Bytes ek = from_hex((*v)[1]);
		return blte_decode(local_->read_blob(ek.data()));
	}
	Bytes ck = from_hex((*v)[0]);
	return read_ckey(ck.data());
}

void Storage::add_manifest(const Bytes &data, const std::string &prefix, int depth) {
	if (depth > 8) throw FormatError("TVFS: nested manifests too deep");
	std::vector<std::pair<std::string, Key9>> nested;
	tvfs_parse(data, [&](TvfsFile &&f) {
		std::string path = prefix.empty() ? f.path : prefix + "/" + f.path;
		if (opt_.expand_nested && f.spans.size() == 1 && nested_.count(f.spans[0].ekey)) {
			nested.emplace_back(path, f.spans[0].ekey);
			return;
		}
		std::string name = normalize(path);
		FileRow row;
		row.name_at = uint32_t(names_.size());
		row.name_len = uint32_t(name.size());
		row.span_at = uint32_t(spans_.size());
		row.span_n = uint32_t(f.spans.size());
		names_.insert(names_.end(), name.begin(), name.end());
		spans_.insert(spans_.end(), f.spans.begin(), f.spans.end());
		rows_.push_back(row);
	});
	for (auto &n : nested) {
		++nested_read_;
		add_manifest(blte_decode(local_->read_blob(n.second)), n.first, depth + 1);
	}
}

std::optional<TvfsFile> Storage::find(const std::string &path) const {
	const FileRow *r = row_of(normalize(path));
	if (!r) return std::nullopt;
	TvfsFile f;
	f.path.assign(names_.data() + r->name_at, r->name_len);
	f.spans.assign(spans_.begin() + r->span_at, spans_.begin() + r->span_at + r->span_n);
	return f;
}

void Storage::for_each_path(const std::function<void(const std::string &, const TvfsFile &)> &fn) const {
	TvfsFile f;
	for (const FileRow &r : rows_) {
		f.path.assign(names_.data() + r.name_at, r.name_len);
		f.spans.assign(spans_.begin() + r.span_at, spans_.begin() + r.span_at + r.span_n);
		fn(f.path, f);
	}
	f.spans.clear();
	for (const auto &o : overlay_) {
		if (row_of(o.first)) continue;
		f.path = o.first;
		fn(f.path, f);
	}
}

OverlayReport Storage::add_overlay(const std::string &folder) {
	namespace fs = std::filesystem;
	const fs::path root = fs::u8path(folder);
	if (!fs::is_directory(root)) throw NotFoundError("no folder " + folder);
	OverlayReport out;
	for (const auto &e : fs::recursive_directory_iterator(root)) {  // links to folders are not followed
		if (!e.is_regular_file()) continue;
		const std::string path = normalize(e.path().lexically_relative(root).generic_u8string());
		++out.files;
		if (!row_of(path)) out.unknown.push_back(path);
		if (!overlay_.insert_or_assign(path, e.path().u8string()).second) out.replaced.push_back(path);
	}
	std::sort(out.unknown.begin(), out.unknown.end());
	std::sort(out.replaced.begin(), out.replaced.end());
	return out;
}

Bytes Storage::read_ekey(const uint8_t *ekey9, size_t expected_size) {
	return blte_decode(local_->read_blob(key9(ekey9)), expected_size);
}

Bytes Storage::read_ckey(const uint8_t *ckey16) {
	auto e = encoding().find(ckey16);
	if (!e) throw NotFoundError("content key " + to_hex(ckey16, 16) + " is not in the encoding table");
	return read_ekey(e->ekey.data(), size_t(e->content_size));
}

Bytes Storage::read(const std::string &path) {
	const std::string name = normalize(path);
	if (auto o = overlay_.find(name); o != overlay_.end()) {
		std::ifstream in(std::filesystem::u8path(o->second), std::ios::binary | std::ios::ate);
		if (!in) throw NotFoundError("cannot open " + o->second);
		Bytes b(size_t(in.tellg()));
		in.seekg(0);
		if (!b.empty() && !in.read(reinterpret_cast<char *>(b.data()), std::streamsize(b.size()))) throw FormatError("cannot read " + o->second);
		return b;
	}
	const FileRow *row = row_of(name);
	if (!row) throw NotFoundError("no file " + path);
	const TvfsSpan *first = spans_.data() + row->span_at, *last = first + row->span_n;
	if (row->span_n == 1 && first->content_offset == 0) return read_ekey(first->ekey.data(), first->content_size);
	size_t total = 0;
	for (const TvfsSpan *s = first; s != last; ++s) total = std::max(total, size_t(s->content_offset) + s->content_size);
	Bytes out(total);
	for (const TvfsSpan *sp = first; sp != last; ++sp) {
		const TvfsSpan &s = *sp;
		Bytes part = read_ekey(s.ekey.data(), s.content_size);
		std::copy(part.begin(), part.end(), out.begin() + s.content_offset);
	}
	return out;
}

}  // namespace sw
