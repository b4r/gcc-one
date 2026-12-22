// SPDX-License-Identifier: GPL-3.0-or-later
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cerrno>
#include <cwchar>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
#include <zlib.h>
#include "bundle_id.h"
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#else
#include <sys/stat.h>
#include <unistd.h>
#endif

namespace fs = std::filesystem;
using std::runtime_error;
extern "C" const unsigned char bundle_begin[], bundle_end[];

// A conventional g++ or c++ filename selects the real C++ driver. A single
// downloaded executable can also select it with a leading --c++ argument.
static bool cppAlias(const fs::path& invoked) {
    auto name = invoked.filename().u8string();
    for (char& ch : name)
        if (ch >= 'A' && ch <= 'Z') ch = char(ch - 'A' + 'a');
    return name=="g++" || name=="c++" || name=="g++.exe" || name=="c++.exe";
}

#ifdef _WIN32
constexpr auto driverName = "bin/gcc.exe";
constexpr auto cppDriverName = "bin/g++.exe";
fs::path cacheParent() {
    const auto p = _wgetenv(L"LOCALAPPDATA");
    if (!p || !fs::path(p).is_absolute()) throw runtime_error("LOCALAPPDATA must be an absolute path");
    return fs::path(p) / "gcc-one";
}
#else
constexpr auto driverName = "bin/gcc";
constexpr auto cppDriverName = "bin/g++";
fs::path cacheParent() {
    const char* p = std::getenv("HOME");
    if (!p || !fs::path(p).is_absolute()) throw runtime_error("HOME must be an absolute path");
#ifdef __APPLE__
    return fs::path(p) / "Library/Caches/gcc-one";
#else
    return fs::path(p) / ".cache/gcc-one";
#endif
}
#endif

class Reader {
    const unsigned char* pos = bundle_begin;
    size_t left = reinterpret_cast<uintptr_t>(bundle_end) - reinterpret_cast<uintptr_t>(bundle_begin);
public:
    const unsigned char* take(size_t n) {
        if (n>left) throw runtime_error("truncated compiler image");
        auto p = pos;
        pos += n;
        left -= n;
        return p;
    }
    uint32_t word() {
        auto p = take(4);
        return p[0] | (uint32_t(p[1])<<8) | (uint32_t(p[2])<<16) | (uint32_t(p[3])<<24);
    }
    void unpack(const fs::path& dir) {
        if (std::memcmp(take(8),"GCCONE01",8)) throw runtime_error("invalid compiler image");
        std::vector<unsigned char> data;
        while (const auto namesize = word()) {
            auto size = word(), compressed = word(), executable = word();
            if (namesize > 4096 || size > 512u*1024*1024 || executable > 1)
                throw runtime_error("invalid compiler image entry");
            std::string name(reinterpret_cast<const char*>(take(namesize)), namesize);
            auto relative = fs::u8path(name);
            if (relative.has_root_path() || name.find_first_of("\\:") != std::string::npos ||
                name.find('\0') != std::string::npos)
                throw runtime_error("invalid file name");
            for (const auto& part : relative)
                if (part==".." || part=="." || part.empty()) throw runtime_error("invalid path");
            auto out = dir / relative;
            fs::create_directories(out.parent_path());
            data.resize(std::max<uint32_t>(1,size));
            uLongf length = static_cast<uLongf>(data.size());
            if (uncompress(data.data(), &length, take(compressed), compressed) != Z_OK || length!=size)
                throw runtime_error("damaged compiler data");
            std::ofstream file;
            file.exceptions(std::ios::failbit|std::ios::badbit);
            file.open(out, std::ios::binary | std::ios::trunc);
            file.write(reinterpret_cast<const char*>(data.data()), size);
            file.close();
#ifndef _WIN32
            if (executable && chmod(out.c_str(),0700)) throw runtime_error("cannot set executable mode");
#endif
        }
        if (left) throw runtime_error("unexpected compiler image trailer");
    }
};

