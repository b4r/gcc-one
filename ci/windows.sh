#!/usr/bin/env bash
# Run on a Linux x86-64 Docker host. The last stage contains only the requested outputs.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
arch=${1:-x64}
case "$arch" in
    x64) name=gcc.exe ;;
    arm64) name=gcc-windows-arm64.exe ;;
    *) echo "Usage: bash ci/windows.sh [x64|arm64]" >&2; exit 2 ;;
esac
sources="$root/dist/sources-windows-$arch"
rev=9ffa6d18ef5bec89f0dcf254e0f8bab3cd7ebb30  # w64devkit v2.12.1
mkdir -p build dist
work=$(mktemp -d "$root/build/win.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
curl -fLSs --retry 4 "https://codeload.github.com/skeeto/w64devkit/tar.gz/$rev" -o "$work/w64devkit.tar.gz"
mkdir "$work/recipe"
tar -xzf "$work/w64devkit.tar.gz" -C "$work/recipe" --strip-components=1
cd "$work/recipe"
cp -R "$root/src" src/gcc-one
cp "$root/ci/launcher-windows.sh" src/gcc-one/
if [[ $arch == arm64 ]]; then
    cp "$root/ci/arm64-build.sh" src/gcc-one-arm64.sh
fi
python3 "$root/ci/trim_recipe.py" Dockerfile "$arch"
cat "$root/ci/windows.docker" >> Dockerfile
if [[ $arch == x64 ]]; then
    echo 'COPY --from=dl-quilt /dl/*.tar.* /sources/' >> Dockerfile
fi
python3 "$root/ci/progress.py" "Windows $arch" docker buildx build --platform linux/amd64 --progress plain --target export-one \
    --output "type=local,dest=$work/output" .
mkdir -p "$sources"
cp "$work/output/gcc.exe" "$root/dist/$name"
cp "$work/output/sources/"* "$work/w64devkit.tar.gz" Dockerfile "$sources/"
(cd "$sources" && sha256sum gcc-*.tar.xz gmp-*.tar.xz mpfr-*.tar.xz mpc-*.tar.xz \
    binutils-*.tar.xz mingw-w64-*.tar.bz2 w64devkit.tar.gz > checksums.txt)
cd "$root"
tar -czf "$sources/build-scripts.tar.gz" .github ci src tests README.md LICENSE
(cd dist && sha256sum "$name" > "$name.sha256")
ls -lh "dist/$name"
