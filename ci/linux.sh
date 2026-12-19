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
name=gcc-linux-$arch
mkdir -p build dist
work=$(mktemp -d "$root/build/linux.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
sources="$work/sources"
mkdir "$sources" "$work/out"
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
fetch musl-1.2.6.tar.gz d585fd3b613c66151fc3249e8ed44f77020cb5e6c1e635a616d3f9f82460512a \
    https://musl.libc.org/releases https://www.musl-libc.org/releases
tar -czf "$sources/build-scripts.tar.gz" .github ci src tests README.md LICENSE
python3 ci/progress.py "Linux $arch" docker run --rm \
    -v "$root/ci:/recipe:ro" -v "$root/src:/launcher:ro" \
    -v "$sources:/sources:ro" -v "$work/out:/out" alpine:3.24 sh -ec '
    apk add --no-cache bash build-base coreutils findutils gawk grep sed tar xz \
        bison flex linux-headers python3 m4 diffutils perl
    exec bash /recipe/linux-build.sh "$1"
' sh "$arch"
install -m 755 "$work/out/$name" "dist/$name"
mkdir -p "dist/sources-linux-$arch"
cp "$sources"/* "dist/sources-linux-$arch/"
(cd dist && sha256sum "$name" > "$name.sha256")
ls -lh "dist/$name"
