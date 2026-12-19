# GCC One · 16.2.0

A standalone GitHub Actions project for a small, single-file GNU C compiler distribution. It has no dependency on Ελληνικά-C. The build downloads source archives, compiles GCC and compresses the installed files into a native launcher. The first invocation extracts a private copy and immediately runs the requested command. Subsequent invocations reuse that copy.

**Status** · The packaging code was tested with Debian GCC 14.2.0 on x86-64 Linux. The Windows and Darwin GCC 16.2.0 builds still need their first runs on GitHub Actions. This source archive contains build scripts and tests. It includes no prebuilt GCC.

| Output from a successful run | Build platform | What the end user needs |
|---|---|---|
| `gcc.exe` | Linux x64 with Docker, then tested on Windows x64 | A modern x64 Windows installation and a writable user profile |
| `gcc-macos-arm64` | Apple Silicon Mac | macOS 15+ and Apple Command Line Tools or Xcode |
| `gcc-macos-x86_64` | Intel Mac | macOS 15+ and Apple Command Line Tools or Xcode |

Each build generates programs for its own platform. Windows includes private MinGW-w64 headers, import libraries, runtime objects and GNU Binutils. It needs no separate MinGW installation, Unix shell, Visual Studio, Python or Docker at run time. The Windows compiler uses the Windows system C runtime. Mac builds use the selected Apple SDK and system tools. No Homebrew runtime installation is intended. Each executable ships a C-only GCC. The temporary compilers used to build GCC support C++. This package omits C++, Fortran, 32-bit multilib, LTO, the IDE, shell and debugger.

## Run on GitHub

Create an empty, separate repository. Place the contents of this folder at the repository root, including the hidden `.github` folder. For example, from the directory containing the downloaded ZIP on Debian, run the following after substituting your own empty repository URL.

```bash
unzip gcc-one-16.2.0.zip
cd gcc-one
git init -b main
git add .
git commit -m "Build a single-file GCC 16.2 C toolchain"
git remote add origin https://github.com/YOUR-ACCOUNT/gcc-one.git
git push -u origin main
```

The workflow must be on the default branch. Go to **Actions → Build portable GCC 16.2.0 → Run workflow**. Choose `windows` for the first Windows-only trial or `all` for Windows and both Mac architectures. The optional source artifacts default to enabled. The workflow runs manually, has read-only repository permissions and publishes no releases. Hosted runner minutes and artifact storage may apply depending on repository visibility and plan.

With an authenticated GitHub CLI you can also trigger it from the repository directory.

```bash
gh workflow run build.yml -f platform=windows -f keep_sources=true
gh run list --workflow build.yml --limit 5
```

Open the run and choose the final artifact whose name starts with `gcc-16.2.0-`. The workflow uploads it only after the native tests pass. The `untested-windows` handoff is an intermediate artifact. Final artifacts and matching source snapshots expire after seven days. The GitHub download is a ZIP containing the one executable and an optional SHA-256 checksum file. Extract it before running. Only the executable is needed afterward.

## Try it on Windows

From PowerShell in the extracted artifact directory, create and run a test in a new directory.

```powershell
$expected = ((Get-Content .\gcc.exe.sha256 -Raw) -split '\s+')[0]
if ((Get-FileHash .\gcc.exe -Algorithm SHA256).Hash -ne $expected) { throw 'Checksum mismatch' }
.\gcc.exe -dumpfullversion
.\gcc.exe -dumpmachine
$demo = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))
@'
#include <stdio.h>
int main(void) { puts("Hello from GCC"); return 0; }
'@ | Set-Content -Encoding ascii "$demo\hello.c"
.\gcc.exe -std=c17 -O2 "$demo\hello.c" -o "$demo\hello.exe"
if ($LASTEXITCODE -eq 0) { & "$demo\hello.exe" }
.\gcc.exe --print-bundle-dir
```

Expected results include `16.2.0`, `x86_64-w64-mingw32` and `Hello from GCC`. The string `mingw32` in the target name is conventional even for x64. No persistent PATH or registry changes are made. You can move the launcher wherever you prefer.

