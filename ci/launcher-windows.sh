#!/bin/sh
# Run with the Linux-hosted cross compiler in a writable copy of src/.
# Never assume that the upstream binutils build saved a resource object.
set -eu
output=$1
case "$output" in
    /tmp/launcher-check.exe)
        printf '%s\n' '#define BUNDLE_ID "probe"' > bundle_id.h
        printf 'GCCONE01' > bundle.dat ;;
    /out/gcc.exe) test -s bundle.dat && test -s bundle_id.h || exit 1 ;;
    *) exit 2 ;;
esac
"$ARCH-windres" /dl/gcc/gcc/config/i386/utf8-mingw32.rc launcher-utf8.o
test -s launcher-utf8.o
"$ARCH-g++" -std=c++17 -Os -static -s -municode -I/deps/include \
    launcher.cpp embed.S /deps/lib/libz.a launcher-utf8.o -o "$output"
test -s "$output"
"$ARCH-objdump" -h "$output" | grep -F '.rsrc'
"$ARCH-objdump" -p "$output" | grep -F 'DLL Name'
