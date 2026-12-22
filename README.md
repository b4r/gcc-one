# GCC One

GCC One packages the **C and C++ compilers** from GCC 16.2.0 in one executable
for Linux, Windows and macOS.

[All releases](https://github.com/b4r/gcc-one/releases) · [C example](#3-compile-and-run-c) · [C++ example](#4-compile-and-run-c) · [Build from source](#build-from-source)

## 1. Download GCC One

Choose **one** file for your system. For most Intel and AMD PCs, choose **x64**.
On a Mac with an M-series chip, choose **Apple silicon**.

| System | Download | Notes |
|---|---|---|
| Linux · glibc | [x64][glibc-x64] · [ARM64][glibc-arm] | Choose this for Debian, Ubuntu or Fedora. |
| Linux · musl | [x64][musl-x64] · [ARM64][musl-arm] | Choose this for Alpine or for static linking by default. |
| Windows | [x64][win-x64] · [ARM64][win-arm] | MinGW-w64 is included. ARM64 requires Windows 11. |
| macOS 15+ | [Intel][mac-intel] · [Apple silicon][mac-arm] | Compiling requires Apple Command Line Tools or Xcode. |

Each build produces programs for its own operating system and CPU.
On Linux, `uname -m` reports `x86_64` for x64 or `aarch64` for ARM64.
The glibc build links dynamically by default. Add `-static` for a static executable.

<details>
<summary>Verify the download</summary>

Before renaming the file, compare its SHA-256 hash with the entry for that filename in
[SHA256SUMS][checksums] from the same release. Substitute the filename you downloaded.

| System | Command |
|---|---|
| Linux | `sha256sum gcc-linux-glibc-amd64` |
| macOS | `shasum -a 256 gcc-macos-arm64` |
| Windows PowerShell | `Get-FileHash .\gcc.exe -Algorithm SHA256` |

If the hashes differ, discard the download. Windows executables are unsigned.
The macOS builds use ad hoc signatures and are not notarized.

</details>

## 2. Set up the compiler

Put the download in a new folder and open a terminal there. The examples use
`gcc` or `gcc.exe` in that folder, so you can leave your system compiler and `PATH` alone.

**Linux and macOS**

Rename the download to `gcc` and make it executable.

```sh
chmod u+x ./gcc
./gcc --version
./gcc --help
```

If macOS blocks the first run, verify the download and follow
[Apple's guidance for opening trusted apps](https://support.apple.com/en-us/102445).

**Before compiling on macOS**

On Intel and Apple silicon, you can run `./gcc --help` and `./gcc --version`
without installing developer tools. This also works with `./gcc --c++ --help`
and `./gcc --c++ --version`. Use these commands on their own.

GCC One uses Apple's macOS SDK for system headers and libraries, plus Apple's
assembler and linker to build programs. If you already have Xcode or the
Command Line Tools, skip this step. Otherwise, install the smaller
[Command Line Tools package](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools)
and finish the installer before compiling.

```sh
xcode-select --install
```

To check that macOS can find the SDK, run `xcrun --sdk macosx --show-sdk-path`.
It should print a directory path.

**Windows PowerShell**

The x64 download is already named `gcc.exe`. On ARM64, rename `gcc-windows-arm64.exe` to `gcc.exe`.

```powershell
.\gcc.exe --version
```

The first run unpacks the compiler into your user cache. Later runs reuse it.
No internet connection is needed to compile.

## 3. Compile and run C

Save this as **`hello.c`** in the same folder. It prints `Hello from C!`.

```c
#include <stdio.h>

int main(void) {
    puts("Hello from C!");
    return 0;
}
```

**Linux and macOS**

```sh
./gcc -std=c17 hello.c -o hello
./hello
```

**Windows PowerShell**

```powershell
.\gcc.exe -std=c17 hello.c -o hello.exe
.\hello.exe
```

## 4. Compile and run C++

Save this as **`hello.cpp`** in the compiler folder. It prints `Hello from C++!`.

```cpp
#include <iostream>

int main() {
    std::cout << "Hello from C++!\n";
}
```

Put **`--c++` first** to select `g++` and link the C++ standard library.

**Linux and macOS**

```sh
./gcc --c++ -std=c++20 hello.cpp -o hello-cpp
./hello-cpp
```

**Windows PowerShell**

```powershell
.\gcc.exe --c++ -std=c++20 hello.cpp -o hello-cpp.exe
.\hello-cpp.exe
```

## More examples

Use `-o` to name the output file. In PowerShell, replace `./gcc` with `.\gcc.exe`
and add `.exe` to executable names.

| Task | Command |
|---|---|
| Check syntax and warnings | `./gcc -Wall -Wextra -fsyntax-only hello.c` |
| Build an optimized C++ program | `./gcc --c++ -std=c++20 -O2 hello.cpp -o fast` |
| Expand C headers and macros | `./gcc -E hello.c -o hello.i` |
| Generate C assembly | `./gcc -S hello.c -o hello.s` |
| Generate C++ assembly | `./gcc --c++ -std=c++20 -S hello.cpp -o hello-cpp.s` |
| Compile an object file | `./gcc -c hello.c -o hello.o` |
| Link that object into a program | `./gcc hello.o -o hello` |
| Show the target platform | `./gcc -dumpmachine` |
| Find the extracted tools and headers | `./gcc --print-bundle-dir` |

<details>
<summary>Use gcc and g++ with a build system</summary>

If your project expects separate C and C++ compilers, give the executable a second name.
Run the first command once. Run the other two from the compiler folder in each new
terminal before configuring your project.

**Linux and macOS**

```sh
ln -s ./gcc ./g++
export CC="$PWD/gcc"
export CXX="$PWD/g++"
```

**Windows PowerShell** (NTFS)

```powershell
New-Item -ItemType HardLink -Path .\g++.exe -Target (Resolve-Path .\gcc.exe).Path
$env:CC = (Resolve-Path .\gcc.exe).Path
$env:CXX = (Resolve-Path .\g++.exe).Path
```

The name `g++` or `g++.exe` selects C++ automatically. Both names share the same cache.
Try `./g++ -std=c++20 hello.cpp -o hello-cpp` or `.\g++.exe -std=c++20 hello.cpp -o hello-cpp.exe`.

For projects with both languages, compile the C files with `gcc` and the C++ files with `g++`.
Use `g++` for the final link so it includes the C++ standard library.

</details>

<details>
<summary>Find or reset the compiler cache</summary>

Run `./gcc --print-bundle-dir` or `.\gcc.exe --print-bundle-dir` to see the folder for this build.
Your account needs permission to write and run files there.

| System | Cache location |
|---|---|
| Linux | `~/.cache/gcc-one/<id>` |
| macOS | `~/Library/Caches/gcc-one/<id>` |
| Windows | `%LOCALAPPDATA%\gcc-one\<id>` |

To free space or repair an incomplete extraction, close all running compilations and
delete only the build folder printed by the command or named in the error.
The next run recreates it. Your compiled programs can run without this cache.

</details>

## Build from source

<details>
<summary>Local builds, tests and GitHub Actions</summary>

Run these commands from the repository root. Builds write their output to `dist/`.

**Linux** requires Docker Engine, Bash, curl, GNU coreutils, tar, Python 3.9+ and Binutils.
Build on the target CPU. This example builds for x64. Substitute `arm64` for an ARM64 host
or `musl` for the static variant.

```sh
bash ci/linux.sh amd64 glibc
python3 tests/check.py dist/gcc-linux-glibc-amd64 16.2.0 amd64 glibc
```

To test just the launcher on Debian with the installed compiler, run the following.

```sh
sudo apt install build-essential python3 zlib1g-dev
bash tests/linux.sh
bash tests/linux-glibc.sh
```

**Windows** builds run on x64 Linux with Docker Engine, Buildx, Bash, curl, tar and Python 3.
Choose one command and test the resulting executable on the matching Windows system.

```sh
bash ci/windows.sh x64
bash ci/windows.sh arm64
```

**macOS** builds require a Mac with the target CPU, Apple developer tools, Git and Python 3.9+.
Use a repository path without spaces.

```sh
bash ci/macos.sh
python3 tests/check.py "dist/gcc-macos-$(uname -m)" 16.2.0
```

**GitHub Actions** — Open [Build portable GCC](https://github.com/b4r/gcc-one/actions/workflows/build.yml),
select **Run workflow** and choose a platform. Download the tested `gcc-16.2.0-*` artifact
and extract the ZIP. Manual runs only upload artifacts.

Pushing a new `vMAJOR.MINOR.PATCH` tag builds and tests all eight targets. Once they pass,
the workflow publishes the executables, `SHA256SUMS` and `gcc-one-sources.tar` together.
Branch pushes do not trigger a build.

</details>

GCC One is licensed under [GPL-3.0-or-later](LICENSE). Bundled components retain their own licenses and exceptions.
The [source archive][sources] includes the toolchain sources, patches and build scripts.

[glibc-x64]: https://github.com/b4r/gcc-one/releases/latest/download/gcc-linux-glibc-amd64
[glibc-arm]: https://github.com/b4r/gcc-one/releases/latest/download/gcc-linux-glibc-arm64
[musl-x64]: https://github.com/b4r/gcc-one/releases/latest/download/gcc-linux-musl-amd64
[musl-arm]: https://github.com/b4r/gcc-one/releases/latest/download/gcc-linux-musl-arm64
[win-x64]: https://github.com/b4r/gcc-one/releases/latest/download/gcc.exe
[win-arm]: https://github.com/b4r/gcc-one/releases/latest/download/gcc-windows-arm64.exe
[mac-intel]: https://github.com/b4r/gcc-one/releases/latest/download/gcc-macos-x86_64
[mac-arm]: https://github.com/b4r/gcc-one/releases/latest/download/gcc-macos-arm64
[checksums]: https://github.com/b4r/gcc-one/releases/latest/download/SHA256SUMS
[sources]: https://github.com/b4r/gcc-one/releases/latest/download/gcc-one-sources.tar
