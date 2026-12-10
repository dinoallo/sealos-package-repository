#!/usr/bin/env bash
set -euo pipefail

# The image is rootfs-typed, so this hook runs on every host. The host behind
# sealos.hub seeds the bundled images into the shared registry, and only the
# first control-plane node (by name) touches the API server so multi-master
# clusters never run Helm concurrently.

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
chart_dir=${rootfs}/charts/cert-manager
values_file=${rootfs}/values/cert-manager-values.yaml
registry_domain=${registryDomain:-sealos.hub}
registry_data=${registryData:-/var/lib/registry}
namespace=${CERT_MANAGER_NAMESPACE:-cert-manager}
release=${CERT_MANAGER_RELEASE:-cert-manager}
timeout=${CERT_MANAGER_TIMEOUT:-10m}

fail() {
  echo "cert-manager: $*" >&2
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
  echo "cert-manager: $(hostname) does not seed cluster resources"
  exit 0
fi

[ -f "${chart_dir}/Chart.yaml" ] || fail "cert-manager chart is missing from the package rootfs"
[ -f "${values_file}" ] || fail "cert-manager values file is missing from the package rootfs"
command -v helm >/dev/null 2>&1 || fail "helm is required (provided by the cilium package)"

helm_extra_args=()
if [ -n "${HELM_OPTS:-}" ]; then
  read -ra helm_extra_args <<<"${HELM_OPTS}"
fi

helm upgrade --install "${release}" "${chart_dir}" \
  --namespace "${namespace}" --create-namespace \
  --wait --timeout "${timeout}" \
  --values "${values_file}" \
  --set crds.enabled=true \
  --set crds.keep=true \
  ${helm_extra_args[@]+"${helm_extra_args[@]}"}

# Helm --wait covers the Deployments and the startup API check job, but wait
# explicitly for the controller, webhook and cainjector so a partially ready
# install fails before the next package starts.
for deployment in cert-manager cert-manager-webhook cert-manager-cainjector; do
  kubectl --request-timeout=20s --namespace "${namespace}" wait \
    --for=condition=Available "deployment/${deployment}" \
    --timeout="${timeout}" >/dev/null
done

echo "cert-manager v1.19.1 initialized"
