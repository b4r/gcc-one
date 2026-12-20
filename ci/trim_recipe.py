"""Narrow the pinned upstream GCC build to one architecture and C and C++ compilers."""
from pathlib import Path
import re
import sys

def windows_tools(text):
    # Older x64 recipes let GCC create its internal resource, leaving the
    # assembler, linker and collect2 on the system code page. Match upstream's
    # UTF-8 setup for these tools while keeping the launcher independent.
    before, marker, tools = text.partition('WORKDIR /binutils\n')
    if not marker or tools.count('WORKDIR /gcc\n') != 1:
        raise ValueError('unexpected native binutils/GCC stages')
    resource = '/binutils/utf8-manifest.o'
    if resource not in tools:
        tools = ('RUN $ARCH-windres /dl/gcc/gcc/config/i386/utf8-mingw32.rc '
                 + resource + '\n' + tools)
        # Modify exactly the two native configure commands. Other libraries
        # and the Linux-hosted bootstrap need their original linker flags.
        native, gcc_dir, final = tools.partition('WORKDIR /gcc\n')
        def add_resource(stage):
            changed, n = re.subn(r'(?m)^([ \t]*LDFLAGS="[^"\n]*)"',
                                 r'\1 -Wl,' + resource + '"', stage, count=1)
            if n != 1:
                raise ValueError('missing linker flags in the Windows build')
            return changed
        if final.count('--disable-win32-registry') != 1:
            raise ValueError('unexpected final GCC configuration')
        if '--disable-win32-utf8-manifest' not in final:
            final = final.replace('--disable-win32-registry',
                                  '--disable-win32-registry --disable-win32-utf8-manifest')
        tools = add_resource(native) + gcc_dir + add_resource(final)
    if (tools.count('-Wl,'+resource) != 2 or '--disable-win32-utf8-manifest' not in tools
            or '$ARCH-windres' not in tools):
        raise ValueError('incomplete UTF-8 configuration for native Windows tools')
    # Link the actual launcher with a tiny payload after zlib, before the
    # expensive second GCC build. The final stage always packs a fresh copy.
    check = ('COPY src/gcc-one/ /launcher-check/\n'
             'RUN cd /launcher-check && sh launcher-windows.sh /tmp/launcher-check.exe\n')
    return before + marker + tools.replace('WORKDIR /gcc\n', check+'WORKDIR /gcc\n')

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
        ('--enable-languages=c,c++,fortran','--enable-languages=c,c++'),
    ):
        if origin not in text:
            raise ValueError('unexpected upstream layout for '+origin)
        text=text.replace(origin, change, 1)
    # Keep the actual g++.exe driver. The launcher handles the c++ alias.
    text, sep, _=text.partition('&& $ARCH-gcc -DEXE=g++.exe')
    if not sep or not text.rstrip().endswith('\\'):
        raise ValueError('expected last C++ alias command')
    text = text.rstrip()[:-1].rstrip()+'\n\n'
    # Both configure invocations use this identical language option.
    text = text.replace('--enable-languages=c,c++', '--enable-languages=c,c++ --disable-libstdcxx-pch')
    return windows_tools(text)

def arm64(text):
    # Keep only the pinned Debian base and the pristine source downloads.
    # x64 has custom x86 assembly and CRT patches that cannot be reused.
    base, boundary, _ = text.partition('FROM base AS dl-gdb')
    expected = ('FROM base AS dl-cross', 'GCC_VERSION=16.2.0',
                'BINUTILS_VERSION=2.47', 'MINGW_VERSION=14.0.0',
                'mingw --strip-components=1')
    if not boundary or not all(item in base for item in expected):
        raise ValueError('unexpected upstream source stage for Windows ARM64')
    return base.rstrip() + """

FROM dl-cross AS cross
ENV ARCH=aarch64-w64-mingw32
ENV PATH="/bootstrap/bin:${PATH}"
COPY src/gcc-final/relocatable.patch src/gcc-final/driver-self-locate.patch /gcc-patches/
COPY src/gcc-one-arm64.sh /arm64-build.sh
COPY src/gcc-one/ /launcher-check/
RUN bash /arm64-build.sh

"""

if __name__=='__main__':
    path=Path(sys.argv[1])
    arch=sys.argv[2] if len(sys.argv)>2 else 'x64'
    path.write_text({'x64':narrow,'arm64':arm64}[arch](path.read_text()))
