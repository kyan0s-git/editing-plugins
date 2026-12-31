#!/bin/sh
# Builds Screen Refilm from this folder, installs it, and removes everything the build needed.
#   sh setup.sh          install or update
#   sh setup.sh --keep   the same, but keep the build files (faster next time)
#
# Installs the plugin for DaVinci Resolve and other OpenFX editors, and the screen-refilm command.
# The plugin folder belongs to the system, so you are asked for your password once, at the end.
# The build uses .setup/, which is deleted only after the tests have passed and the copies are in
# place. If anything fails it stays, so a second try is quick.
set -eu

keep=
case ${1-} in
  '') ;;
  --keep) keep=1 ;;
  -h | --help) sed -n '2,/^set /{/^set /!s/^# \{0,1\}//p;}' "$0"; exit 0 ;;
  *) echo "Unknown option: $1 (try --help)" >&2; exit 2 ;;
esac

die() { printf '\nNot installed: %s\n' "$1" >&2; exit 1; }
step() { printf '\n== %s\n' "$1"; }

cd "$(dirname "$0")"
root=$(pwd -P)
[ -f screen-refilm/CMakeLists.txt ] || die "run this from the Screen Refilm source folder"
work=$root/.setup # everything this script downloads
case $(uname -s) in
  Darwin) xcode-select -p >/dev/null 2>&1 || die "Apple's command line tools are missing. Run: xcode-select --install" ;;
  Linux) command -v cc >/dev/null || die "a C compiler is missing. Debian/Ubuntu: sudo apt install build-essential. Fedora: sudo dnf install gcc gcc-c++. Arch: sudo pacman -S base-devel" ;;
  *) die "this script is for Mac and Linux. On Windows use setup.ps1" ;;
esac

# --- CMake --------------------------------------------------------------------------------
mkdir -p "$work"
v=$(cmake --version 2>/dev/null | sed -n 's/^cmake version \([0-9]*\)\.\([0-9]*\).*/\1 \2/p')
if [ -z "$v" ] || [ "${v% *}" -lt 3 ] || { [ "${v% *}" = 3 ] && [ "${v#* }" -lt 16 ]; }; then
  if [ ! -x "$work/py/bin/cmake" ]; then
    step "Downloading a temporary copy of CMake"
    python3 -m venv "$work/py" 2>/dev/null && "$work/py/bin/pip" install -q --no-cache-dir --disable-pip-version-check cmake ||
      die "CMake is missing. Mac: brew install cmake. Debian/Ubuntu: sudo apt install cmake. Fedora: sudo dnf install cmake"
  fi
  PATH=$work/py/bin:$PATH
fi
jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)

# --- Build and test -----------------------------------------------------------------------
step "Building"
{ cmake -S screen-refilm -B "$work/build" -DCMAKE_BUILD_TYPE=Release &&
  cmake --build "$work/build" -j "$jobs"; } >"$work/build.log" 2>&1 || { tail -n 30 "$work/build.log"; die "the build failed"; }
step "Testing"
set --
command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null || { echo "ffmpeg is missing, so the command is only tested in part."; set -- -E cli_smoke; }
(cd "$work/build" && ctest --output-on-failure "$@") || die "a test failed. An older version, if any, is unchanged"

# --- Install and clean up -----------------------------------------------------------------
step "Installing"
bin=$HOME/.local/bin
mkdir -p "$bin"
cp "$work/build/screen-refilm" "$bin/screen-refilm.new"
cmp -s "$work/build/screen-refilm" "$bin/screen-refilm.new" || die "the copy is not complete. An older version, if any, is unchanged"
mv -f "$bin/screen-refilm.new" "$bin/screen-refilm"
if [ "$(uname -s)" = Darwin ]; then to=/Library/OFX/Plugins; else to=/usr/OFX/Plugins; fi
name=ScreenRefilm.ofx.bundle
[ "$(uname -s)" = Linux ] || codesign --force --deep --sign - "$work/build/$name" || die "the plugin could not be signed for this Mac"
as=
[ "$(id -u)" = 0 ] || { as=sudo; echo "Your password is needed to write to $to"; }
$as mkdir -p "$to" && $as rm -rf "$to/$name.new" && $as cp -R "$work/build/$name" "$to/$name.new" &&
  diff -r "$work/build/$name" "$to/$name.new" && $as rm -rf "$to/$name" && $as mv "$to/$name.new" "$to/$name" ||
  die "the plugin could not be copied to $to. Run this again to retry (it will be quick)"

if [ -n "$keep" ]; then
  step "Keeping the build files"
else
  step "Removing the build files and downloads"
  set -- "$work"
  size=$(du -shc "$@" 2>/dev/null | tail -n 1 | cut -f1)
  rm -rf "$@"
  echo "Freed $size"
fi
{ git rev-parse HEAD >.git/setup-installed; } 2>/dev/null || :

printf '\nScreen Refilm is installed. Restart your editor. In DaVinci Resolve it is under\nEffects > OpenFX > Editing Plugins. The command is called screen-refilm.\n'
command -v ffmpeg >/dev/null || echo "The command also needs ffmpeg. The plugin does not."
case :$PATH: in
  *":$bin:"*) ;;
  *) printf 'Add it to your PATH first: echo '\''export PATH="$HOME/.local/bin:$PATH"'\'' >> ~/.profile, then log in again.\n' ;;
esac
