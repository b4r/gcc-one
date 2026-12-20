# GCC One · 16.2.0

A standalone GitHub Actions project for a small, single-file GNU C and C++ compiler distribution. It has no dependency on Ελληνικά-C. The build downloads source archives, compiles GCC and compresses the installed files into a native launcher. The first invocation extracts a private copy and immediately runs the requested command. Subsequent invocations reuse that copy.

This repository contains source, build scripts and tests. Windows ARM64 and the four Linux builds are experimental. Run their manual jobs before tagging a release.

| Output from a successful run | Build platform | What the end user needs |
|---|---|---|
| `gcc.exe` | Linux x64 with Docker, then tested on Windows x64 | A modern x64 Windows installation and a writable user profile |
| `gcc-windows-arm64.exe` | Linux x64 with Docker, then tested on Windows 11 ARM64 | Windows 11 ARM64 and a writable user profile |
| `gcc-macos-arm64` | Apple Silicon Mac | macOS 15+ and Apple Command Line Tools or Xcode |
| `gcc-macos-x86_64` | Intel Mac | macOS 15+ and Apple Command Line Tools or Xcode |
| `gcc-linux-glibc-amd64` | x86-64 Ubuntu runner, Debian 12 container | x86-64 Linux, glibc for dynamically linked programs |
| `gcc-linux-glibc-arm64` | AArch64 Ubuntu runner, Debian 12 container | ARM64 Linux, glibc for dynamically linked programs |
| `gcc-linux-musl-amd64` | x86-64 Ubuntu runner, Alpine container | x86-64 Linux |
| `gcc-linux-musl-arm64` | AArch64 Ubuntu runner, Alpine container | ARM64 Linux |

Each build generates programs for its own platform. Windows includes private MinGW-w64 headers, import libraries, runtime objects and GNU Binutils. It needs no separate MinGW installation, Unix shell, Visual Studio, Python or Docker at run time. The Windows compiler uses the Windows system C runtime. All four Linux executables contain headers, startup files, the selected C library, GCC and GNU Binutils. They need a writable home directory that permits executing the cached tools. Mac builds use the selected Apple SDK and system tools. No Homebrew runtime installation is intended. Each executable ships GCC, G++, the C++ standard library headers and static libstdc++ and libsupc++ libraries. The C++ driver is selected by a leading `--c++` argument or the executable name `g++` (`g++.exe` on Windows). The launcher requests static linking of libstdc++ and libgcc in C++ mode; the platform C library may still be dynamically linked. This package omits Fortran, 32-bit multilib, LTO, the IDE, shell and debugger.

## Run on GitHub

Commit the files at the root of your GCC One repository, including both YAML files in `.github/workflows/`. Once the workflow is on the default branch, open **Actions → Build portable GCC 16.2.0 → Run workflow**.

| Manual selection | Builds |
|---|---|
| `windows-arm64` | Windows ARM64 only |
| `windows-x64` | Windows x64 only |
| `windows` | Both Windows targets |
| `macos-arm64` or `macos-x86_64` | One Mac target |
| `macos` | Both Mac targets |
| `linux-amd64` or `linux-arm64` | One glibc target |
| `linux` | Both glibc targets |
| `musl-amd64` or `musl-arm64` | One musl target |
| `musl` | Both musl targets |
| `linux-all` | Both libraries on both Linux CPUs |
| `all` | All eight targets |

**Upgrading from the six-target project** — the earlier `gcc-linux-amd64` and `gcc-linux-arm64` were musl builds. Use `musl-amd64` or `musl-arm64` to get that behavior. Update any scripts that refer to the old filenames.

The Windows jobs build from source on separate Linux runners. Each passes the result to its own native Windows runner. The Mac and Linux jobs each build and test on the matching hardware. A manual run only uploads workflow artifacts. Turn off `keep_sources` for a test run to save storage. For an authenticated GitHub CLI in the repository directory, run the following.

```bash
gh workflow run build.yml --ref master -f platform=linux-amd64 -f keep_sources=false
gh run list --workflow build.yml --limit 5
```

To run all four Linux builds, select `linux-all` instead. For each Windows or Linux build, the log prints elapsed time, last known build stage, line count, seconds since the last output and free disk space every minute. A growing line count shows new output. A quiet compiler can still be working. On failure check the first diagnostic and the last lines printed by the build.

Download the tested artifact beginning with `gcc-16.2.0-`. The `untested-windows-*` artifacts are temporary inputs for the native tests. Manual builds retain final artifacts for seven days. Extract the ZIP before use. Users only need the matching executable.

## Tag releases

