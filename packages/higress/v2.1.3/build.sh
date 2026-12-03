#!/bin/sh
set -eu

# Build the Higress package payload:
#   payload/higress/chart      upstream chart with the Sealos overlays applied
#   payload/higress/overlays   Sealos chart overlays, re-applied by package-init
#   payload/higress/images.env repository-relative references of bundled images
#   payload/usr/bin/helm       pinned Helm used by package-init
#   payload/usr/bin/yq         pinned yq used to read the Sealos global values
#   registry/docker            bundled images in the in-cluster registry layout
higress_version=2.1.3
chart_sha256=c5b410c90a8cf43e38ad517d393987c54ec9a799f2a8067731a32599dd6afd7c
helm_version=3.16.2
yq_version=v4.44.3
crane_version=v0.20.2
registry_version=2.8.3
case "${TARGETARCH}" in
  amd64)
    helm_checksum=9318379b847e333460d33d291d4c088156299a26cd93d570a7f5d0c36e50b5bb
    yq_binary=yq_linux_amd64
    yq_sha256=a2c097180dd884a8d50c956ee16a9cec070f30a7947cf4ebf87d5f36213e9ed7
    crane_archive=go-containerregistry_Linux_x86_64.tar.gz
    crane_sha256=c14340087103ba9dadf61d45acd20675490fd0ccbd56ac7901fc1b502137f44b
    registry_archive=registry_2.8.3_linux_amd64.tar.gz
    registry_sha256=b1f750ecbe09f38e2143e22c61a25e3da2afe1510d9522859230b480e642ceff
    ;;
  arm64)
    helm_checksum=1888301aeb7d08a03b6d9f4d2b73dcd09b89c41577e80e3455c113629fc657a4
    yq_binary=yq_linux_arm64
    yq_sha256=0e7e1524f68d91b3ff9b089872d185940ab0fa020a5a9052046ef10547023156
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

# Upstream image references, copied into the in-cluster registry under the
# repository-relative names the chart and the Sealos wasm plugin ConfigMap use.
upstream_hub=higress-registry.ap-southeast-7.cr.aliyuncs.com/higress
gateway_image="${upstream_hub}/gateway:${higress_version}"
pilot_image="${upstream_hub}/pilot:${higress_version}"
controller_image="${upstream_hub}/higress:${higress_version}"
basic_auth_plugin_source=higress-registry.cn-hangzhou.cr.aliyuncs.com/plugins/basic-auth:2.0.0
basic_auth_plugin_image=plugins/basic-auth:2.0.0
request_block_plugin_source=higress-registry.cn-hangzhou.cr.aliyuncs.com/plugins/request-block:1.0.0
request_block_plugin_image=plugins/request-block:1.0.0
csp_frame_ancestors_plugin_source=docker.io/zijiren/csp-frame-ancestors:1.0.1
csp_frame_ancestors_plugin_image=zijiren/csp-frame-ancestors:1.0.1
cluster_rate_limit_plugin_source=docker.io/zijiren/cluster-key-rate-limit:1.0.0
cluster_rate_limit_plugin_image=zijiren/cluster-key-rate-limit:1.0.0

apk add --no-cache ca-certificates curl tar gzip
payload=/payload/opt/sealos/payload
chart_dir=${payload}/higress/chart
mkdir -p "${chart_dir}" "${payload}/usr/bin" /tmp/helm /tmp/registry-data

# 1. Upstream chart (the published tarball ships the subcharts as directories).
chart_archive="higress-${higress_version}.tgz"
curl -fsSL --retry 3 "https://higress.io/helm-charts/${chart_archive}" -o "/tmp/${chart_archive}"
printf '%s  %s\n' "${chart_sha256}" "/tmp/${chart_archive}" | sha256sum -c -
tar -xzf "/tmp/${chart_archive}" --strip-components=1 -C "${chart_dir}"

# 2. Sealos overlays: the higress-console condition, the higress-core template
#    fixes and the console ingress tweak maintained by the Sealos Pro package.
#    package-init re-applies https.yaml / https-offline.yaml from the same
#    overlay directory based on the certificate mode at install time.
cp /overlays/Chart.yaml "${chart_dir}/Chart.yaml"
cp /overlays/higress-core/configmap.yaml "${chart_dir}/charts/higress-core/templates/configmap.yaml"
cp /overlays/higress-core/plugins.yaml "${chart_dir}/charts/higress-core/templates/plugins.yaml"
cp /overlays/higress-core/https.yaml "${chart_dir}/charts/higress-core/templates/https.yaml"
cp /overlays/higress-console/ingress.yaml "${chart_dir}/charts/higress-console/templates/ingress.yaml"
cp /overlays/higress-console/values.yaml "${chart_dir}/charts/higress-console/values.yaml"
cp -a /overlays "${payload}/higress/overlays"

