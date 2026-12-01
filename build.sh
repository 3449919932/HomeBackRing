#!/usr/bin/env bash
set -e
cd "$(dirname "$0")"
export THEOS="${THEOS:-$HOME/theos}"
export PATH="$THEOS/bin:$PATH"
make clean >/dev/null 2>&1 || true
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
ls -l packages/*.deb
