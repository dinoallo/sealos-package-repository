#!/bin/sh
set -eu

version=1.6.16
case "${TARGETARCH}" in
  amd64)
    checksum=72f5dacbd59877024e37b929cc6e9e05d1a8395682066de607ff52ba43e99d47
    libseccomp_checksum=108fe67957ca7cf9ba51d801118a1b37d404bea7b6e365025cd00779e9eca38d
    ;;
  arm64)
    checksum=a0fdceda8d78127d3e368cd0aba9385b0c1329e2dd75a5a752c947c0138e0cd0
    libseccomp_checksum=be675cf3b7778d88e8f6156c501d32fcbe77636b3dcf18bf2bc7e5daf3dde256
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

archive="cri-containerd-cni-${version}-linux-${TARGETARCH}.tar.gz"
url="https://github.com/containerd/containerd/releases/download/v${version}/${archive}"
mkdir -p /tmp/containerd /tmp/libseccomp /payload/opt/sealos/payload/usr/bin /payload/opt/sealos/payload/opt/cni/bin /payload/opt/sealos/payload/opt/containerd/lib
apk add --no-cache binutils ca-certificates curl gzip tar xz
rm -f "/tmp/${archive}"
curl -fsSL --retry 3 "${url}" -o "/tmp/${archive}"
printf '%s  %s\n' "${checksum}" "/tmp/${archive}" | sha256sum -c -
tar -xzf "/tmp/${archive}" -C /tmp/containerd

libseccomp_package="libseccomp2_2.5.4-1+deb12u1_${TARGETARCH}.deb"
libseccomp_url="https://deb.debian.org/debian/pool/main/libs/libseccomp/${libseccomp_package}"
rm -f "/tmp/${libseccomp_package}"
curl -fsSL --retry 3 "${libseccomp_url}" -o "/tmp/${libseccomp_package}"
printf '%s  %s\n' "${libseccomp_checksum}" "/tmp/${libseccomp_package}" | sha256sum -c -
cd /tmp/libseccomp
ar x "/tmp/${libseccomp_package}" data.tar.xz
tar -xJf data.tar.xz
cd /

cp -a /tmp/containerd/usr/local/bin/. /payload/opt/sealos/payload/usr/bin/
cp -a /tmp/containerd/usr/local/sbin/. /payload/opt/sealos/payload/usr/bin/
cp -a /tmp/containerd/opt/cni/bin/. /payload/opt/sealos/payload/opt/cni/bin/
for library in /tmp/libseccomp/usr/lib/*/libseccomp.so.2* /tmp/libseccomp/usr/lib/libseccomp.so.2*; do
  [ -e "${library}" ] || continue
  cp -a "${library}" /payload/opt/sealos/payload/opt/containerd/lib/
done
