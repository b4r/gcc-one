#!/bin/sh
# Native build dependencies only. The output is tested outside this container.
set -eu
arch=$1
libc=$2
case "$libc" in
    glibc)
        export DEBIAN_FRONTEND=noninteractive
        if [ "$KEEP_SOURCES" = true ]; then
            # Enable exactly the same Debian suites for source and binary packages.
            if [ -f /etc/apt/sources.list.d/debian.sources ]; then
                sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/debian.sources
            else
                sed -n 's/^deb /deb-src /p' /etc/apt/sources.list >/etc/apt/sources.list.d/source.list
            fi
        fi
        apt-get -o Acquire::Retries=3 update
        apt-get -o Acquire::Retries=3 install -y --no-install-recommends \
            build-essential libc6-dev linux-libc-dev gawk xz-utils bison flex python3 m4 perl ca-certificates
        test "$(dpkg --print-architecture)" = "$arch"
        # Save exact source revisions including Debian patches. These are
        # shared between CPUs if the runners use the same archive revision.
        if [ "$KEEP_SOURCES" = true ]; then
            mkdir -p /out/debian
            cd /out/debian
            dpkg-query -W -f='${binary:Package}\t${Version}\t${source:Package}\t${source:Version}\n' \
                libc6 libc6-dev linux-libc-dev >"packages-$arch.tsv"
            for pkg in libc6-dev linux-libc-dev; do
                source=$(dpkg-query -W -f='${source:Package}=${source:Version}' "$pkg")
                echo "==> fetching Debian source $source"
                apt-get -o Acquire::Retries=3 --download-only --only-source source "$source"
            done
            cd /
        fi
        ;;
    musl)
        apk add --no-cache bash build-base coreutils findutils gawk grep sed tar xz \
            bison flex linux-headers python3 m4 diffutils perl
        ;;
    *) exit 2 ;;
esac
exec bash /recipe/linux-build.sh "$arch" "$libc"
