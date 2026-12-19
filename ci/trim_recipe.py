"""Narrow the pinned upstream GCC build to one architecture and a C-only final compiler."""
from pathlib import Path
import sys

def narrow(text):
    if 'GCC_VERSION=16.2.0' not in text or 'FROM variant-' not in text:
        raise ValueError('unexpected GCC recipe')
    # Stop before extra tools. Both GCC stages use the same MinGW-w64 runtime.
    text, sep, _ = text.partition('# Create various tool aliases')
    if not sep or text.count('--enable-languages=c,c++,fortran') != 2:
        raise ValueError('expected two GCC builds and the alias boundary')
    for origin, change in (
        ('GCC_MULTILIB=enable','GCC_MULTILIB=disable'),
        ('CRT_LIB32=enable','CRT_LIB32=disable'),
        ('GCC_ARCH_FLAG="--with-arch-32=pentium4 --with-fpmath=sse"','GCC_ARCH_FLAG=""'),
        ('--enable-languages=c,c++,fortran','--enable-languages=c,c++'),
        ('--enable-languages=c,c++,fortran','--enable-languages=c'),
    ):
        if origin not in text:
            raise ValueError('unexpected upstream layout for '+origin)
        text=text.replace(origin, change, 1)
    # The temporary Linux-to-Windows C++ compiler is needed to compile GCC itself.
    # The final C-only compiler has no c++.exe alias.
    text, sep, _=text.partition('&& $ARCH-gcc -DEXE=g++.exe')
    if not sep or not text.rstrip().endswith('\\'):
        raise ValueError('expected last C++ alias command')
    return text.rstrip()[:-1].rstrip()+'\n\n'

if __name__=='__main__':
    path=Path(sys.argv[1])
    path.write_text(narrow(path.read_text()))
