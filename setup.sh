#!/usr/bin/env bash
# Installs and updates the project on Linux (x86_64). Run it once to install; run it again any
# time to update: it does only the steps that are not done yet.
#
#   1. fetches the newest version from the repository (a git checkout with no local changes)
#   2. asks for the game folder (the one with .build.info and Data/) and remembers it
#   3. downloads Godot and checks its SHA-512
#   4. fetches godot-cpp at the commit the repository pins
#   5. downloads the type definitions (d4data's definitions.json, MIT) and checks their SHA-256
#   6. builds the native module when it is missing or older than its sources
#   7. imports the project and writes start.sh
#
#   ./setup.sh [--game DIR] [--defs FILE] [--no-update] [--no-launch] [--rebuild]
#
# Needs: curl, unzip, sha512sum, sha256sum, cmake 3.17+, a C++17 compiler (g++ or clang++), and
# git or a network connection for godot-cpp. On Debian/Ubuntu: sudo apt install curl unzip cmake
# g++ git; on Fedora: sudo dnf install curl unzip cmake gcc-c++ git
set -euo pipefail

GODOT_VERSION="4.7.2"
GODOT_CPP_COMMIT="e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77"   # native/godot-cpp, as the repository pins it
DEFS_COMMIT="a611a3a48853828953fdacddde6e909cc7cf521c"        # DiabloTools/d4data, as docs/SOURCES.md names it
DEFS_SHA256="92a5b699e2a70eeb4fc0f9f5b010be8e8db1c8d6c4f5836b7959e82e5fcd2bf4"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLS="$ROOT/tools"
GODOT_DIR="$TOOLS/godot"
GODOT="$GODOT_DIR/Godot_v${GODOT_VERSION}-stable_linux.x86_64"
LIBRARY="$ROOT/bin/libswnative.linux.template_release.x86_64.so"
SETTINGS="$TOOLS/setup.conf"   # what setup remembers: the game folder, your own definitions
GAME_DIR=""
DEFS=""
UPDATE=1
LAUNCH=1
REBUILD=0
RESTARTED=0
ARGS=("$@")

while [ $# -gt 0 ]; do
	case "$1" in
		--game) GAME_DIR="$2"; shift 2 ;;
		--defs) DEFS="$2"; shift 2 ;;
		--no-update) UPDATE=0; shift ;;
		--no-launch) LAUNCH=0; shift ;;
		--rebuild) REBUILD=1; shift ;;
		--restarted) RESTARTED=1; shift ;;   # set by the script itself after it updated itself
		*) echo "unknown option: $1"; exit 1 ;;
	esac
done

step() { printf '\n== %s\n' "$1"; }
fail() { echo "$1" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || fail "Missing: $1 ($2)"; }
is_game_dir() { [ -n "$1" ] && [ -f "$1/.build.info" ] && [ -d "$1/Data/data" ]; }

# --- 1. the newest version ---
step "Updating"
IS_CHECKOUT=0
if command -v git >/dev/null 2>&1 && [ -e "$ROOT/.git" ]; then IS_CHECKOUT=1; fi
if [ "$UPDATE" = 0 ] || [ "$RESTARTED" = 1 ]; then
	echo "Skipped"
elif [ "$IS_CHECKOUT" = 0 ]; then
	echo "Not a git checkout: nothing to fetch (download a newer copy to update)."
else
	if [ -n "$(git -C "$ROOT" status --porcelain --untracked-files=no)" ]; then
		echo "Local changes in the working tree: not updating (they are kept as they are)."
	else
		BEFORE="$(git -C "$ROOT" rev-parse HEAD)"
		if ! git -C "$ROOT" pull --ff-only --quiet; then
			echo "Could not update (offline, or the branch has diverged): setting up what is here."
		else
			AFTER="$(git -C "$ROOT" rev-parse HEAD)"
			if [ "$BEFORE" = "$AFTER" ]; then
				echo "Already the newest version"
			else
				echo "Updated ${BEFORE:0:7} -> ${AFTER:0:7}"
				# a newer setup script takes over, once
				if [ -n "$(git -C "$ROOT" diff --name-only "$BEFORE" "$AFTER" -- setup.sh)" ]; then
					echo "setup.sh itself changed: starting the new one"
					exec bash "$ROOT/setup.sh" ${ARGS[@]+"${ARGS[@]}"} --restarted
				fi
			fi
		fi
	fi
	echo "Version: $(git -C "$ROOT" log --oneline -1)"
fi

# --- 2. the game folder ---
step "The game folder"
mkdir -p "$TOOLS"
SAVED_GAME=""; SAVED_DEFS=""
if [ -f "$SETTINGS" ]; then
	SAVED_GAME="$(sed -n 's/^game_dir=//p' "$SETTINGS" | head -n 1)"
	SAVED_DEFS="$(sed -n 's/^defs=//p' "$SETTINGS" | head -n 1)"
