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
with tempfile.TemporaryDirectory(prefix='gcc-one-test-') as tmp:
    work = Path(tmp).resolve()
    env = os.environ.copy()
    for var in ['GCC_EXEC_PREFIX','COMPILER_PATH','LIBRARY_PATH','CPATH',
                'C_INCLUDE_PATH','CPLUS_INCLUDE_PATH','SDKROOT','INCLUDE','LIB']:
        env.pop(var, None)
    if win:
        env['LOCALAPPDATA']=str(work/'Profile with spaces')
        system=Path(env['SystemRoot'])
        env['PATH']=os.pathsep.join(map(str,[system/'System32',system]))
    else:
        env['HOME']=str(work/'Profile with spaces')
        env['PATH']='/usr/bin:/bin:/usr/sbin:/sbin'
    dest = work/'Compiler with spaces'/('gcc.exe' if win else 'gcc')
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
        assert target=='x86_64-w64-mingw32',target
    if mac:
        arch = 'aarch64' if platform.machine()=='arm64' else 'x86_64'
        assert target.startswith(arch+'-apple-darwin'),target
    helpers=['cc1']+(['as','ld'] if win else [])
    for helper in helpers:
        path=Path(run('-print-prog-name='+helper))
        if win and not path.is_file():
            path=path.with_suffix('.exe')
        assert root in path.resolve(strict=True).parents, (helper,path)
    if not sys.platform.startswith('linux'):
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
    run('-O2','-Wall','-Werror','-std=c17','-c','το πρόγραμμα.c','-o','first file.o')
    run('-O2','first file.o','second.c','-o',str(program))
    assert run(program=program)=='native GCC 42'
    (work/'bad.c').write_text('#error expected_failure\n')
    run('-c','bad.c',expected_return=1)
    assert not (work/'bad.o').exists()
    assert marker==(root/'.complete').stat().st_mtime_ns
    shutil.rmtree(root)
    assert Path(run('--print-bundle-dir')).resolve()==root
    print('Passed cold and warm runs, concurrent extraction, relocation, Unicode,')
    print('C compilation, native linking, execution, error status and cache recreation.')
