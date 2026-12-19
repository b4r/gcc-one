#!/usr/bin/env bash
# Quick packaging test on a Debian development machine. Host GCC and binutils
# stand in for source builds. The launcher and target sysroot use the real code.
set -euo pipefail
export LC_ALL=C.UTF-8
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
target=$(gcc -dumpmachine)
case "$target" in
    x86_64-linux-gnu) arch=amd64 ;;
    aarch64-linux-gnu) arch=arm64 ;;
    *) echo "Use a native amd64 or arm64 Debian GCC" >&2; exit 2 ;;
esac
version=$(gcc -dumpversion)
helper=prefix/libexec/gcc/$target/$version
libs=prefix/lib/gcc/$target/$version
mkdir -p "$helper" "$libs" prefix/bin
cp -L "$(command -v gcc)" prefix/bin/gcc
for prog in as ld; do cp -L "$(command -v "$prog")" prefix/bin/; done
for prog in cc1 collect2; do cp -L "$(gcc -print-prog-name="$prog")" "$helper/"; done
hostlibs=$(dirname "$(gcc -print-libgcc-file-name)")
cp -rL "$hostlibs/include" "$libs/"
cp -L "$hostlibs"/crt*.o "$hostlibs"/libgcc*.a "$hostlibs"/libgcc_s.so "$libs/"
cp -L "$(gcc -print-file-name=libgcc_s.so.1)" "$libs/"
python3 "$root/ci/glibc-sysroot.py" prefix "$target"
python3 "$root/src/pack.py" prefix linux-static
g++ -std=c++17 -DGCC_ONE_PORTABLE_LINUX -DGCC_ONE_GLIBC -Wall -Wextra -Werror \
    -I. -static -no-pie "$root/src/launcher.cpp" "$root/src/embed.S" -lz -o gcc-one
export HOME="$tmp/Αρχείο with spaces"
cat > 'το πρόγραμμα.c' <<'C'
#include <stdio.h>
#include <math.h>
#include <errno.h>
#include <gnu/libc-version.h>
int main(void) {
    printf("glibc %s, sqrt = %d\n", gnu_get_libc_version(), (int)sqrt(1764));
}
C
# Distribution GCC enables LTO plugins by default. The release disables LTO.
compile() {
    PATH=/nonexistent ./gcc-one -fno-use-linker-plugin -fno-builtin -std=c17 -O2 \
        'το πρόγραμμα.c' -lm "$@"
}
compile -o dynamic
compile -static -o static
PYTHONPATH="$root/tests" python3 -B - "$arch" <<'PY'
import sys
from linux_elf import check_static, check_glibc
check_static('gcc-one',sys.argv[1])
check_glibc('dynamic',sys.argv[1])
check_static('static',sys.argv[1])
PY
mv "$HOME/.cache/gcc-one" "$tmp/hidden-cache"
for app in ./dynamic ./static; do "$app" | grep 'sqrt = 42'; done
echo 'glibc default and static programs both ran without the cache.'
