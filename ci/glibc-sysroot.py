#!/usr/bin/env python3
"""Stage Debian's C development files into a relocatable private sysroot."""
import re
from pathlib import Path
import shutil
import subprocess as sp
import sys

LOADERS = {'x86_64-linux-gnu': 'ld-linux-x86-64.so.2',
           'aarch64-linux-gnu': 'ld-linux-aarch64.so.1'}


def install_headers(files, dest, triple):
    # Upstream GCC does not require Debian's multiarch directory layout.
    # Preserve the structure inside bits/, sys/, asm/, linux/ and friends.
    for source in files:
        if not source.is_relative_to('/usr/include') or not source.is_file():
            continue
        rel = source.relative_to('/usr/include')
        if rel.parts[0] == triple:
            rel = rel.relative_to(triple)
        out = dest/rel
        out.parent.mkdir(parents=True, exist_ok=True)
        if out.exists() and out.read_bytes() != source.read_bytes():
            raise ValueError(f'Conflicting header {rel}')
        shutil.copyfile(source, out)


def install_libraries(dest, triple, dev_libs):
    dest.mkdir(parents=True, exist_ok=True)
    libdir = Path('/usr/lib')/triple
    runtime = Path('/lib')/triple
    for pattern in ('*crt*.o', 'lib*.a'):
        for src in libdir.glob(pattern):
            # Restrict static libraries to those from libc6-dev.
            if src.name not in dev_libs:
                continue
            shutil.copyfile(src, dest/src.name)
    # Files used while linking. A normal executable uses the system loader
    # and shared libraries at run time, with no path back to the cache.
    for name in ('libc.so.6', 'libm.so.6', LOADERS[triple]):
        shutil.copyfile(runtime/name, dest/name)
    if triple.startswith('x86_64'):
        shutil.copyfile(runtime/'libmvec.so.1', dest/'libmvec.so.1')
    for name in ('libc.so', 'libm.so', 'libmvec.so', 'libresolv.so'):
        if (libdir/name).is_file():
            shutil.copyfile(libdir/name, dest/name)
    # Debian's libc.so and, on x86-64, libm.so and libm.a are ld scripts.
    # Their paths must still work when the compiler moves to another home.
    for name in ('libc.so', 'libm.so', 'libm.a'):
        path = dest/name
        data = path.read_bytes()
        if data.startswith((b'!<arch>', b'\x7fELF')):
            continue
        text = data.decode('ascii')
        if 'GROUP' not in text:
            raise ValueError(f'Unexpected linker script {name}')
        text = re.sub(r'/(?:usr/)?lib(?:64)?/(?:[a-z0-9_-]+/)?([a-zA-Z0-9_.+-]+)', r'\1', text)
        if re.search(r'/(?:usr/)?lib', text):
            raise ValueError(f'Unresolved linker path in {name}')
        path.write_text(text, encoding='ascii')
    for name in ('crt1.o','Scrt1.o','crti.o','crtn.o','libc.a','libc_nonshared.a','libm.a'):
        if not (dest/name).is_file():
            raise ValueError(f'Missing glibc component {name}')


def package_files(package):
    return [Path(p) for p in sp.check_output(['dpkg-query', '-L', package], text=True).splitlines()]


if __name__ == '__main__':
    prefix, triple = Path(sys.argv[1]), sys.argv[2]
    if triple not in LOADERS:
        raise SystemExit(f'Unexpected Debian target {triple}')
    dev = package_files('libc6-dev')
    dev_libs = {p.name for p in dev if p.parent == Path('/usr/lib')/triple}
    usr = prefix/'sysroot/usr'
    install_headers(dev + package_files('linux-libc-dev'), usr/'include', triple)
    install_libraries(usr/'lib', triple, dev_libs)
    for pkg in ('libc6', 'libc6-dev', 'linux-libc-dev'):
        notices = prefix/'notices'/pkg
        notices.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(Path('/usr/share/doc')/pkg/'copyright', notices/'copyright')
