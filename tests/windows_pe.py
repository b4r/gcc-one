"""Check 64-bit Windows image headers without loading the executable."""
from pathlib import Path
import struct

TARGETS = {
    'x64': ('x86_64-w64-mingw32', 0x8664),
    'arm64': ('aarch64-w64-mingw32', 0xaa64),
}


def require_machine(path, arch):
    """Reject x64 emulation, hybrid images, wrong word size and malformed files."""
    path = Path(path)
    _, expected = TARGETS[arch]
    with path.open('rb') as f:
        dos = f.read(64)
        if len(dos) != 64 or dos[:2] != b'MZ':
            raise ValueError(f'{path} is missing the DOS header')
        offset, = struct.unpack_from('<I', dos, 60)
        f.seek(offset)
        pe = f.read(26)
    if offset < 64 or len(pe) != 26 or pe[:4] != b'PE\0\0':
        raise ValueError(f'{path} has an invalid PE header')
    machine, = struct.unpack_from('<H', pe, 4)
    magic, = struct.unpack_from('<H', pe, 24)
    if machine != expected or magic != 0x20b:
        raise ValueError(f'{path}: expected {arch} PE32+, got machine={machine:#06x} magic={magic:#05x}')
