#!/usr/bin/env bash
set -euo pipefail

# The image is rootfs-typed, so this hook runs on every host. The host behind
# sealos.hub seeds the bundled images into the shared registry, and only the
# first control-plane node (by name) touches the API server so multi-master
# clusters never run Helm concurrently.

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
chart_dir=${rootfs}/charts/metrics-server
values_file=${rootfs}/values/metrics-server-values.yaml
registry_domain=${registryDomain:-sealos.hub}
registry_data=${registryData:-/var/lib/registry}
namespace=${METRICS_SERVER_NAMESPACE:-kube-system}
release=${METRICS_SERVER_RELEASE:-metrics-server}
timeout=${METRICS_SERVER_TIMEOUT:-10m}

fail() {
  echo "metrics-server: $*" >&2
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
  echo "metrics-server: $(hostname) does not seed cluster resources"
  exit 0
fi

[ -f "${chart_dir}/Chart.yaml" ] || fail "metrics-server chart is missing from the package rootfs"
[ -f "${values_file}" ] || fail "metrics-server values file is missing from the package rootfs"
command -v helm >/dev/null 2>&1 || fail "helm is required (provided by the cilium package)"

helm_extra_args=()
if [ -n "${HELM_OPTS:-}" ]; then
  read -ra helm_extra_args <<<"${HELM_OPTS}"
fi

helm upgrade --install "${release}" "${chart_dir}" \
  --namespace "${namespace}" --create-namespace \
  --wait --timeout "${timeout}" \
  --values "${values_file}" \
  ${helm_extra_args[@]+"${helm_extra_args[@]}"}

# Helm --wait only waits for the Deployment. The APIService can take a few
# seconds to become Available after the pod is ready, and kubectl top / HPA
# depend on it.
attempts=0
until kubectl --request-timeout=20s get apiservice v1beta1.metrics.k8s.io \
  -o jsonpath='{.status.conditions[?(@.type=="Available")].status}' 2>/dev/null | grep -q True; do
  attempts=$((attempts + 1))
  if [ "${attempts}" -ge 30 ]; then
    kubectl --request-timeout=20s get apiservice v1beta1.metrics.k8s.io -o yaml >&2 || true
    fail "v1beta1.metrics.k8s.io did not become Available"
  fi
  sleep 2
done

echo "metrics-server v0.6.4 initialized"
