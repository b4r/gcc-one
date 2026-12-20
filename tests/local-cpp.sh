#!/usr/bin/env bash
# Called by local packaging tests. Distribution GCC and g++ are fixtures.
set -euo pipefail
prefix=$1
target=$(gcc -dumpmachine)
version=$(gcc -dumpversion)
helper="$prefix/libexec/gcc/$target/$version"
libs="$prefix/lib/gcc/$target/$version"
mkdir -p "$prefix/bin" "$helper" "$libs" "$prefix/include/c++"
cp -L "$(command -v g++)" "$prefix/bin/g++"
cp -L "$(g++ -print-prog-name=cc1plus)" "$helper/"
for lib in libstdc++.a libsupc++.a; do
    cp -L "$(g++ -print-file-name="$lib")" "$libs/$lib"
done
cp -rL "/usr/include/c++/$version" "$prefix/include/c++/"
# Debian stores machine-specific C++ headers in another directory.
mkdir -p "$prefix/include/c++/$version/$target"
cp -rL "/usr/include/$target/c++/$version/." "$prefix/include/c++/$version/$target/"
mkdir -p "$prefix/include/$target/c++/$version"
cp -rL "/usr/include/$target/c++/$version/." "$prefix/include/$target/c++/$version/"
