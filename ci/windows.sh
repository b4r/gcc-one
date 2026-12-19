#!/usr/bin/env bash
# Run on a Linux x86-64 Docker host. The last stage contains only the requested outputs.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
rev=9ffa6d18ef5bec89f0dcf254e0f8bab3cd7ebb30  # w64devkit v2.12.1
mkdir -p build dist
work=$(mktemp -d "$root/build/win.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
curl -fLSs --retry 4 "https://codeload.github.com/skeeto/w64devkit/tar.gz/$rev" -o "$work/w64devkit.tar.gz"
mkdir "$work/recipe"
tar -xzf "$work/w64devkit.tar.gz" -C "$work/recipe" --strip-components=1
cd "$work/recipe"
cp -R "$root/src" src/gcc-one
python3 "$root/ci/trim_recipe.py" Dockerfile
cat "$root/ci/windows.docker" >> Dockerfile
docker buildx build --platform linux/amd64 --progress plain --target export-one \
    --output "type=local,dest=$work/output" .
mkdir -p "$root/dist/sources-windows"
cp "$work/output/gcc.exe" "$root/dist/gcc.exe"
cp "$work/output/sources/"* "$work/w64devkit.tar.gz" Dockerfile "$root/dist/sources-windows/"
cd "$root"
tar -czf dist/sources-windows/build-scripts.tar.gz .github ci src tests README.md LICENSE
(cd dist && sha256sum gcc.exe > gcc.exe.sha256)
ls -lh dist/gcc.exe
