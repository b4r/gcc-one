#!/usr/bin/env bash
# Run only inside the fresh Linux container created by ci/linux.sh.
set -euo pipefail
export LC_ALL=C CONFIG_SHELL=/bin/bash MAKEINFO=true
arch=$1
libc=$2
name=gcc-linux-$libc-$arch
case "$arch:$(uname -m)" in
    amd64:x86_64|arm64:aarch64) ;;
    *) echo "Unexpected container architecture" >&2; exit 2 ;;
esac
target=$(gcc -dumpmachine)
packages=(binutils gcc gmp mpfr mpc)
launcher_flags=(-DGCC_ONE_PORTABLE_LINUX)
case "$libc" in
    glibc)
        [[ $target == "$(uname -m)"-linux-gnu ]]
        launcher_flags+=(-DGCC_ONE_GLIBC)
        pie=--enable-default-pie
        ;;
    musl)
        [[ $target == "$(uname -m)"-*-linux-musl ]]
        packages+=(musl)
        pie=--disable-default-pie
        ;;
    *) exit 2 ;;
esac
jobs=$(nproc)
if ((jobs > 4)); then jobs=4; fi
prefix=/work/bundle
mkdir -p "$prefix" /work/src
(cd /sources && sha256sum -c checksums.txt)
for pkg in "${packages[@]}"; do
    mkdir -p "/work/src/$pkg"
    tar -xf /sources/"$pkg"-*.tar.* -C "/work/src/$pkg" --strip-components=1
    mkdir -p "$prefix/notices/$pkg"
    find "/work/src/$pkg" -maxdepth 1 -type f \( -name 'COPYING*' -o -name 'LICENSE*' -o -name COPYRIGHT \) \
        -exec cp '{}' "$prefix/notices/$pkg/" ';'
done
cp /work/src/binutils/zlib/README "$prefix/notices/zlib-README"
stage() {
    echo "==> $1"
    mkdir "/work/$1"
    cd "/work/$1"
}
stage "$libc"
if [[ $libc == glibc ]]; then
    python3 /recipe/glibc-sysroot.py "$prefix" "$target"
else
    CC=gcc CFLAGS="-O2 -g0 -std=gnu17 -fno-stack-protector" \
        /work/src/musl/configure --prefix=/usr --disable-shared --disable-wrapper
    make -j"$jobs"
    make DESTDIR="$prefix/sysroot" install
fi
test -s "$prefix/sysroot/usr/lib/libc.a"
test -s "$prefix/sysroot/usr/include/stdio.h"

# Append -static at the driver, including for links mediated by libtool.
# Leave shared-library probes and relocatable links alone.
cat >/work/static-cc <<'SH'
#!/bin/sh
driver=gcc
case "$0" in *c++) driver=g++ ;; esac
for flag; do
    case "$flag" in -c|-S|-E|-r|-shared|-M|-MM) exec "$driver" "$@" ;; esac
done
exec "$driver" "$@" -static -no-pie
SH
chmod +x /work/static-cc
ln -s static-cc /work/static-c++
export CC=/work/static-cc CXX=/work/static-c++
export CFLAGS='-O2 -g0 -std=gnu17' CXXFLAGS='-O2 -g0'
printf 'int main(){}\n' | "$CXX" -x c++ - -o /work/probe
/work/probe
common=(--build="$target" --host="$target" --disable-shared --enable-static --disable-nls)
stage binutils
/work/src/binutils/configure "${common[@]}" --prefix=/work/tools --target="$target" --with-sysroot=/ \
    --disable-multilib --disable-werror --disable-gdb --disable-gprofng --disable-sim \
    --disable-plugins --disable-gold --without-zstd --disable-debuginfod
make -j"$jobs" MAKEINFO=true
make MAKEINFO=true install
mkdir -p "$prefix/bin"
for tool in as ld ar nm objdump ranlib strip; do
    install -m755 "/work/tools/bin/$tool" "$prefix/bin/$tool"
