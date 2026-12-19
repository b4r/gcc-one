"""Check 64-bit Linux executables without executing any of them."""
from pathlib import Path
import struct
import subprocess


def inspect_elf(binary, arch):
    binary = Path(binary)
    with binary.open('rb') as f:
        header = f.read(64)
    if len(header) != 64 or header[:6] != b'\x7fELF\x02\x01':
        raise ValueError(f'Expected a little-endian 64-bit ELF file at {binary}')
    kind, machine = struct.unpack_from('<HH', header, 16)
    if kind not in (2, 3) or machine != {'amd64': 62, 'arm64': 183}[arch]:
        raise ValueError(f'Expected a {arch} executable at {binary}')
    info = subprocess.check_output(['readelf', '-W', '-l', '-d', str(binary)],
                                   text=True, env={'PATH':'/usr/bin:/bin','LC_ALL':'C'})
    return info


def check_glibc(binary, arch):
    info = inspect_elf(binary, arch)
    loader = {'amd64': '/lib64/ld-linux-x86-64.so.2',
              'arm64': '/lib/ld-linux-aarch64.so.1'}[arch]
    if f'program interpreter: {loader}]' not in info or '[libc.so.6]' not in info:
        raise ValueError(f'Expected system glibc linkage in {binary}')
    if '(RPATH)' in info or '(RUNPATH)' in info:
        raise ValueError(f'Unexpected runtime search path in {binary}')


def check_static(binary, arch):
    info = inspect_elf(binary, arch)
    if 'INTERP' in info or '(NEEDED)' in info:
        raise ValueError(f'Found an external runtime dependency in {binary}')
