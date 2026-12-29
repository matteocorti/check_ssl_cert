#!/bin/bash
set -euo pipefail
prefix="$RUNNER_TEMP/tls"
mkdir "$RUNNER_TEMP/source"
cd "$RUNNER_TEMP/source"
curl -fsSL --retry 3 "$ARCHIVE" -o tls.tar.gz
printf '%s  tls.tar.gz\n' "$SHA256" | sha256sum -c -
tar -xzf tls.tar.gz --strip-components=1
if [[ "$ARCHIVE" == */libressl-* ]]; then
  ./configure --prefix="$prefix" --with-openssldir="$prefix/ssl" --disable-shared
  make -j"$(nproc)"
  make install
else
  ./config --prefix="$prefix" --openssldir="$prefix/ssl" no-shared no-tests
  make -j"$(nproc)"
  make install_sw install_ssldirs
fi
