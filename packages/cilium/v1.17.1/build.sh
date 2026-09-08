#!/bin/sh
set -eu

cilium_version=1.17.1
helm_version=3.16.2
case "${TARGETARCH}" in
  amd64)
    helm_checksum=9318379b847e333460d33d291d4c088156299a26cd93d570a7f5d0c36e50b5bb
    ;;
  arm64)
    helm_checksum=1888301aeb7d08a03b6d9f4d2b73dcd09b89c41577e80e3455c113629fc657a4
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

apk add --no-cache ca-certificates curl tar gzip
mkdir -p /tmp/cilium /tmp/helm /payload/opt/sealos/payload/cilium/chart /payload/opt/sealos/payload/usr/bin

cilium_archive="cilium-${cilium_version}.tar.gz"
cilium_url="https://github.com/cilium/cilium/archive/refs/tags/v${cilium_version}.tar.gz"
rm -f "/tmp/${cilium_archive}"
curl -fsSL --retry 3 "${cilium_url}" -o "/tmp/${cilium_archive}"
printf '%s  %s\n' 849a7270773f00a8a1dbf3e5d38584d5e5455cefde1578134b3d29d56c925301 "/tmp/${cilium_archive}" | sha256sum -c -
tar -xzf "/tmp/${cilium_archive}" \
  --strip-components=4 \
  -C /payload/opt/sealos/payload/cilium/chart \
  "cilium-${cilium_version}/install/kubernetes/cilium"

helm_archive="helm-v${helm_version}-linux-${TARGETARCH}.tar.gz"
helm_url="https://get.helm.sh/${helm_archive}"
rm -f "/tmp/${helm_archive}"
curl -fsSL --retry 3 "${helm_url}" -o "/tmp/${helm_archive}"
printf '%s  %s\n' "${helm_checksum}" "/tmp/${helm_archive}" | sha256sum -c -
tar -xzf "/tmp/${helm_archive}" -C /tmp/helm
install -m 0755 "/tmp/helm/linux-${TARGETARCH}/helm" /payload/opt/sealos/payload/usr/bin/helm
