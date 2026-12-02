#!/usr/bin/env bash
set -e
cd "$(dirname "$0")"
export THEOS="${THEOS:-$HOME/theos}"
export PATH="$THEOS/bin:$PATH"

# Theos 默认用 lzma；macOS 没装 xz 时回退 gzip
COMPRESS_ARGS=()
if ! command -v xz >/dev/null 2>&1; then
	COMPRESS_ARGS=(THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip)
fi

make clean >/dev/null 2>&1 || true
make package FINALPACKAGE=1 "${COMPRESS_ARGS[@]}"

make clean >/dev/null 2>&1 || true
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide "${COMPRESS_ARGS[@]}"

ls -l packages/*.deb
