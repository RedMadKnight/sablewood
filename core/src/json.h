// A small JSON reader and writer for tables the core loads (type definitions) and prints.
//
// Enough for well-formed files: objects keep their key order, numbers are kept as double and,
// when they are whole, as int64 too. Errors throw FormatError with the byte offset.
#pragma once

#include <map>
#include <memory>
#include <string>
#include <vector>

#include "bytes.h"

namespace sw::json {

struct Value {
	enum class Kind { Null, Bool, Number, String, Array, Object };
	Kind kind = Kind::Null;
	bool b = false;
	double num = 0;
	int64_t integer = 0;  // valid when the number has no fraction or exponent
	std::string str;
	std::vector<Value> items;                           // Array
	std::vector<std::pair<std::string, Value>> fields;  // Object, in file order

	bool is_null() const { return kind == Kind::Null; }
	bool is_object() const { return kind == Kind::Object; }
	bool is_array() const { return kind == Kind::Array; }
	const Value *find(const std::string &key) const;  // Object member or nullptr
	int64_t as_int(int64_t def = 0) const { return kind == Kind::Number ? integer : def; }
	const std::string &as_string() const { return str; }
};

Value parse(const char *text, size_t size);
inline Value parse(const Bytes &b) { return parse(reinterpret_cast<const char *>(b.data()), b.size()); }

// Writes a string as a JSON literal, quotes included.
void write_string(std::string &out, const std::string &s);

// Writes a value as JSON text; indent < 0 writes it on one line.
void write(std::string &out, const Value &v, int indent = 1, int level = 0);

// Value builders, for code that produces trees.
Value make_null();
Value make_bool(bool b);
Value make_int(int64_t i);
Value make_number(double d);
Value make_string(std::string s);
Value make_array();
Value make_object();

}  // namespace sw::json
