#!/usr/bin/env bash
set -euo pipefail

# The image is rootfs-typed, so this hook runs on every host. The host behind
# sealos.hub seeds the bundled images into the shared registry, and only the
# first control-plane node (by name) touches the API server so multi-master
# clusters never run Helm concurrently.

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
chart_dir=${rootfs}/charts/kubeblocks
crds_dir=${chart_dir}/crds
kbcli_bin=${rootfs}/opt/kbcli
values_file=${rootfs}/values/kubeblocks-values.yaml
registry_domain=${registryDomain:-sealos.hub}
registry_data=${registryData:-/var/lib/registry}
namespace=${KUBEBLOCKS_NAMESPACE:-kb-system}
image_repo=${KUBEBLOCKS_IMAGE_REPO:-dinoallo}
image_tag=${KUBEBLOCKS_IMAGE_TAG:-v0.9.3}
charts_tag=${KUBEBLOCKS_CHARTS_TAG:-0.9.3}
addon_timeout=${KUBEBLOCKS_ADDON_TIMEOUT:-300}

fail() {
  echo "kubeblocks: $*" >&2
  exit 1
}

seed_registry() {
  local source="${package_dir}/payload/registry/docker"
  [ -d "${source}" ] || return 0
  install -d "${registry_data}/docker"
  cp -a "${source}/." "${registry_data}/docker/"
  systemctl try-restart registry.service >/dev/null 2>&1 || true
}

# sealos.hub always points at the node that serves the shared registry.
is_registry_host() {
  local ip
  ip=$(getent hosts "${registry_domain}" 2>/dev/null | awk '{print $1; exit}') || true
  [ -n "${ip}" ] || return 1
  ip -o addr show 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | grep -qx "${ip}"
}

# Every master computes the same control-plane leader: the first node name in
# sort order. Only that node is allowed to change cluster state.
is_cluster_leader() {
  command -v kubectl >/dev/null 2>&1 || return 1
  local leader
  leader=$(kubectl --request-timeout=20s get nodes \
    --selector node-role.kubernetes.io/control-plane \
    --no-headers -o custom-columns=:metadata.name 2>/dev/null | sort | head -n 1) || true
  [ -n "${leader}" ] && [ "${leader}" = "$(hostname | tr 'A-Z' 'a-z')" ]
}

addon_phase() {
  kubectl --request-timeout=20s get addon snapshot-controller \
    -o jsonpath='{.status.phase}' 2>/dev/null || true
}

wait_addon() {
  local expected=$1 timeout=$2 start now phase
  start=$(date +%s)
  while true; do
    phase=$(addon_phase)
    if [ "${phase}" = "${expected}" ]; then
      echo "snapshot-controller addon is ${expected}"
      return 0
    fi
    now=$(date +%s)
    if [ $((now - start)) -ge "${timeout}" ]; then
      fail "timed out waiting for the snapshot-controller addon to become ${expected}, current phase: '${phase:-NotFound}'"
    fi
    sleep 5
  done
}

if [ -z "${KUBECONFIG:-}" ]; then
  if [ -f /root/.kube/config ]; then
    KUBECONFIG=/root/.kube/config
  elif [ -f /etc/kubernetes/admin.conf ]; then
    KUBECONFIG=/etc/kubernetes/admin.conf
  fi
fi
export KUBECONFIG

if is_registry_host; then
  seed_registry
fi

if ! is_cluster_leader; then
  echo "kubeblocks: $(hostname) does not seed cluster resources"
  exit 0
fi

[ -f "${chart_dir}/Chart.yaml" ] || fail "KubeBlocks chart is missing from the package rootfs"
[ -d "${crds_dir}" ] || fail "KubeBlocks CRDs are missing from the package rootfs"
[ -f "${values_file}" ] || fail "KubeBlocks values file is missing from the package rootfs"
[ -x "${kbcli_bin}" ] || fail "kbcli is missing from the package rootfs"
command -v helm >/dev/null 2>&1 || fail "helm is required (provided by the cilium package)"

install -m 0755 "${kbcli_bin}" /usr/bin/kbcli

# Helm only installs CRDs from crds/ on a fresh install, so refresh them
# explicitly and wait until the API server serves the new types. The chart
# ships one file per CRD. The CSI snapshot CRDs under crds/snapshot are left
# to the snapshot-crds package this package depends on, which has applied them
# already; two installers managing the same CRDs is what that dependency
# removes. A cleanup that just ran may still be terminating CRDs, so retry
# the apply for a while.
crd_files=()
while IFS= read -r file; do
  crd_files+=("${file}")
done < <(find "${crds_dir}" -type f -name '*.yaml' -not -path "${crds_dir}/snapshot/*" | sort)
[ "${#crd_files[@]}" -gt 0 ] || fail "no CRD files found under ${crds_dir}"

apply_crds() {
  local file=$1 attempt
  for attempt in 1 2 3 4 5 6; do
    if kubectl create -f "${file}" >/dev/null 2>&1 || kubectl replace -f "${file}" >/dev/null 2>&1; then
      return 0
    fi
    sleep 10
  done
  kubectl create -f "${file}" 2>/dev/null || kubectl replace -f "${file}"
}

for file in "${crd_files[@]}"; do
  apply_crds "${file}"
done
for file in "${crd_files[@]}"; do
  kubectl wait --for=condition=Established --timeout=180s -f "${file}"
done

# Image references keep their upstream registries; image-cri-shim rewrites them
# to sealos.hub:<port>, where the bundled copies are served from.
helm upgrade --install kubeblocks "${chart_dir}" \
  --namespace "${namespace}" --create-namespace \
  --wait --timeout 10m \
  --values "${values_file}" \
  --set snapshot-controller.enabled=true \
  --set priorityClassName=system-cluster-critical \
  --set image.registry=ghcr.io \
  --set "image.repository=${image_repo}/kubeblocks" \
  --set "image.tools.repository=${image_repo}/kubeblocks-tools" \
  --set "image.datascript.repository=${image_repo}/kubeblocks-datascript" \
  --set "image.tag=${image_tag}" \
  --set upgradeAddons=true \
  --set addonChartsImage.registry=docker.io \
  --set addonChartsImage.repository=apecloud/kubeblocks-charts \
  --set "addonChartsImage.tag=${charts_tag}" \
  --set dataProtection.image.registry=ghcr.io \
  --set "dataProtection.image.repository=${image_repo}/kubeblocks-dataprotection" \
  --set "dataProtection.image.tag=${image_tag}"

# The chart registers snapshot-controller as a built-in addon and enables it
# with the tolerations from the values file; the addon controller installs it
# from the bundled chart archive.
wait_addon Enabled "${addon_timeout}"

echo "kubeblocks v0.9.3 initialized"