## Try it on macOS

Install the tools once if `xcrun --sdk macosx --show-sdk-path` cannot find an SDK. Run `xcode-select --install` and finish the system installer. From the extracted artifact directory, restore the execute bit that the ZIP download can lose.

```bash
set -e
compiler="./gcc-macos-$(uname -m)"
shasum -a 256 -c "$compiler.sha256"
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

## What happens at launch

The launcher stores the payload in a read-only section of the executable. It uses zlib for decompression. No network request or external extraction program is needed. A versioned directory name comes from the first 128 bits of the payload's SHA-256 hash. The launcher writes to a staging directory and renames it into place once the extraction is complete. Concurrent launches can safely finish against the same directory. The cache ID distinguishes builds. It does not authenticate a downloaded file or recheck all cached files on every run.

- Windows uses `%LOCALAPPDATA%\gcc-one\<id>`.
- Mac uses `~/Library/Caches/gcc-one/<id>`.
- Run the launcher with `--print-bundle-dir` to see the current path. To reclaim space or repair a damaged extraction, close any active compilations and delete only that build's cache directory. It will be recreated on the next invocation.
- Source and binary output files remain in the caller's working directory unless an option specifies another path. The launcher returns GCC's exit status and reserves 125 for its own startup failures.

## Verification and local builds

The workflow copies the executable to a new directory containing spaces, isolates the cache, runs two concurrent first launches, checks tool paths, compiles a Greek-named source file and links a second translation unit. It runs the result, checks invalid C returns an error, and removes and recreates the cache. Windows tests remove developer tools from PATH and use a Win32 API call. Mac tests run after the original install directory has been removed. The runner tests provide smoke coverage. A clean user VM is still a useful release check.

On Debian 13, from the repository root, test the launcher with the installed compiler.

```bash
sudo apt-get update
sudo apt-get install build-essential python3 zlib1g-dev
bash tests/linux.sh
```

The Debian test also checks rejection of a truncated payload. It uses system binutils and libc and produces no Linux release. To build the Windows executable locally on x86-64 Linux with Docker Engine and Buildx installed, run the following.

```bash
docker buildx version
bash ci/windows.sh
(cd dist && sha256sum -c gcc.exe.sha256)
```

For a local Mac build use a native Mac with Xcode tools, Git and Python 3.9 or newer. Keep the repository path free of spaces for GCC's own build scripts.

```bash
bash ci/macos.sh
python3 tests/check.py "dist/gcc-macos-$(uname -m)" 16.2.0
```

## Source and build notes

- The Windows recipe uses the [w64devkit 2.12.1 source tree](https://github.com/skeeto/w64devkit/commit/9ffa6d18ef5bec89f0dcf254e0f8bab3cd7ebb30). The build narrows its Dockerfile to the x64 compiler stages. It checks the expected layout and fails if the source recipe is incompatible. The compiler and its libraries are built from source inside Docker. A separate Windows runner tests the native result.
- Mac uses the [GNU GCC 16.2.0 sources](https://gcc.gnu.org/pub/gcc/releases/gcc-16.2.0/) and [Homebrew's Darwin patch](https://github.com/Homebrew/homebrew-core/blob/main/Patches/gcc/gcc-16.2.0.diff) from a fixed revision. It builds GMP, MPFR and MPC in the GCC source tree, disables bootstrapping and uses Apple's Clang as the initial compiler. The launcher discovers the SDK at runtime, unless the caller supplied a sysroot.
- For a version upgrade, review both upstream recipes, refresh the archive hashes and patch, and change the expected versions and artifact names in the workflow. A different upstream Dockerfile may require changes in `ci/trim_recipe.py`.
- Project code is supplied under GPL-3.0-or-later. The toolchain components retain their own licenses and exceptions. For distribution, preserve the corresponding source, build scripts and notices alongside the binaries. The separate source artifacts help with that. Review them before publication and retain them beyond the temporary Actions window.

[GitHub Actions manual triggers](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) · [Apple Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools) · [GNU GPL version 3](https://www.gnu.org/licenses/gpl-3.0.html)
