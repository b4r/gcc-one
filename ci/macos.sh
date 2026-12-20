#!/usr/bin/env bash
# Build the native Darwin C and C++ compilers using the runner's Apple Clang and SDK.
set -euo pipefail
export LC_ALL=C
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
arch=$(uname -m)
case "$arch" in
  arm64) cpu=aarch64 ;;
  x86_64) cpu=x86_64 ;;
  *) echo "Unsupported macOS architecture $arch" >&2; exit 1 ;;
esac
out="$root/dist"
sources="$out/sources-macos-$arch"
mkdir -p "$sources" build
work=$(mktemp -d "$root/build/darwin.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
prefix="$work/prefix"
mkdir "$work/obj" "$prefix"
name=gcc-macos-$arch
export MACOSX_DEPLOYMENT_TARGET=15.0
SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
export SDKROOT
export CC=/usr/bin/clang CXX=/usr/bin/clang++ CONFIG_SHELL=/bin/bash
# libcody probes for exactly C++11. A later -std flag in CXXFLAGS would
# override its own -std=c++11. Only the launcher explicitly requests C++17.
export CFLAGS='-O2 -g0 -std=gnu17' CXXFLAGS='-O2 -g0'
# GCC's x86 runtime headers use the C23 bool keyword. Keep the host
# Clang dialect out of the target libraries compiled by the new GCC.
export CFLAGS_FOR_TARGET='-O2 -g0 -std=gnu23'
jobs=$(sysctl -n hw.ncpu)
if [[ "$jobs" -gt 3 ]]; then jobs=3; fi
if command -v gmake >/dev/null; then makecmd=$(command -v gmake); else makecmd=/usr/bin/make; fi

fetch_gnu() {
  local subdir=$1 file=$2 hash=$3 url
  for url in https://ftp.gnu.org/gnu https://mirrors.kernel.org/gnu https://ftp.wayne.edu/gnu; do
    if curl -fsSL --retry 2 --connect-timeout 25 "$url/$subdir/$file" -o "$sources/$file"; then
      if (cd "$sources" && printf '%s  %s\n' "$hash" "$file" | shasum -a 256 -c -); then
        return 0
      fi
    fi
  done
  echo "No verified download of $file" >&2
  exit 1
}
fetch_gnu gcc/gcc-16.2.0 gcc-16.2.0.tar.xz e6738e29597f733270731aa90600f37ffdc045079dfc27ec7e8192cc81085c3e
fetch_gnu gmp gmp-6.3.0.tar.xz a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
fetch_gnu mpfr mpfr-4.2.2.tar.xz b67ba0383ef7e8a8563734e2e889ef5ec3c3b898a01d00fa0a6869ad81c6ce01
fetch_gnu mpc mpc-1.4.1.tar.xz 91204cd32f164bd3b7c992d4a6a8ce6519511aadab30f78b6982d0bf8d73e931
# Use the version-specific Darwin changes from Homebrew, including Apple Silicon.
rev=cc41647afbc2f79d9fcf32810401bcd0b3168790
curl -fsSL --retry 4 "https://raw.githubusercontent.com/Homebrew/homebrew-core/$rev/Patches/gcc/gcc-16.2.0.diff" \
    -o "$sources/darwin.diff"
(cd "$sources" && shasum -a 256 ./*.tar.xz darwin.diff > checksums.txt)
tar -czf "$sources/build-scripts.tar.gz" .github ci src tests README.md LICENSE
cd "$work"
tar -xf "$sources/gcc-16.2.0.tar.xz"
src="$work/gcc-16.2.0"
(cd "$src" && GIT_CEILING_DIRECTORIES="$work" git apply --no-index --whitespace=nowarn "$sources/darwin.diff")
for pkg in gmp mpfr mpc; do
    mkdir "$src/$pkg"
    tar -xf "$sources/$pkg"-*.tar.xz --strip-components=1 -C "$src/$pkg"
done
cd "$work/obj"
"$src/configure" --prefix="$prefix" --build="$cpu-apple-darwin$(uname -r)" \
    --with-sysroot="$SDKROOT" --with-as=/usr/bin/as --with-ld=/usr/bin/ld \
    --enable-languages=c,c++ --disable-libstdcxx-pch --disable-bootstrap --disable-multilib \
    --disable-nls --disable-werror --disable-lto --without-isl --without-zstd \
    --disable-libsanitizer --disable-libquadmath --disable-libgomp --disable-libssp \
    --disable-libitm --enable-shared=libgcc --disable-plugin --enable-checking=release
# Check this small prerequisite before launching the parallel compiler build.
if ! "$makecmd" MAKEINFO=true configure-libcody; then
    if [[ -r libcody/config.log ]]; then
        grep -n -C 6 -E 'is for C[+][+]11|error:|fatal error:' libcody/config.log >&2 || true
    fi
    exit 1
fi
"$makecmd" -j"$jobs" MAKEINFO=true all-gcc
"$makecmd" -j"$jobs" MAKEINFO=true all-target-libgcc
"$makecmd" -j"$jobs" MAKEINFO=true all-target-libstdc++-v3
"$makecmd" MAKEINFO=true install-gcc install-target-libgcc install-target-libstdc++-v3
mkdir -p "$prefix/notices/gcc"
cp "$src"/COPYING* "$prefix/notices/gcc/"
for pkg in gmp mpfr mpc; do
    mkdir "$prefix/notices/$pkg"
    find "$src/$pkg" -maxdepth 1 -type f \( -name 'COPYING*' -o -name 'LICENSE*' \) \
        -exec cp '{}' "$prefix/notices/$pkg/" ';'
done
# Catch build-machine-only dylibs before distributing. Apple's tools supply the SDK.
while IFS= read -r -d '' exe; do
    if file -b "$exe" | grep -q '^Mach-O'; then
        if otool -L "$exe" | tail -n +2 | grep -Ev '^[[:space:]]+(/usr/lib/|/System/Library/)'; then
            echo "External dependency in $exe" >&2
            exit 1
        fi
        codesign --force --sign - "$exe"
    fi
done < <(find "$prefix/bin" "$prefix/libexec" -type f -print0)
cd "$work"
python3 "$root/src/pack.py" "$prefix" macos
/usr/bin/clang++ -std=c++17 -Os -I. "$root/src/launcher.cpp" "$root/src/embed.S" -lz -o "$out/$name"
codesign --force --sign - "$out/$name"
codesign --verify "$out/$name"
# The CI test must find the relocated compiler after the configured prefix disappears.
mv "$prefix" "$work/hidden-install"
(cd "$out" && shasum -a 256 "$name" > "$name.sha256")
ls -lh "$out/$name"
