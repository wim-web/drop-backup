#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
cd .build
cmake=$(command -v cmake || true)
if [[ -z "$cmake" ]]; then
  cmake="$PWD/tools/cmake/data/bin/cmake"
  if [[ ! -x "$cmake" ]]; then
    python3 -m pip install --disable-pip-version-check --target tools cmake==3.31.10
  fi
fi
if [[ ! -f libzip.tar.xz ]]; then
  curl -fLsS --retry 2 https://libzip.org/download/libzip-1.12.1.tar.xz -o libzip.tar.xz
fi
echo 'c40062022a1963c80573d48f6070792297cecd7c6bffe3aefcac0d8b9bee8913  libzip.tar.xz' | shasum -a 256 -c -
tar -xf libzip.tar.xz
"$cmake" -S libzip-1.12.1 -B zip -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
  -DENABLE_COMMONCRYPTO=ON -DENABLE_OPENSSL=OFF -DENABLE_GNUTLS=OFF -DENABLE_BZIP2=OFF \
  -DENABLE_LZMA=OFF -DENABLE_ZSTD=OFF -DBUILD_TOOLS=OFF -DBUILD_REGRESS=OFF \
  -DBUILD_OSSFUZZ=OFF -DBUILD_EXAMPLES=OFF -DBUILD_DOC=OFF -DBUILD_SHARED_LIBS=OFF
"$cmake" --build zip --parallel 6
