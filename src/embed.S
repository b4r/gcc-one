/* Each native linker puts the compressed toolchain in read-only memory.
   On macOS this keeps the payload inside the signed executable. */
#ifdef __APPLE__
.section __TEXT,__const
.globl _bundle_begin
.globl _bundle_end
_bundle_begin:
.incbin "bundle.dat"
_bundle_end:
#else
#ifdef _WIN32
.section .rdata,"dr"
#else
.section .rodata
#endif
.globl bundle_begin
.globl bundle_end
bundle_begin:
.incbin "bundle.dat"
bundle_end:
#ifdef __linux__
.section .note.GNU-stack,"",%progbits
#endif
#endif
