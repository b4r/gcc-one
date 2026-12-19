#!/usr/bin/env python3
"""Build a read-only, relocatable C toolchain image from a fresh install prefix."""
import hashlib
from pathlib import Path
import struct
import sys
import zlib

def keep(p, platform):
    # Always preserve the GCC target directory layout, including support objects.
    if p.parts[0] == 'bin':
        programs = {'gcc', 'cpp', 'gcov'}
        if platform == 'windows':
            programs.update(('as', 'ld', 'ar', 'nm', 'objcopy', 'objdump',
                             'ranlib', 'strip', 'windres', 'dlltool'))
            return p.name.lower() in {s+'.exe' for s in programs} or p.suffix.lower()=='.dll'
        return p.name in programs
    if p.parts[0] not in {'lib', 'libexec', 'include', 'lib64', 'notices',
                          'x86_64-w64-mingw32'}:
        return False
    if 'c++' in p.parts or p.suffix in {'.la', '.pyc', '.gch'}:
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
            if any(ch in name for ch in '\\:\x00') or name.casefold() in seen:
                raise ValueError(f'unsafe or duplicate entry: {name}')
            seen.add(name.casefold())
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
    required = [driver] + (['bin/as.exe','bin/ld.exe'] if windows else [])
    if not all(p in seen for p in required) or not any(
            x.endswith('/cc1.exe' if windows else '/cc1') for x in seen):
        raise SystemExit('Incomplete toolchain. Check GCC, cc1 and binutils paths.')
    stamp = digest.hexdigest()[:32]
    Path('bundle_id.h').write_text('#define BUNDLE_ID "' + stamp + '"\n')
    print(f'{count} files, {total:,} bytes -> {Path("bundle.dat").stat().st_size:,} bytes. Cache ID {stamp}')

if __name__ == '__main__':
    if len(sys.argv)!=3 or sys.argv[2] not in ('windows','macos','linux'):
        raise SystemExit('Usage: pack.py PREFIX windows|macos|linux')
    pack(sys.argv[1], sys.argv[2])
