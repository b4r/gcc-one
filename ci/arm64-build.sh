#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Starts from verified upstream archives inside the Linux build container.
# Linux -> Windows ARM64 bootstrap, then Windows ARM64 -> Windows ARM64 GCC.
set -euo pipefail
export LC_ALL=C
[[ $ARCH == aarch64-w64-mingw32 && $PREFIX == /w64devkit ]]
build=$(gcc -dumpmachine)
jobs=$(nproc)
if (( jobs > 4 )); then jobs=4; fi
export MAKEINFO=true
stage() {
    echo "==> $1"
    mkdir -p "/$1"
    cd "/$1"
}
build_install() {
    make -j"$jobs" MAKEINFO=true "$@"
    make MAKEINFO=true "$@" install
}
binflags=(--build="$build" --target="$ARCH" --disable-nls --disable-multilib
          --disable-werror --with-static-standard-libraries --without-zstd)
gccflags=(--build="$build" --target="$ARCH" --disable-bootstrap --disable-multilib
          --enable-static --disable-shared --enable-threads=win32
          --enable-version-specific-runtime-libs --enable-checking=release
          --disable-nls --disable-werror --disable-lto --disable-libgomp
          --disable-libstdcxx-pch --disable-libquadmath --disable-libsanitizer
          --disable-libitm --disable-libssp --disable-libcc1 --disable-fixincludes
          --without-isl --without-zstd
          CFLAGS=-O2 CXXFLAGS=-O2 CFLAGS_FOR_TARGET=-O2 CXXFLAGS_FOR_TARGET=-O2
          LDFLAGS_FOR_TARGET=-s)
hostflags=(--build="$build" --host="$ARCH" --enable-static --disable-shared)

# Backport GCC r17-825 (Evgeny Karpov, 3d17fa457242e0ca1a304c8fc953f778dcfe02c7).
# Restore GCC's default constructor priorities on AArch64 COFF. Recent MinGW
# startup code relies on this. Make the change before building either GCC.
coff=/dl/gcc/gcc/config/aarch64/aarch64-coff.h
if grep -Eq '^#define[[:space:]]+SUPPORTS_INIT_PRIORITY[[:space:]]+0$' "$coff"; then
    sed -i -E '/^#undef[[:space:]]+SUPPORTS_INIT_PRIORITY$/d;
               /^#define[[:space:]]+SUPPORTS_INIT_PRIORITY[[:space:]]+0$/d' "$coff"
fi

# GCC 16.2.0 has no host configuration for aarch64-w64-mingw32. Backport the
# upstream config.host entries so the Windows-hosted build gets the MinGW host
# objects and -lws2_32 (needed by libcommon's sarif-sink.o) instead of failing
# to link gcov with undefined __imp_socket/__imp_connect.
python3 - <<'PY'
from pathlib import Path
path = Path('/dl/gcc/gcc/config.host')
text = path.read_text()
host_case = (
    '  aarch64*-*-freebsd* | aarch64*-*-linux* | aarch64*-*-fuchsia* |\\\n'
    '  aarch64*-*-darwin*)\n'
)
host_case_new = (
    '  aarch64*-*-freebsd* | aarch64*-*-linux* | aarch64*-*-fuchsia* |\\\n'
    '  aarch64*-*-darwin* | aarch64*-*-mingw32*)\n'
)
mingw_case = '  i[34567]86-*-mingw32* | x86_64-*-mingw*)\n'
mingw_case_new = (
    '  i[34567]86-*-mingw32* | x86_64-*-mingw* | aarch64*-*-mingw*)\n'
)
if mingw_case in text:
    if host_case not in text:
        raise SystemExit('unexpected GCC config.host aarch64 host stanza')
    text = text.replace(host_case, host_case_new, 1)
    text = text.replace(mingw_case, mingw_case_new, 1)
    path.write_text(text)
if host_case_new not in text or mingw_case_new not in text:
    raise SystemExit('unexpected GCC config.host MinGW host stanza')
PY

# Windows ARM64 requires ASLR/DYNAMIC_BASE in PE images. GCC's host configure
# probes -no-pie, which on MinGW emits --disable-dynamicbase via LINK_SPEC and
# makes the installed gcc.exe fail CreateProcess with Windows error 193.
# Keep LD_PICFLAG empty for MinGW hosts.
python3 - <<'PY'
from pathlib import Path
path = Path('/dl/gcc/gcc/configure')
text = path.read_text()
old = '''if test x$enable_host_pie = xyes; then
  LD_PICFLAG=-pie
elif test x$gcc_cv_no_pie = xyes; then
  LD_PICFLAG=-no-pie
else
  LD_PICFLAG=
fi
'''
new = '''if test x$enable_host_pie = xyes; then
  LD_PICFLAG=-pie
elif test x$gcc_cv_no_pie = xyes; then
  case $host in
    *mingw*) LD_PICFLAG= ;;
    *) LD_PICFLAG=-no-pie ;;
  esac
else
  LD_PICFLAG=
fi
'''
if old in text:
    text = text.replace(old, new, 1)
    path.write_text(text)
if new not in text:
    raise SystemExit('unexpected GCC configure LD_PICFLAG logic')
PY

stage x-binutils
/dl/binutils/configure "${binflags[@]}" --prefix=/bootstrap --with-sysroot=/bootstrap
build_install

# Use the MinGW-w64 UCRT headers and import libraries for AArch64 only.
# Keep the bootstrap compiler, its C++ headers and its Linux binaries out of PREFIX.
stage headers
/dl/mingw/mingw-w64-headers/configure --build="$build" --host="$ARCH" \
    --prefix="$PREFIX" --with-default-msvcrt=ucrt