fi
if [ -z "$GAME_DIR" ] && is_game_dir "$SAVED_GAME"; then
	GAME_DIR="$SAVED_GAME"
	echo "Remembered from the last setup"
fi
while ! is_game_dir "$GAME_DIR"; do
	[ -n "$GAME_DIR" ] && echo "No .build.info and Data/data in: $GAME_DIR"
	read -r -p "Game folder (the one with .build.info and Data/): " GAME_DIR
	GAME_DIR="${GAME_DIR%\"}"; GAME_DIR="${GAME_DIR#\"}"
done
GAME_DIR="$(cd "$GAME_DIR" && pwd)"
echo "Game files: $GAME_DIR"

# --- 3. Godot ---
step "Godot $GODOT_VERSION"
if [ -x "$GODOT" ]; then
	echo "Already in tools/godot"
else
	need curl "to download Godot"; need unzip "to unpack Godot"; need sha512sum "to check the download"
	mkdir -p "$GODOT_DIR"
	ZIP_NAME="Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip"
	BASE="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable"
	echo "Downloading $BASE/$ZIP_NAME"
	curl -fL --progress-bar -o "$GODOT_DIR/$ZIP_NAME" "$BASE/$ZIP_NAME"
	curl -fsSL -o "$GODOT_DIR/SHA512-SUMS.txt" "$BASE/SHA512-SUMS.txt"
	(cd "$GODOT_DIR" && grep " $ZIP_NAME\$" SHA512-SUMS.txt | sha512sum -c -) || { rm -f "$GODOT_DIR/$ZIP_NAME"; fail "The Godot download does not match its SHA-512: removed"; }
	unzip -o -q "$GODOT_DIR/$ZIP_NAME" -d "$GODOT_DIR"
	rm -f "$GODOT_DIR/$ZIP_NAME" "$GODOT_DIR/SHA512-SUMS.txt"
	chmod +x "$GODOT"
	# an older Godot from an earlier setup is not needed any more
	find "$GODOT_DIR" -maxdepth 1 -name 'Godot_v*' ! -name "Godot_v${GODOT_VERSION}-*" -exec rm -f {} +
fi

# --- 4. godot-cpp (the native module's Godot bindings) ---
step "godot-cpp"
CPP_DIR="$ROOT/native/godot-cpp"
CPP_MARK="$CPP_DIR/.setup-commit"   # written when the sources came as a download, not a submodule
if [ "$IS_CHECKOUT" = 1 ]; then
	git -C "$ROOT" submodule update --init native/godot-cpp
	echo "At the commit the repository pins"
elif [ -f "$CPP_DIR/CMakeLists.txt" ] && [ -f "$CPP_MARK" ] && [ "$(cat "$CPP_MARK")" = "$GODOT_CPP_COMMIT" ]; then
	echo "Already in native/godot-cpp"
else
	need curl "to download godot-cpp"; need unzip "to unpack godot-cpp"
	echo "Downloading godot-cpp $GODOT_CPP_COMMIT"
	curl -fL -o "$ROOT/native/godot-cpp.zip" "https://github.com/godotengine/godot-cpp/archive/$GODOT_CPP_COMMIT.zip"
	rm -rf "$CPP_DIR" "$ROOT/native/godot-cpp-unpack"
	unzip -q "$ROOT/native/godot-cpp.zip" -d "$ROOT/native/godot-cpp-unpack"
	mv "$ROOT/native/godot-cpp-unpack/godot-cpp-$GODOT_CPP_COMMIT" "$CPP_DIR"
	echo "$GODOT_CPP_COMMIT" > "$CPP_MARK"
	rm -rf "$ROOT/native/godot-cpp.zip" "$ROOT/native/godot-cpp-unpack"
	REBUILD=1   # other bindings: the module is built against them again
fi

# --- 5. the type definitions ---
step "Type definitions (definitions.json)"
if [ -z "$DEFS" ] && [ -n "$SAVED_DEFS" ] && [ -f "$SAVED_DEFS" ]; then
	DEFS="$SAVED_DEFS"
	echo "Your own file, remembered from the last setup"
fi
OWN_DEFS=""
if [ -n "$DEFS" ]; then
	[ -f "$DEFS" ] || fail "No such file: $DEFS"
	DEFS="$(cd "$(dirname "$DEFS")" && pwd)/$(basename "$DEFS")"
	OWN_DEFS="$DEFS"
	echo "Using: $DEFS"
