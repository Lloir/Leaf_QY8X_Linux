#!/bin/bash
SC=$WORK
podman run --rm --platform linux/arm/v7 -v "$SC/aabuild":/work docker.io/arm32v7/debian:bookworm bash -c '
  set -e; export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y --no-install-recommends ca-certificates git cmake g++ make pkg-config \
    libboost-all-dev libusb-1.0-0-dev libssl-dev libprotobuf-dev protobuf-compiler zlib1g-dev rapidjson-dev >/dev/null
  cd /work
  rm -rf aasdk && git clone --depth 1 https://github.com/openDsh/aasdk.git
  cd aasdk
  sed -i "/FIPS_mode_set(0);/d" src/Transport/SSLWrapper.cpp
  mkdir -p build && cd build
  cmake -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/work/stage .. >/work/aasdk_cmake.log 2>&1
  make -j"$(nproc)" >/work/aasdk_make.log 2>&1 && echo AASDK_MAKE_OK || { echo AASDK_MAKE_FAIL; grep -iE "error:" /work/aasdk_make.log | head -20; exit 1; }
  make install >/work/aasdk_install.log 2>&1 || true
  echo "=== installed libs ==="; find /work/stage /work/aasdk -name "libaasdk*.so*" 2>/dev/null | head
  echo "=== headers ==="; ls /work/stage/include 2>/dev/null | head'
echo "=== EXIT $? ==="