build_install
cp -a "$PREFIX/include" /bootstrap/
ln -s . /bootstrap/mingw
test -s /bootstrap/include/windows.h

stage x-gcc
/dl/gcc/configure "${gccflags[@]}" --prefix=/bootstrap --with-sysroot=/bootstrap \
    --with-native-system-header-dir=/include --enable-languages=c,c++ LDFLAGS=-s
make -j"$jobs" MAKEINFO=true all-gcc
make MAKEINFO=true install-gcc
[[ $("$ARCH-gcc" -dumpmachine) == "$ARCH" ]]
printf '%s\n' '__attribute__((constructor(200))) static void init(void) {}' | \
    "$ARCH-gcc" -x c -c -o priority.o -

stage crt
/dl/mingw/mingw-w64-crt/configure --build="$build" --host="$ARCH" --prefix="$PREFIX" \
    --with-default-msvcrt=ucrt --disable-dependency-tracking --disable-lib32 \
    --disable-lib64 --disable-libarm32 --enable-libarm64 CFLAGS=-O2
build_install
# Some configurations use an architecture-specific library directory.
if [[ ! -s "$PREFIX/lib/crt2.o" && -s "$PREFIX/libarm64/crt2.o" ]]; then
    mkdir -p "$PREFIX/lib"
    cp -a "$PREFIX/libarm64/." "$PREFIX/lib/"
fi
for file in crt2.o libkernel32.a libmsvcrt.a libmingw32.a; do test -s "$PREFIX/lib/$file"; done
mkdir -p /bootstrap/lib
cp -a "$PREFIX/lib/." /bootstrap/lib/

stage x-gcc
build_install
# Catch missing CRT, static C++ support, or wrong architecture before building GCC again.
printf '%s\n' '#include <windows.h>' '#include <filesystem>' \
    'static_assert(sizeof(void*) == 8);' '#ifndef __aarch64__' '#error Wrong target' '#endif' \
    'int main(){return std::filesystem::exists(L".") ? 0 : 1;}' > test.cc
"$ARCH-g++" -std=c++17 -static -s test.cc -o test.exe
"$ARCH-objdump" -f test.exe
cd /
rm -rf /x-gcc /x-binutils /crt

# Build the Windows-hosted assembler and linker. Give all tools the same UTF-8
# manifest so Greek source paths survive the compiler, assembler and linker.
stage binutils
"$ARCH-windres" /dl/gcc/gcc/config/i386/utf8-mingw32.rc utf8-manifest.o
ldflags="-static -s -Wl,/binutils/utf8-manifest.o"
/dl/binutils/configure "${binflags[@]}" --host="$ARCH" --prefix="$PREFIX" \
    --with-sysroot="$PREFIX" CFLAGS=-O2 LDFLAGS="$ldflags"
build_install tooldir="$PREFIX"
test -s "$PREFIX/bin/as.exe"
test -s "$PREFIX/bin/ld.exe"

stage gmp
/dl/gmp/configure "${hostflags[@]}" --prefix=/deps --disable-assembly \
    CC="$ARCH-gcc" CFLAGS="-O2 -std=gnu17"
build_install
stage mpfr
/dl/mpfr/configure "${hostflags[@]}" --prefix=/deps --with-gmp=/deps CC="$ARCH-gcc" CFLAGS=-O2
build_install
stage mpc
/dl/mpc/configure "${hostflags[@]}" --prefix=/deps --with-gmp=/deps --with-mpfr=/deps \
    CC="$ARCH-gcc" CFLAGS=-O2
build_install
stage zlib
/dl/binutils/zlib/configure --build="$build" --host="$ARCH" CC="$ARCH-gcc" CFLAGS=-O2
make -j"$jobs" libz.a
cp libz.a /deps/lib/
cp /dl/binutils/zlib/{zlib.h,zconf.h} /deps/include/

(cd /launcher-check && sh launcher-windows.sh /tmp/launcher-check.exe)
stage gcc
# Apply the pinned w64devkit relocatable-driver patches. Without them the
# Windows-hosted compiler keeps hard-coded /mingw/include paths and cannot find
# stdio.h in the relocated cache; driver-self-locate lets the driver find its
# own bin directory.
patch -d /dl/gcc -p1 --forward --batch < /gcc-patches/driver-self-locate.patch
patch -d /dl/gcc -p1 --forward --batch < /gcc-patches/relocatable.patch
/dl/gcc/configure "${gccflags[@]}" --host="$ARCH" --prefix="$PREFIX" \
    --with-sysroot="$PREFIX" --with-native-system-header-dir=/include \
    --with-gmp=/deps --with-mpfr=/deps --with-mpc=/deps --enable-languages=c,c++ \
    --disable-win32-registry --disable-win32-utf8-manifest \
    CC="$ARCH-gcc" CXX="$ARCH-g++" CC_FOR_TARGET="$ARCH-gcc" CXX_FOR_TARGET="$ARCH-g++ -nostdinc++" LDFLAGS="$ldflags"
build_install
test -s "$PREFIX/bin/gcc.exe"
test -s "$PREFIX/lib/gcc/$ARCH/16.2.0/libgcc.a"
test -s "$PREFIX/libexec/gcc/$ARCH/16.2.0/cc1.exe"
test -s "$PREFIX/bin/g++.exe"
test -s "$PREFIX/libexec/gcc/$ARCH/16.2.0/cc1plus.exe"
