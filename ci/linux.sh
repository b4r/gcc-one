#!/usr/bin/env bash
# Build natively on each Linux runner. Docker is needed only for the build.
set -euo pipefail
export LC_ALL=C
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
case "$(uname -m)" in
    x86_64) native=amd64 ;;
    aarch64) native=arm64 ;;
    *) echo "Unsupported CPU" >&2; exit 2 ;;
esac
arch=${1:-$native}
[[ $arch == "$native" ]] || { echo "Use a native $arch runner" >&2; exit 2; }
libc=${2:-glibc}
case "$libc" in
    glibc) image=debian:bookworm-slim ;;
    musl) image=alpine:3.24 ;;
    *) echo "Usage: bash ci/linux.sh [amd64|arm64] [glibc|musl]" >&2; exit 2 ;;
esac
keep=${KEEP_SOURCES:-true}
[[ $keep == true || $keep == false ]] || exit 2
id=linux-$libc-$arch
name=gcc-$id
mkdir -p build dist
work=$(mktemp -d "$root/build/linux.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
sources="$work/sources"
mkdir "$sources" "$work/out"
# Keep the host runner as the owner so cleanup can remove downloaded sources.
if [[ $libc == glibc && $keep == true ]]; then mkdir "$work/out/debian"; fi
fetch() {
    local file=$1 digest=$2 url
    shift 2
    for url; do
        if curl -fsSL --retry 3 --connect-timeout 25 "$url/$file" -o "$sources/$file" &&
            (cd "$sources" && printf '%s  %s\n' "$digest" "$file" | sha256sum --check -); then
            printf '%s  %s\n' "$digest" "$file" >> "$sources/checksums.txt"
            return
        fi
    done
    echo "No verified download of $file" >&2
    exit 1
}
fetch_gnu() {
    fetch "$2" "$3" "https://ftp.wayne.edu/gnu/$1" "https://mirrors.kernel.org/gnu/$1" "https://ftp.gnu.org/gnu/$1"
}
fetch_gnu gcc/gcc-16.2.0 gcc-16.2.0.tar.xz e6738e29597f733270731aa90600f37ffdc045079dfc27ec7e8192cc81085c3e
fetch_gnu gmp gmp-6.3.0.tar.xz a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
fetch_gnu mpfr mpfr-4.2.2.tar.xz b67ba0383ef7e8a8563734e2e889ef5ec3c3b898a01d00fa0a6869ad81c6ce01
fetch_gnu mpc mpc-1.4.1.tar.xz 91204cd32f164bd3b7c992d4a6a8ce6519511aadab30f78b6982d0bf8d73e931
fetch_gnu binutils binutils-2.47.tar.xz 154ab23b60070e8f27013c22977f1129425d67d1e8acd6e13010e617811e4cff
if [[ $libc == musl ]]; then
    fetch musl-1.2.6.tar.gz d585fd3b613c66151fc3249e8ed44f77020cb5e6c1e635a616d3f9f82460512a \
        https://musl.libc.org/releases https://www.musl-libc.org/releases \
        https://distfiles.alpinelinux.org/distfiles/v3.24
fi
tar -czf "$sources/build-scripts.tar.gz" .github ci src tests README.md LICENSE
python3 ci/progress.py "$id" docker run --rm -e "KEEP_SOURCES=$keep" \
    -v "$root/ci:/recipe:ro" -v "$root/src:/launcher:ro" \
    -v "$sources:/sources:ro" -v "$work/out:/out" "$image" \
    sh /recipe/linux-container.sh "$arch" "$libc"
install -m 755 "$work/out/$name" "dist/$name"
if [[ $keep == true ]]; then
    if [[ $libc == glibc ]]; then
        cp -R "$work/out/debian" "$sources/"
        (cd "$sources"
         test -s "debian/packages-$arch.tsv"
         for pkg in glibc linux; do
             compgen -G "debian/${pkg}_*.dsc" >/dev/null
             compgen -G "debian/${pkg}_*.orig.tar.*" >/dev/null
         done
         sha256sum debian/* >> checksums.txt)
    fi
    (cd "$sources" && sha256sum --strict -c checksums.txt)
    mkdir -p "dist/sources-$id"
    # Replace the generated Debian subtree so old package versions stay out.
    if [[ -d "dist/sources-$id/debian" ]]; then
        mv "dist/sources-$id/debian" "$work/previous-debian"
    fi
    cp -R "$sources"/* "dist/sources-$id/"
fi
(cd dist && sha256sum "$name" > "$name.sha256")
ls -lh "dist/$name"