Branch pushes and merges do not start a build. Pushing a new tag matching `vMAJOR.MINOR.PATCH` builds and tests all eight targets. After they pass, the release job verifies the binaries and source archives, checks the tag still points to the built commit, and creates a GitHub Release. Its ten assets are the eight executables, `SHA256SUMS` and `gcc-one-sources.tar`. Only this job has write permission. Release staging artifacts expire after two days.

Use an unused tag after committing and pushing your changes. For example, if the next release is `v1.2.0`, run the following.

```bash
git tag -a v1.2.0 -m "GCC One v1.2.0"
git push origin refs/tags/v1.2.0
```

## Compile C++

The same downloaded executable can compile and link both languages.

```bash
./gcc-linux-glibc-amd64 --c++ -std=c++23 hello.cpp -o hello
```

On Windows use PowerShell:

```powershell
.\gcc.exe --c++ -std=c++23 hello.cpp -o hello.exe
```

For build systems that expect separate CC and CXX commands, create an alias to the existing executable. On Linux and macOS, for example:

```bash
export CC="$PWD/gcc-linux-glibc-amd64" # choose the appropriate filename
ln -s "$CC" g++
export CXX="$PWD/g++"
```

On Windows, use a hard link on the same NTFS volume:

```powershell
$env:CC = (Resolve-Path .\gcc.exe).Path
New-Item -ItemType HardLink -Path .\g++.exe -Target $env:CC
$env:CXX = (Resolve-Path .\g++.exe).Path
```

Both names use the same embedded compiler and cache. No second compiler download is needed. The extracted standard headers can be browsed under the directory reported by `--print-bundle-dir`.

## Try it on Windows

Run these commands from the directory containing the downloaded compiler. Choose the filename for your processor. Set `CC` to the full executable path so Ελληνικά-C can use the compiler directly, even if a different `cc` or `gcc` is on your PATH.

```powershell
# For Windows x64 change this filename to gcc.exe.
$name = 'gcc-windows-arm64.exe'
$env:CC = (Resolve-Path ".\$name").Path
if (Test-Path "$name.sha256") {
    $expected = ((Get-Content "$name.sha256" -Raw) -split '\s+')[0]
    if ((Get-FileHash $env:CC -Algorithm SHA256).Hash -ne $expected) { throw 'Checksum mismatch' }
}
& $env:CC -dumpfullversion
& $env:CC -dumpmachine
$demo = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))
@'
#include <stdio.h>
int main(void) { puts("Hello from GCC"); return 0; }
'@ | Set-Content -Encoding ascii "$demo\hello.c"
& $env:CC -std=c17 -O2 "$demo\hello.c" -o "$demo\hello.exe"
if ($LASTEXITCODE -eq 0) { & "$demo\hello.exe" }
& $env:CC --print-bundle-dir
```

Expect GCC `16.2.0`, the target `aarch64-w64-mingw32` on ARM64 or `x86_64-w64-mingw32` on x64, and `Hello from GCC`. Both targets produce 64-bit programs. The environment setting lasts for this PowerShell session. If Ελληνικά-C is installed, check which executable it selected with `ellinika-c doctor`.

## Try it on macOS

Install the tools once if `xcrun --sdk macosx --show-sdk-path` cannot find an SDK. Run `xcode-select --install` and finish the system installer. From the extracted artifact directory, restore the execute bit that the ZIP download can lose.

```bash
set -e
compiler="./gcc-macos-$(uname -m)"
if [ -f "$compiler.sha256" ]; then
    shasum -a 256 -c "$compiler.sha256"
elif [ -f SHA256SUMS ]; then
    grep -F "  ${compiler#./}" SHA256SUMS | shasum -a 256 -c -
fi
chmod +x "$compiler"
"$compiler" -dumpfullversion
"$compiler" -dumpmachine
demo=$(mktemp -d)
printf '%s\n' '#include <stdio.h>' 'int main(void) { puts("Hello from GCC"); return 0; }' > "$demo/hello.c"
"$compiler" -O2 -std=c17 "$demo/hello.c" -o "$demo/hello"
"$demo/hello"
"$compiler" --print-bundle-dir
```

Mac binaries use ad hoc signatures. The workflow does not provide Developer ID signing or notarization. Windows outputs are unsigned. Platform security checks may apply to downloads.

## Try it on Linux

Choose the CPU with `uname -m`. For a typical Debian or Ubuntu machine, start with glibc. For Alpine or a standalone C exercise you want to copy between Linux distributions on the same CPU, choose musl.