fs::path ensureInstalled() {
    const fs::path base = cacheParent(), dest = base / BUNDLE_ID;
#ifndef _WIN32
    struct PrivateMask {
        mode_t old = umask(0077);
        ~PrivateMask() {umask(old);}
    } mask;
#endif
    fs::create_directories(base);
#ifndef _WIN32
    struct stat st{};
    if (lstat(base.c_str(), &st) || !S_ISDIR(st.st_mode) || st.st_uid!=geteuid() || (st.st_mode&0022))
        throw runtime_error("cache directory must belong to you and be private");
#endif
    auto ready = [&] {
        return !fs::is_symlink(dest) && fs::is_regular_file(dest/".complete") &&
               fs::is_regular_file(dest/driverName) && fs::is_regular_file(dest/cppDriverName);
    };
    if (fs::exists(dest)) {
        if (ready()) return dest;
        throw runtime_error("incomplete cache, remove " + dest.u8string() + " and retry");
    }
#ifdef _WIN32
    const auto pid = GetCurrentProcessId();
#else
    const auto pid = getpid();
#endif
    const auto temp = base / (std::string("stage-")+std::to_string(pid)+"-"+
                   std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    if (!fs::create_directory(temp)) throw runtime_error("failed to create staging directory");
    try {
        Reader{}.unpack(temp);
        if (!fs::is_regular_file(temp/driverName) || !fs::is_regular_file(temp/cppDriverName))
            throw runtime_error("missing GCC or G++ driver");
        std::ofstream marker(temp / ".complete");
        marker << BUNDLE_ID << '\n';
        marker.close();
        if (!marker) throw runtime_error("cannot write cache marker");
        std::error_code ec;
        fs::rename(temp,dest,ec);
        if (ec) {
            if (!ready()) throw fs::filesystem_error("cannot publish cache",dest,ec);
            fs::remove_all(temp); // Another concurrent compiler finished first.
        }
    } catch (...) {
        std::error_code ignored;
        fs::remove_all(temp,ignored);
        throw;
    }
    return dest;
}

#ifdef _WIN32
int main(int argc, char** argv) try {
    auto root = ensureInstalled();
    if (argc==2 && std::strcmp(argv[1],"--print-bundle-dir")==0) {
        std::cout << root.u8string() << '\n';
        return 0;
    }
    const bool selectCpp = argc>1 && std::strcmp(argv[1],"--c++")==0;
    // Preserve the rest of the original Windows command line, including response files.
    const wchar_t* rest = GetCommandLineW();
    while (*rest==L' ' || *rest==L'\t') ++rest;
    // Use the wide command line for alias detection so Unicode install paths work.
    std::wstring invoked;
    if (*rest==L'"') {
        ++rest;
        while (*rest && *rest!=L'"') invoked.push_back(*rest++);
        if (*rest==L'"') ++rest;
    } else {
        while (*rest && *rest!=L' ' && *rest!=L'\t') invoked.push_back(*rest++);
    }
    const bool cpp = selectCpp || cppAlias(fs::path(invoked));
    const auto driver = (root/(cpp?cppDriverName:driverName)).make_preferred().wstring();
    auto old = _wgetenv(L"PATH");
    auto path = (root/"bin").wstring()+L";"+(old?old:L"");
    if (!SetEnvironmentVariableW(L"PATH",path.c_str())) throw runtime_error("cannot set child PATH");
    auto skipToken = [&] {
        bool quoted = false;
        while (*rest && (quoted || (*rest!=L' ' && *rest!=L'\t'))) {
            if (*rest==L'"') quoted = !quoted;
            ++rest;
        }
    };
    if (selectCpp) {
        while (*rest==L' ' || *rest==L'\t') ++rest;
        skipToken(); // consume only the leading --c++ option, leave user args untouched
    }
    // Link the GNU C++ runtime into ordinary executables so they do not
    // require the compiler cache or a separate GNU runtime installation.
    std::wstring cmd = L"\"" + driver + L"\" \"-B" + (root/"bin").wstring() + L"/\"";
    if (cpp) cmd += L" -static-libstdc++ -static-libgcc";
    cmd += rest;
    STARTUPINFOW si{};
    si.cb=sizeof(si);
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(driver.c_str(),cmd.data(),nullptr,nullptr,TRUE,0,nullptr,nullptr,&si,&process))
        throw runtime_error("cannot start GCC, Windows error " + std::to_string(GetLastError()));
    CloseHandle(process.hThread);
    DWORD code=1;
    bool ok=WaitForSingleObject(process.hProcess,INFINITE)==WAIT_OBJECT_0 &&
            GetExitCodeProcess(process.hProcess,&code);
    CloseHandle(process.hProcess);
    if (!ok) throw runtime_error("cannot obtain GCC exit status");
    return static_cast<int>(code);
#else
#ifdef __APPLE__
static std::string macSDK() {
    const char* env=std::getenv("SDKROOT");
    if (env && *env=='/' && fs::is_directory(env)) return env;
    FILE* f=popen("/usr/bin/xcrun --sdk macosx --show-sdk-path","r");
    char buf[4096]{};
    bool read = f && fgets(buf,sizeof(buf),f);
    if (!f || pclose(f)!=0 || !read)
        throw runtime_error("install Apple's Command Line Tools with xcode-select --install");
    buf[strcspn(buf,"\r\n")]=0;
    return buf;
}
#endif
int main(int argc, char** argv) try {
    auto root=ensureInstalled();
    if (argc==2 && !std::strcmp(argv[1],"--print-bundle-dir")) {
        std::cout << root.string() << '\n';
        return 0;
    }
    const bool selectCpp = argc>1 && !std::strcmp(argv[1],"--c++");
    const bool cpp = selectCpp || cppAlias(fs::path(argv[0]));
    const int first = selectCpp?2:1;
    std::string driver=(root/(cpp?cppDriverName:driverName)).string();
    std::vector<char*> args{driver.data()};
    std::string staticCpp="-static-libstdc++", staticGcc="-static-libgcc";
    if (cpp) {
        args.push_back(staticCpp.data());
        args.push_back(staticGcc.data());
    }
#ifdef __APPLE__
    std::string sdk, option="-isysroot";
    // Only a standalone driver query can bypass SDK discovery. A leading
    // --c++ has already been consumed when computing first.
    const bool infoOnly = argc == first + 1 &&
        (!std::strcmp(argv[first], "--help") || !std::strcmp(argv[first], "--version"));
    bool selectSDK = !infoOnly;
    for (int i=first;i<argc;++i)
        if (!std::strncmp(argv[i],"-isysroot",9) || !std::strncmp(argv[i],"--sysroot",9))
            selectSDK=false;
    if (selectSDK) {
        sdk=macSDK();
        args.push_back(option.data());
        args.push_back(sdk.data());
    }
#endif
#if defined(__linux__) && defined(GCC_ONE_PORTABLE_LINUX)
    // Keep host binutils and libc out of the default search paths.
    std::string tools="-B"+(root/"bin").string()+"/";
    std::string sysroot="--sysroot="+(root/"sysroot").string();
    std::string libs="-B"+(root/"sysroot/usr/lib").string()+"/";
    std::string link="-static";
    // A glibc program uses the normal system loader by default. The
    // launcher and compiler tools remain static in both distributions.
#ifdef GCC_ONE_GLIBC
    bool useStatic=false;
#else
    bool useStatic=true;
#endif
    bool bundled=true;
    for (int i=first;i<argc;++i) {
        const std::string arg(argv[i]);
        if (arg=="--sysroot" || arg.rfind("--sysroot=",0)==0) bundled=false;
        if (arg=="-static" || arg=="-static-pie" || arg=="-pie" ||
            arg=="-shared" || arg=="-r") useStatic=false;
    }
    args.push_back(tools.data());
    if (bundled) {
        args.push_back(sysroot.data());
        args.push_back(libs.data());
        if (useStatic) args.push_back(link.data());
    }
#endif
    args.insert(args.end(),argv+first,argv+argc);
    args.push_back(nullptr);
    execv(driver.c_str(),args.data());
    throw runtime_error("cannot start GCC: "+std::string(std::strerror(errno)));
#endif
} catch (const std::exception& e) {
    std::cerr << "gcc-one: " << e.what() << '\n';
    return 125;
}
