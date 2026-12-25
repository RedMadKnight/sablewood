#include "config.h"

#include <algorithm>
#include <cctype>
#include <sstream>

namespace sw {

static std::vector<std::string> split(const std::string &s, char sep) {
	std::vector<std::string> out;
	std::string cur;
	for (char c : s) {
		if (c == sep) out.push_back(cur), cur.clear();
		else cur.push_back(c);
	}
	out.push_back(cur);
	return out;
}

static std::string trim(const std::string &s) {
	size_t a = s.find_first_not_of(" \t\r\n"), b = s.find_last_not_of(" \t\r\n");
	return a == std::string::npos ? "" : s.substr(a, b - a + 1);
}

static std::vector<std::string> lines(const std::string &text) {
	std::vector<std::string> out;
	for (auto &l : split(text, '\n')) {
		std::string t = trim(l);
		if (!t.empty()) out.push_back(t);
	}
	return out;
}

BuildInfo BuildInfo::parse(const std::string &text) {
	BuildInfo bi;
	auto ls = lines(text);
	if (ls.empty()) throw FormatError(".build.info is empty");
	std::vector<std::string> names;
	for (auto &cell : split(ls[0], '|')) names.push_back(trim(cell.substr(0, cell.find('!'))));
	for (size_t i = 1; i < ls.size(); ++i) {
		auto cells = split(ls[i], '|');
		std::map<std::string, std::string> row;
		for (size_t c = 0; c < names.size() && c < cells.size(); ++c) row[names[c]] = trim(cells[c]);
		bi.rows.push_back(std::move(row));
	}
	return bi;
}

const std::map<std::string, std::string> &BuildInfo::active() const {
	if (rows.empty()) throw FormatError(".build.info has no build rows");
	for (auto &r : rows) {
		auto it = r.find("Active");
		if (it != r.end() && it->second == "1") return r;
	}
	return rows[0];
}

KeyValueConfig KeyValueConfig::parse(const std::string &text) {
	KeyValueConfig cfg;
	for (auto &l : lines(text)) {
		if (l[0] == '#') continue;
		size_t eq = l.find('=');
		if (eq == std::string::npos) continue;
		std::string key = trim(l.substr(0, eq));
		std::istringstream vs(l.substr(eq + 1));
		std::vector<std::string> vals;
		for (std::string v; vs >> v;) vals.push_back(v);
		cfg.values[key] = std::move(vals);
	}
	return cfg;
}

const std::vector<std::string> *KeyValueConfig::get(const std::string &key) const {
	auto it = values.find(key);
	return it == values.end() ? nullptr : &it->second;
}

std::string KeyValueConfig::first(const std::string &key) const {
	auto v = get(key);
	return v && !v->empty() ? (*v)[0] : "";
}

std::string config_path(const std::string &game_dir, const std::string &key_hex) {
	std::string k = key_hex;
	std::transform(k.begin(), k.end(), k.begin(), [](unsigned char c) { return char(std::tolower(c)); });
	if (k.size() < 4) throw FormatError("config key too short: " + key_hex);
	return game_dir + "/Data/config/" + k.substr(0, 2) + "/" + k.substr(2, 2) + "/" + k;
}

}  // namespace sw
