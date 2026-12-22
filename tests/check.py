#!/usr/bin/env python3
"""Exercise the actual program using a directory with no build products."""
import concurrent.futures
import os
from pathlib import Path
import platform
import shutil
import subprocess as sp
import sys
import tempfile

exe = Path(sys.argv[1]).resolve(strict=True)
expected = sys.argv[2]
win = sys.platform=='win32'
mac = sys.platform=='darwin'
portable = sys.platform.startswith('linux') and len(sys.argv)>3
if portable:
    from linux_elf import check_glibc, check_static, inspect_elf
    if len(sys.argv)!=5 or sys.argv[4] not in ('glibc','musl'):
        raise SystemExit('Specify executable, GCC version, amd64|arm64 and glibc|musl')
    libc = sys.argv[4]
    linux_arch = sys.argv[3]
    cpu = {'amd64':'x86_64', 'arm64':'aarch64'}[linux_arch]
    assert cpu == platform.machine(), platform.machine()
    check_static(exe, linux_arch)
if win:
    from windows_pe import TARGETS, require_machine
    win_arch = sys.argv[3] if len(sys.argv)>3 else (
        'arm64' if platform.machine().lower() in ('aarch64','arm64') else 'x64')
    require_machine(exe, win_arch)
with tempfile.TemporaryDirectory(prefix='gcc-one-test-') as tmp:
    work = Path(tmp).resolve()
    env = os.environ.copy()
    for var in ['GCC_EXEC_PREFIX','COMPILER_PATH','LIBRARY_PATH','CPATH',
                'C_INCLUDE_PATH','CPLUS_INCLUDE_PATH','SDKROOT','INCLUDE','LIB']:
        env.pop(var, None)
    if win:
        env['LOCALAPPDATA']=str(work/'Profile with spaces')
        # os.environ uppercases keys on Windows, so a plain copy loses the
        # mixed-case SystemRoot name.
        system_root=next((v for k,v in env.items() if k.upper()=='SYSTEMROOT'), None)
        if not system_root:
            raise RuntimeError('SYSTEMROOT is not set')
        system=Path(system_root)
        env['PATH']=os.pathsep.join(map(str,[system/'System32',system]))
    else:
        env['HOME']=str(work/'Profile with spaces')
        env['PATH']='/nonexistent' if portable else '/usr/bin:/bin:/usr/sbin:/sbin'
    dest = work/'Compiler with spaces'/(exe.name if win else 'gcc')
    dest.parent.mkdir()
    shutil.copy2(exe,dest)
    def run(*args, expected_return=0, program=dest):
        proc=sp.run([str(program),*args],cwd=work,env=env,capture_output=True,timeout=240)
        if proc.returncode != expected_return:
            raise RuntimeError(f'{args} returned {proc.returncode} instead of {expected_return}\n'
                               f'{proc.stdout!r}\n{proc.stderr!r}')
        return proc.stdout.decode('utf-8').strip()
    # Competing first invocations must never see half-unpacked files.
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        results=list(pool.map(lambda _:run('--print-bundle-dir'),range(2)))
    assert results[0]==results[1],results
    root=Path(results[0]).resolve(strict=True)
    assert work in root.parents
    assert not list(root.parent.glob('stage-*'))
    marker=(root/'.complete').stat().st_mtime_ns
    version=run('-dumpfullversion')
    target=run('-dumpmachine')
    print('GCC',version,'target',target,'cache',root,flush=True)
    assert version==expected,version
    if win:
        if target != TARGETS[win_arch][0]:
            raise RuntimeError(f'Expected {TARGETS[win_arch][0]}, got {target}')
        require_machine(root/'bin/gcc.exe', win_arch)
        for binary in root.rglob('*.exe'):
            require_machine(binary, win_arch)
        for binary in root.rglob('*.dll'):
            require_machine(binary, win_arch)
    if mac:
        arch = 'aarch64' if platform.machine()=='arm64' else 'x86_64'
        assert target.startswith(arch+'-apple-darwin'),target
    if portable:
        suffix = '-linux-gnu' if libc=='glibc' else '-linux-musl'
        assert target.startswith(cpu+'-') and target.endswith(suffix), target
        (work/'headers.c').write_text('#include <stdio.h>\n#include <errno.h>\n')
        macros = run('-E','-dM','headers.c')
        assert ('#define __GLIBC__ ' in macros)==(libc=='glibc'), 'Unexpected libc headers'
        if libc=='glibc':
            assert (root/'sysroot/usr/include/gnu/libc-version.h').is_file()
        assert Path(run('-print-sysroot')).resolve()==root/'sysroot'
        for part in ('libc.a','crt1.o','crti.o','crtn.o','libm.a'):
            path=Path(run('-print-file-name='+part)).resolve(strict=True)
            assert root/'sysroot' in path.parents, path
        for part in ('bin/gcc','bin/as','bin/ld'):
            check_static(root/part, linux_arch)
        for directory in (root/'bin',root/'libexec'):
            for binary in directory.rglob('*'):
                if binary.is_file() and os.access(binary,os.X_OK):
                    check_static(binary, linux_arch)
    helpers=['cc1']+(['as','ld'] if win or portable else [])
    for helper in helpers:
        path=Path(run('-print-prog-name='+helper))
        if win and not path.is_file():
            path=path.with_suffix('.exe')
        assert root in path.resolve(strict=True).parents, (helper,path)
        if win:
            require_machine(path, win_arch)
    if portable or not sys.platform.startswith('linux'):
        library=Path(run('-print-libgcc-file-name'))
        assert root in library.resolve(strict=True).parents,library
    (work/'το πρόγραμμα.c').write_text("""
#include <stdio.h>
#include <stdlib.h>
#ifdef _WIN32
#include <windows.h>
#endif
int answer(void);
int main(void) {
#ifdef _WIN32
    if (!GetCurrentProcessId()) return EXIT_FAILURE;
#endif
    printf("native GCC %d\\n", answer());
    return answer()==42 ? EXIT_SUCCESS : EXIT_FAILURE;
}
""",encoding='utf-8')
    (work/'second.c').write_text('int answer(void){return 6*7;}\n')
    program=work/('my hello.exe' if win else 'my hello')
    run('-O2','-Wall','-Werror','-std=c17','-finput-charset=UTF-8',
        '-c','το πρόγραμμα.c','-o','first file.o')
    run('-O2','first file.o','second.c','-o',str(program),'-lm')
    if portable:
        if libc=='glibc':
            check_glibc(program, linux_arch)
            static = work/'static output'
            run('-static','first file.o','second.c','-o',str(static),'-lm')
            check_static(static, linux_arch)
            assert run(program=static)=='native GCC 42'
        else:
            check_static(program, linux_arch)
        run('-E','το πρόγραμμα.c','-o','demo.i')
        run('-S','demo.i','-o','demo.s')
        assert (work/'demo.s').stat().st_size>0
        print(f'Checked static ELF tools, {libc} headers, assembly and output linkage with an empty tool PATH.')
    if win:
        require_machine(program, win_arch)
        print(f'Checked {win_arch} PE headers on the launcher, tools and generated program.')
    if run(program=program) != 'native GCC 42':
        raise RuntimeError('Unexpected output from the compiled test program')
    # Verify both the C++ driver and standard library really reside in the bundle.
    assert run('--c++','-dumpfullversion')==expected
    assert run('--c++','-dumpmachine')==target
    cpp_helper=Path(run('--c++','-print-prog-name=cc1plus'))
    if win and not cpp_helper.is_file():
        cpp_helper=cpp_helper.with_suffix('.exe')
    assert root in cpp_helper.resolve(strict=True).parents, cpp_helper
    cpp_library=Path(run('--c++','-print-file-name=libstdc++.a')).resolve(strict=True)
    assert root in cpp_library.parents,cpp_library
    (work/'το πρόγραμμα.cpp').write_text(r"""
#include <iostream>
#include <vector>
#include <string>
#include <stdexcept>
#include <filesystem>
extern "C" int answer(void);
int main() {
    std::vector<int> values{6, 7};
    std::string message = "native C++";
    try {
        if (message.contains("C++") && std::filesystem::exists("second.c")
            && values[0] * values[1] == answer())
            throw std::runtime_error(message);
    } catch (const std::exception& e) {
        std::cout << e.what() << " " << answer() << "\n";
        return 0;
    }
    return 1;
}
""",encoding='utf-8')
    cpp_program=work/('my cpp.exe' if win else 'my cpp')
    alias_program=work/('alias cpp.exe' if win else 'alias cpp')
    run('-c','second.c','-o','c helper.o')
    run('--c++','-std=c++23','-O2','-Wall','-Werror',
        '-finput-charset=UTF-8','-c','το πρόγραμμα.cpp','-o','cpp helper.o')
    run('--c++','cpp helper.o','c helper.o','-o',str(cpp_program))
    assert run(program=cpp_program)=='native C++ 42'
    alias=dest.parent/('g++.exe' if win else 'g++')
    try:
        os.link(dest,alias)
    except OSError:
        shutil.copy2(dest,alias)
    run('cpp helper.o','c helper.o','-o',str(alias_program),program=alias)
    assert run(program=alias_program)=='native C++ 42'
    if mac:
        from unittest.mock import patch
        # SDKROOT was removed above. Hide the active developer directory
        # for these subprocesses without changing the runner's settings.
        with patch.dict(env, DEVELOPER_DIR=str(work/'missing developer tools')):
            for driver, prefix in ((dest, ()), (dest, ('--c++',)), (alias, ())):
                assert expected in run(*prefix, '--version', program=driver)
                assert run(*prefix, '--help', program=driver)
            run('-c', 'second.c', expected_return=125)
        print('Passed macOS help and version checks without SDK discovery.')
    if portable:
        if libc=='glibc':
            check_glibc(cpp_program,linux_arch)
            info=inspect_elf(cpp_program,linux_arch)
            assert "libstdc++.so" not in info and "libgcc_s.so" not in info
            cpp_static=work/'static cpp'
            run('--c++','-static','cpp helper.o','c helper.o','-o',str(cpp_static))
            check_static(cpp_static,linux_arch)
            assert run(program=cpp_static)=='native C++ 42'
        else:
            check_static(cpp_program,linux_arch)
    if win:
        require_machine(cpp_program,win_arch)
    (work/'bad.cpp').write_text('#error expected_failure\n')
    run('--c++','-c','bad.cpp',expected_return=1)
    assert not (work/'bad.o').exists()
    (work/'bad.c').write_text('#error expected_failure\n')
    run('-c','bad.c',expected_return=1)
    assert not (work/'bad.o').exists()
    assert marker==(root/'.complete').stat().st_mtime_ns
    shutil.rmtree(root)
    assert Path(run('--print-bundle-dir')).resolve()==root
    shutil.rmtree(root)
    assert run(program=program)=='native GCC 42', 'C output still depends on the compiler cache'
    assert run(program=cpp_program)=='native C++ 42', 'C++ output still depends on compiler cache'
    assert run(program=alias_program)=='native C++ 42'
    print('Passed cold and warm runs, concurrent extraction, relocation, Unicode,')
    print('C and C++23 compilation, native linking, execution, error status and cache recreation.')