# 3. Helm binary used by package-init and for the build-time render check.
helm_archive="helm-v${helm_version}-linux-${TARGETARCH}.tar.gz"
curl -fsSL --retry 3 "https://get.helm.sh/${helm_archive}" -o "/tmp/${helm_archive}"
printf '%s  %s\n' "${helm_checksum}" "/tmp/${helm_archive}" | sha256sum -c -
tar -xzf "/tmp/${helm_archive}" -C /tmp/helm
install -m 0755 "/tmp/helm/linux-${TARGETARCH}/helm" "${payload}/usr/bin/helm"

# yq reads the Sealos global values file in package-init. Bundle it because
# platform hosts do not all ship one (Sealos Pro does, the OSS installer
# leaves /root/.sealos/cloud/bin empty).
curl -fsSL --retry 3 \
  "https://github.com/mikefarah/yq/releases/download/${yq_version}/${yq_binary}" \
  -o /tmp/yq
printf '%s  %s\n' "${yq_sha256}" /tmp/yq | sha256sum -c -
install -m 0755 /tmp/yq "${payload}/usr/bin/yq"

# Render the chart with the package values and the same image overrides
# package-init applies, so template or overlay breakage fails the build.
"${payload}/usr/bin/helm" template higress "${chart_dir}" --namespace higress-system \
  -f /etc/higress/higress-values.yaml \
  --set-string "higress-core.gateway.domain=127.0.0.1.nip.io" \
  --set-string "higress-core.gateway.hub=sealos.hub:5000/higress" \
  --set-string "higress-core.gateway.tag=${higress_version}" \
  --set-string "higress-core.controller.hub=sealos.hub:5000/higress" \
  --set-string "higress-core.controller.tag=${higress_version}" \
  --set-string "higress-core.pilot.hub=sealos.hub:5000/higress" \
  --set-string "higress-core.pilot.tag=${higress_version}" \
  >/dev/null

# 4. Bundle the images into the in-cluster registry layout (<rootfs>/registry).
#    The gateway, pilot and controller images are multi-architecture indexes;
#    crane copies only the target platform. The wasm plugin images are single
#    OCI artifacts without a platform and are copied as-is.
bundle=/tmp/image-bundle
mkdir -p "${bundle}"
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

# Upstream registries occasionally reset connections or reject anonymous
# pulls transiently, so give every copy a few attempts.
copy_image() {
  src=$1
  dst=$2
  shift 2
  attempt=1
  until "${bundle}/crane" copy "${src}" "127.0.0.1:5055/${dst}" --insecure "$@"; do
    if [ "${attempt}" -ge 3 ]; then
      echo "failed to copy ${src} after ${attempt} attempts" >&2
      return 1
    fi
    attempt=$((attempt + 1))
    echo "retrying ${src} (attempt ${attempt})" >&2
    sleep $((attempt * 10))
  done
}

for image in "${gateway_image}" "${pilot_image}" "${controller_image}"; do
  copy_image "${image}" "higress/${image##*/}" --platform "linux/${TARGETARCH}"
done
copy_image "${basic_auth_plugin_source}" "${basic_auth_plugin_image}"
copy_image "${request_block_plugin_source}" "${request_block_plugin_image}"
copy_image "${csp_frame_ancestors_plugin_source}" "${csp_frame_ancestors_plugin_image}"
copy_image "${cluster_rate_limit_plugin_source}" "${cluster_rate_limit_plugin_image}"

mkdir -p /payload
cp -a /tmp/registry-data /payload/registry

# Repository-relative image references consumed by package-init.
cat > "${payload}/higress/images.env" <<EOF2
HIGRESS_IMAGE_REPOSITORY=higress
HIGRESS_IMAGE_TAG=${higress_version}
HIGRESS_WASM_BASIC_AUTH_IMAGE=${basic_auth_plugin_image}
HIGRESS_WASM_REQUEST_BLOCK_IMAGE=${request_block_plugin_image}
HIGRESS_WASM_CSP_FRAME_ANCESTORS_IMAGE=${csp_frame_ancestors_plugin_image}
HIGRESS_WASM_CLUSTER_RATE_LIMIT_IMAGE=${cluster_rate_limit_plugin_image}
EOF2
