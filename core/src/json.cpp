#include "json.h"

#include <cstdio>
#include <cstdlib>

namespace sw::json {

const Value *Value::find(const std::string &key) const {
	for (auto &kv : fields)
		if (kv.first == key) return &kv.second;
	return nullptr;
}

namespace {

struct Parser {
	const char *p, *b, *e;
	int depth = 0;

	[[noreturn]] void fail(const std::string &msg) const {
		throw FormatError("JSON: " + msg + " at offset " + std::to_string(p - b));
	}
	void ws() {
		while (p < e && (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r')) ++p;
	}
	bool lit(const char *s) {
		size_t n = std::strlen(s);
		if (size_t(e - p) < n || std::memcmp(p, s, n) != 0) return false;
		p += n;
		return true;
	}
	static void utf8(std::string &out, uint32_t c) {
		if (c < 0x80) {
			out += char(c);
		} else if (c < 0x800) {
			out += char(0xC0 | c >> 6), out += char(0x80 | (c & 0x3F));
		} else if (c < 0x10000) {
			out += char(0xE0 | c >> 12), out += char(0x80 | (c >> 6 & 0x3F)), out += char(0x80 | (c & 0x3F));
		} else {
			out += char(0xF0 | c >> 18), out += char(0x80 | (c >> 12 & 0x3F)), out += char(0x80 | (c >> 6 & 0x3F));
			out += char(0x80 | (c & 0x3F));
		}
	}
	uint32_t hex4() {
		if (e - p < 4) fail("short \\u escape");
		uint32_t v = 0;
		for (int i = 0; i < 4; ++i) {
			char c = *p++;
			v <<= 4;
			if (c >= '0' && c <= '9') v |= uint32_t(c - '0');
			else if (c >= 'a' && c <= 'f') v |= uint32_t(c - 'a' + 10);
			else if (c >= 'A' && c <= 'F') v |= uint32_t(c - 'A' + 10);
			else fail("bad \\u escape");
		}
		return v;
	}
	std::string string() {
		if (p >= e || *p != '"') fail("expected a string");
		++p;
		std::string s;
		while (true) {
			if (p >= e) fail("unterminated string");
			char c = *p++;
			if (c == '"') break;
			if (c != '\\') {
				s += c;
				continue;
			}
			if (p >= e) fail("unterminated escape");
			switch (char x = *p++) {
				case '"': s += '"'; break;
				case '\\': s += '\\'; break;
				case '/': s += '/'; break;
				case 'b': s += '\b'; break;
				case 'f': s += '\f'; break;
				case 'n': s += '\n'; break;
				case 'r': s += '\r'; break;
				case 't': s += '\t'; break;
				case 'u': {
					uint32_t c1 = hex4();
					if (c1 >= 0xD800 && c1 < 0xDC00 && lit("\\u")) {
						uint32_t c2 = hex4();
						c1 = 0x10000 + ((c1 - 0xD800) << 10) + (c2 - 0xDC00);
					}
					utf8(s, c1);
					break;
				}
				default: fail(std::string("bad escape \\") + x);
			}
		}
		return s;
	}
	Value value() {
		if (++depth > 200) fail("nesting too deep");
		ws();
		if (p >= e) fail("unexpected end");
		Value v;
		char c = *p;
		if (c == '{') {
			v.kind = Value::Kind::Object;
			++p, ws();
			if (p < e && *p == '}') {
				++p;
			} else {
				while (true) {
					ws();
					std::string k = string();
					ws();
					if (p >= e || *p != ':') fail("expected ':'");
					++p;
					v.fields.emplace_back(std::move(k), value());
					ws();
					if (p < e && *p == ',') { ++p; continue; }
					if (p < e && *p == '}') { ++p; break; }
					fail("expected ',' or '}'");
				}
			}
		} else if (c == '[') {
			v.kind = Value::Kind::Array;
			++p, ws();
			if (p < e && *p == ']') {
				++p;
			} else {
				while (true) {
					v.items.push_back(value());
					ws();
					if (p < e && *p == ',') { ++p; continue; }
					if (p < e && *p == ']') { ++p; break; }
					fail("expected ',' or ']'");
				}
			}
		} else if (c == '"') {
			v.kind = Value::Kind::String;
			v.str = string();
		} else if (lit("true")) {
			v.kind = Value::Kind::Bool, v.b = true;
		} else if (lit("false")) {
			v.kind = Value::Kind::Bool;
		} else if (lit("null")) {
		} else if (c == '-' || (c >= '0' && c <= '9')) {
			const char *s = p;
			bool whole = true;
			if (*p == '-') ++p;
			while (p < e && ((*p >= '0' && *p <= '9') || *p == '.' || *p == 'e' || *p == 'E' || *p == '+' || *p == '-')) {
				if (*p == '.' || *p == 'e' || *p == 'E') whole = false;
				++p;
			}
			std::string t(s, p);
			v.kind = Value::Kind::Number;
			v.num = std::strtod(t.c_str(), nullptr);
			v.integer = whole ? std::strtoll(t.c_str(), nullptr, 10) : int64_t(v.num);
		} else {
			fail(std::string("unexpected character '") + c + "'");
		}
		--depth;
		return v;
	}
};

}  // namespace

Value parse(const char *text, size_t size) {
	Parser ps{text, text, text + size};
	if (size >= 3 && uint8_t(text[0]) == 0xEF && uint8_t(text[1]) == 0xBB && uint8_t(text[2]) == 0xBF) ps.p += 3;
	Value v = ps.value();
	ps.ws();
	if (ps.p != ps.e) ps.fail("trailing data");
	return v;
}

void write_string(std::string &out, const std::string &s) {
	out += '"';
	for (unsigned char c : s) {
		switch (c) {
			case '"': out += "\\\""; break;
			case '\\': out += "\\\\"; break;
			case '\n': out += "\\n"; break;
			case '\r': out += "\\r"; break;
			case '\t': out += "\\t"; break;
			default:
				if (c < 0x20) {
					static const char *hx = "0123456789abcdef";
					out += "\\u00";
					out += hx[c >> 4];
					out += hx[c & 15];
				} else {
					out += char(c);
				}
		}
	}
	out += '"';
}

void write(std::string &out, const Value &v, int indent, int level) {
	auto nl = [&](int lv) {
		if (indent < 0) return;
		out += '\n';
		out.append(size_t(indent * lv), ' ');
	};
	switch (v.kind) {
		case Value::Kind::Null: out += "null"; break;
		case Value::Kind::Bool: out += v.b ? "true" : "false"; break;
		case Value::Kind::Number: {
			if (double(v.integer) == v.num) {
				out += std::to_string(v.integer);
			} else {
				char buf[40];
				std::snprintf(buf, sizeof buf, "%.9g", v.num);
				out += buf;
			}
			break;
		}
		case Value::Kind::String: write_string(out, v.str); break;
		case Value::Kind::Array:
			out += '[';
			for (size_t i = 0; i < v.items.size(); ++i) {
				if (i) out += ',';
				nl(level + 1);
				write(out, v.items[i], indent, level + 1);
			}
			if (!v.items.empty()) nl(level);
			out += ']';
			break;
		case Value::Kind::Object:
			out += '{';
			for (size_t i = 0; i < v.fields.size(); ++i) {
				if (i) out += ',';
				nl(level + 1);
				write_string(out, v.fields[i].first);
				out += indent < 0 ? ":" : ": ";
				write(out, v.fields[i].second, indent, level + 1);
			}
			if (!v.fields.empty()) nl(level);
			out += '}';
			break;
	}
}

Value make_null() { return Value{}; }
Value make_bool(bool b) {
	Value v;
	v.kind = Value::Kind::Bool, v.b = b;
	return v;
}
Value make_int(int64_t i) {
	Value v;
	v.kind = Value::Kind::Number, v.integer = i, v.num = double(i);
	return v;
}
Value make_number(double d) {
	Value v;
	v.kind = Value::Kind::Number, v.num = d, v.integer = int64_t(d);
	return v;
}
Value make_string(std::string s) {
	Value v;
	v.kind = Value::Kind::String, v.str = std::move(s);
	return v;
}
Value make_array() {
	Value v;
	v.kind = Value::Kind::Array;
	return v;
}
Value make_object() {
	Value v;
	v.kind = Value::Kind::Object;
	return v;
}

}  // namespace sw::json