else
	need sha256sum "to check the definitions"
	DEFS_DIR="$TOOLS/d4data"
	DEFS="$DEFS_DIR/definitions.json"
	if [ -f "$DEFS" ] && [ "$(sha256sum "$DEFS" | cut -d ' ' -f 1)" = "$DEFS_SHA256" ]; then
		echo "Already in tools/d4data"
	else
		need curl "to download the definitions"
		mkdir -p "$DEFS_DIR"
		BASE="https://raw.githubusercontent.com/DiabloTools/d4data/$DEFS_COMMIT"
		echo "Downloading $BASE/definitions.json"
		curl -fL --progress-bar -o "$DEFS" "$BASE/definitions.json"
		[ "$(sha256sum "$DEFS" | cut -d ' ' -f 1)" = "$DEFS_SHA256" ] || { rm -f "$DEFS"; fail "The definitions download does not match its SHA-256: removed"; }
		echo "SHA-256 checked"
		curl -fsSL -o "$DEFS_DIR/LICENSE" "$BASE/LICENSE" || echo "Its LICENSE file could not be downloaded (MIT: see the d4data repository)."
	fi
fi
printf 'game_dir=%s\ndefs=%s\n' "$GAME_DIR" "$OWN_DEFS" > "$SETTINGS"

# --- 6. the native module, when it is missing or older than its sources ---
STALE=0
if [ -f "$LIBRARY" ] && [ -n "$(find "$ROOT/core/src" "$ROOT/native/src" "$ROOT/core/CMakeLists.txt" "$ROOT/native/CMakeLists.txt" -type f -newer "$LIBRARY" -print -quit 2>/dev/null)" ]; then
	STALE=1
fi
if [ "$REBUILD" = 1 ] || [ "$STALE" = 1 ] || [ ! -f "$LIBRARY" ]; then
	if [ "$STALE" = 1 ]; then step "Building the native module (its sources are newer)"; else step "Building the native module (a few minutes the first time)"; fi
	need cmake "sudo apt install cmake"
	command -v c++ >/dev/null 2>&1 || command -v g++ >/dev/null 2>&1 || command -v clang++ >/dev/null 2>&1 || fail "Missing: a C++ compiler (sudo apt install g++)"
	# godot-cpp links libstdc++ statically; Fedora and its relatives ship no static libstdc++
	# (libstdc++-static), so link it as a shared library there: the module is built on this machine
	CXX_CMD="${CXX:-$(command -v c++ || command -v g++ || command -v clang++)}"
	mkdir -p "$ROOT/native/build"
	STATIC_CPP=ON
	echo 'int main() { return 0; }' > "$ROOT/native/build/static-probe.cpp"
	if ! "$CXX_CMD" -static-libgcc -static-libstdc++ "$ROOT/native/build/static-probe.cpp" -o "$ROOT/native/build/static-probe" >/dev/null 2>&1; then
		STATIC_CPP=OFF
		echo "No static libstdc++ here: the module links the system's libstdc++"
	fi
	rm -f "$ROOT/native/build/static-probe.cpp" "$ROOT/native/build/static-probe"
	cmake -S "$ROOT/native" -B "$ROOT/native/build" -DCMAKE_BUILD_TYPE=Release -DGODOTCPP_USE_STATIC_CPP="$STATIC_CPP"
	# a bare --parallel lets make start every job at once and runs out of memory: one job per core,
	# and no more than one per 1.5 GB of free memory
	JOBS="$(nproc 2>/dev/null || echo 2)"
	MEM_KB="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || true)"
	if [ -n "$MEM_KB" ]; then
		MEM_JOBS=$(( MEM_KB / 1572864 )); [ "$MEM_JOBS" -lt 1 ] && MEM_JOBS=1
		[ "$MEM_JOBS" -lt "$JOBS" ] && JOBS="$MEM_JOBS"
	fi
	echo "Building with $JOBS jobs"
	cmake --build "$ROOT/native/build" --config Release --parallel "$JOBS"
else
	step "Native module"
	echo "Up to date (use --rebuild to build it again)"
fi
[ -f "$LIBRARY" ] || fail "No $LIBRARY after the build"

# --- 7. the project's import and the launcher ---
step "Importing the project"
"$GODOT" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
echo "Done"

step "start.sh"
cat > "$ROOT/start.sh" <<EOF
#!/usr/bin/env bash
# Written by setup.sh: starts the game with your game folder. To update, run ./setup.sh again.
cd "\$(dirname "\${BASH_SOURCE[0]}")"
exec "./tools/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64" --path . -- --game="$GAME_DIR" --defs="$DEFS"
EOF
chmod +x "$ROOT/start.sh"
echo "Start the game with ./start.sh. To update later, run ./setup.sh again."

if [ "$LAUNCH" = 1 ]; then
	step "Starting the game"
	"$ROOT/start.sh" &
fi