done
# Keep the launcher independent of how binutils itself selected zlib.
stage launcher-zlib
/work/src/binutils/zlib/configure --disable-shared --enable-static
make -j"$jobs" libz.a
cp libz.a /work/libz.a
# Only the selected executables and bundled zlib are needed after this point.
cd /work
rm -rf /work/binutils /work/tools
stage gcc
for pkg in gmp mpfr mpc; do mv "/work/src/$pkg" /work/src/gcc/; done
export CFLAGS_FOR_TARGET='-O2 -g0 -std=gnu23'
# Do not pass --disable-host-pie: GCC 16 treats enable_host_pie=no as
# non-empty in gcc/Makefile and expects libiberty/pic/libiberty.a, which
# --disable-shared does not build. Host PIE defaults off on Linux anyway.
/work/src/gcc/configure "${common[@]}" --prefix="$prefix" --target="$target" \
    --with-sysroot="$prefix/sysroot" --with-native-system-header-dir=/usr/include \
    --enable-languages=c,c++ --disable-bootstrap --disable-multilib --disable-werror \
    "$pie" --disable-multiarch --disable-plugin --disable-lto \
    --disable-libsanitizer --disable-libquadmath --disable-libgomp --disable-libssp \
    --disable-libitm --disable-libcc1 --disable-libstdcxx-pch --disable-fixincludes \
    --without-isl --without-zstd --enable-checking=release
make -j"$jobs" MAKEINFO=true all-gcc
echo '==> target libgcc'
make -j"$jobs" MAKEINFO=true all-target-libgcc
echo '==> target libstdc++ and libatomic'
make -j"$jobs" MAKEINFO=true all-target-libstdc++-v3 all-target-libatomic
make MAKEINFO=true install-gcc install-target-libgcc install-target-libstdc++-v3 install-target-libatomic
# GCC can canonicalize the vendor field of a native Debian triple.
installed_target=$("$prefix/bin/gcc" -dumpmachine)
test -s "$prefix/lib/gcc/$installed_target/16.2.0/libgcc.a"
stage pack
# Only strip host executables. Preserve target startup objects and archives.
while IFS= read -r -d '' exe; do
    if readelf -h "$exe" >/dev/null 2>&1; then strip --strip-unneeded "$exe"; fi
done < <(find "$prefix/bin" "$prefix/libexec" -type f -perm /111 -print0)
python3 /launcher/pack.py "$prefix" linux-static
g++ -std=c++17 "${launcher_flags[@]}" -Os -static -no-pie -s \
    -I. -I/work/src/binutils/zlib /launcher/launcher.cpp /launcher/embed.S \
    /work/libz.a -o "/out/$name"

# Prove that a fresh compiler can link a C program without even a host /usr.
# This directory is disposable and contains no shell or build dependencies.
echo '==> compiling inside an empty root directory'
jail=/work/isolated
mkdir -p "$jail"/{dev,tmp,home}
touch "$jail/dev/null"
cp "/out/$name" "$jail/gcc"
printf '%s\n' '#include <stdio.h>' 'int main(void) { return puts("isolated C") < 0; }' > "$jail/hello.c"
chroot_bin=$(command -v chroot)
# Both targets must compile and run a static program in isolation. Also
# link the glibc default here and run it using Debian's normal runtime.
compile_isolated() {
    env -i HOME=/home PATH=/nonexistent "$chroot_bin" "$jail" /gcc -std=c17 /hello.c "$@"
}
if [[ $libc == glibc ]]; then
    compile_isolated -o /dynamic
    test "$("$jail/dynamic")" = "isolated C"
    compile_isolated -static -o /hello
else
    compile_isolated -o /hello
fi
test "$(env -i "$chroot_bin" "$jail" /hello)" = "isolated C"
echo '==> isolated C program passed'
cat > "$jail/hello.cpp" <<'CPP'
#include <iostream>
#include <vector>
#include <stdexcept>
int main() {
    try { throw std::runtime_error("isolated C++"); }
    catch (const std::exception& e) { std::cout << e.what() << '\n'; }
}
CPP
env -i HOME=/home PATH=/nonexistent "$chroot_bin" "$jail" /gcc --c++ -std=c++23 -static /hello.cpp -o /hello-cpp
test "$(env -i "$chroot_bin" "$jail" /hello-cpp)" = "isolated C++"
if [[ $libc == glibc ]]; then
    env -i HOME=/home PATH=/nonexistent "$chroot_bin" "$jail" /gcc --c++ -std=c++23 /hello.cpp -o /dynamic-cpp
    test "$("$jail/dynamic-cpp")" = "isolated C++"
fi
echo '==> isolated C++ program passed'