| Linux variant | Default C program | Included development files |
|---|---|---|
| glibc | Uses the system glibc loader. Pass `-static` for static linking. | Debian 12 glibc 2.36, C startup objects and Linux userspace headers |
| musl | Static, with no system C library required at runtime | musl 1.2.6 headers, C startup objects and static libraries |

Both compiler launchers and the compiler tools are statically linked. A dynamically linked program needs a compatible glibc and loader on its destination machine. The exact runtime requirements depend on the functions you use. Libraries installed by your distribution are outside the bundled sysroot. Supplying `--sysroot=DIR` overrides the packaged C library paths and musl's automatic `-static` option.

Run these commands from the download directory. Change `libc=glibc` to `libc=musl` to try the other variant.

```bash
libc=glibc
case "$(uname -m)" in
    x86_64) arch=amd64 ;;
    aarch64) arch=arm64 ;;
    *) echo "Unsupported CPU" >&2; exit 1 ;;
esac
name=gcc-linux-$libc-$arch
if [ -f "$name.sha256" ]; then
    sha256sum -c "$name.sha256" || exit 1
elif [ -f SHA256SUMS ]; then
    grep -F "  $name" SHA256SUMS | sha256sum -c - || exit 1
fi
chmod +x "$name"
export CC="$PWD/$name"
"$CC" -dumpmachine
"$CC" -dumpfullversion
demo=$(mktemp -d)
cd "$demo" || exit 1
printf '%s\n' '#include <stdio.h>' 'int main(void) { puts("Hello from GCC"); }' > hello.c
"$CC" -std=c17 -Wall -O2 hello.c -o hello && ./hello
```

If you have GNU Binutils installed, compare `readelf -l ./hello` for the two outputs. The glibc program has an interpreter entry containing the system loader path. The default musl program has none. With glibc, try `"$CC" -static hello.c -o hello-static` to see the difference.

To explore the individual compilation stages, keep using that directory. The intermediate files show what the preprocessor, compiler and assembler each produce. The header in the extracted compiler is a readable copy.

```bash
bundle=$("$CC" --print-bundle-dir)
head -n 25 "$bundle/sysroot/usr/include/stdio.h"
"$CC" -E hello.c -o hello.i
"$CC" -S hello.i -o hello.s
"$CC" -c hello.s -o hello.o
"$bundle/bin/objdump" -d hello.o
"$CC" hello.o -o hello
./hello
```

The same `CC` variable can point Ελληνικά-C at this executable. To make it available under the name `gcc`, install it into a directory already on your PATH as `gcc`. Check with `command -v gcc` before replacing any existing command.

## What happens at launch

The launcher stores the payload in a read-only section of the executable. It uses zlib for decompression. No network request or external extraction program is needed. A versioned directory name comes from the first 128 bits of the payload's SHA-256 hash. The launcher writes to a staging directory and renames it into place once the extraction is complete. Concurrent launches can safely finish against the same directory. The cache ID distinguishes builds. It does not authenticate a downloaded file or recheck all cached files on every run.

- Windows uses `%LOCALAPPDATA%\gcc-one\<id>`.
- Linux uses `~/.cache/gcc-one/<id>`.
- Mac uses `~/Library/Caches/gcc-one/<id>`.
- Run the launcher with `--print-bundle-dir` to see the current path. To reclaim space or repair a damaged extraction, close any active compilations and delete only that build's cache directory. It will be recreated on the next invocation.
- Source and binary output files remain in the caller's working directory unless an option specifies another path. The launcher returns GCC's exit status and reserves 125 for its own startup failures.

## Verification and local builds

The workflow copies the executable to a new directory containing spaces, isolates the cache, runs two concurrent first launches, checks tool paths, compiles a Greek-named source file and links a second translation unit. It runs the result, checks invalid C returns an error, and removes and recreates the cache. Windows tests remove developer tools from PATH and use a Win32 API call. They check the PE machine type of the launcher, extracted tools and generated executable in addition to the GCC target. The ARM64 job rejects x64 images even when Windows could run them under emulation. Mac tests run after the original install directory has been removed. Linux tests compile and run a static program in an otherwise empty root directory. The glibc job also links a dynamic program there and runs it against Debian’s normal runtime. A second test on Ubuntu empties the tool search PATH and verifies the compiler target, libc headers, ELF architecture, default linkage and independence of the output from the compiler cache. The runner tests provide smoke coverage. A clean user VM is still a useful release check.

On Debian 13, from the repository root, test the launcher with the installed compiler.

```bash
sudo apt-get update
sudo apt-get install build-essential python3 zlib1g-dev
bash tests/linux.sh
bash tests/linux-glibc.sh
```

