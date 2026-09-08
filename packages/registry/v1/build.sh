#!/bin/sh
set -eu

version=2.8.3
case "${TARGETARCH}" in
  amd64)
    checksum=b1f750ecbe09f38e2143e22c61a25e3da2afe1510d9522859230b480e642ceff
    ;;
  arm64)
    checksum=7d2252eeeac97dd60fb9b36bebd15b95d7f947c4c82b8e0824cb55233ece9cd0
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

archive="registry_${version}_linux_${TARGETARCH}.tar.gz"
url="https://github.com/distribution/distribution/releases/download/v${version}/${archive}"
mkdir -p /tmp/registry /payload/opt/sealos/payload/usr/bin
apk add --no-cache ca-certificates curl
rm -f "/tmp/${archive}"
curl -fsSL --retry 3 "${url}" -o "/tmp/${archive}"
printf '%s  %s\n' "${checksum}" "/tmp/${archive}" | sha256sum -c -
tar -xzf "/tmp/${archive}" -C /tmp/registry
install -m 0755 /tmp/registry/registry /payload/opt/sealos/payload/usr/bin/registry
