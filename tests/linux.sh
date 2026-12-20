#!/usr/bin/env bash
# Local packaging test with an already installed Linux GCC and system C libraries.
set -euo pipefail
export LC_ALL=C.UTF-8
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
target=$(gcc -dumpmachine)
version=$(gcc -dumpversion)
helper=prefix/libexec/gcc/$target/$version
mkdir -p prefix/bin "$helper"
cp -L "$(command -v gcc)" prefix/bin/gcc
for name in cc1 collect2; do
    cp -L "$(gcc -print-prog-name="$name")" "$helper/"
done
lib=$(dirname "$(gcc -print-libgcc-file-name)")
dest=prefix/lib/gcc/$target/$version
mkdir -p "$dest"
cp -rL "$lib/include" "$dest/"
cp -L "$lib"/crt*.o "$lib"/libgcc*.a "$lib"/libgcc_s.so "$dest/"
cp -L "$(gcc -print-file-name=liblto_plugin.so)" "$helper/"
bash "$root/tests/local-cpp.sh" prefix
python3 "$root/src/pack.py" prefix linux
g++ -std=c++17 -O2 -Wall -Wextra -Werror -I. "$root/src/launcher.cpp" "$root/src/embed.S" -lz -o gcc-one
python3 "$root/tests/check.py" "$tmp/gcc-one" "$(gcc -dumpfullversion)"
# A broken first installation must not publish a partial compiler.
printf 'GCCONE01\003\000\000' > bundle.dat
g++ -std=c++17 -I. "$root/src/launcher.cpp" "$root/src/embed.S" -lz -o corrupt
code=0
HOME="$tmp/incomplete" ./corrupt --print-bundle-dir 2> error.log || code=$?
test "$code" -eq 125
grep -q 'truncated compiler image' error.log
test -z "$(ls -A "$tmp/incomplete/.cache/gcc-one")"
echo 'Incomplete image rejected, cache remained empty.'