The first test covers truncated archives. The second packages the local glibc development files and tests dynamic and static linking. Both use the installed compiler and binutils. To build the self-contained Linux version from source on a native Linux host, install Docker Engine, curl, Bash, GNU coreutils, tar and Python 3.9 or newer. The test also uses readelf from binutils. Docker installs the remaining build dependencies in a temporary container.

```bash
case "$(uname -m)" in x86_64) arch=amd64 ;; aarch64) arch=arm64 ;; esac
libc=glibc   # or musl
KEEP_SOURCES=false bash ci/linux.sh "$arch" "$libc"
(cd dist && sha256sum -c "gcc-linux-$libc-$arch.sha256")
python3 tests/check.py "dist/gcc-linux-$libc-$arch" 16.2.0 "$arch" "$libc"
```

To build the Windows executable locally on x86-64 Linux with Docker Engine and Buildx installed, run the following.

```bash
docker buildx version
# Choose one architecture.
bash ci/windows.sh arm64
(cd dist && sha256sum -c gcc-windows-arm64.exe.sha256)

# Or build for Windows x64.
bash ci/windows.sh x64
(cd dist && sha256sum -c gcc.exe.sha256)
```

For a local Mac build use a native Mac with Xcode tools, Git and Python 3.9 or newer. Keep the repository path free of spaces for GCC's own build scripts.

```bash
bash ci/macos.sh
python3 tests/check.py "dist/gcc-macos-$(uname -m)" 16.2.0
```

## Source and build notes

- All Linux targets compile GCC and Binutils from checksum-verified sources on matching hardware. The glibc container uses Debian 12’s [libc6-dev](https://packages.debian.org/bookworm/libc6-dev) and [linux-libc-dev](https://packages.debian.org/bookworm/linux-libc-dev) packages. It copies their development files into a private sysroot and adapts the linker scripts for relocation. The glibc runtime supplies the link-time shared objects. With source retention enabled, APT downloads the matching Debian source packages, including Debian patches. A release always enables this and records both package inventories.
- The musl build compiles [musl 1.2.6](https://musl.libc.org/releases/) from source in Alpine 3.24. Both variants use a single GCC compilation stage per architecture. The release stores identical input archives once alongside a checksum list and build scripts for each target.
- Both Windows jobs build their own launcher manifest using GCC’s UTF-8 resource. They link a test copy of the launcher before building the final GCC, then link it again with the real payload. The launcher's object is independent of the Binutils build directory.
- The Windows x64 recipe uses the [w64devkit 2.12.1 source tree](https://github.com/skeeto/w64devkit/commit/9ffa6d18ef5bec89f0dcf254e0f8bab3cd7ebb30). The build narrows its Dockerfile to the x64 compiler stages. It checks the expected layout and fails if the source recipe is incompatible. The compiler and its libraries are built from source inside Docker. A separate Windows runner tests the native result.
- Windows ARM64 uses the same checksum-pinned source downloads for GCC 16.2.0, GNU Binutils 2.47, MinGW-w64 14.0.0, GMP, MPFR and MPC. Its separate script builds the Linux cross compiler, ARM64 UCRT startup files, Windows-hosted tools and C/C++ compilers. It backports [GCC r17-825](https://github.com/gcc-mirror/gcc/commit/3d17fa457242e0ca1a304c8fc953f778dcfe02c7) for constructor priority support. The ARM64 build uses the Windows threading model. Its build script is included in `build-scripts-windows-arm64.tar.gz`, alongside `Dockerfile.windows-arm64` and a manifest for the shared source archives in the release source bundle.
- Mac uses the [GNU GCC 16.2.0 sources](https://gcc.gnu.org/pub/gcc/releases/gcc-16.2.0/) and [Homebrew's Darwin patch](https://github.com/Homebrew/homebrew-core/blob/main/Patches/gcc/gcc-16.2.0.diff) from a fixed revision. It builds GMP, MPFR and MPC in the GCC source tree, disables bootstrapping and uses Apple's Clang as the initial compiler. The launcher discovers the SDK at runtime, unless the caller supplied a sysroot.
- For a version upgrade, review the upstream recipes, refresh the archive hashes and patch, and change the expected versions and artifact names in the workflow. A different upstream Dockerfile may require changes in `ci/trim_recipe.py`.
- Project code is supplied under GPL-3.0-or-later. The toolchain components retain their own licenses and exceptions. For distribution, preserve the corresponding source, build scripts and notices alongside the binaries. The separate source artifacts help with that. Review them before publication and retain them beyond the temporary Actions window.

[GitHub Actions manual triggers](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) · [Apple Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools) · [GNU GPL version 3](https://www.gnu.org/licenses/gpl-3.0.html)
