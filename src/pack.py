#!/usr/bin/env python3
"""Build a read-only, relocatable C and C++ toolchain image from a fresh install prefix."""
import hashlib
from pathlib import Path
import struct
import sys
import zlib

def keep(p, platform):
    # Always preserve the GCC target directory layout, including support objects.
    if p.parts[0] == 'bin':
        programs = {'gcc', 'g++', 'cpp', 'gcov'}
        if platform == 'linux-static':
            programs.update(('as', 'ld', 'ar', 'nm', 'objdump', 'ranlib', 'strip'))
        if platform == 'windows':
            programs.update(('as', 'ld', 'ar', 'nm', 'objcopy', 'objdump',
                             'ranlib', 'strip', 'windres', 'dlltool'))
            return p.name.lower() in {s+'.exe' for s in programs} or p.suffix.lower()=='.dll'
        return p.name in programs
    if platform == 'linux-static' and p.parts[0]=='libexec':
        # The installed maintenance scripts are specific to the builder.
        return p.name in {'cc1','cc1plus','collect2'}
    if platform == 'linux-static' and p.parts[0]=='sysroot':
        return p.parts[1:3] in {('usr','include'),('usr','lib')}
    if p.parts[0] not in {'lib', 'libexec', 'include', 'lib64', 'notices',
                          'x86_64-w64-mingw32', 'aarch64-w64-mingw32'}:
        return False
    if p.suffix in {'.la', '.pyc'} or any(part.endswith('.gch') for part in p.parts):
        return False
    return True

def pack(prefix, platform):
    root = Path(prefix).resolve(strict=True)
    windows = platform == 'windows'
    seen = set()
    digest = hashlib.sha256()
    total = 0
    count = 0
    with open('bundle.dat', 'wb') as output:
        def add(data):
            digest.update(data)
            output.write(data)
        add(b'GCCONE01')
        for path in sorted(root.rglob('*')):
            p = path.relative_to(root)
            if not keep(p,platform) or path.is_dir():
                continue
            if not path.resolve(strict=True).is_relative_to(root) or not path.is_file():
                raise ValueError(f'not an internal regular file: {path}')
            name = p.as_posix()
            # Linux UAPI has case-distinct names such as xt_DSCP.h and xt_dscp.h.
            key = name if platform in ('linux','linux-static') else name.casefold()
            if any(ch in name for ch in '\\:\x00') or key in seen:
                raise ValueError(f'unsafe or duplicate entry: {name}')
            seen.add(key)
            data = path.read_bytes()
            block = zlib.compress(data, 9)
            encoded = name.encode('utf-8')
            mode = int(bool(path.stat().st_mode & 0o111) or p.suffix.lower()=='.exe')
            add(struct.pack('<IIII', len(encoded), len(data), len(block), mode))
            add(encoded)
            add(block)
            count += 1
            total += len(data)
        add(struct.pack('<I',0))
    driver = 'bin/gcc.exe' if windows else 'bin/gcc'
    cpp_driver = 'bin/g++.exe' if windows else 'bin/g++'
    required = [driver, cpp_driver] + (['bin/as.exe','bin/ld.exe'] if windows else [])
    if platform == 'linux-static':
        required.extend(['bin/as','bin/ld','sysroot/usr/include/stdio.h',
                         'sysroot/usr/include/stdlib.h','sysroot/usr/lib/crtn.o',
                         'sysroot/usr/lib/crt1.o','sysroot/usr/lib/crti.o',
                         'sysroot/usr/lib/libm.a','sysroot/usr/lib/libc.a'])
        if not any(x.endswith('/libgcc.a') for x in seen):
            raise SystemExit('Missing target libgcc.a')
    missing = [p for p in required if p not in seen]
    for tool in ('cc1','cc1plus'):
        suffix = '/' + tool + ('.exe' if windows else '')
        if not any(x.endswith(suffix) for x in seen):
            missing.append(tool)
    for lib in ('libstdc++.a','libsupc++.a'):
        if not any(x.endswith('/'+lib) for x in seen):
            missing.append(lib)
    if not any('/c++/' in x and x.endswith('/iostream') for x in seen):
        missing.append('C++ standard library headers')
    if missing:
        raise SystemExit('Incomplete toolchain: '+', '.join(missing))
    stamp = digest.hexdigest()[:32]
    Path('bundle_id.h').write_text('#define BUNDLE_ID "' + stamp + '"\n')
    print(f'{count} files, {total:,} bytes -> {Path("bundle.dat").stat().st_size:,} bytes. Cache ID {stamp}')

if __name__ == '__main__':
    if len(sys.argv)!=3 or sys.argv[2] not in ('windows','macos','linux','linux-static'):
        raise SystemExit('Usage: pack.py PREFIX windows|macos|linux|linux-static')
    pack(sys.argv[1], sys.argv[2])
