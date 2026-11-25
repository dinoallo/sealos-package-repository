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

# Bundle the three images the chart renders with the package values into the
# in-cluster registry layout (<rootfs>/registry). The destination repositories
# match what the image-cri-shim would rewrite quay.io references to, so the
# chart overrides in images.env and shim-based rewrites resolve identically.
# The chart's envoy digest pins a multi-architecture index; crane copies only
# the target platform, so the digest is not preserved and package-init refers
# to the bundled images by tag.
envoy_image_version=v1.31.5-1739264036-958bef243c6c66fcfd73ca319f2eb49fff1eb2ae
crane_version=v0.20.2
registry_version=2.8.3
case "${TARGETARCH}" in
  amd64)
    crane_archive=go-containerregistry_Linux_x86_64.tar.gz
    crane_sha256=c14340087103ba9dadf61d45acd20675490fd0ccbd56ac7901fc1b502137f44b
    registry_archive=registry_2.8.3_linux_amd64.tar.gz
    registry_sha256=b1f750ecbe09f38e2143e22c61a25e3da2afe1510d9522859230b480e642ceff
    ;;
  arm64)
    crane_archive=go-containerregistry_Linux_arm64.tar.gz
    crane_sha256=aff0db48825124c9331ea310057214bd4e92c01aa2e414d539e9659841d9422a
    registry_archive=registry_2.8.3_linux_arm64.tar.gz
    registry_sha256=7d2252eeeac97dd60fb9b36bebd15b95d7f947c4c82b8e0824cb55233ece9cd0
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

bundle=/tmp/image-bundle
mkdir -p "${bundle}" /tmp/registry-data
curl -fsSL --retry 3 \
  "https://github.com/google/go-containerregistry/releases/download/${crane_version}/${crane_archive}" \
  -o "${bundle}/crane.tgz"
printf '%s  %s\n' "${crane_sha256}" "${bundle}/crane.tgz" | sha256sum -c -
tar -xzf "${bundle}/crane.tgz" -C "${bundle}" crane

curl -fsSL --retry 3 \
  "https://github.com/distribution/distribution/releases/download/v${registry_version}/${registry_archive}" \
  -o "${bundle}/registry.tgz"
printf '%s  %s\n' "${registry_sha256}" "${bundle}/registry.tgz" | sha256sum -c -
tar -xzf "${bundle}/registry.tgz" -C "${bundle}" registry

cat > "${bundle}/config.yml" <<EOF2
version: 0.1
log:
  fields:
    service: registry
storage:
  cache:
    blobdescriptor: inmemory
  filesystem:
    rootdirectory: /tmp/registry-data
http:
  addr: 127.0.0.1:5055
EOF2

"${bundle}/registry" serve "${bundle}/config.yml" >"${bundle}/registry.log" 2>&1 &
registry_pid=$!
trap 'kill "${registry_pid}" 2>/dev/null || true' EXIT
attempts=0
until curl -fsS http://127.0.0.1:5055/v2/ >/dev/null 2>&1; do
  attempts=$((attempts + 1))
  if [ "${attempts}" -ge 30 ]; then
    cat "${bundle}/registry.log" >&2
    exit 1
  fi
  sleep 1
done

agent_image="cilium/cilium:v${cilium_version}"
operator_image="cilium/operator-generic:v${cilium_version}"
envoy_image="cilium/cilium-envoy:${envoy_image_version}"
for image in "${agent_image}" "${operator_image}" "${envoy_image}"; do
  "${bundle}/crane" copy "quay.io/${image}" "127.0.0.1:5055/${image}" \
    --insecure --platform "linux/${TARGETARCH}"
done

mkdir -p /payload
cp -a /tmp/registry-data /payload/registry

# Repository-relative image references consumed by package-init to build the
# chart image overrides for the in-cluster registry.
cat > /payload/opt/sealos/payload/cilium/images.env <<EOF2
CILIUM_AGENT_IMAGE=${agent_image}
CILIUM_OPERATOR_IMAGE=${operator_image}
CILIUM_ENVOY_IMAGE=${envoy_image}
EOF2
